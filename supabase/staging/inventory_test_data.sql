-- ============================================================
-- 【読み取りだけ・検証用】回帰テスト用に残しているテストデータの一覧（何も書きかえない）
--
-- 使い方：SQL Editor に全文を貼って Run → 結果を CSV でダウンロードして保管する（「テストデータの記録」）。
--   次に回帰テストをするときも同じ SQL を流し、前回の CSV と比べれば、データが消えたり増えたりしていないかが分かる。
-- 表示するもの：アカウント（ユーザー名・メールアドレス。パスワードは出さない）、フォロー、サークル（メンバーと状態）、
--               お題、回答（公開範囲）、コメント、交換日記（招待・書き込み）
-- ============================================================
select * from (
  select 1 as no, 'アカウント' as category, p.username as item,
         u.email || ' / 作成 ' || to_char(u.created_at, 'YYYY-MM-DD') as detail
    from auth.users u join public.profiles p on p.id = u.id
  union all
  select 2, 'フォロー', fa.username || ' → ' || fb.username, ''
    from public.follows f join public.profiles fa on fa.id = f.follower_id join public.profiles fb on fb.id = f.following_id
  union all
  select 3, 'サークル', c.name,
         '作成 ' || cp.username || ' / 公開範囲 ' || coalesce(c.visibility, 'public') || ' / 参加方式 ' || coalesce(c.join_policy, 'open')
         || ' / メンバー ' || coalesce((select string_agg(mp.username || '(' || coalesce(m.status, 'member') || ')', ', ' order by mp.username)
                                        from public.circle_members m join public.profiles mp on mp.id = m.user_id where m.circle_id = c.id), 'なし')
    from public.circles c join public.profiles cp on cp.id = c.created_by
  union all
  select 4, 'サークルのお題', c.name || '：' || po.body,
         '種類 ' || po.kind || ' / 返信 ' || (select count(*) from public.circle_replies r where r.post_id = po.id)
         || ' / 投票 ' || (select count(*) from public.circle_votes v where v.post_id = po.id)
    from public.circle_posts po join public.circles c on c.id = po.circle_id
  union all
  select 5, '回答', ap.username || '：' || left(a.body, 30),
         '公開範囲 ' || a.visibility || ' / コメント ' || (select count(*) from public.comments x where x.answer_id = a.id)
    from public.answers a join public.profiles ap on ap.id = a.user_id
  union all
  select 6, '交換日記', d.theme,
         '作成 ' || dp.username || ' / 公開範囲 ' || d.visibility
         || ' / 招待 ' || coalesce((select string_agg(mp.username, ', ') from public.diary_page_mentions dm join public.profiles mp on mp.id = dm.user_id where dm.page_id = d.id), 'なし')
         || ' / 書き込み ' || (select count(*) from public.diary_entries e where e.page_id = d.id)
    from public.diary_pages d join public.profiles dp on dp.id = d.created_by
) t
order by no, category, item;
