-- LayerFarm PostgreSQL schema for Supabase
-- Run in Supabase SQL Editor on a NEW project. Review before applying to an existing database.

create extension if not exists pgcrypto;

create type public.farm_role as enum ('owner', 'supervisor', 'attendant');
create type public.task_status as enum ('completed', 'needs_help', 'not_done');
create type public.farm_event_status as enum ('planned', 'administered', 'cancelled', 'overdue');

create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text not null default '',
  phone text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.farms (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  country text not null default 'Nigeria',
  currency_code text not null default 'NGN',
  timezone text not null default 'Africa/Lagos',
  created_by uuid not null references auth.users(id),
  created_at timestamptz not null default now()
);

create table public.farm_members (
  id uuid primary key default gen_random_uuid(),
  farm_id uuid not null references public.farms(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role public.farm_role not null default 'attendant',
  active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (farm_id, user_id)
);

create table public.houses (
  id uuid primary key default gen_random_uuid(),
  farm_id uuid not null references public.farms(id) on delete cascade,
  name text not null,
  description text,
  active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (farm_id, name),
  unique (id, farm_id)
);

create table public.flocks (
  id uuid primary key default gen_random_uuid(),
  farm_id uuid not null references public.farms(id) on delete cascade,
  house_id uuid not null,
  name text not null,
  breed text,
  placement_date date not null,
  initial_bird_count integer not null check (initial_bird_count >= 0),
  current_bird_count integer not null check (current_bird_count >= 0),
  status text not null default 'active' check (status in ('active','closed','sold')),
  created_at timestamptz not null default now(),
  foreign key (house_id, farm_id) references public.houses(id, farm_id) on delete cascade,
  unique (id, farm_id)
);

-- A staff member can be assigned to one or more houses. Empty assignments mean no house access for attendants.
create table public.house_assignments (
  id uuid primary key default gen_random_uuid(),
  farm_id uuid not null references public.farms(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  house_id uuid not null,
  assigned_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  foreign key (house_id, farm_id) references public.houses(id, farm_id) on delete cascade,
  unique (farm_id, user_id, house_id)
);

create table public.task_templates (
  id uuid primary key default gen_random_uuid(),
  farm_id uuid not null references public.farms(id) on delete cascade,
  house_id uuid,
  flock_id uuid,
  title text not null,
  instructions text not null,
  shift_label text not null default 'Daily',
  frequency text not null default 'daily' check (frequency in ('daily','weekly','once','age_based')),
  due_time time,
  start_week integer,
  end_week integer,
  active boolean not null default true,
  created_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  foreign key (house_id, farm_id) references public.houses(id, farm_id) on delete cascade,
  foreign key (flock_id, farm_id) references public.flocks(id, farm_id) on delete cascade
);

create table public.task_completions (
  id uuid primary key default gen_random_uuid(),
  farm_id uuid not null references public.farms(id) on delete cascade,
  task_id uuid not null references public.task_templates(id) on delete cascade,
  house_id uuid,
  flock_id uuid,
  staff_id uuid not null references auth.users(id),
  task_date date not null default (now() at time zone 'Africa/Lagos')::date,
  status public.task_status not null default 'completed',
  note text,
  evidence_path text,
  submitted_at timestamptz not null default now(),
  reviewed_by uuid references auth.users(id),
  reviewed_at timestamptz,
  review_note text,
  foreign key (house_id, farm_id) references public.houses(id, farm_id) on delete restrict,
  foreign key (flock_id, farm_id) references public.flocks(id, farm_id) on delete restrict,
  unique (task_id, staff_id, task_date)
);

create table public.farm_records (
  id uuid primary key default gen_random_uuid(),
  farm_id uuid not null references public.farms(id) on delete cascade,
  house_id uuid,
  flock_id uuid,
  staff_id uuid not null references auth.users(id),
  record_type text not null check (record_type in ('production','feed','health','litter','water','environment','weight','biosecurity','incident')),
  record_date date not null default (now() at time zone 'Africa/Lagos')::date,
  flock_week integer,
  details jsonb not null default '{}'::jsonb,
  photo_path text,
  audio_path text,
  submitted_at timestamptz not null default now(),
  reviewed_by uuid references auth.users(id),
  reviewed_at timestamptz,
  review_status text not null default 'pending' check (review_status in ('pending','reviewed','follow_up')),
  review_note text,
  foreign key (house_id, farm_id) references public.houses(id, farm_id) on delete restrict,
  foreign key (flock_id, farm_id) references public.flocks(id, farm_id) on delete restrict
);

create table public.farm_events (
  id uuid primary key default gen_random_uuid(),
  farm_id uuid not null references public.farms(id) on delete cascade,
  house_id uuid,
  flock_id uuid,
  title text not null,
  event_type text not null default 'vaccination' check (event_type in ('vaccination','treatment','weighing','inspection','other')),
  due_date date not null,
  reminder_days integer not null default 3 check (reminder_days between 0 and 90),
  veterinary_instructions text,
  status public.farm_event_status not null default 'planned',
  created_by uuid not null references auth.users(id),
  created_at timestamptz not null default now(),
  foreign key (house_id, farm_id) references public.houses(id, farm_id) on delete restrict,
  foreign key (flock_id, farm_id) references public.flocks(id, farm_id) on delete restrict
);

create table public.event_administrations (
  id uuid primary key default gen_random_uuid(),
  farm_id uuid not null references public.farms(id) on delete cascade,
  event_id uuid not null references public.farm_events(id) on delete cascade,
  administered_by uuid not null references auth.users(id),
  administered_at timestamptz not null default now(),
  vaccine_or_product text not null,
  batch_number text,
  expiry_date date,
  birds_treated integer not null check (birds_treated >= 0),
  observations text,
  evidence_path text
);

create table public.egg_sales (
  id uuid primary key default gen_random_uuid(),
  farm_id uuid not null references public.farms(id) on delete cascade,
  house_id uuid,
  flock_id uuid,
  recorded_by uuid not null references auth.users(id),
  sale_date date not null default current_date,
  buyer text not null,
  crates numeric(12,2) not null check (crates > 0),
  price_per_crate numeric(14,2) not null check (price_per_crate >= 0),
  amount_paid numeric(14,2) not null default 0 check (amount_paid >= 0),
  notes text,
  created_at timestamptz not null default now(),
  foreign key (house_id, farm_id) references public.houses(id, farm_id) on delete restrict,
  foreign key (flock_id, farm_id) references public.flocks(id, farm_id) on delete restrict
);

create table public.feed_inventory_transactions (
  id uuid primary key default gen_random_uuid(),
  farm_id uuid not null references public.farms(id) on delete cascade,
  house_id uuid,
  flock_id uuid,
  recorded_by uuid not null references auth.users(id),
  transaction_type text not null check (transaction_type in ('received','issued','adjustment')),
  feed_type text not null,
  quantity_kg numeric(12,2) not null check (quantity_kg > 0),
  unit_cost numeric(14,2),
  supplier_or_destination text,
  batch_number text,
  transaction_date date not null default current_date,
  created_at timestamptz not null default now(),
  foreign key (house_id, farm_id) references public.houses(id, farm_id) on delete restrict,
  foreign key (flock_id, farm_id) references public.flocks(id, farm_id) on delete restrict
);

create table public.help_requests (
  id uuid primary key default gen_random_uuid(),
  farm_id uuid not null references public.farms(id) on delete cascade,
  house_id uuid,
  flock_id uuid,
  staff_id uuid not null references auth.users(id),
  task_id uuid references public.task_templates(id) on delete restrict,
  message text,
  status text not null default 'open' check (status in ('open','in_progress','resolved')),
  assigned_to uuid references auth.users(id),
  created_at timestamptz not null default now(),
  resolved_at timestamptz,
  foreign key (house_id, farm_id) references public.houses(id, farm_id) on delete restrict,
  foreign key (flock_id, farm_id) references public.flocks(id, farm_id) on delete restrict
);

create table public.audit_log (
  id bigint generated always as identity primary key,
  farm_id uuid not null references public.farms(id) on delete cascade,
  actor_id uuid references auth.users(id),
  action text not null,
  table_name text not null,
  row_id uuid,
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create index on public.farm_members (user_id, farm_id) where active;
create index on public.house_assignments (farm_id, user_id, house_id);
create index on public.farm_records (farm_id, record_date desc, record_type);
create index on public.task_completions (farm_id, task_date desc, staff_id);
create index on public.farm_events (farm_id, due_date, status);
create index on public.egg_sales (farm_id, sale_date desc);
create index on public.feed_inventory_transactions (farm_id, transaction_date desc);

-- Security helper functions. SECURITY DEFINER avoids recursive RLS policy evaluation.
create or replace function public.is_farm_member(p_farm_id uuid)
returns boolean language sql stable security definer set search_path = public
as $$ select exists (select 1 from public.farm_members m where m.farm_id=p_farm_id and m.user_id=auth.uid() and m.active); $$;

create or replace function public.has_farm_role(p_farm_id uuid, p_roles public.farm_role[])
returns boolean language sql stable security definer set search_path = public
as $$ select exists (select 1 from public.farm_members m where m.farm_id=p_farm_id and m.user_id=auth.uid() and m.active and m.role=any(p_roles)); $$;

create or replace function public.can_access_house(p_farm_id uuid, p_house_id uuid)
returns boolean language sql stable security definer set search_path = public
as $$
  select public.has_farm_role(p_farm_id, array['owner','supervisor']::public.farm_role[])
    or (p_house_id is not null and exists (
      select 1 from public.house_assignments a
      where a.farm_id=p_farm_id and a.house_id=p_house_id and a.user_id=auth.uid()
    ));
$$;

create or replace function public.create_farm(p_name text)
returns uuid language plpgsql security definer set search_path = public
as $$
declare new_farm_id uuid;
begin
  if auth.uid() is null then raise exception 'Sign in is required'; end if;
  insert into public.farms(name, created_by) values (trim(p_name), auth.uid()) returning id into new_farm_id;
  insert into public.farm_members(farm_id,user_id,role) values (new_farm_id,auth.uid(),'owner');
  return new_farm_id;
end; $$;

grant execute on function public.create_farm(text) to authenticated;
grant execute on function public.is_farm_member(uuid) to authenticated;
grant execute on function public.has_farm_role(uuid, public.farm_role[]) to authenticated;
grant execute on function public.can_access_house(uuid, uuid) to authenticated;

-- Automatically create a profile for each new Auth user.
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = public
as $$
begin
  insert into public.profiles(id, full_name, phone)
  values (new.id, coalesce(new.raw_user_meta_data->>'full_name',''), new.phone)
  on conflict (id) do nothing;
  return new;
end; $$;
create trigger on_auth_user_created after insert on auth.users
for each row execute procedure public.handle_new_user();

-- Enable RLS on all farm data.
alter table public.profiles enable row level security;
alter table public.farms enable row level security;
alter table public.farm_members enable row level security;
alter table public.houses enable row level security;
alter table public.flocks enable row level security;
alter table public.house_assignments enable row level security;
alter table public.task_templates enable row level security;
alter table public.task_completions enable row level security;
alter table public.farm_records enable row level security;
alter table public.farm_events enable row level security;
alter table public.event_administrations enable row level security;
alter table public.egg_sales enable row level security;
alter table public.feed_inventory_transactions enable row level security;
alter table public.help_requests enable row level security;
alter table public.audit_log enable row level security;

create policy "profiles readable by same farm members" on public.profiles for select to authenticated
using (id=auth.uid() or exists (
  select 1 from public.farm_members mine join public.farm_members theirs on mine.farm_id=theirs.farm_id
  where mine.user_id=auth.uid() and mine.active and theirs.user_id=profiles.id and theirs.active
));
create policy "users update own profile" on public.profiles for update to authenticated using (id=auth.uid()) with check (id=auth.uid());

create policy "members read farms" on public.farms for select to authenticated using (public.is_farm_member(id));
create policy "owners update farms" on public.farms for update to authenticated using (public.has_farm_role(id,array['owner']::public.farm_role[])) with check (public.has_farm_role(id,array['owner']::public.farm_role[]));

create policy "members read membership" on public.farm_members for select to authenticated using (public.is_farm_member(farm_id));
create policy "owners manage membership" on public.farm_members for all to authenticated using (public.has_farm_role(farm_id,array['owner']::public.farm_role[])) with check (public.has_farm_role(farm_id,array['owner']::public.farm_role[]));

-- Shared lookup tables: attendants only see houses/flocks assigned to them.
create policy "members read permitted houses" on public.houses for select to authenticated using (public.is_farm_member(farm_id) and (public.has_farm_role(farm_id,array['owner','supervisor']::public.farm_role[]) or public.can_access_house(farm_id,id)));
create policy "managers manage houses" on public.houses for all to authenticated using (public.has_farm_role(farm_id,array['owner','supervisor']::public.farm_role[])) with check (public.has_farm_role(farm_id,array['owner','supervisor']::public.farm_role[]));
create policy "members read permitted flocks" on public.flocks for select to authenticated using (public.is_farm_member(farm_id) and (public.has_farm_role(farm_id,array['owner','supervisor']::public.farm_role[]) or public.can_access_house(farm_id,house_id)));
create policy "managers manage flocks" on public.flocks for all to authenticated using (public.has_farm_role(farm_id,array['owner','supervisor']::public.farm_role[])) with check (public.has_farm_role(farm_id,array['owner','supervisor']::public.farm_role[]));

create policy "members read assignments" on public.house_assignments for select to authenticated using (public.is_farm_member(farm_id));
create policy "managers manage assignments" on public.house_assignments for all to authenticated using (public.has_farm_role(farm_id,array['owner','supervisor']::public.farm_role[])) with check (public.has_farm_role(farm_id,array['owner','supervisor']::public.farm_role[]));

create policy "members read active task templates" on public.task_templates for select to authenticated using (public.is_farm_member(farm_id) and (house_id is null or public.can_access_house(farm_id,house_id)));
create policy "managers manage task templates" on public.task_templates for all to authenticated using (public.has_farm_role(farm_id,array['owner','supervisor']::public.farm_role[])) with check (public.has_farm_role(farm_id,array['owner','supervisor']::public.farm_role[]));

create policy "staff read own or managers read all task completions" on public.task_completions for select to authenticated using (public.is_farm_member(farm_id) and (staff_id=auth.uid() or public.has_farm_role(farm_id,array['owner','supervisor']::public.farm_role[])) and (house_id is null or public.can_access_house(farm_id,house_id)));
create policy "attendants submit own task completions" on public.task_completions for insert to authenticated with check (public.is_farm_member(farm_id) and staff_id=auth.uid() and (house_id is null or public.can_access_house(farm_id,house_id)));
create policy "managers review task completions" on public.task_completions for update to authenticated using (public.has_farm_role(farm_id,array['owner','supervisor']::public.farm_role[])) with check (public.has_farm_role(farm_id,array['owner','supervisor']::public.farm_role[]));

create policy "staff read own records managers read permitted house records" on public.farm_records for select to authenticated using (public.is_farm_member(farm_id) and (staff_id=auth.uid() or public.has_farm_role(farm_id,array['owner','supervisor']::public.farm_role[])) and (house_id is null or public.can_access_house(farm_id,house_id)));
create policy "attendants submit own farm records" on public.farm_records for insert to authenticated with check (public.is_farm_member(farm_id) and staff_id=auth.uid() and (house_id is null or public.can_access_house(farm_id,house_id)));
create policy "managers review farm records" on public.farm_records for update to authenticated using (public.has_farm_role(farm_id,array['owner','supervisor']::public.farm_role[])) with check (public.has_farm_role(farm_id,array['owner','supervisor']::public.farm_role[]));

create policy "members read events" on public.farm_events for select to authenticated using (public.is_farm_member(farm_id) and (house_id is null or public.can_access_house(farm_id,house_id)));
create policy "managers manage events" on public.farm_events for all to authenticated using (public.has_farm_role(farm_id,array['owner','supervisor']::public.farm_role[])) with check (public.has_farm_role(farm_id,array['owner','supervisor']::public.farm_role[]));
create policy "members read administrations" on public.event_administrations for select to authenticated using (public.is_farm_member(farm_id));
create policy "assigned staff record administrations" on public.event_administrations for insert to authenticated with check (public.is_farm_member(farm_id) and administered_by=auth.uid() and exists (select 1 from public.farm_events e where e.id=event_id and e.farm_id=event_administrations.farm_id and (e.house_id is null or public.can_access_house(e.farm_id,e.house_id))));

create policy "managers read sales" on public.egg_sales for select to authenticated using (public.has_farm_role(farm_id,array['owner','supervisor']::public.farm_role[]));
create policy "staff record sales" on public.egg_sales for insert to authenticated with check (public.is_farm_member(farm_id) and recorded_by=auth.uid() and (house_id is null or public.can_access_house(farm_id,house_id)));
create policy "managers update sales" on public.egg_sales for update to authenticated using (public.has_farm_role(farm_id,array['owner','supervisor']::public.farm_role[])) with check (public.has_farm_role(farm_id,array['owner','supervisor']::public.farm_role[]));

create policy "managers read feed inventory" on public.feed_inventory_transactions for select to authenticated using (public.has_farm_role(farm_id,array['owner','supervisor']::public.farm_role[]));
create policy "staff record feed issues" on public.feed_inventory_transactions for insert to authenticated with check (public.is_farm_member(farm_id) and recorded_by=auth.uid() and (house_id is null or public.can_access_house(farm_id,house_id)));
create policy "managers update feed inventory" on public.feed_inventory_transactions for update to authenticated using (public.has_farm_role(farm_id,array['owner','supervisor']::public.farm_role[])) with check (public.has_farm_role(farm_id,array['owner','supervisor']::public.farm_role[]));

create policy "staff read own help managers read all" on public.help_requests for select to authenticated using (public.is_farm_member(farm_id) and (staff_id=auth.uid() or public.has_farm_role(farm_id,array['owner','supervisor']::public.farm_role[])));
create policy "staff create own help requests" on public.help_requests for insert to authenticated with check (public.is_farm_member(farm_id) and staff_id=auth.uid());
create policy "managers update help requests" on public.help_requests for update to authenticated using (public.has_farm_role(farm_id,array['owner','supervisor']::public.farm_role[])) with check (public.has_farm_role(farm_id,array['owner','supervisor']::public.farm_role[]));

create policy "owners read audit log" on public.audit_log for select to authenticated using (public.has_farm_role(farm_id,array['owner']::public.farm_role[]));

-- Private evidence bucket. Files should be stored under {farm_id}/{house_id}/{filename}.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('layerfarm-evidence','layerfarm-evidence',false,10485760,array['image/jpeg','image/png','image/webp','audio/webm','audio/mp4','audio/mpeg'])
on conflict (id) do nothing;

create policy "farm members upload evidence" on storage.objects for insert to authenticated
with check (bucket_id='layerfarm-evidence' and public.is_farm_member(((storage.foldername(name))[1])::uuid));
create policy "farm members read permitted evidence" on storage.objects for select to authenticated
using (bucket_id='layerfarm-evidence' and public.is_farm_member(((storage.foldername(name))[1])::uuid));

-- Important: never put the Supabase service_role key in browser code.

-- Explicit API privileges. RLS remains the row-level security boundary.
grant usage on schema public to authenticated;
grant select, update on public.profiles to authenticated;
grant select, update on public.farms to authenticated;
grant select, insert, update, delete on public.farm_members to authenticated;
grant select, insert, update, delete on public.houses to authenticated;
grant select, insert, update, delete on public.flocks to authenticated;
grant select, insert, update, delete on public.house_assignments to authenticated;
grant select, insert, update, delete on public.task_templates to authenticated;
grant select, insert, update on public.task_completions to authenticated;
grant select, insert, update on public.farm_records to authenticated;
grant select, insert, update, delete on public.farm_events to authenticated;
grant select, insert on public.event_administrations to authenticated;
grant select, insert, update on public.egg_sales to authenticated;
grant select, insert, update on public.feed_inventory_transactions to authenticated;
grant select, insert, update on public.help_requests to authenticated;
grant select on public.audit_log to authenticated;
