-- ============================================================
-- 0003 の取り消し：日記を読む方針を、本番の適用前の定義（2026-11-13 の読み取り結果）に戻す。データには触れない。
-- 注意：戻すと、アプリで交換日記を作れない不具合も元に戻る。
-- ============================================================
begin;
drop policy if exists "diary_pages readable" on public.diary_pages;
create policy "diary_pages readable" on public.diary_pages for select using (public.can_see_diary_page(id));
commit;
