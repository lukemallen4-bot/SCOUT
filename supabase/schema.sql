-- SCOUT company workspaces
-- Run this once in the Supabase SQL editor (Project → SQL Editor → New query → paste → Run).
--
-- How access works:
--   * Each company has a workspace tied to its email domain (e.g. acmefoods.com).
--   * Signing in with an email code proves the person owns that address, so anyone
--     with a matching address joins that company's workspace as a tech.
--   * People outside the domain (contractors) get in only through an invite.
--   * Row-level security enforces all of this inside the database: a signed-in
--     person can only ever read their own company's rows, whatever the app does.
--
-- Roles:  tech  = read all company cases, create cases, edit/delete their own
--         lead  = tech + edit/delete anyone's cases in the company
--         admin = lead + manage members and invites


-- ---------- tables ----------

create table if not exists public.companies (
  id           uuid primary key default gen_random_uuid(),
  name         text not null,
  email_domain text unique,                -- lower case, e.g. 'acmefoods.com'; null = invite only
  auto_join    boolean not null default true,
  created_at   timestamptz not null default now(),
  constraint domain_lower check (email_domain = lower(email_domain)),
  constraint no_public_domains check (email_domain is null or email_domain not in (
    'gmail.com','googlemail.com','yahoo.com','outlook.com','hotmail.com','live.com',
    'icloud.com','me.com','aol.com','proton.me','protonmail.com','msn.com','comcast.net'))
);

create table if not exists public.members (
  company_id uuid not null references public.companies(id) on delete cascade,
  user_id    uuid not null references auth.users(id) on delete cascade,
  email      text not null,
  role       text not null default 'tech' check (role in ('tech','lead','admin')),
  created_at timestamptz not null default now(),
  primary key (company_id, user_id)
);
create index if not exists members_user_idx on public.members(user_id);

create table if not exists public.invites (
  company_id uuid not null references public.companies(id) on delete cascade,
  email      text not null check (email = lower(email)),
  role       text not null default 'tech' check (role in ('tech','lead','admin')),
  created_at timestamptz not null default now(),
  primary key (company_id, email)
);

create table if not exists public.cases (
  company_id uuid not null references public.companies(id) on delete cascade,
  id         text not null,
  author_id  uuid not null default auth.uid() references auth.users(id) on delete set null,
  data       jsonb not null,
  updated_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  primary key (company_id, id),
  constraint data_size check (pg_column_size(data) < 200000)
);
create index if not exists cases_updated_idx on public.cases(company_id, updated_at desc);

-- ---------- helper functions ----------
-- security definer so policies can look up membership without recursing through
-- the members table's own policies.

create or replace function public.my_company_ids()
returns setof uuid language sql stable security definer set search_path = public as $$
  select company_id from public.members where user_id = auth.uid()
$$;

create or replace function public.my_role(cid uuid)
returns text language sql stable security definer set search_path = public as $$
  select role from public.members where user_id = auth.uid() and company_id = cid
$$;

-- Called by the app right after sign-in. Joins the caller to any company whose
-- domain matches their verified email (if auto_join is on) and to any company
-- that invited them. Returns how many memberships were added.
create or replace function public.join_my_company()
returns integer language plpgsql security definer set search_path = public as $$
declare
  uid   uuid := auth.uid();
  mail  text := lower(coalesce(auth.jwt() ->> 'email', ''));
  dom   text := split_part(mail, '@', 2);
  added integer := 0;
  n     integer;
begin
  if uid is null or mail = '' or dom = '' then
    return 0;
  end if;

  insert into public.members (company_id, user_id, email, role)
  select i.company_id, uid, mail, i.role
  from public.invites i
  where i.email = mail
  on conflict (company_id, user_id) do nothing;
  get diagnostics n = row_count; added := added + n;
  delete from public.invites where email = mail;

  insert into public.members (company_id, user_id, email, role)
  select c.id, uid, mail, 'tech'
  from public.companies c
  where c.auto_join and c.email_domain = dom
  on conflict (company_id, user_id) do nothing;
  get diagnostics n = row_count; added := added + n;

  return added;
end
$$;

revoke all on function public.join_my_company() from public, anon;
grant execute on function public.join_my_company() to authenticated;
revoke all on function public.my_company_ids() from public, anon;
grant execute on function public.my_company_ids() to authenticated;
revoke all on function public.my_role(uuid) from public, anon;
grant execute on function public.my_role(uuid) to authenticated;

-- Keep updated_at honest and author_id fixed after creation.
create or replace function public.cases_guard()
returns trigger language plpgsql as $$
begin
  if tg_op = 'UPDATE' then
    new.author_id  := old.author_id;
    new.created_at := old.created_at;
  end if;
  new.updated_at := now();
  return new;
end
$$;
drop trigger if exists cases_guard on public.cases;
create trigger cases_guard before insert or update on public.cases
  for each row execute function public.cases_guard();

-- Members can't change their own role or move themselves to another company.
create or replace function public.members_guard()
returns trigger language plpgsql as $$
begin
  if new.company_id <> old.company_id or new.user_id <> old.user_id then
    raise exception 'members: company and user cannot change';
  end if;
  return new;
end
$$;
drop trigger if exists members_guard on public.members;
create trigger members_guard before update on public.members
  for each row execute function public.members_guard();

-- ---------- row-level security ----------

alter table public.companies enable row level security;
alter table public.members   enable row level security;
alter table public.invites   enable row level security;
alter table public.cases     enable row level security;

-- companies: members can see their own company; only admins can rename it.
drop policy if exists companies_read on public.companies;
create policy companies_read on public.companies for select to authenticated
  using (id in (select public.my_company_ids()));
drop policy if exists companies_admin_update on public.companies;
create policy companies_admin_update on public.companies for update to authenticated
  using (public.my_role(id) = 'admin') with check (public.my_role(id) = 'admin');

-- members: see your coworkers; admins add, change and remove them.
drop policy if exists members_read on public.members;
create policy members_read on public.members for select to authenticated
  using (company_id in (select public.my_company_ids()));
drop policy if exists members_admin_insert on public.members;
create policy members_admin_insert on public.members for insert to authenticated
  with check (public.my_role(company_id) = 'admin');
drop policy if exists members_admin_update on public.members;
create policy members_admin_update on public.members for update to authenticated
  using (public.my_role(company_id) = 'admin') with check (public.my_role(company_id) = 'admin');
drop policy if exists members_admin_delete on public.members;
create policy members_admin_delete on public.members for delete to authenticated
  using (public.my_role(company_id) = 'admin' or user_id = auth.uid());

-- invites: admins only.
drop policy if exists invites_admin_all on public.invites;
create policy invites_admin_all on public.invites for all to authenticated
  using (public.my_role(company_id) = 'admin') with check (public.my_role(company_id) = 'admin');

-- cases: everyone in the company reads; authors edit their own; leads and admins edit all.
drop policy if exists cases_read on public.cases;
create policy cases_read on public.cases for select to authenticated
  using (company_id in (select public.my_company_ids()));
drop policy if exists cases_insert on public.cases;
create policy cases_insert on public.cases for insert to authenticated
  with check (company_id in (select public.my_company_ids()) and author_id = auth.uid());
drop policy if exists cases_update on public.cases;
create policy cases_update on public.cases for update to authenticated
  using (author_id = auth.uid() or public.my_role(company_id) in ('lead','admin'))
  with check (company_id in (select public.my_company_ids()));
drop policy if exists cases_delete on public.cases;
create policy cases_delete on public.cases for delete to authenticated
  using (author_id = auth.uid() or public.my_role(company_id) in ('lead','admin'));

-- Signed-out visitors get nothing.
revoke all on public.companies, public.members, public.invites, public.cases from anon;
grant select, insert, update, delete on public.companies, public.members, public.invites, public.cases to authenticated;

-- ---------- live updates ----------
-- Realtime respects the policies above, so people only receive their company's changes.
do $$ begin
  alter publication supabase_realtime add table public.cases;
exception when duplicate_object or undefined_object then null;
end $$;

-- ---------- adding a company (run per customer) ----------
-- insert into public.companies (name, email_domain) values ('Acme Foods', 'acmefoods.com');
--
-- After the first person from Acme signs in once, make them the admin:
-- update public.members set role = 'admin' where email = 'jane@acmefoods.com';
--
-- Invite a contractor with an outside email:
-- insert into public.invites (company_id, email, role)
--   select id, 'mike@sparkyelectric.com', 'tech' from public.companies where name = 'Acme Foods';
--
-- Invite-only company (no domain auto-join):
-- update public.companies set auto_join = false where name = 'Acme Foods';
