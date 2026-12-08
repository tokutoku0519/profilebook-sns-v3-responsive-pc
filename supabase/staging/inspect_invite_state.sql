-- ============================================================
-- 【読み取りだけ・本番でも検証用でも実行できる】招待制（0004）の状態を確かめる（何も書きかえない）
--
-- 使い方：SQL Editor に全文を貼って Run。結果の表（no・item・value）を見る。
--   0004 の適用前でも適用後でもエラーにならない（表がなければ「（なし）」と表示）。
-- ============================================================
set transaction read only;
select * from (
  select 1 as no, '設定の表（signup_settings）' as item,
         case when to_regclass('public.signup_settings') is null then '（なし）' else 'あり' end as value
  union all
  select 2, '招待制のモード / 受け付ける登録方法 / 規約の版',
         case when to_regclass('public.signup_settings') is null then '（なし）'
              else (xpath('/row/v/text()', query_to_xml(
                     'select mode || '' / '' || array_to_string(allowed_providers, '','') || '' / '' || terms_version as v from public.signup_settings where id',
                     false, true, '')))[1]::text end
  union all
  select 3, '登録を止めるトリガー（miri_enforce_signup）',
         coalesce((select case tgenabled when 'O' then '有効' when 'D' then '無効' else tgenabled::text end
                     from pg_trigger where tgname = 'miri_enforce_signup' and tgrelid = 'auth.users'::regclass), '（なし）')
  union all
  select 4, '0004 の関数の数（8 つ）',
         (select count(*) from pg_proc where pronamespace = 'public'::regnamespace
           and proname in ('miri_invite_code_hash', 'miri_check_signup', 'miri_enforce_signup', 'hook_before_user_created',
                           'issue_invitation', 'revoke_invitation', 'my_consent_status', 'record_my_consent'))::text
  union all
  select 5, '新しいアカウントの名前をメールアドレスから作るか（handle_new_user）',
         case when pg_get_functiondef('public.handle_new_user()'::regprocedure) like '%split_part(new.email%' then '作る（0004 の前の定義）'
              when pg_get_functiondef('public.handle_new_user()'::regprocedure) like '%なまえ未設定%' then '作らない（0004 の定義）'
              else 'どちらとも違う' end
  union all
  select 6, 'アプリ（anon / authenticated）から招待の表を読めるか',
         case when to_regclass('public.invitations') is null then '（なし）'
              else (has_table_privilege('anon', 'public.invitations', 'select') or has_table_privilege('authenticated', 'public.invitations', 'select'))::text end
  union all
  select 7, 'アプリ（authenticated）から招待を発行できるか',
         case when to_regprocedure('public.issue_invitation(text, int, text)') is null then '（なし）'
              else has_function_privilege('authenticated', 'public.issue_invitation(text, int, text)', 'execute')::text end
  union all
  select 8, 'Supabase Auth（supabase_auth_admin）がフックの関数を呼べるか',
         case when to_regprocedure('public.hook_before_user_created(jsonb)') is null then '（なし）'
              when not exists (select 1 from pg_roles where rolname = 'supabase_auth_admin') then '（この DB には supabase_auth_admin がない）'
              else has_function_privilege('supabase_auth_admin', 'public.hook_before_user_created(jsonb)', 'execute')::text end
  union all
  select 9, '招待の数 / 使用記録の数 / 同意の記録の数',
         case when to_regclass('public.invitations') is null then '（なし）'
              else (xpath('/row/v/text()', query_to_xml(
                     'select (select count(*) from public.invitations) || '' / '' || (select count(*) from public.invitation_redemptions) || '' / '' || (select count(*) from public.consent_records) as v',
                     false, true, '')))[1]::text end
  union all
  select 10, 'アカウントの数（auth.users）', (select count(*) from auth.users)::text
) t order by no;
