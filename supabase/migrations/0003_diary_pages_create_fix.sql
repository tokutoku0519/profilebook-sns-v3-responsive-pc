-- ============================================================
-- 0003 交換日記を作れない不具合の修正【案・未適用】
--
-- 不具合：アプリで交換日記を作ると、保存されずに失敗する（「日記を作れませんでした」の短い表示だけが出る）。
--   アプリは日記を「作ると同時に読み返す」（insert ... returning）。日記を読む方針（diary_pages readable）は
--   判定の関数 can_see_diary_page(id) だけで決めていて、この関数からは、同じ命令で作ったばかりの行がまだ見えない。
--   そのため「作った本人も読めない行」と判定され、作成そのものが取り消される。
--   0001・0002 とは関係なく、2026-11-13 の本番の定義のままでも起きる（手元の本番の形の DB で再現）。
--
-- 直し方：日記を読む方針に「自分が作った日記」「全体公開の日記」を、行そのものの値で判定する条件を足す。
--   この 2 つは can_see_diary_page がもともと許している条件と同じなので、読める人の範囲は 1 人も広がらない。
--   （フォロワー限定・招待制の判定は、これまでどおり関数で行う）
--
-- 変えないもの：テーブル・列・データ・ほかの方針・関数。日記の書きこみ・招待・削除の方針。
-- 実行：Supabase の SQL Editor に全文を貼って Run（1 トランザクション。途中で失敗すれば何も変わらない）
-- 取り消し：0003_diary_pages_create_fix_rollback.sql
-- ============================================================
begin;

drop policy if exists "diary_pages readable" on public.diary_pages;
create policy "diary_pages readable" on public.diary_pages for select using (
  created_by = auth.uid()
  or visibility = 'public'
  or public.can_see_diary_page(id));

commit;
