-- ============================================================
-- 【検証用プロジェクト（miri-staging）だけで実行】プレビューが「検証用の DB につながっている」と確かめるための目印
--
-- 何をするか：
--   public.miri_environment() という関数を 1 つ作る。呼ぶと 'staging' という文字を返すだけ。
--   プレビューのアプリは、公開キー（anon）でこの関数を呼び、'staging' が返ったときだけ DB を使う。
--   本番にはこの関数を作らない → もしプレビューが本番につながっても「目印なし」で、DB の読み書き・ログインを止める。
-- 返すもの：'staging' の文字だけ（データ・ユーザー・設定は何も返さない）
-- 変えないもの：テーブル・データ・ほかの関数・方針（RLS）
-- 安全のため：検証用の印（_miri_environment）がない、または @example.com 以外のユーザーがいるデータベースでは、
--             何も作らずに止まる（本番で誤って実行しても何も変わらない）
-- 取り消し：01_environment_marker_rollback.sql
-- ============================================================
begin;

do $$
begin
  if to_regclass('public._miri_environment') is null then
    raise exception '検証用の印がありません。本番では実行しないでください（何も変えていません）';
  end if;
  if not exists (select 1 from public._miri_environment where name = 'staging') then
    raise exception '検証用の印がありません。本番では実行しないでください（何も変えていません）';
  end if;
  if exists (select 1 from auth.users where email is null or lower(email) not like '%@example.com') then
    raise exception 'テスト用（@example.com）以外のユーザーがいます。本番・使用中のデータベースではありませんか？（何も変えていません）';
  end if;
end $$;

-- 印の表（_miri_environment）はアプリから読めないまま（RLS で閉じている）。
-- この関数だけが、表の持ち主の権限で 'staging' の有無を確かめて返す。
create or replace function public.miri_environment()
returns text
language sql
stable
security definer
set search_path = public
as $$
  select e.name from public._miri_environment e where e.name = 'staging' limit 1;
$$;

revoke all on function public.miri_environment() from public;
grant execute on function public.miri_environment() to anon, authenticated;

commit;

-- 確認：'staging' と 1 行出れば成功
select public.miri_environment() as environment;
