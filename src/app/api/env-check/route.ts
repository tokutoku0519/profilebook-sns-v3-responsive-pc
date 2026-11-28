import { NextResponse } from 'next/server';
import { checkStagingMarker, isPreviewDeploy, supabaseUrlOrNull } from '@/lib/dbGuard';
import { getRuntime } from '@/lib/translation/server/service';

// ============================================================
// プレビューが「どのデータベースにつながっているか」を確かめるページ（/api/env-check）
//
// ・本番（Production）では 404（何も返さない）
// ・秘密の値（キー）は返さない。返すのは、つながっている Supabase のホスト名・目印の有無・設定の有無だけ
// ・判定：つながった DB に、検証用の目印 public.miri_environment()（'staging' を返す。
//   supabase/staging/01_environment_marker.sql）があるかを、公開キー（anon）だけで確かめる。
//   service_role キーは使わない。本番の DB には目印がないので、もし本番につながっていれば「危険」と出る
// ・プレビューのアプリは、目印を確かめられないあいだ、DB の読み書き・ログインを止める（src/lib/dbGuard.ts）
// ============================================================
export const dynamic = 'force-dynamic';
export const runtime = 'nodejs';

export async function GET() {
  if (process.env.VERCEL_ENV === 'production') return new NextResponse('Not Found', { status: 404 });

  const raw = process.env.NEXT_PUBLIC_SUPABASE_URL || '';
  let host: string | null = null;
  try { host = raw ? new URL(raw).host : null; } catch { host = 'invalid'; }
  const connected = !!supabaseUrlOrNull();

  const marker = await checkStagingMarker();   // 'staging' | 'not_staging' | 'unreachable' | 'not_configured'
  const stagingMarker = marker === 'staging' ? true : marker === 'not_staging' ? false : null;
  const preview = isPreviewDeploy();
  // プレビューのアプリが DB を使えるか（目印を確かめられたときだけ）。本番・開発では安全装置は働かない
  const dataAccess = !preview ? 'not_guarded' : marker === 'staging' ? 'allowed' : 'blocked';

  const verdict = !connected
    ? 'DB につながっていない（安全。検証用の値が未設定か、NEXT_PUBLIC_DB_LABEL=staging がない）'
    : marker === 'staging'
      ? 'OK：検証用（miri-staging）につながっている'
      : marker === 'not_staging'
        ? '危険：検証用の目印がない DB につながっている（本番の可能性）。アプリは読み書き・ログインを止めています。環境変数を見直すか、検証用の DB に 01_environment_marker.sql を適用してください'
        : '確認できない：DB に届かない。アプリは読み書き・ログインを止めています。しばらくして再読みこみしてください';

  let translationEnabled: boolean | null = null;
  try { translationEnabled = getRuntime().cfg.enabled; } catch { translationEnabled = null; }

  return NextResponse.json({
    verdict,
    vercelEnv: process.env.VERCEL_ENV ?? null,
    isPreview: preview,
    // ブラウザ側の安全装置が働くには、Vercel が NEXT_PUBLIC_VERCEL_ENV を公開している必要がある
    browserGuardActive: process.env.NEXT_PUBLIC_VERCEL_ENV === 'preview',
    appEnv: process.env.NEXT_PUBLIC_APP_ENV ?? null,
    dbLabel: process.env.NEXT_PUBLIC_DB_LABEL ?? null,
    supabaseHost: host,
    connected,
    stagingMarker,
    markerCheck: marker,
    dataAccess,
    serviceRoleKeySet: !!process.env.SUPABASE_SERVICE_ROLE_KEY,
    translationEnabled,
    branch: process.env.VERCEL_GIT_COMMIT_REF ?? null,
    commit: (process.env.VERCEL_GIT_COMMIT_SHA ?? '').slice(0, 7) || null,
  }, { headers: { 'cache-control': 'no-store' } });
}
