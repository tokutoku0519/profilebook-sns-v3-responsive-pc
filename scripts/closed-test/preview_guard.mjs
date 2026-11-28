// ============================================================
// プレビューの安全装置のテスト：つながった DB が検証用だと確かめられないと、読み書き・ログインを止めるか
//
// 仮の Supabase（http://localhost:54398）の「検証用の目印」（rpc/miri_environment）を
//   on：'staging' を返す ／ off：関数がない（404。本番と同じ）／ down：500（届かない）
// に切りかえて確かめる。ブラウザの通信は Playwright で、サーバーの通信（/api/env-check）は小さな HTTP サーバーで受ける。
//
// 使い方（プレビューとしてビルド）：
//   NEXT_PUBLIC_VERCEL_ENV=preview NEXT_PUBLIC_DB_LABEL=staging NEXT_PUBLIC_APP_ENV=production \
//   NEXT_PUBLIC_SUPABASE_URL=http://localhost:54398 NEXT_PUBLIC_SUPABASE_ANON_KEY=anon-test-key npm run build
//   VERCEL_ENV=preview npx next start -p 3401
//   PW=<playwright の index.js> node scripts/closed-test/preview_guard.mjs
// 本番としてビルドした場合（NEXT_PUBLIC_VERCEL_ENV=production、VERCEL_ENV=production）は MODE=production を付けて実行：
//   目印の問い合わせを一度もしないこと・/api/env-check が 404 になることを確かめる
// ============================================================
import http from 'node:http';
const _pw = await import(process.env.PW); const { chromium } = _pw.chromium ? _pw : _pw.default;
const BASE = 'http://localhost:3401';
const SB = 'http://localhost:54398';
const PROD = process.env.MODE === 'production';
let marker = 'on';
const hits = { marker: 0, auth: 0, rest: 0, writes: 0 };

function markerReply() {
  if (marker === 'on') return { status: 200, body: JSON.stringify('staging') };
  if (marker === 'off') return { status: 404, body: JSON.stringify({ code: 'PGRST202', message: 'Could not find the function public.miri_environment' }) };
  return { status: 500, body: JSON.stringify({ message: 'down' }) };
}
// サーバー（/api/env-check）からの問い合わせを受ける
const server = http.createServer((req, res) => {
  if (req.url.startsWith('/rest/v1/rpc/miri_environment')) { hits.marker++; const r = markerReply(); res.writeHead(r.status, { 'content-type': 'application/json' }); res.end(r.body); return; }
  res.writeHead(404); res.end();
});
await new Promise((r) => server.listen(54398, r));

const U = { id: 'aaaaaaaa-2222-4222-8222-222222222222', email: 'guard@example.com', username: 'user_guard', created_at: '2026-07-01T00:00:00Z' };
const BOOK = { nickname: 'まもるくん', __game: { coins: 10, setupBonus: '1', dailyLogin: new Date().toDateString(), loginStreak: 1 }, __rev: 'r0' };
const b64u = (o) => Buffer.from(JSON.stringify(o)).toString('base64url');
const exp = Math.floor(Date.now() / 1000) + 86400;
const userObj = { id: U.id, aud: 'authenticated', role: 'authenticated', email: U.email, app_metadata: {}, user_metadata: {}, created_at: U.created_at };
const session = { access_token: `${b64u({ alg: 'HS256' })}.${b64u({ sub: U.id, role: 'authenticated', exp })}.sig`, token_type: 'bearer', expires_in: 86400, expires_at: exp, refresh_token: 'r', user: userObj };

const results = []; let failed = 0;
const check = (label, ok, detail = '') => { results.push(`  ${ok ? '✅' : '❌'} ${label}${detail ? ` — ${detail}` : ''}`); if (!ok) failed++; };
const browser = await chromium.launch();

async function newPage() {
  const ctx = await browser.newContext({ viewport: { width: 1366, height: 900 } });
  await ctx.route(/fonts\.(googleapis|gstatic)\.com/, (r) => r.fulfill({ status: 200, body: '' }));
  await ctx.route(`${SB}/**`, async (route) => {
    const req = route.request(); const url = new URL(req.url()); const p = url.pathname; const m = req.method();
    const obj = (req.headers()['accept'] || '').includes('vnd.pgrst.object');
    const json = (st, b) => route.fulfill({ status: st, contentType: 'application/json', headers: { 'content-range': '0-0/0', 'access-control-allow-origin': '*' }, body: b === undefined ? '' : JSON.stringify(b) });
    if (p === '/rest/v1/rpc/miri_environment') { hits.marker++; const r = markerReply(); return route.fulfill({ status: r.status, contentType: 'application/json', body: r.body }); }
    if (p.startsWith('/auth/v1/')) {
      hits.auth++;
      if (p === '/auth/v1/token') return json(200, session);
      if (p.startsWith('/auth/v1/user')) return json(200, userObj);
      return json(200, {});
    }
    hits.rest++;
    if (m !== 'GET' && m !== 'HEAD') hits.writes++;
    if (p === '/rest/v1/profiles') { const row = { id: U.id, username: U.username, display_name: 'まもる', avatar_url: null, is_official: false, titles: [] }; return obj ? json(200, row) : json(200, [row]); }
    if (p === '/rest/v1/profile_book') {
      if (m === 'GET') return obj ? json(200, { book: BOOK }) : json(200, [{ book: BOOK }]);
      return json(200, [{ id: U.id }]);
    }
    if (m === 'GET' || m === 'HEAD') return obj ? json(406, { code: 'PGRST116' }) : json(200, []);
    return json(201, undefined);
  });
  const page = await ctx.newPage();
  const errs = []; page.on('pageerror', (e) => errs.push(e.message));
  return { ctx, page, errs };
}
async function login(page) {
  await page.goto(`${BASE}/`, { waitUntil: 'domcontentloaded' }); await page.waitForTimeout(800);
  const tab = page.getByRole('button', { name: /^ログイン$/ }); if (await tab.count() > 1) await tab.first().click();
  await page.getByPlaceholder('メールアドレス').fill(U.email);
  await page.getByPlaceholder(/パスワード/).fill('secret123');
  await page.locator('button[type="submit"]').click();
  await page.waitForFunction(() => /^\/user_/.test(location.pathname), null, { timeout: 12000 }).catch(() => {});
  await page.waitForTimeout(1500);
}
const reset = () => { for (const k of Object.keys(hits)) hits[k] = 0; };
const envCheck = async () => { const r = await fetch(`${BASE}/api/env-check`); return { status: r.status, body: r.status === 200 ? await r.json() : null }; };

if (PROD) {
  // 本番としてビルドしたもの：安全装置は働かない（いつもどおり）
  reset(); marker = 'off';
  const { ctx, page, errs } = await newPage();
  await login(page);
  check('本番：目印がなくても、いつもどおりログイン・読みこみができる', /^\/user_guard/.test(new URL(page.url()).pathname) && hits.auth > 0 && hits.rest > 0, new URL(page.url()).pathname);
  check('本番：目印の問い合わせを一度もしない（通信の仕方は今までと同じ）', hits.marker === 0, `${hits.marker} 回`);
  check('本番：/api/env-check は 404', (await envCheck()).status === 404);
  check('本番：赤い警告は出ない', (await page.locator('[data-preview-db-warning]').count()) === 0);
  check('本番：ページエラーなし', errs.length === 0, errs.join(' | '));
  await ctx.close();
} else {
  // 1. 目印あり（検証用）
  reset(); marker = 'on';
  { const r = await envCheck();
    check('1-a 目印あり：/api/env-check が「OK：検証用」・dataAccess=allowed（service_role キーなし）', r.body?.markerCheck === 'staging' && r.body?.dataAccess === 'allowed' && r.body?.serviceRoleKeySet === false && /^OK/.test(r.body?.verdict ?? ''), JSON.stringify({ v: r.body?.verdict, m: r.body?.markerCheck, d: r.body?.dataAccess })); }
  { const { ctx, page, errs } = await newPage();
    await login(page);
    check('1-b 目印あり：ログインしてアプリに入れる・プロフ帳を読める', /^\/user_guard/.test(new URL(page.url()).pathname) && hits.auth > 0 && hits.rest > 0, `${new URL(page.url()).pathname} auth=${hits.auth} rest=${hits.rest}`);
    check('1-c 目印の問い合わせは、ページを開いてから 1 回だけ（毎回の通信のたびには聞かない）', hits.marker >= 1 && hits.marker <= 3, `${hits.marker} 回（サーバーの確認を含む）`);
    check('1-d 目印あり：赤い警告は出ない', (await page.locator('[data-preview-db-warning]').count()) === 0);
    check('1-e ページエラーなし', errs.length === 0, errs.join(' | '));
    await ctx.close(); }

  // 2. 目印なし（本番と同じ）
  reset(); marker = 'off';
  { const r = await envCheck();
    check('2-a 目印なし：/api/env-check が「危険」・dataAccess=blocked', r.body?.markerCheck === 'not_staging' && r.body?.dataAccess === 'blocked' && /^危険/.test(r.body?.verdict ?? ''), JSON.stringify({ m: r.body?.markerCheck, d: r.body?.dataAccess })); }
  { const { ctx, page, errs } = await newPage();
    await login(page);
    check('2-b 目印なし：ログインの通信を DB に送らない（止める）', hits.auth === 0, `auth=${hits.auth}`);
    check('2-c 目印なし：データの読み書きを一度も DB に送らない', hits.rest === 0 && hits.writes === 0, `rest=${hits.rest} writes=${hits.writes}`);
    check('2-d 目印なし：アプリには入れない', !/^\/user_guard/.test(new URL(page.url()).pathname), new URL(page.url()).pathname);
    check('2-f 目印なし：画面の上に赤い警告（本番の可能性・止めている）が出る', (await page.locator('[data-preview-db-warning="not_staging"]').count()) === 1);
    check('2-e ページエラーなし', errs.length === 0, errs.join(' | '));
    await ctx.close(); }

  // 3. 届かない → あとで目印が確かめられれば、再読みこみで使えるようになる
  reset(); marker = 'down';
  { const r = await envCheck();
    check('3-a 届かない：/api/env-check が「確認できない」・dataAccess=blocked', r.body?.markerCheck === 'unreachable' && r.body?.dataAccess === 'blocked', JSON.stringify({ m: r.body?.markerCheck, d: r.body?.dataAccess })); }
  { const { ctx, page } = await newPage();
    await login(page);
    check('3-b 届かない：ログイン・データの通信を止める', hits.auth === 0 && hits.rest === 0, `auth=${hits.auth} rest=${hits.rest}`);
    marker = 'on'; reset();
    await page.waitForTimeout(16000);   // 確認できなかったときは 15 秒後に確かめ直す
    await login(page);
    check('3-c 届くようになれば、15 秒後の確かめ直しで使えるようになる', /^\/user_guard/.test(new URL(page.url()).pathname) && hits.auth > 0, `${new URL(page.url()).pathname} auth=${hits.auth}`);
    await ctx.close(); }
}

await browser.close(); server.close();
console.log(results.join('\n'));
console.log(`\n${failed ? `❌ ${failed} 件が失敗` : '✅ すべて合格'}（${results.length} 項目）`);
process.exit(failed ? 1 : 0);
