'use client';

// ============================================================
// 招待ページ（/invite?code=…）：招待されたメールアドレスで新規登録する
//
// ・登録できるかどうかはサーバー（DB のトリガー＋フック）が決める。この画面は、招待コード・同意の印・規約の版を
//   登録のときに一緒に送るだけ（サーバーで照合し、コードはアカウントの記録に残さない）
// ・招待コードは端末に保存しない。アドレスバーからもすぐ消す
// ============================================================
import { useCallback, useEffect, useState } from 'react';
import { useRouter } from 'next/navigation';
import { supabase } from '@/lib/supabase';
import { TERMS_VERSION } from '@/lib/terms';
import { prepareLocalForUser } from '@/lib/localData';
import { signupErrorMessage } from '@/lib/signup';
import { Turnstile, TURNSTILE_ENABLED, resetTurnstile } from '@/components/Turnstile';

function setAuthCookie() {
  const expires = new Date(Date.now() + 30 * 24 * 60 * 60 * 1000).toUTCString();
  document.cookie = `miri_auth=1; path=/; expires=${expires}; SameSite=Strict`;
}

export default function InvitePage() {
  const router = useRouter();
  const [code, setCode] = useState('');
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [agreed, setAgreed] = useState(false);
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState('');
  const [emailSent, setEmailSent] = useState(false);
  const [captchaToken, setCaptchaToken] = useState('');
  const onToken = useCallback((t: string) => setCaptchaToken(t), []);

  // 招待リンクのコードを読み、アドレスバーからは消す（履歴・画面の共有に残さない）
  useEffect(() => {
    const params = new URLSearchParams(window.location.search);
    const c = params.get('code');
    if (c) {
      setCode(c);
      window.history.replaceState({}, '', '/invite');
    }
  }, []);

  async function handleSubmit(e: React.FormEvent) {
    e.preventDefault();
    setError('');
    if (!code.trim()) { setError('招待コードを入力してください'); return; }
    if (!agreed) { setError('利用規約とプライバシーポリシーへの同意が必要です'); return; }
    if (!supabase) { setError('設定エラーです'); return; }
    setLoading(true);

    if (TURNSTILE_ENABLED) {
      if (!captchaToken) { setError('「私はロボットではありません」の確認を完了してください'); setLoading(false); return; }
      try {
        const res = await fetch('/api/turnstile', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ token: captchaToken }) });
        const j = await res.json().catch(() => ({ success: false }));
        if (!j.success) { setError('ボット確認に失敗しました。もう一度お試しください'); setCaptchaToken(''); resetTurnstile(); setLoading(false); return; }
      } catch { setError('確認に失敗しました。通信環境をご確認ください'); setLoading(false); return; }
    }

    const { data, error: err } = await supabase.auth.signUp({
      email: email.trim(),
      password,
      options: {
        // サーバー（0004）が照合する：招待コード・同意の印・規約の版。コードは登録時にアカウントの記録から消される
        data: { invite_code: code.trim(), terms_agreed: true, terms_version: TERMS_VERSION },
        emailRedirectTo: `${window.location.origin}/welcome`,
      },
    });
    if (err) {
      setError(signupErrorMessage(err.message));
      setLoading(false); setCaptchaToken(''); resetTurnstile();
      return;
    }
    setCode('');   // 画面の状態からも消す
    if (data.session) {
      try {
        prepareLocalForUser(data.user?.id);   // 前にこの端末を使っていた人のデータを消す
        localStorage.removeItem('miri_username');
        localStorage.removeItem('miri_displayname');
      } catch {}
      setAuthCookie();
      router.push('/setup');   // ID・表示名を最初に決めてもらう
    } else {
      setEmailSent(true);
    }
    setLoading(false);
  }

  if (emailSent) {
    return (
      <div className="flex min-h-screen items-center justify-center bg-base px-6">
        <div className="w-full max-w-sm rounded-[32px] bg-white p-8 text-center shadow-card" data-invite="email-sent">
          <p className="mb-4 text-3xl">📧</p>
          <p className="mb-2 text-lg font-black text-ink">確認メールを送信しました</p>
          <p className="text-sm font-bold leading-6 text-muted">招待されたメールアドレスに届いたリンクを開くと、登録が完了します。</p>
        </div>
      </div>
    );
  }

  return (
    <div className="flex min-h-screen flex-col items-center justify-center gap-8 bg-base px-6 py-10">
      <div className="flex flex-col items-center gap-3">
        <img src="/icon.png" alt="Miri" className="h-20 w-20 rounded-[24px] shadow-card" />
        <p className="text-2xl font-black text-ink">Miri</p>
        <p className="text-sm font-bold text-muted">招待を受け取った方の登録</p>
      </div>

      <div className="w-full max-w-sm rounded-[32px] bg-white p-8 shadow-card">
        <form onSubmit={handleSubmit} className="flex flex-col gap-4" data-invite="form">
          <label className="flex flex-col gap-1">
            <span className="text-xs font-black text-muted">招待コード</span>
            <input value={code} onChange={(e) => setCode(e.target.value)} required autoComplete="off" spellCheck={false}
              placeholder="XXXX-XXXX-XXXX-XXXX-XXXX-XXXX" data-invite-code
              className="h-12 w-full rounded-full border-2 border-purple/20 bg-base px-5 font-mono text-sm font-bold text-ink placeholder:text-muted focus:border-pink focus:outline-none" />
          </label>
          <label className="flex flex-col gap-1">
            <span className="text-xs font-black text-muted">招待されたメールアドレス</span>
            <input type="email" value={email} onChange={(e) => setEmail(e.target.value)} required autoComplete="email"
              placeholder="メールアドレス"
              className="h-12 w-full rounded-full border-2 border-purple/20 bg-base px-5 text-sm font-bold text-ink placeholder:text-muted focus:border-pink focus:outline-none" />
          </label>
          <label className="flex flex-col gap-1">
            <span className="text-xs font-black text-muted">パスワード</span>
            <input type="password" value={password} onChange={(e) => setPassword(e.target.value)} required minLength={6} autoComplete="new-password"
              placeholder="パスワード（6文字以上）"
              className="h-12 w-full rounded-full border-2 border-purple/20 bg-base px-5 text-sm font-bold text-ink placeholder:text-muted focus:border-pink focus:outline-none" />
          </label>
          <div className="rounded-2xl bg-base px-4 py-3">
            <label className="flex cursor-pointer items-start gap-3">
              <input type="checkbox" checked={agreed} onChange={(e) => { setAgreed(e.target.checked); setError(''); }} data-invite-agree
                className="mt-0.5 h-5 w-5 shrink-0 cursor-pointer accent-pink" />
              <span className="text-xs font-bold leading-5 text-ink">
                <a href="/terms" target="_blank" rel="noopener noreferrer" className="text-pink underline">利用規約</a>
                と
                <a href="/privacy" target="_blank" rel="noopener noreferrer" className="text-pink underline">プライバシーポリシー</a>
                に同意します
              </span>
            </label>
            <p className="mt-2 pl-8 text-[10px] font-bold leading-4 text-muted">
              プロフィールや公開設定の回答は、他のユーザーや未ログインの訪問者にも公開されます（項目ごとに公開／フォロワー限定／非公開を選べます）。また、本サービスには企業からのPR質問が含まれ、回答データは個人を特定できない統計データに加工したうえで、企業のリサーチ等に利用・提供されることがあります。
            </p>
          </div>
          {TURNSTILE_ENABLED && <Turnstile onToken={onToken} />}
          {error && <p className="text-center text-xs font-bold leading-5 text-red-500" role="alert" data-invite-error>{error}</p>}
          <button type="submit" disabled={loading || !agreed} data-invite-submit
            className="h-12 w-full rounded-full bg-pink text-sm font-black text-white shadow-floating transition active:scale-[0.98] disabled:opacity-60">
            {loading ? '...' : '登録する'}
          </button>
        </form>
        <a href="/" className="mt-4 block w-full text-center text-xs font-bold text-muted">← すでにアカウントをお持ちの方はログイン</a>
      </div>
    </div>
  );
}
