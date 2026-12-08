// ============================================================
// 招待制の登録（画面）のテスト。仮の Supabase で、招待ページ・トップ・/login・/welcome・/setup を確かめる
// ※ 登録できるかどうかの判定そのもの（DB のトリガー・フック）は supabase/tests/closed-test/test_0004.sql で確かめる
// 使い方：NEXT_PUBLIC_APP_ENV=production NEXT_PUBLIC_SUPABASE_URL=http://mock.supabase.test NEXT_PUBLIC_SUPABASE_ANON_KEY=anon-test-key
//         で build → next start -p 3401 → PW=<playwright の index.js> node scripts/closed-test/invite_signup.mjs
// ============================================================
const _pw = await import(process.env.PW); const { chromium } = _pw.chromium ? _pw : _pw.default;
const BASE = 'http://localhost:3401';
const SB = 'http://mock.supabase.test';
const CODE = 'AB12-CD34-EF56-7890-ABCD-EF12';
const NEW_NAME = 'なまえ未設定';
const b64u = (o) => Buffer.from(JSON.stringify(o)).toString('base64url');
const exp = Math.floor(Date.now() / 1000) + 86400;
const users = {
  'ok@example.com': { id: '11111111-aaaa-4aaa-8aaa-111111111111' },
  'placeholder@example.com': { id: '22222222-aaaa-4aaa-8aaa-222222222222' },
};
const profiles = {};   // id → { username, display_name }
const consent = {};    // id → agreed?
const calls = { signup: [], recordConsent: 0 };
const userObj = (email) => ({ id: users[email].id, aud: 'authenticated', role: 'authenticated', email, app_metadata: { provider: 'email' }, user_metadata: {}, created_at: new Date().toISOString() });
const session = (email) => ({ access_token: `${b64u({ alg: 'HS256' })}.${b64u({ sub: users[email].id, role: 'authenticated', exp })}.sig`, token_type: 'bearer', expires_in: 86400, expires_at: exp, refresh_token: 'r', user: userObj(email) });
const subOf = (auth) => { try { return JSON.parse(Buffer.from((auth || '').replace('Bearer ', '').split('.')[1], 'base64url').toString()).sub; } catch { return null; } };

const results = []; let failed = 0;
const check = (label, ok, detail = '') => { results.push(`  ${ok ? '✅' : '❌'} ${label}${detail ? ` — ${detail}` : ''}`); if (!ok) failed++; };
const browser = await chromium.launch();

async function newPage() {
  const ctx = await browser.newContext({ viewport: { width: 1280, height: 900 } });
  await ctx.route(/fonts\.(googleapis|gstatic)\.com/, (r) => r.fulfill({ status: 200, body: '' }));
  await ctx.route(`${SB}/**`, async (route) => {
    const req = route.request(); const url = new URL(req.url()); const p = url.pathname; const m = req.method(); const q = decodeURIComponent(url.search);
    const obj = (req.headers()['accept'] || '').includes('vnd.pgrst.object');
    const json = (st, b) => route.fulfill({ status: st, contentType: 'application/json', headers: { 'content-range': '0-0/0' }, body: b === undefined ? '' : JSON.stringify(b) });
    const me = subOf(req.headers()['authorization']);
    if (p === '/auth/v1/signup') {
      const body = JSON.parse(req.postData() || '{}'); calls.signup.push(body);
      if (body.email === 'hook@example.com') return json(403, { code: 403, error_code: 'hook_error', msg: '招待コードを確認できませんでした。招待のメールアドレスとコードをご確認ください' });
      if (body.email === 'trigger@example.com') return json(500, { code: 500, error_code: 'unexpected_failure', msg: 'Database error saving new user' });
      if (body.email === 'confirm@example.com') return json(200, { id: '33333333-aaaa-4aaa-8aaa-333333333333', email: body.email, aud: 'authenticated', role: '', app_metadata: {}, user_metadata: {} });
      profiles[users[body.email].id] = { username: 'user_111111111111', display_name: NEW_NAME };
      return json(200, session(body.email));
    }
    if (p === '/auth/v1/token') {
      const body = JSON.parse(req.postData() || '{}');
      if (users[body.email]) { profiles[users[body.email].id] ??= { username: 'user_222222222222', display_name: NEW_NAME }; return json(200, session(body.email)); }
      return json(400, { error: 'invalid_grant' });
    }
    if (p.startsWith('/auth/v1/user')) { const e = Object.keys(users).find((k) => users[k].id === me); return e ? json(200, userObj(e)) : json(401, {}); }
    if (p.startsWith('/auth/v1/')) return json(200, {});
    if (p === '/rest/v1/rpc/my_consent_status') return json(200, [{ agreed: !!consent[me], current_version: '1.1' }]);
    if (p === '/rest/v1/rpc/record_my_consent') { const b = JSON.parse(req.postData() || '{}'); if (b.p_terms_version === '1.1') { consent[me] = true; calls.recordConsent++; return json(200, true); } return json(200, false); }
    if (p === '/rest/v1/profiles') {
      const idm = q.match(/id=eq\.([0-9a-f-]+)/); const um = q.match(/username=eq\.([^&]+)/);
      if (m === 'PATCH' && idm) { const b = JSON.parse(req.postData() || '{}'); profiles[idm[1]] = { ...profiles[idm[1]], ...b }; return json(200, [{ id: idm[1] }]); }
      if (um) { const hit = Object.entries(profiles).find(([, v]) => v.username === um[1]); const row = hit ? { id: hit[0], ...hit[1] } : null; return obj ? (row ? json(200, row) : json(406, { code: 'PGRST116' })) : json(200, row ? [row] : []); }
      const id = idm?.[1]; const row = id && profiles[id] ? { id, ...profiles[id], avatar_url: null, is_official: false, titles: [] } : null;
      return obj ? (row ? json(200, row) : json(406, { code: 'PGRST116' })) : json(200, row ? [row] : []);
    }
    if (m === 'GET' || m === 'HEAD') return obj ? json(406, { code: 'PGRST116' }) : json(200, []);
    return json(201, undefined);
  });
  const page = await ctx.newPage();
  const errs = []; page.on('pageerror', (e) => errs.push(e.message));
  return { ctx, page, errs };
}
async function fillInvite(page, email, agree = true) {
  await page.locator('input[type="email"]').fill(email);
  await page.locator('input[type="password"]').fill('secret123');
  if (agree) await page.locator('[data-invite-agree]').check();
}
const storageDump = (page) => page.evaluate(() => JSON.stringify({ ...localStorage }) + JSON.stringify({ ...sessionStorage }));

// 1. トップ・/login：新規登録はなく、招待ページへの案内だけ
{
  const { ctx, page } = await newPage();
  await page.goto(`${BASE}/`, { waitUntil: 'domcontentloaded' }); await page.waitForTimeout(800);
  const body = await page.locator('body').innerText();
  check('1-a トップ：「アカウントを作成する」はなく、招待ページへの案内がある', !body.includes('アカウントを作成する') && (await page.locator('[data-invite-link]').count()) === 1);
  check('1-b トップ：Google のボタンは「登録済みの方」のログイン用', body.includes('Googleでログイン（登録済みの方）'));
  await page.goto(`${BASE}/login`, { waitUntil: 'domcontentloaded' }); await page.waitForTimeout(800);
  const body2 = await page.locator('body').innerText();
  check('1-c /login：「アカウントを作成する」はなく、招待ページへの案内がある', !body2.includes('アカウントを作成する') && (await page.locator('[data-invite-link]').count()) === 1);
  await ctx.close();
}

// 2. 招待リンク：コードが入り、アドレスバーからは消える。同意しないと送れない
{
  const { ctx, page } = await newPage();
  await page.goto(`${BASE}/invite?code=${CODE}`, { waitUntil: 'domcontentloaded' }); await page.waitForTimeout(800);
  check('2-a 招待リンクのコードが欄に入る', (await page.locator('[data-invite-code]').inputValue()) === CODE);
  check('2-b アドレスバーからコードが消える', !page.url().includes(CODE) && new URL(page.url()).pathname === '/invite', page.url());
  await fillInvite(page, 'ok@example.com', false);
  check('2-c 同意しないと「登録する」を押せない', await page.locator('[data-invite-submit]').isDisabled());
  await ctx.close();
}

// 3. 正しい招待：送る内容・/setup・同意・はじめる
{
  calls.signup.length = 0;
  const { ctx, page, errs } = await newPage();
  await page.goto(`${BASE}/invite?code=${CODE}`, { waitUntil: 'domcontentloaded' }); await page.waitForTimeout(800);
  await fillInvite(page, 'ok@example.com');
  await page.locator('[data-invite-submit]').click();
  await page.waitForURL(/\/setup$/, { timeout: 10000 }).catch(() => {});
  const sent = calls.signup[0] ?? {};
  check('3-a 登録のときに、招待コード・同意の印・規約の版を一緒に送る', sent.data?.invite_code === CODE && sent.data?.terms_agreed === true && sent.data?.terms_version === '1.1', JSON.stringify(sent.data));
  check('3-b 登録できたら /setup（ID・表示名を最初に決める）', new URL(page.url()).pathname === '/setup', page.url());
  check('3-c 端末（localStorage・sessionStorage）に招待コードが残らない', !(await storageDump(page)).includes(CODE.replace(/-/g, '')) && !(await storageDump(page)).includes(CODE));
  await page.waitForTimeout(800);
  check('3-d /setup：同意の記録がないので、同意の欄が出る', (await page.locator('[data-setup-consent]').count()) === 1);
  await page.getByPlaceholder('miriid（英数字・_）').fill('invited_user');
  await page.getByPlaceholder('みんなに見える名前').fill('しょうたいさん');
  await page.waitForTimeout(800);
  const submit = page.locator('button[type="submit"]');
  check('3-e 同意するまで「はじめる」を押せない', await submit.isDisabled());
  await page.locator('[data-setup-consent] input[type="checkbox"]').check();
  await page.waitForTimeout(300);
  await submit.click();
  await page.waitForTimeout(2500);
  check('3-f 同意を記録してから進む（サーバーの関数を呼ぶ）', calls.recordConsent === 1, `${calls.recordConsent} 回`);
  check('3-g 表示名を決めたあとは、/setup に戻されずに進む', new URL(page.url()).pathname !== '/setup', page.url());
  check('3-h ページエラーなし', errs.length === 0, errs.join(' | '));
  await ctx.close();
}

// 4. 断られたとき：分かるメッセージ（理由の細部や内部のエラーは出さない）
{
  const { ctx, page } = await newPage();
  await page.goto(`${BASE}/invite?code=${CODE}`, { waitUntil: 'domcontentloaded' }); await page.waitForTimeout(800);
  await fillInvite(page, 'hook@example.com'); await page.locator('[data-invite-submit]').click(); await page.waitForTimeout(1500);
  check('4-a フックの拒否：「招待コードを確認できませんでした…」を表示', (await page.locator('[data-invite-error]').innerText()).includes('招待コードを確認できませんでした'));
  await fillInvite(page, 'trigger@example.com'); await page.locator('[data-invite-submit]').click(); await page.waitForTimeout(1500);
  const msg = await page.locator('[data-invite-error]').innerText();
  check('4-b トリガーの拒否（Database error）：内部のエラーではなく同じ案内を表示', msg.includes('招待コードを確認できませんでした') && !/Database|MIRI_/.test(msg), msg);
  check('4-c 断られても /invite のまま（アプリには入らない）', new URL(page.url()).pathname === '/invite');
  await fillInvite(page, 'confirm@example.com'); await page.locator('[data-invite-submit]').click(); await page.waitForTimeout(1500);
  check('4-d 確認メールが必要な設定のとき：「確認メールを送信しました」', (await page.locator('[data-invite="email-sent"]').count()) === 1);
  await ctx.close();
}

// 5. Google などで登録が断られて戻ってきたとき
{
  const { ctx, page } = await newPage();
  await page.goto(`${BASE}/welcome?error=access_denied&error_description=${encodeURIComponent('Database error saving new user')}`, { waitUntil: 'domcontentloaded' }); await page.waitForTimeout(1000);
  const t = await page.locator('body').innerText();
  check('5-a /welcome：「登録できませんでした」と招待制の案内を表示（内部のエラーは出さない）', (await page.locator('[data-welcome="denied"]').count()) === 1 && t.includes('招待') && !t.includes('Database'), t.slice(0, 80));
  check('5-b アドレスバーからエラーの内容が消える', !page.url().includes('error'));
  await ctx.close();
}

// 6. 表示名が仮のままのアカウント（例：Google で登録された人）は、ログインすると /setup へ
{
  const { ctx, page } = await newPage();
  await page.goto(`${BASE}/`, { waitUntil: 'domcontentloaded' }); await page.waitForTimeout(800);
  await page.getByPlaceholder('メールアドレス').fill('placeholder@example.com');
  await page.getByPlaceholder(/パスワード/).fill('secret123');
  await page.locator('button[type="submit"]').click();
  await page.waitForURL(/\/setup$/, { timeout: 10000 }).catch(() => {});
  check('6 表示名が「なまえ未設定」のままなら、ログイン後に /setup へ', new URL(page.url()).pathname === '/setup', page.url());
  await ctx.close();
}

await browser.close();
console.log(results.join('\n'));
console.log(`\n${failed ? `❌ ${failed} 件が失敗` : '✅ すべて合格'}（${results.length} 項目）`);
process.exit(failed ? 1 : 0);
