-- Run this once in Supabase: Dashboard → SQL Editor → New query.
-- It is independent from the OPTQVO database tables.

create table if not exists public.community_profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text,
  created_at timestamptz not null default now()
);

create table if not exists public.groups (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(name) between 2 and 100),
  description text check (description is null or char_length(description) <= 1000),
  created_by uuid not null references public.community_profiles(id) on delete cascade,
  created_at timestamptz not null default now()
);

create table if not exists public.group_memberships (
  group_id uuid not null references public.groups(id) on delete cascade,
  user_id uuid not null references public.community_profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (group_id, user_id)
);

create or replace function public.create_community_profile()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into public.community_profiles (id, display_name)
  values (new.id, coalesce(new.raw_user_meta_data ->> 'display_name', split_part(new.email, '@', 1)));
  return new;
end;
$$;

drop trigger if exists on_auth_user_created_community_builder on auth.users;
create trigger on_auth_user_created_community_builder
  after insert on auth.users for each row execute procedure public.create_community_profile();

-- A read-only directory for the web page.
create or replace view public.groups_with_counts with (security_invoker = true) as
select g.id, g.name, g.description, g.created_at, p.display_name as creator_name,
       count(m.user_id)::int as member_count
from public.groups g
join public.community_profiles p on p.id = g.created_by
left join public.group_memberships m on m.group_id = g.id
group by g.id, p.display_name;

alter table public.community_profiles enable row level security;
alter table public.groups enable row level security;
alter table public.group_memberships enable row level security;

create policy "profiles readable" on public.community_profiles for select using (true);
create policy "groups readable" on public.groups for select using (true);
create policy "memberships readable" on public.group_memberships for select using (true);
create policy "authenticated users create groups" on public.groups for insert to authenticated with check (created_by = auth.uid());
create policy "users join as themselves" on public.group_memberships for insert to authenticated with check (user_id = auth.uid());
create policy "users leave groups themselves" on public.group_memberships for delete to authenticated using (user_id = auth.uid());

grant select on public.groups_with_counts to anon, authenticated;

