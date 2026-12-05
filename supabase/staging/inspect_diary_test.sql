-- ============================================================
-- 【読み取りだけ・検証用】交換日記「テスト招待日記」が DB に保存されているかを確かめる（何も書きかえない）
--
-- 使い方：SQL Editor に全文を貼って Run。結果の表（table_name・total・test_diary）を見る。
--   total      … そのテーブルの全件数
--   test_diary … 「テスト招待日記」に関係する件数（日記そのもの／招待／書き込み）
-- ============================================================
select 1 as no, 'diary_pages（日記そのもの）' as table_name,
       count(*) as total,
       count(*) filter (where theme = 'テスト招待日記') as test_diary
  from public.diary_pages
union all
select 2, 'diary_page_mentions（招待された人）',
       count(*),
       count(*) filter (where page_id in (select id from public.diary_pages where theme = 'テスト招待日記'))
  from public.diary_page_mentions
union all
select 3, 'diary_entries（書き込み）',
       count(*),
       count(*) filter (where page_id in (select id from public.diary_pages where theme = 'テスト招待日記'))
  from public.diary_entries
order by 1;
