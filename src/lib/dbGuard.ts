// ============================================================
// プレビュー（Vercel の Preview）が本番のデータベースにつながらないようにする安全装置
//
// ・プレビューでは、検証用 DB の印（NEXT_PUBLIC_DB_LABEL=staging）があるときだけ Supabase の URL を返す。
//   印がなければ、Supabase には一切つながない（画面は「設定がない」状態で動く）。
// ・本番（Production）と手元の開発には影響しない。
// ・プレビューかどうかは、ブラウザでは NEXT_PUBLIC_VERCEL_ENV（Vercel のシステム環境変数を公開する設定が必要）、
//   サーバーでは VERCEL_ENV で判断する。
// ============================================================
export function isPreviewDeploy(): boolean {
  return (process.env.NEXT_PUBLIC_VERCEL_ENV || process.env.VERCEL_ENV) === 'preview';
}

/** この配信で使ってよい Supabase の URL。プレビューで検証用の印がなければ null（つながない） */
export function supabaseUrlOrNull(): string | null {
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL || null;
  if (!url) return null;
  if (isPreviewDeploy() && process.env.NEXT_PUBLIC_DB_LABEL !== 'staging') return null;
  return url;
}

// ============================================================
// 二重目の安全装置：プレビューでは、つながった DB が本当に検証用かを、DB 自身に確かめてから使う
//
// ・検証用の DB にだけ public.miri_environment()（'staging' を返すだけの関数。
//   supabase/staging/01_environment_marker.sql）がある。本番には作らない。
// ・プレビューでは、Supabase へのすべての通信（読み書き・ログイン）の前に、公開キー（anon）でこの関数を呼ぶ。
//   'staging' が返ったときだけ通す。返らなければ（関数がない＝本番かもしれない／届かない）、通信を止めて 503 を返す。
// ・環境変数の取り違え（DB_LABEL=staging のまま本番の URL を入れた、など）でも、本番の DB は読み書きされない。
// ・本番（Production）と手元の開発では何もしない（いつもどおりの通信）。
// ============================================================
export type PreviewDbStatus = 'staging' | 'not_staging' | 'unreachable' | 'not_configured';

const MARKER_PATH = '/rest/v1/rpc/miri_environment';
const RETRY_MS = 15_000;   // 確認できなかったときは、15 秒たったらもう一度確かめる（確認できたら、その後は確かめ直さない）
let cachedStatus: { status: PreviewDbStatus; at: number } | null = null;
let inflight: Promise<PreviewDbStatus> | null = null;

function rawFetch(): typeof fetch {
  return (input: RequestInfo | URL, init?: RequestInit) => globalThis.fetch(input, init);
}

/** 検証用の目印を DB に問い合わせる（キャッシュなし）。公開キーだけを使う */
export async function checkStagingMarker(base: typeof fetch = rawFetch()): Promise<PreviewDbStatus> {
  const url = supabaseUrlOrNull();
  const anon = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY;
  if (!url || !anon) return 'not_configured';
  try {
    const res = await base(`${url.replace(/\/+$/, '')}${MARKER_PATH}`, {
      method: 'POST',
      headers: { apikey: anon, Authorization: `Bearer ${anon}`, 'Content-Type': 'application/json', Accept: 'application/json' },
      body: '{}',
      cache: 'no-store',
    });
    if (res.status >= 500) return 'unreachable';
    if (!res.ok) return 'not_staging';            // 関数がない（404）・鍵が違う（401）など
    const body = await res.json().catch(() => null);
    return body === 'staging' ? 'staging' : 'not_staging';
  } catch {
    return 'unreachable';
  }
}

/** プレビューの接続先の状態（キャッシュあり）。本番・開発では常に 'staging' 扱い（＝止めない） */
export async function previewDbStatus(base: typeof fetch = rawFetch()): Promise<PreviewDbStatus> {
  if (!isPreviewDeploy()) return 'staging';
  if (cachedStatus && (cachedStatus.status === 'staging' || Date.now() - cachedStatus.at < RETRY_MS)) return cachedStatus.status;
  if (!inflight) {
    inflight = checkStagingMarker(base)
      .then((status) => { cachedStatus = { status, at: Date.now() }; return status; })
      .finally(() => { inflight = null; });
  }
  return inflight;
}

/** プレビューで DB を使ってよいか（本番・開発では常に true） */
export async function previewDbAllowed(): Promise<boolean> {
  return (await previewDbStatus()) === 'staging';
}

function requestUrl(input: RequestInfo | URL): string {
  if (typeof input === 'string') return input;
  if (input instanceof URL) return input.href;
  return input.url;
}

/** Supabase のクライアントに渡す fetch。プレビューでは、目印を確かめてから通す（確かめられなければ 503） */
export function previewSafeFetch(base?: typeof fetch): typeof fetch {
  const f = base ?? rawFetch();
  return async (input: RequestInfo | URL, init?: RequestInit) => {
    if (requestUrl(input).includes(MARKER_PATH)) return f(input, init);
    const status = await previewDbStatus(f);
    if (status === 'staging') return f(input, init);
    const body = {
      code: 'MIRI_PREVIEW_DB_UNVERIFIED',
      message: 'プレビューの接続先が検証用のデータベースだと確認できないため、読み書き・ログインを止めています',
      details: status,
      hint: 'supabase/staging/01_environment_marker.sql を検証用の DB に適用し、プレビューの環境変数を確認してください',
    };
    return new Response(JSON.stringify(body), { status: 503, headers: { 'Content-Type': 'application/json' } });
  };
}

/**
 * Supabase のクライアントの設定に、プレビューの安全装置を足す。
 * 本番・開発では、渡された設定をそのまま返す（通信の仕方は今までと同じ）。
 */
export function withPreviewGuard<T extends Record<string, any> | undefined>(options?: T): T {
  if (!isPreviewDeploy()) return options as T;
  const opts: Record<string, any> = options ?? {};
  return { ...opts, global: { ...(opts.global ?? {}), fetch: previewSafeFetch(opts.global?.fetch) } } as unknown as T;
}
