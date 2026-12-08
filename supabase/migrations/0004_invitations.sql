-- ============================================================
-- 0004 招待制の登録【案・未適用】（docs/invite-only-signup-plan.md の 5・6 章）
--
-- しくみ
--  ・本体はトリガー（auth.users に行が入る直前・同じトランザクション）。招待されていなければ、アカウントを作らせない。
--    フック（hook_before_user_created）は、その前に分かりやすいメッセージを返すためだけのもの。
--    フックが登録されていなくても、トリガーが必ず止める。
--  ・招待はメールアドレスに結びつけ、1 回だけ。コードはハッシュだけを保存し、登録時にアカウントの記録からも消す。
--  ・「使用済み」は使用記録（アカウントに連動）で決める。未確認のまま放置されたアカウントを消すと、招待は使える状態に戻る。
--  ・規約（プライバシーポリシーを含む。src/lib/terms.ts の TERMS_VERSION）の版が一致しなければ登録させず、
--    同意の記録をサーバーの時刻で残す。
--  ・招待制のあいだはメール登録だけを受け付ける（Google などの新規・匿名ログインは拒否）。
--  ・新しいアカウントの表示名・ユーザー名を、メールアドレスから作らない（D5）。
--  ・招待制をやめるとき：update public.signup_settings set mode = 'open';（アカウントはそのまま）
--
-- 変えないもの：既存のアカウント・データ・ほかの方針。既存のユーザーのログイン（作成のときだけ動く）。
-- 実行：Supabase の SQL Editor に全文を貼って Run（1 トランザクション）
-- 取り消し：0004_invitations_rollback.sql
-- ============================================================
begin;

-- ── 設定（1 行だけ）
create table if not exists public.signup_settings (
  id boolean primary key default true check (id),
  mode text not null default 'invite' check (mode in ('invite', 'open')),
  allowed_providers text[] not null default array['email'],
  terms_version text not null,               -- 利用規約・プライバシーポリシーの版（src/lib/terms.ts と同じ）
  updated_at timestamptz not null default now()
);
insert into public.signup_settings (id, terms_version) values (true, '1.1') on conflict (id) do nothing;

-- ── 招待（コードそのものは保存しない）
create table if not exists public.invitations (
  id uuid primary key default gen_random_uuid(),
  kind text not null default 'personal' check (kind in ('personal', 'shared', 'friend')),
  code_hash text not null unique,
  email text check (email is null or email = lower(email)),
  max_uses int not null default 1 check (max_uses > 0),
  expires_at timestamptz not null,
  revoked_at timestamptz,
  inviter_user_id uuid references auth.users(id) on delete set null,
  note text,
  created_at timestamptz not null default now(),
  check (kind <> 'personal' or (email is not null and max_uses = 1))
);
create index if not exists invitations_email_idx on public.invitations (email);

-- ── 使用記録（アカウントを消すと消える＝招待が使える状態に戻る）
create table if not exists public.invitation_redemptions (
  id bigserial primary key,
  invitation_id uuid not null references public.invitations(id) on delete cascade,
  user_id uuid not null unique references auth.users(id) on delete cascade deferrable initially deferred,
  redeemed_at timestamptz not null default now()
);
create index if not exists invitation_redemptions_inv_idx on public.invitation_redemptions (invitation_id);

-- ── 同意の記録（時刻はサーバー）
create table if not exists public.consent_records (
  id bigserial primary key,
  user_id uuid not null references auth.users(id) on delete cascade deferrable initially deferred,
  terms_version text not null,
  source text not null check (source in ('signup', 'setup')),
  agreed_at timestamptz not null default now()
);
create index if not exists consent_records_user_idx on public.consent_records (user_id);

-- アプリ（anon・authenticated）からは、どの表も読めない・書けない（方針なし＋権限なし）
alter table public.signup_settings enable row level security;
alter table public.invitations enable row level security;
alter table public.invitation_redemptions enable row level security;
alter table public.consent_records enable row level security;
revoke all on public.signup_settings, public.invitations, public.invitation_redemptions, public.consent_records from public, anon, authenticated;
revoke all on sequence public.invitation_redemptions_id_seq, public.consent_records_id_seq from public, anon, authenticated;

-- ── コードの正規化とハッシュ（大文字・英数字だけにしてから SHA-256）
create or replace function public.miri_invite_code_hash(p_code text)
returns text language sql immutable set search_path = public as $$
  select encode(sha256(convert_to(upper(regexp_replace(coalesce(p_code, ''), '[^0-9A-Za-z]', '', 'g')), 'UTF8')), 'hex');
$$;

-- ── 登録できるかの判定（フックとトリガーの共通部分）
--   p_lock = true のとき（トリガー）は招待の行をロックする（同時に使われても 1 回分しか通らない）
create or replace function public.miri_check_signup(
  p_email text, p_provider text, p_is_anonymous boolean, p_meta jsonb, p_lock boolean,
  out ok boolean, out reason text, out invitation_id uuid)
language plpgsql security definer set search_path = public as $$
declare
  s public.signup_settings%rowtype;
  v_code text := nullif(btrim(coalesce(p_meta ->> 'invite_code', '')), '');
  v_inv public.invitations%rowtype;
  v_used int;
begin
  ok := false; invitation_id := null;
  select * into s from public.signup_settings where id;
  if not found then reason := 'not_configured'; return; end if;
  if s.mode = 'open' then ok := true; reason := 'open'; return; end if;

  if coalesce(p_is_anonymous, false) then reason := 'anonymous_not_allowed'; return; end if;
  if not (coalesce(nullif(p_provider, ''), 'email') = any (s.allowed_providers)) then reason := 'provider_not_allowed'; return; end if;
  if nullif(btrim(coalesce(p_email, '')), '') is null then reason := 'email_required'; return; end if;
  if v_code is null then reason := 'invite_required'; return; end if;
  if coalesce(p_meta ->> 'terms_version', '') <> s.terms_version
     or coalesce(p_meta ->> 'terms_agreed', '') <> 'true' then reason := 'consent_required'; return; end if;

  if p_lock then
    select * into v_inv from public.invitations i
     where i.code_hash = public.miri_invite_code_hash(v_code) for update;
  else
    select * into v_inv from public.invitations i
     where i.code_hash = public.miri_invite_code_hash(v_code);
  end if;
  -- どこが違うかは、外には区別して返さない（推測の手がかりにしない）
  if not found
     or v_inv.revoked_at is not null
     or v_inv.expires_at <= now()
     or (v_inv.email is not null and v_inv.email <> lower(btrim(p_email))) then
    reason := 'invalid_invite'; return;
  end if;
  select count(*) into v_used from public.invitation_redemptions r where r.invitation_id = v_inv.id;
  if v_used >= v_inv.max_uses then reason := 'invalid_invite'; return; end if;

  ok := true; reason := 'invited'; invitation_id := v_inv.id;
end $$;

-- ── 本体：アカウントの行が入る直前（同じトランザクション）。招待されていなければ作らせない
create or replace function public.miri_enforce_signup()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  r record;
  v_meta jsonb := coalesce(new.raw_user_meta_data, '{}'::jsonb);
  v_terms text;
begin
  select * into r from public.miri_check_signup(
    new.email,
    new.raw_app_meta_data ->> 'provider',
    coalesce((to_jsonb(new) ->> 'is_anonymous')::boolean, false),
    v_meta, true);
  if not r.ok then
    raise exception 'MIRI_SIGNUP_BLOCKED:%', r.reason using errcode = 'P0001';
  end if;
  -- 招待コード・同意の印は、アカウントの記録（ログイン情報にも載る）に残さない
  new.raw_user_meta_data := v_meta - 'invite_code' - 'terms_agreed' - 'terms_agreed_at';
  if r.invitation_id is not null then
    insert into public.invitation_redemptions (invitation_id, user_id) values (r.invitation_id, new.id);
  end if;
  -- 同意の記録（招待制ではここまでで版の一致を確認済み。公開登録では、版が合うときだけ記録）
  select terms_version into v_terms from public.signup_settings where id;
  if coalesce(v_meta ->> 'terms_agreed', '') = 'true' and v_meta ->> 'terms_version' = v_terms then
    insert into public.consent_records (user_id, terms_version, source) values (new.id, v_terms, 'signup');
  end if;
  return new;
end $$;

drop trigger if exists miri_enforce_signup on auth.users;
create trigger miri_enforce_signup before insert on auth.users
  for each row execute function public.miri_enforce_signup();

-- ── フック（Supabase Auth の「Before User Created」に登録する）：分かりやすいメッセージを返すだけ
--   渡される内容に invite_code などが含まれない場合は判定せずに通す（本体のトリガーが必ず判定する）
create or replace function public.hook_before_user_created(event jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  u jsonb := coalesce(event -> 'user', '{}'::jsonb);
  r record;
  msg text;
begin
  if not (u ? 'user_metadata') then return '{}'::jsonb; end if;
  select * into r from public.miri_check_signup(
    u ->> 'email',
    u -> 'app_metadata' ->> 'provider',
    coalesce((u ->> 'is_anonymous')::boolean, false),
    coalesce(u -> 'user_metadata', '{}'::jsonb), false);
  if r.ok then return '{}'::jsonb; end if;
  msg := case r.reason
    when 'consent_required' then '利用規約とプライバシーポリシーへの同意が必要です'
    when 'provider_not_allowed' then 'いまは招待されたメールアドレスでの登録だけを受け付けています'
    when 'anonymous_not_allowed' then 'いまは招待されたメールアドレスでの登録だけを受け付けています'
    else '招待コードを確認できませんでした。招待のメールアドレスとコードをご確認ください'
  end;
  return jsonb_build_object('error', jsonb_build_object('http_code', 403, 'message', msg));
end $$;

-- ── 招待の発行・取り消し（SQL Editor から使う。アプリからは呼べない）
--   使い方：select * from public.issue_invitation('someone@example.com', 14, 'メモ');
--   表示されたコード（1 回だけ表示。DB にはハッシュだけ）を招待リンクにして送る：https://<サイト>/invite?code=<コード>
create or replace function public.issue_invitation(p_email text, p_days int default 14, p_note text default null)
returns table (email text, code text, expires_at timestamptz)
language plpgsql security definer set search_path = public as $$
declare
  v_email text := lower(btrim(coalesce(p_email, '')));
  v_raw text := upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 12) || substr(replace(gen_random_uuid()::text, '-', ''), 1, 12));
  v_code text := substr(v_raw, 1, 4) || '-' || substr(v_raw, 5, 4) || '-' || substr(v_raw, 9, 4) || '-'
              || substr(v_raw, 13, 4) || '-' || substr(v_raw, 17, 4) || '-' || substr(v_raw, 21, 4);
  v_exp timestamptz := now() + make_interval(days => greatest(1, least(coalesce(p_days, 14), 90)));
begin
  if v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'メールアドレスの形が正しくありません: %', p_email; end if;
  if exists (
    select 1 from public.invitations i
     where i.email = v_email and i.revoked_at is null and i.expires_at > now()
       and not exists (select 1 from public.invitation_redemptions r where r.invitation_id = i.id)) then
    raise exception 'このメールアドレスには、まだ使われていない招待があります。先に revoke_invitation(''%'') で取り消してください', v_email;
  end if;
  insert into public.invitations (kind, code_hash, email, max_uses, expires_at, note)
  values ('personal', public.miri_invite_code_hash(v_code), v_email, 1, v_exp, p_note);
  return query select v_email, v_code, v_exp;
end $$;

create or replace function public.revoke_invitation(p_email text)
returns int language plpgsql security definer set search_path = public as $$
declare n int;
begin
  update public.invitations set revoked_at = now()
   where email = lower(btrim(p_email)) and revoked_at is null
     and not exists (select 1 from public.invitation_redemptions r where r.invitation_id = invitations.id);
  get diagnostics n = row_count;
  return n;
end $$;

-- ── /setup で使う：自分の同意の記録があるか・同意を記録する（ログインしている本人だけ）
create or replace function public.my_consent_status()
returns table (agreed boolean, current_version text)
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.consent_records c, public.signup_settings s
                  where s.id and c.user_id = auth.uid() and c.terms_version = s.terms_version),
         (select terms_version from public.signup_settings where id);
$$;
create or replace function public.record_my_consent(p_terms_version text)
returns boolean language plpgsql security definer set search_path = public as $$
declare v text;
begin
  if auth.uid() is null then return false; end if;
  select terms_version into v from public.signup_settings where id;
  if p_terms_version is distinct from v then return false; end if;
  insert into public.consent_records (user_id, terms_version, source) values (auth.uid(), v, 'setup');
  return true;
end $$;

-- ── 新しいアカウントの表示名・ユーザー名をメールアドレスから作らない（D5。本番の定義の名前の部分だけを変更）
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles (id, username, display_name)
  values (new.id, 'user_' || left(replace(new.id::text, '-', ''), 12), 'なまえ未設定')
  on conflict (id) do nothing;
  return new;
end; $$;

-- ── 実行の権限
revoke all on function public.miri_invite_code_hash(text) from public, anon, authenticated;
revoke all on function public.miri_check_signup(text, text, boolean, jsonb, boolean) from public, anon, authenticated;
revoke all on function public.miri_enforce_signup() from public, anon, authenticated;
revoke all on function public.hook_before_user_created(jsonb) from public, anon, authenticated;
revoke all on function public.issue_invitation(text, int, text) from public, anon, authenticated;
revoke all on function public.revoke_invitation(text) from public, anon, authenticated;
revoke all on function public.my_consent_status() from public, anon;
revoke all on function public.record_my_consent(text) from public, anon;
grant execute on function public.my_consent_status() to authenticated;
grant execute on function public.record_my_consent(text) to authenticated;
do $$ begin
  if exists (select 1 from pg_roles where rolname = 'supabase_auth_admin') then
    execute 'grant execute on function public.hook_before_user_created(jsonb) to supabase_auth_admin';
  end if;
end $$;

commit;
