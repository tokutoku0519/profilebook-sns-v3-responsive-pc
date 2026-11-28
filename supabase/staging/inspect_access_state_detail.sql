-- ============================================================
-- 【読み取りだけ・本番でも検証用でも実行できる】0001・0002 が適用されているかを、1 項目ずつ確かめる（何も書きかえない）
--
-- 使い方：SQL Editor に全文を貼って Run。結果の表（no・item・value・if_not_applied・if_applied）を見る。
--   value が if_not_applied と同じ列なら「未適用」、if_applied と同じなら「適用済み」。
--   どのデータベースで実行したかも分かるように、検証用の印・目印の関数・ユーザーの数も表示する。
-- ============================================================
select 1 as no, 'このデータベースに検証用の印（_miri_environment）があるか' as item,
       case when to_regclass('public._miri_environment') is null then 'なし' else 'あり' end as value,
       '検証用なら「あり」／本番なら「なし」' as if_not_applied, '（同じ）' as if_applied
union all
select 2, '目印の関数 miri_environment() があるか（01_environment_marker.sql）',
       case when exists (select 1 from pg_proc where pronamespace = 'public'::regnamespace and proname = 'miri_environment') then 'あり' else 'なし' end,
       '検証用なら「あり」／本番なら「なし」', '（同じ）'
union all
select 3, 'ユーザーの数（auth.users）', count(*)::text, '検証用なら 4', '（同じ）' from auth.users
union all
select 4, '0001 の判定の関数の数（7 つ）',
       count(*)::text, '0', '7'
  from pg_proc where pronamespace = 'public'::regnamespace
   and proname in ('circle_viewer_can_see', 'circle_viewer_is_member', 'circle_viewer_is_owner', 'circle_post_viewer_is_member',
                   'circle_post_target_is_member', 'circle_join_status_ok', 'viewer_is_official')
union all
select 5, '0001：サークルを読む方針（circles readable）の条件',
       coalesce((select qual from pg_policies where schemaname = 'public' and tablename = 'circles' and policyname = 'circles readable'), '（方針なし）'),
       'true', '((auth.uid() IS NOT NULL) AND ... から始まる長い条件'
union all
select 6, '0001：申請中を含むメンバー一覧を読む方針（circle_members readable）の条件',
       coalesce((select qual from pg_policies where schemaname = 'public' and tablename = 'circle_members' and policyname = 'circle_members readable'), '（方針なし）'),
       'true', '((user_id = auth.uid()) OR ... から始まる条件'
union all
select 7, '0002：回答へのコメントを読む方針（comments readable）の条件',
       coalesce((select qual from pg_policies where schemaname = 'public' and tablename = 'comments' and policyname = 'comments readable'), '（方針なし）'),
       'true', '(EXISTS ( SELECT 1 FROM answers a ... から始まる条件'
union all
select 8, '0002：日記の書きこみを編集する方針（diary_entries update own）があるか',
       case when exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'diary_entries' and policyname = 'diary_entries update own') then 'あり' else 'なし' end,
       'なし', 'あり'
union all
select 9, '対象の 11 テーブルの方針の数',
       count(*)::text, '34', '35'
  from pg_policies where schemaname = 'public'
   and tablename in ('circles', 'circle_members', 'circle_posts', 'circle_replies', 'circle_votes',
                     'comments', 'reactions', 'blog_comments', 'blog_likes', 'diary_page_mentions', 'diary_entries')
order by 1;
