-- ============================================================
-- 0004（招待制の登録）のテスト（手元の PostgreSQL。検証用の形の DB に 0001〜0004 を適用してから実行）
-- 登録は、Supabase Auth と同じく auth.users に行を入れることで再現する。結果は PASS / FAIL。最後に rollback（何も残らない）
-- ============================================================
\set QUIET on
begin;
create function pg_temp.ok(c boolean, label text) returns void language plpgsql as $$
begin raise notice '% %', case when c then 'PASS' else 'FAIL' end, label; end $$;
-- 登録を試す：成功なら 'ok'、止められたら理由（MIRI_SIGNUP_BLOCKED:...）を返す
create function pg_temp.try_signup(p_email text, p_provider text, p_meta jsonb, p_id uuid default gen_random_uuid()) returns text language plpgsql as $$
begin
  insert into auth.users (id, email, raw_app_meta_data, raw_user_meta_data)
  values (p_id, p_email, jsonb_build_object('provider', p_provider, 'providers', jsonb_build_array(p_provider)), p_meta);
  return 'ok';
exception when others then return sqlerrm;
end $$;
create temp table t (k text primary key, v text);

-- ── 1. 発行：コードは 1 回だけ表示され、DB にはハッシュだけ
insert into t select 'alice2', code from public.issue_invitation('newbie@example.com', 14, 'テスト');
insert into t select 'other',  code from public.issue_invitation('other@example.com', 14);
insert into t select 'old',    code from public.issue_invitation('old@example.com', 14);
update public.invitations set expires_at = now() - interval '1 minute' where email = 'old@example.com';
insert into t select 'revoked', code from public.issue_invitation('revoked@example.com', 14);
select public.revoke_invitation('revoked@example.com');
select pg_temp.ok((select v from t where k = 'alice2') ~ '^[0-9A-F]{4}(-[0-9A-F]{4}){5}$', '発行：コードは 24 文字（4 文字ずつ区切り）');
select pg_temp.ok(not exists (select 1 from public.invitations i, t where t.k = 'alice2'
                               and (to_jsonb(i)::text ilike '%' || replace(t.v, '-', '') || '%' or to_jsonb(i)::text ilike '%' || t.v || '%')),
  '発行：招待の表にコードの平文は残らない（ハッシュだけ）');
do $$ begin
  perform public.issue_invitation('newbie@example.com', 14);
  perform pg_temp.ok(false, '発行：未使用の招待があるメールには二重に発行しない');
exception when others then perform pg_temp.ok(true, '発行：未使用の招待があるメールには二重に発行しない'); end $$;

-- ── 2. 拒否されるもの
select pg_temp.ok(pg_temp.try_signup('stranger@example.com', 'email', jsonb_build_object('terms_version', '1.1', 'terms_agreed', true)) like '%invite_required%', '拒否：招待コードなし');
select pg_temp.ok(pg_temp.try_signup('newbie@example.com', 'email', jsonb_build_object('invite_code', 'AAAA-BBBB-CCCC-DDDD-EEEE-FFFF', 'terms_version', '1.1', 'terms_agreed', true)) like '%invalid_invite%', '拒否：存在しないコード');
select pg_temp.ok(pg_temp.try_signup('someoneelse@example.com', 'email', jsonb_build_object('invite_code', (select v from t where k = 'alice2'), 'terms_version', '1.1', 'terms_agreed', true)) like '%invalid_invite%', '拒否：別のメールアドレスでは使えない');
select pg_temp.ok(pg_temp.try_signup('old@example.com', 'email', jsonb_build_object('invite_code', (select v from t where k = 'old'), 'terms_version', '1.1', 'terms_agreed', true)) like '%invalid_invite%', '拒否：期限切れ');
select pg_temp.ok(pg_temp.try_signup('revoked@example.com', 'email', jsonb_build_object('invite_code', (select v from t where k = 'revoked'), 'terms_version', '1.1', 'terms_agreed', true)) like '%invalid_invite%', '拒否：取り消し済み');
select pg_temp.ok(pg_temp.try_signup('newbie@example.com', 'email', jsonb_build_object('invite_code', (select v from t where k = 'alice2'), 'terms_version', '1.0', 'terms_agreed', true)) like '%consent_required%', '拒否：規約の版が古い');
select pg_temp.ok(pg_temp.try_signup('newbie@example.com', 'email', jsonb_build_object('invite_code', (select v from t where k = 'alice2'), 'terms_version', '1.1')) like '%consent_required%', '拒否：同意の印がない');
select pg_temp.ok(pg_temp.try_signup('newbie@example.com', 'google', jsonb_build_object('invite_code', (select v from t where k = 'alice2'), 'terms_version', '1.1', 'terms_agreed', true)) like '%provider_not_allowed%', '拒否：Google（コードと同意をそろえても）');
select pg_temp.ok(pg_temp.try_signup('newbie@example.com', 'google', jsonb_build_object('full_name', 'Google User', 'email', 'newbie@example.com')) like '%provider_not_allowed%', '拒否：Google の新規（ふつうの Google ログイン）');
select pg_temp.ok(pg_temp.try_signup('newbie@example.com', '', jsonb_build_object('full_name', 'x')) like '%invite_required%', '拒否：登録の経路が空でも、コードがなければ通らない（経路の偽装に頼らない）');
select pg_temp.ok((select count(*) from public.invitation_redemptions) = 0 and (select count(*) from auth.users where email in ('newbie@example.com','stranger@example.com')) = 0,
  '拒否のあと：アカウントも使用記録も作られていない');

-- ── 3. 正しい招待での登録
select pg_temp.ok(pg_temp.try_signup(' NewBie@Example.com ', 'email',
  jsonb_build_object('invite_code', lower(replace((select v from t where k = 'alice2'), '-', ' ')), 'terms_version', '1.1', 'terms_agreed', true, 'terms_agreed_at', '2000-01-01T00:00:00Z'),
  'aaaa0000-0000-4000-8000-00000000aaaa') = 'ok', '成功：招待のメール＋コード（大文字小文字・区切りの違いは許す）');
select pg_temp.ok(not exists (select 1 from auth.users u, t where t.k = 'alice2' and u.id = 'aaaa0000-0000-4000-8000-00000000aaaa'
                               and (u.raw_user_meta_data::text ilike '%' || replace(t.v, '-', '') || '%' or u.raw_user_meta_data ? 'invite_code')),
  '成功：アカウントの記録（ログイン情報に載る部分）に招待コードが残らない');
select pg_temp.ok((select count(*) from public.invitation_redemptions where user_id = 'aaaa0000-0000-4000-8000-00000000aaaa') = 1, '成功：使用記録ができる');
select pg_temp.ok((select terms_version = '1.1' and source = 'signup' and agreed_at > now() - interval '1 minute' from public.consent_records where user_id = 'aaaa0000-0000-4000-8000-00000000aaaa'),
  '成功：同意の記録は版 1.1・サーバーの時刻（画面から送られた 2000 年の日時は使わない）');
select pg_temp.ok((select username ~ '^user_[0-9a-f]{12}$' and display_name = 'なまえ未設定' from public.profiles where id = 'aaaa0000-0000-4000-8000-00000000aaaa'),
  '成功：表示名・ユーザー名にメールアドレスが使われない（D5）');
select pg_temp.ok(pg_temp.try_signup('newbie@example.com', 'email', jsonb_build_object('invite_code', (select v from t where k = 'alice2'), 'terms_version', '1.1', 'terms_agreed', true)) like '%invalid_invite%', '拒否：使用済みのコードはもう使えない');

-- ── 4. 途中で失敗したら、使用済みにならない（同じトランザクションで巻き戻る）
do $$ begin
  begin
    perform pg_temp.try_signup('other@example.com', 'email', jsonb_build_object('invite_code', (select v from t where k = 'other'), 'terms_version', '1.1', 'terms_agreed', true));
    raise exception 'あとの処理で失敗した';
  exception when raise_exception then null; end;
end $$;
select pg_temp.ok((select count(*) from public.invitation_redemptions r join public.invitations i on i.id = r.invitation_id where i.email = 'other@example.com') = 0
              and (select count(*) from auth.users where email = 'other@example.com') = 0, '途中失敗：アカウントも使用記録も残らない');
select pg_temp.ok(pg_temp.try_signup('other@example.com', 'email', jsonb_build_object('invite_code', (select v from t where k = 'other'), 'terms_version', '1.1', 'terms_agreed', true), 'bbbb0000-0000-4000-8000-00000000bbbb') = 'ok',
  '途中失敗のあと：同じ招待で登録し直せる');

-- ── 5. 放置されたアカウントを消すと、招待が使える状態に戻る
delete from auth.users where id = 'bbbb0000-0000-4000-8000-00000000bbbb';
select pg_temp.ok((select count(*) from public.invitation_redemptions where user_id = 'bbbb0000-0000-4000-8000-00000000bbbb') = 0, 'アカウントを消すと使用記録も消える');
select pg_temp.ok(pg_temp.try_signup('other@example.com', 'email', jsonb_build_object('invite_code', (select v from t where k = 'other'), 'terms_version', '1.1', 'terms_agreed', true)) = 'ok', '消したあと：同じ招待でもう一度登録できる');

-- ── 6. フック：分かりやすいメッセージ（判定できないときは通し、トリガーに任せる）
select pg_temp.ok((public.hook_before_user_created(jsonb_build_object('user', jsonb_build_object('email', 'x@example.com', 'app_metadata', jsonb_build_object('provider', 'email'), 'user_metadata', '{}'::jsonb)))) -> 'error' ->> 'message' like '招待コードを確認できませんでした%', 'フック：招待なしは分かりやすいメッセージで拒否');
select pg_temp.ok((public.hook_before_user_created(jsonb_build_object('user', jsonb_build_object('email', 'x@example.com', 'app_metadata', jsonb_build_object('provider', 'google'), 'user_metadata', '{}'::jsonb)))) -> 'error' ->> 'message' like 'いまは招待された%', 'フック：Google の新規は拒否');
select pg_temp.ok((public.hook_before_user_created(jsonb_build_object('user', jsonb_build_object('email', 'x@example.com', 'app_metadata', jsonb_build_object('provider', 'email'), 'user_metadata', jsonb_build_object('invite_code', 'X', 'terms_version', '1.1'))))) -> 'error' ->> 'http_code' = '403', 'フック：拒否は http_code 403');
select pg_temp.ok(public.hook_before_user_created('{"user":{"email":"x@example.com"}}'::jsonb) = '{}'::jsonb, 'フック：判定に必要な情報がなければ通す（本体のトリガーが止める）');
insert into t select 'hookok', code from public.issue_invitation('hookok@example.com', 14);
select pg_temp.ok(public.hook_before_user_created(jsonb_build_object('user', jsonb_build_object('email', 'hookok@example.com', 'app_metadata', jsonb_build_object('provider', 'email'),
  'user_metadata', jsonb_build_object('invite_code', (select v from t where k = 'hookok'), 'terms_version', '1.1', 'terms_agreed', true)))) = '{}'::jsonb, 'フック：正しい招待は通す（使用済みにはしない）');
select pg_temp.ok((select count(*) from public.invitation_redemptions r join public.invitations i on i.id = r.invitation_id where i.email = 'hookok@example.com') = 0, 'フック：判定だけで、使用済みにはしない');

-- ── 7. 既存のアカウント：ログイン（行の更新）には影響しない
update auth.users set raw_user_meta_data = coalesce(raw_user_meta_data, '{}'::jsonb) || '{"last_login_note":"x"}'::jsonb where email = 'miri-test-alice@example.com';
select pg_temp.ok((select count(*) from auth.users where email like 'miri-test-%@example.com') = 4, '既存の 4 アカウントはそのまま（更新もできる＝ログインに影響しない）');

-- ── 8. アプリ（anon・authenticated）からは見えない・使えない
select set_config('request.jwt.claims', json_build_object('sub', (select id from public.profiles where username = 'test_alice'), 'role', 'authenticated')::text, true);
set local role authenticated;
do $$ begin
  begin perform 1 from public.invitations; perform pg_temp.ok(false, 'アプリ：招待の表を読めない');
  exception when insufficient_privilege then perform pg_temp.ok(true, 'アプリ：招待の表を読めない'); end;
  begin perform public.issue_invitation('evil@example.com', 14); perform pg_temp.ok(false, 'アプリ：招待を発行できない');
  exception when insufficient_privilege then perform pg_temp.ok(true, 'アプリ：招待を発行できない'); end;
  begin perform public.hook_before_user_created('{}'::jsonb); perform pg_temp.ok(false, 'アプリ：フックの関数を呼べない');
  exception when insufficient_privilege then perform pg_temp.ok(true, 'アプリ：フックの関数を呼べない'); end;
  begin perform 1 from public.consent_records; perform pg_temp.ok(false, 'アプリ：同意の記録を直接読めない');
  exception when insufficient_privilege then perform pg_temp.ok(true, 'アプリ：同意の記録を直接読めない'); end;
  begin update public.signup_settings set mode = 'open'; perform pg_temp.ok(false, 'アプリ：招待制を勝手にやめられない');
  exception when insufficient_privilege then perform pg_temp.ok(true, 'アプリ：招待制を勝手にやめられない'); end;
end $$;
select pg_temp.ok((select agreed = false and current_version = '1.1' from public.my_consent_status()), '本人：同意の記録がなければ「なし」と分かる（/setup で同意画面を出す）');
select pg_temp.ok(public.record_my_consent('1.0') = false, '本人：古い版の同意は記録しない');
select pg_temp.ok(public.record_my_consent('1.1') = true, '本人：今の版で同意を記録できる');
select pg_temp.ok((select agreed from public.my_consent_status()), '本人：記録のあとは「あり」になる');
reset role;
select set_config('request.jwt.claims', '{"role":"anon"}', true);
set local role anon;
do $$ begin
  begin perform public.record_my_consent('1.1'); perform pg_temp.ok(false, 'ログインなし：同意の記録の関数を呼べない');
  exception when insufficient_privilege then perform pg_temp.ok(true, 'ログインなし：同意の記録の関数を呼べない'); end;
end $$;
reset role;

-- ── 9. 招待制をやめる（open）と、ふつうに登録できる
update public.signup_settings set mode = 'open';
select pg_temp.ok(pg_temp.try_signup('free@example.com', 'google', '{}'::jsonb) = 'ok', 'open にすると、招待なし・Google でも登録できる（やめるときは 1 行）');
rollback;
