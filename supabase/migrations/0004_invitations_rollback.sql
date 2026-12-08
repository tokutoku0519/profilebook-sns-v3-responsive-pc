-- ============================================================
-- 0004 の取り消し：招待制の登録をやめ、登録時のトリガーを本番の適用前の定義（2026-11-13）に戻す。
-- 注意
--  ・先に Supabase の Auth Hooks で「Before User Created」のフックを外すこと（外さないと、消えた関数を呼んで登録が失敗する）
--  ・招待・使用記録・同意の記録の表も消える（招待のコードは使えなくなる）。既存のアカウント・プロフィールには触れない
--  ・一時的に招待制だけをやめたいときは、取り消さずに update public.signup_settings set mode = 'open'; を使う
-- ============================================================
begin;
drop trigger if exists miri_enforce_signup on auth.users;
drop function if exists public.miri_enforce_signup();
drop function if exists public.hook_before_user_created(jsonb);
drop function if exists public.issue_invitation(text, int, text);
drop function if exists public.revoke_invitation(text);
drop function if exists public.my_consent_status();
drop function if exists public.record_my_consent(text);
drop function if exists public.miri_check_signup(text, text, boolean, jsonb, boolean);
drop function if exists public.miri_invite_code_hash(text);
drop table if exists public.consent_records;
drop table if exists public.invitation_redemptions;
drop table if exists public.invitations;
drop table if exists public.signup_settings;

create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path to 'public' as $function$
declare base_name text;
begin
  base_name := coalesce(nullif(split_part(new.email, '@', 1), ''), left(new.id::text, 8));
  insert into public.profiles (id, username, display_name)
  values (new.id, base_name || '_' || left(new.id::text, 4), base_name)
  on conflict (id) do nothing;
  return new;
end; $function$;
commit;
