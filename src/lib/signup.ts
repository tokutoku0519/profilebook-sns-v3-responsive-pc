// ============================================================
// 新規登録のモード（招待制）と、登録の失敗メッセージ
//
// ・既定は「招待制」（invite）。公開登録に戻すときだけ NEXT_PUBLIC_SIGNUP_MODE=open にする
//   （本番の環境変数を足さなくても、招待制で動く）
// ・登録できるかどうかはサーバー（DB のトリガー＋ユーザー作成前フック。supabase/migrations/0004_invitations.sql）が決める。
//   画面は案内するだけ（画面だけで止めても、API を直接呼べば登録できてしまうため）
// ============================================================
export type SignupMode = 'invite' | 'open';
export const SIGNUP_MODE: SignupMode = process.env.NEXT_PUBLIC_SIGNUP_MODE === 'open' ? 'open' : 'invite';

/** 新しいアカウントの仮の表示名（0004 の handle_new_user と同じ）。これのままなら /setup へ案内する */
export const NEW_USER_DISPLAY_NAME = 'なまえ未設定';

/** フック（0004 の hook_before_user_created）が返す、そのまま見せてよいメッセージ */
const HOOK_MESSAGES = [
  '利用規約とプライバシーポリシーへの同意が必要です',
  'いまは招待されたメールアドレスでの登録だけを受け付けています',
  '招待コードを確認できませんでした。招待のメールアドレスとコードをご確認ください',
];

/** Supabase の登録エラーを、利用者に見せる言葉にする（招待コードや内部の理由は表示しない） */
export function signupErrorMessage(raw: string | undefined | null): string {
  const m = (raw ?? '').trim();
  const hook = HOOK_MESSAGES.find((h) => m.includes(h));
  if (hook) return hook;
  if (/already registered|already been registered|user already exists/i.test(m)) return 'このメールアドレスは登録済みです。ログインしてください';
  if (/signups? not allowed|signup is disabled/i.test(m)) return 'いまは新規登録を受け付けていません';
  if (/rate limit|too many/i.test(m)) return '短い時間に何度も試したため、しばらく受け付けられません。時間をおいてお試しください';
  if (/password/i.test(m)) return 'パスワードは 6 文字以上にしてください';
  // トリガーで止まったとき（Database error saving new user・MIRI_SIGNUP_BLOCKED）を含め、理由は区別しない
  return '招待コードを確認できませんでした。招待のメールアドレスとコードをご確認ください';
}

/** Google などの外部ログインで、登録が断られて戻ってきたときのメッセージ */
export function oauthErrorMessage(description: string | null): string {
  const d = description ?? '';
  const hook = HOOK_MESSAGES.find((h) => d.includes(h));
  if (hook) return hook;
  return 'いまは招待されたメールアドレスでの登録だけを受け付けています。招待を受け取った方は、招待のページからメールアドレスで登録してください';
}
