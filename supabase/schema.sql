-- Church Register: central database for offline-first sync.
-- Paste this whole file into Supabase > SQL Editor > New query > Run.
-- It is safe to run more than once.

-- ------------------------------------------------------------ tables

create table if not exists public.churches (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  created_at timestamptz not null default now()
);

-- The project may already have a churches table: add what sync needs without touching other columns.
alter table public.churches add column if not exists invite_code text;
update public.churches set invite_code = substr(replace(gen_random_uuid()::text, '-', ''), 1, 10) where invite_code is null;
alter table public.churches alter column invite_code set default substr(replace(gen_random_uuid()::text, '-', ''), 1, 10);
alter table public.churches alter column invite_code set not null;
create unique index if not exists churches_invite_code_key on public.churches (invite_code);

create table if not exists public.memberships (
  church_id uuid not null references public.churches (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  role text not null default 'staff',
  created_at timestamptz not null default now(),
  primary key (church_id, user_id)
);

create sequence if not exists public.records_seq;

-- One row per church record (member, attendance, transaction ...).
-- rev goes up on every accepted change; seq orders changes for pulling.
create table if not exists public.records (
  church_id uuid not null references public.churches (id) on delete cascade,
  tbl text not null,
  uid text not null,
  rev integer not null default 1,
  data jsonb not null default '{}'::jsonb,
  deleted boolean not null default false,
  seq bigint not null default nextval('public.records_seq'),
  updated_by uuid,
  updated_at timestamptz not null default now(),
  primary key (church_id, tbl, uid)
);

create index if not exists records_pull_idx on public.records (church_id, seq);

-- ------------------------------------------------- row level security

alter table public.churches enable row level security;
alter table public.memberships enable row level security;
alter table public.records enable row level security;

drop policy if exists "read own membership" on public.memberships;
create policy "read own membership" on public.memberships
  for select to authenticated using (user_id = auth.uid());

drop policy if exists "read own church" on public.churches;
create policy "read own church" on public.churches
  for select to authenticated
  using (id in (select church_id from public.memberships where user_id = auth.uid()));

drop policy if exists "read own church records" on public.records;
create policy "read own church records" on public.records
  for select to authenticated
  using (church_id in (select church_id from public.memberships where user_id = auth.uid()));

-- No insert/update/delete policies: all writes go through the functions below.

-- --------------------------------------------------------- functions

create or replace function public.my_church()
returns uuid
language sql
stable
security definer
set search_path = public
as $$
  select church_id from public.memberships
  where user_id = auth.uid()
  order by created_at
  limit 1
$$;

create or replace function public.church_info()
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select jsonb_build_object(
    'church_id', c.id, 'name', c.name, 'invite_code', c.invite_code, 'role', m.role)
  from public.churches c
  join public.memberships m on m.church_id = c.id
  where m.user_id = auth.uid()
  order by m.created_at
  limit 1
$$;

create or replace function public.create_church(church_name text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  cid uuid;
  code text;
begin
  if auth.uid() is null then
    raise exception 'Please sign in first';
  end if;
  if exists (select 1 from public.memberships where user_id = auth.uid()) then
    raise exception 'This account already belongs to a church';
  end if;
  if church_name is null or length(trim(church_name)) = 0 then
    raise exception 'Enter the church name';
  end if;
  insert into public.churches (name) values (trim(church_name))
    returning id, invite_code into cid, code;
  insert into public.memberships (church_id, user_id, role) values (cid, auth.uid(), 'owner');
  return jsonb_build_object('church_id', cid, 'name', trim(church_name), 'invite_code', code, 'role', 'owner');
end
$$;

create or replace function public.join_church(code text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  cid uuid;
  cname text;
begin
  if auth.uid() is null then
    raise exception 'Please sign in first';
  end if;
  if exists (select 1 from public.memberships where user_id = auth.uid()) then
    raise exception 'This account already belongs to a church';
  end if;
  select id, name into cid, cname from public.churches where invite_code = lower(trim(code));
  if cid is null then
    raise exception 'That invite code was not found';
  end if;
  insert into public.memberships (church_id, user_id, role) values (cid, auth.uid(), 'staff');
  return jsonb_build_object('church_id', cid, 'name', cname, 'role', 'staff');
end
$$;

-- Accepts changes from a device. A change is applied only when the device
-- saw the latest revision (base_rev). Otherwise it is returned as a conflict
-- so the device can merge it. Repeating the same change is harmless.
create or replace function public.sync_push(items jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  cid uuid := public.my_church();
  it jsonb;
  cur public.records%rowtype;
  new_data jsonb;
  new_deleted boolean;
  new_rev integer;
  accepted jsonb := '[]'::jsonb;
  conflicts jsonb := '[]'::jsonb;
begin
  if cid is null then
    raise exception 'Create or join a church first';
  end if;

  for it in select value from jsonb_array_elements(items)
  loop
    new_deleted := coalesce((it ->> 'deleted')::boolean, false);
    select * into cur from public.records
      where church_id = cid and tbl = it ->> 'tbl' and uid = it ->> 'uid'
      for update;

    if not found then
      insert into public.records (church_id, tbl, uid, rev, data, deleted, updated_by)
      values (cid, it ->> 'tbl', it ->> 'uid', 1, coalesce(it -> 'data', '{}'::jsonb), new_deleted, auth.uid());
      accepted := accepted || jsonb_build_array(
        jsonb_build_object('tbl', it ->> 'tbl', 'uid', it ->> 'uid', 'rev', 1));
    else
      new_data := case when new_deleted then cur.data else coalesce(it -> 'data', cur.data) end;
      if cur.data = new_data and cur.deleted = new_deleted then
        -- already applied (for example a retry after a dropped connection)
        accepted := accepted || jsonb_build_array(
          jsonb_build_object('tbl', cur.tbl, 'uid', cur.uid, 'rev', cur.rev));
      elsif cur.rev = coalesce((it ->> 'base_rev')::integer, 0) then
        new_rev := cur.rev + 1;
        update public.records
          set rev = new_rev, data = new_data, deleted = new_deleted,
              seq = nextval('public.records_seq'), updated_by = auth.uid(), updated_at = now()
          where church_id = cid and tbl = cur.tbl and uid = cur.uid;
        accepted := accepted || jsonb_build_array(
          jsonb_build_object('tbl', cur.tbl, 'uid', cur.uid, 'rev', new_rev));
      else
        conflicts := conflicts || jsonb_build_array(
          jsonb_build_object('tbl', cur.tbl, 'uid', cur.uid, 'rev', cur.rev,
                             'data', cur.data, 'deleted', cur.deleted));
      end if;
    end if;
  end loop;

  return jsonb_build_object('accepted', accepted, 'conflicts', conflicts);
end
$$;

-- Sends a device every change made after "since" (in batches).
create or replace function public.sync_pull(since bigint, lim integer default 500)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  cid uuid := public.my_church();
  res jsonb;
  mx bigint;
begin
  if cid is null then
    raise exception 'Create or join a church first';
  end if;

  select coalesce(jsonb_agg(to_jsonb(r) order by r.seq), '[]'::jsonb),
         coalesce(max(r.seq), since)
    into res, mx
    from (
      select tbl, uid, rev, data, deleted, seq
      from public.records
      where church_id = cid and seq > since
      order by seq
      limit greatest(1, least(lim, 1000))
    ) r;

  return jsonb_build_object(
    'records', res,
    'max_seq', mx,
    'more', exists (select 1 from public.records where church_id = cid and seq > mx));
end
$$;

-- Only signed-in users may call these.
revoke all on function public.my_church() from public, anon;
revoke all on function public.church_info() from public, anon;
revoke all on function public.create_church(text) from public, anon;
revoke all on function public.join_church(text) from public, anon;
revoke all on function public.sync_push(jsonb) from public, anon;
revoke all on function public.sync_pull(bigint, integer) from public, anon;
grant execute on function public.my_church() to authenticated;
grant execute on function public.church_info() to authenticated;
grant execute on function public.create_church(text) to authenticated;
grant execute on function public.join_church(text) to authenticated;
grant execute on function public.sync_push(jsonb) to authenticated;
grant execute on function public.sync_pull(bigint, integer) to authenticated;
