-- ============================================================
-- 0003（交換日記を作れない不具合の修正）のテスト（手元の PostgreSQL。検証用の形の DB に 0001・0002・0003 を適用してから実行）
-- アプリと同じ順番で操作する：日記を作って読み返す → 招待 → 最初の書き込み → 招待された人が書く・直す
-- 結果は PASS / FAIL で表示する。最後に rollback するので、DB には何も残らない
-- ============================================================
\set QUIET on
begin;
create function pg_temp.ok(c boolean, label text) returns void language plpgsql as $$
begin raise notice '% %', case when c then 'PASS' else 'FAIL' end, label; end $$;
create function pg_temp.as_user(u text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', (select id from public.profiles where username = u), 'role', 'authenticated')::text, true);
$$;
grant execute on all functions in schema pg_temp to anon, authenticated;
create temp table ids (k text primary key, v uuid);
grant all on ids to anon, authenticated;

-- ── alice：招待制の日記を作る（アプリと同じ insert ... returning）
select pg_temp.as_user('test_alice'); set local role authenticated;
do $$ declare x uuid; begin
  insert into public.diary_pages (theme, created_by, visibility) values ('__0003 招待日記', auth.uid(), 'mentioned') returning id into x;
  insert into ids values ('mentioned', x);
  perform pg_temp.ok(x is not null, 'alice：招待制の日記を作って、すぐ読み返せる（以前はここで失敗していた）');
exception when insufficient_privilege then perform pg_temp.ok(false, 'alice：招待制の日記を作って、すぐ読み返せる（以前はここで失敗していた）'); end $$;
insert into public.diary_page_mentions (page_id, user_id) select (select v from ids where k = 'mentioned'), id from public.profiles where username = 'test_bob';
insert into public.diary_entries (page_id, user_id, body) values ((select v from ids where k = 'mentioned'), auth.uid(), 'ありすの最初の書き込み');
select pg_temp.ok(true, 'alice：bob を招待し、最初の書き込みができる');
do $$ declare x uuid; begin
  insert into public.diary_pages (theme, created_by, visibility) values ('__0003 フォロワー日記', auth.uid(), 'followers') returning id into x;
  insert into ids values ('followers', x);
  insert into public.diary_pages (theme, created_by, visibility) values ('__0003 全体日記', auth.uid(), 'public') returning id into x;
  insert into ids values ('public', x);
  perform pg_temp.ok(true, 'alice：フォロワー限定・全体公開の日記も作れる');
exception when insufficient_privilege then perform pg_temp.ok(false, 'alice：フォロワー限定・全体公開の日記も作れる'); end $$;
reset role;

-- ── bob（招待された人・alice のフォロワー）
select pg_temp.as_user('test_bob'); set local role authenticated;
select pg_temp.ok((select count(*) from public.diary_pages where id = (select v from ids where k = 'mentioned')) = 1, 'bob：招待された日記が一覧に出る');
select pg_temp.ok((select count(*) from public.diary_entries where page_id = (select v from ids where k = 'mentioned')) = 1, 'bob：alice の書き込みが読める');
select pg_temp.ok((select count(*) from public.diary_pages where id = (select v from ids where k = 'followers')) = 1, 'bob：フォロワー限定の日記が見える');
insert into public.diary_entries (page_id, user_id, body) values ((select v from ids where k = 'mentioned'), auth.uid(), 'ボブの書き込み');
update public.diary_entries set body = 'ボブの書き込み（修正済み）' where page_id = (select v from ids where k = 'mentioned') and user_id = auth.uid();
reset role;
select pg_temp.ok((select body from public.diary_entries where page_id = (select v from ids where k = 'mentioned') and user_id = (select id from public.profiles where username = 'test_bob')) = 'ボブの書き込み（修正済み）', 'bob：書き込み・修正ができる');

-- ── carol（関係のない人）
select pg_temp.as_user('test_carol'); set local role authenticated;
select pg_temp.ok((select count(*) from public.diary_pages where id in (select v from ids where k in ('mentioned', 'followers'))) = 0, 'carol：招待制・フォロワー限定の日記は見えない');
select pg_temp.ok((select count(*) from public.diary_entries where page_id = (select v from ids where k = 'mentioned')) = 0
              and (select count(*) from public.diary_page_mentions where page_id = (select v from ids where k = 'mentioned')) = 0, 'carol：招待制の日記の書き込み・招待先は見えない');
select pg_temp.ok((select count(*) from public.diary_pages where id = (select v from ids where k = 'public')) = 1, 'carol：全体公開の日記は見える（今までどおり）');
do $$ begin
  insert into public.diary_entries (page_id, user_id, body) values ((select v from ids where k = 'mentioned'), auth.uid(), 'x');
  perform pg_temp.ok(false, 'carol：招待制の日記には書きこめない');
exception when insufficient_privilege then perform pg_temp.ok(true, 'carol：招待制の日記には書きこめない'); end $$;
do $$ begin
  insert into public.diary_pages (theme, created_by, visibility) values ('__なりすまし', (select id from public.profiles where username = 'test_alice'), 'public');
  perform pg_temp.ok(false, 'carol：ほかの人の名前で日記を作れない');
exception when insufficient_privilege then perform pg_temp.ok(true, 'carol：ほかの人の名前で日記を作れない'); end $$;
reset role;

-- ── ログインしていない人
select set_config('request.jwt.claims', '{"role":"anon"}', true); set local role anon;
select pg_temp.ok((select count(*) from public.diary_pages where id in (select v from ids where k in ('mentioned', 'followers'))) = 0, 'ログインなし：招待制・フォロワー限定の日記は見えない');
reset role;
rollback;
