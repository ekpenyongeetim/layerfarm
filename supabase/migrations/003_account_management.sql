-- LayerFarm V3 migration for the EXISTING connected schema.
-- Run once in SQL Editor as project administrator. No table/record is dropped.
-- Transaction: any SQL error rolls back the whole migration.
begin;

alter table public.profiles add column if not exists language text not null default 'en';
alter table public.profiles add column if not exists voice_guidance boolean not null default true;
alter table public.profiles add column if not exists show_reminders boolean not null default true;
alter table public.profiles add column if not exists avatar_path text;
alter table public.farms add column if not exists address text;
alter table public.farms add column if not exists logo_path text;
alter table public.farms add column if not exists crate_size integer not null default 30 check (crate_size > 0);
alter table public.farms add column if not exists egg_price numeric(14,2) not null default 5700 check (egg_price >= 0);
alter table public.farms add column if not exists mortality_alert_pct numeric(5,2) not null default 0.5 check (mortality_alert_pct between 0 and 100);
alter table public.houses add column if not exists housing_type text not null default 'deep_litter';
alter table public.houses add column if not exists capacity integer check (capacity > 0);
alter table public.flocks add column if not exists feed_grams numeric(6,2) check (feed_grams > 0);
alter table public.flocks add column if not exists expected_lay_pct numeric(5,2) check (expected_lay_pct between 0 and 100);
alter table public.flocks add column if not exists closed_at date;
alter table public.task_templates add column if not exists assigned_staff_id uuid references auth.users(id);
alter table public.task_templates add column if not exists starts_on date;
alter table public.task_templates add column if not exists ends_on date;
alter table public.task_templates add column if not exists weekday integer check (weekday between 0 and 6);
alter table public.task_templates add column if not exists once_on date;
alter table public.task_templates add column if not exists required_record text check (required_record in ('production','feed','health','litter','water','environment','weight','biosecurity','incident'));
alter table public.task_completions add column if not exists record_id uuid references public.farm_records(id) on delete restrict;
alter table public.task_completions add column if not exists task_title text;
alter table public.task_completions add column if not exists task_shift text;
alter table public.farm_events add column if not exists assigned_staff_id uuid references auth.users(id);
alter table public.farm_events add column if not exists due_time time;
alter table public.event_administrations add column if not exists withdrawal_until date;
alter table public.egg_sales add column if not exists eggs_per_crate integer not null default 30 check (eggs_per_crate > 0);
alter table public.help_requests add column if not exists resolution_note text;

-- Preserve existing completion rows; expand uniqueness to house/flock scope.
alter table public.task_completions drop constraint if exists task_completions_task_id_staff_id_task_date_key;
create unique index if not exists lf_task_scope_unique on public.task_completions
(task_id,staff_id,task_date,coalesce(house_id,'00000000-0000-0000-0000-000000000000'::uuid),coalesce(flock_id,'00000000-0000-0000-0000-000000000000'::uuid));
update public.task_completions c set task_title=t.title,task_shift=t.shift_label from public.task_templates t where c.task_id=t.id and c.task_title is null;

-- Existing Auth accounts may predate the original profile trigger.
insert into public.profiles(id,full_name,phone)
select id,coalesce(raw_user_meta_data->>'full_name',''),phone from auth.users
on conflict(id) do nothing;

create table if not exists public.lf_invitations (
 id uuid primary key default gen_random_uuid(), farm_id uuid not null references public.farms(id) on delete restrict,
 email text not null, role public.farm_role not null check(role in ('attendant','supervisor')),
 house_id uuid, token_hash text not null unique, expires_at timestamptz not null,
 created_by uuid not null references auth.users(id), created_at timestamptz not null default now(),
 accepted_by uuid references auth.users(id), accepted_at timestamptz, revoked_at timestamptz,
 foreign key(house_id,farm_id) references public.houses(id,farm_id) on delete restrict
);
alter table public.lf_invitations enable row level security;
-- No direct access to invitation hashes; safe RPCs below return only public invite metadata.
revoke all on public.lf_invitations from anon,authenticated;

create table if not exists public.lf_notification_reads (
 farm_id uuid not null references public.farms(id) on delete cascade,
 user_id uuid not null references auth.users(id) on delete cascade,
 notification_key text not null check(length(notification_key) between 1 and 250),
 read_at timestamptz not null default now(),
 primary key(farm_id,user_id,notification_key)
);
alter table public.lf_notification_reads enable row level security;
drop policy if exists lf_own_notification_reads on public.lf_notification_reads;
create policy lf_own_notification_reads on public.lf_notification_reads for all to authenticated
using(user_id=auth.uid() and public.is_farm_member(farm_id))
with check(user_id=auth.uid() and public.is_farm_member(farm_id));
grant select,insert,update,delete on public.lf_notification_reads to authenticated;

-- Optional TOTP: verified factors require aal2 for farm access, even via direct API calls.
create or replace function public.lf_mfa_ok()
returns boolean language sql stable security definer set search_path=public as $$
 select auth.uid() is not null and (coalesce(auth.jwt()->>'aal','aal1')='aal2' or
 not exists(select 1 from auth.mfa_factors where user_id=auth.uid() and status::text='verified'));
$$;
create or replace function public.is_farm_member(p_farm_id uuid)
returns boolean language sql stable security definer set search_path=public as $$
 select public.lf_mfa_ok() and exists(select 1 from public.farm_members where farm_id=p_farm_id and user_id=auth.uid() and active);
$$;
create or replace function public.has_farm_role(p_farm_id uuid,p_roles public.farm_role[])
returns boolean language sql stable security definer set search_path=public as $$
 select public.lf_mfa_ok() and exists(select 1 from public.farm_members where farm_id=p_farm_id and user_id=auth.uid() and active and role=any(p_roles));
$$;
revoke execute on function public.lf_mfa_ok() from public,anon;
grant execute on function public.lf_mfa_ok() to authenticated;

create or replace function public.can_access_house(p_farm_id uuid,p_house_id uuid)
returns boolean language sql stable security definer set search_path=public as $$
 select public.has_farm_role(p_farm_id,array['owner','supervisor']::public.farm_role[])
 or (public.is_farm_member(p_farm_id) and p_house_id is not null and exists(
 select 1 from public.house_assignments a join public.houses h on h.id=a.house_id and h.farm_id=a.farm_id
 where a.farm_id=p_farm_id and a.house_id=p_house_id and a.user_id=auth.uid() and h.active));
$$;

create or replace function public.lf_create_invite(p_farm uuid,p_email text,p_role public.farm_role,p_house uuid default null)
returns text language plpgsql security definer set search_path=public as $$
declare token uuid:=gen_random_uuid();
begin
 if not public.has_farm_role(p_farm,array['owner']::public.farm_role[]) then raise exception 'Only an owner can invite staff'; end if;
 if p_role not in ('attendant','supervisor') or p_email is null or position('@' in p_email)<2 then raise exception 'Invalid invitation'; end if;
 if p_role='attendant' and (p_house is null or not exists(select 1 from public.houses where id=p_house and farm_id=p_farm and active)) then raise exception 'Choose an active house'; end if;
 if p_role='supervisor' then p_house:=null; end if;
 insert into public.lf_invitations(farm_id,email,role,house_id,token_hash,expires_at,created_by)
 values(p_farm,lower(trim(p_email)),p_role,p_house,encode(sha256(convert_to(token::text,'UTF8')),'hex'),now()+interval '7 days',auth.uid());
 return token::text;
end $$;

create or replace function public.lf_list_invites(p_farm uuid)
returns table(id uuid,email text,role public.farm_role,house_id uuid,expires_at timestamptz,accepted_at timestamptz,revoked_at timestamptz)
language sql stable security definer set search_path=public as $$
 select i.id,i.email,i.role,i.house_id,i.expires_at,i.accepted_at,i.revoked_at from public.lf_invitations i
 where i.farm_id=p_farm and public.has_farm_role(p_farm,array['owner']::public.farm_role[]) order by i.created_at desc;
$$;

create or replace function public.lf_revoke_invite(p_id uuid)
returns void language plpgsql security definer set search_path=public as $$
begin
 update public.lf_invitations i set revoked_at=now() where i.id=p_id and i.accepted_at is null and i.revoked_at is null
 and public.has_farm_role(i.farm_id,array['owner']::public.farm_role[]);
 if not found then raise exception 'Invitation not available'; end if;
end $$;

create or replace function public.lf_join_invite(p_token text)
returns uuid language plpgsql security definer set search_path=public as $$
declare i public.lf_invitations%rowtype; u auth.users%rowtype;
begin
 if not public.lf_mfa_ok() then raise exception 'Verify your two-factor code first'; end if;
 select * into u from auth.users where id=auth.uid();
 if not found or u.email_confirmed_at is null then raise exception 'Confirm your email and sign in first'; end if;
 select * into i from public.lf_invitations where token_hash=encode(sha256(convert_to(trim(p_token),'UTF8')),'hex') for update;
 if not found or i.revoked_at is not null or i.accepted_at is not null or i.expires_at<=now() or lower(u.email) is distinct from i.email then raise exception 'This invitation is invalid, expired, used, or belongs to another email'; end if;
 if exists(select 1 from public.farm_members where farm_id=i.farm_id and user_id=u.id) then raise exception 'This account already has a membership; ask the owner to manage it'; end if;
 if i.role='attendant' and not exists(select 1 from public.houses where id=i.house_id and farm_id=i.farm_id and active) then raise exception 'The assigned house is archived. Request a new invitation'; end if;
 insert into public.farm_members(farm_id,user_id,role) values(i.farm_id,u.id,i.role);
 if i.house_id is not null then insert into public.house_assignments(farm_id,user_id,house_id,assigned_by) values(i.farm_id,u.id,i.house_id,i.created_by); end if;
 update public.lf_invitations set accepted_by=u.id,accepted_at=now() where id=i.id;
 return i.farm_id;
end $$;

create or replace function public.lf_set_member(p_farm uuid,p_user uuid,p_role public.farm_role,p_active boolean)
returns void language plpgsql security definer set search_path=public as $$
begin
 if not public.has_farm_role(p_farm,array['owner']::public.farm_role[]) or p_user=auth.uid() or p_role not in ('attendant','supervisor') then raise exception 'You cannot change this membership'; end if;
 update public.farm_members set role=p_role,active=p_active where farm_id=p_farm and user_id=p_user and role<>'owner';
 if not found then raise exception 'Staff member not found or protected owner'; end if;
end $$;

create or replace function public.lf_set_assignment(p_farm uuid,p_user uuid,p_house uuid,p_enabled boolean)
returns void language plpgsql security definer set search_path=public as $$
begin
 if not public.has_farm_role(p_farm,array['owner','supervisor']::public.farm_role[]) then raise exception 'Manager access required'; end if;
 if not exists(select 1 from public.farm_members where farm_id=p_farm and user_id=p_user and role='attendant' and active) then raise exception 'Choose an active attendant'; end if;
 if not exists(select 1 from public.houses where farm_id=p_farm and id=p_house) then raise exception 'Invalid house'; end if;
 if p_enabled then
  if not exists(select 1 from public.houses where farm_id=p_farm and id=p_house and active) then raise exception 'Choose an active house'; end if;
  insert into public.house_assignments(farm_id,user_id,house_id,assigned_by) values(p_farm,p_user,p_house,auth.uid()) on conflict(farm_id,user_id,house_id) do nothing;
 else delete from public.house_assignments where farm_id=p_farm and user_id=p_user and house_id=p_house; end if;
end $$;

-- Transfer as a distinct action; old records keep their original locations.
create or replace function public.lf_transfer_flock(p_flock uuid,p_house uuid)
returns void language plpgsql security definer set search_path=public as $$
declare f public.flocks%rowtype;
begin
 select * into f from public.flocks where id=p_flock for update;
 if not found or not public.has_farm_role(f.farm_id,array['owner','supervisor']::public.farm_role[]) then raise exception 'Manager access required'; end if;
 if f.status<>'active' or not exists(select 1 from public.houses where id=p_house and farm_id=f.farm_id and active) then raise exception 'Choose an active flock and house'; end if;
 update public.flocks set house_id=p_house where id=p_flock;
 update public.task_templates set house_id=p_house where flock_id=p_flock and active;
 update public.farm_events set house_id=p_house where flock_id=p_flock and status in ('planned','overdue');
end $$;

revoke all on function public.lf_create_invite(uuid,text,public.farm_role,uuid),public.lf_list_invites(uuid),public.lf_revoke_invite(uuid),public.lf_join_invite(text),public.lf_set_member(uuid,uuid,public.farm_role,boolean),public.lf_set_assignment(uuid,uuid,uuid,boolean),public.lf_transfer_flock(uuid,uuid) from public,anon;
grant execute on function public.lf_create_invite(uuid,text,public.farm_role,uuid),public.lf_list_invites(uuid),public.lf_revoke_invite(uuid),public.lf_join_invite(text),public.lf_set_member(uuid,uuid,public.farm_role,boolean),public.lf_set_assignment(uuid,uuid,uuid,boolean),public.lf_transfer_flock(uuid,uuid) to authenticated;
revoke execute on function public.create_farm(text) from public,anon;

-- No client-side membership edits or deletions of historical records.
revoke insert,update,delete on public.farm_members,public.house_assignments from authenticated;
revoke delete on public.houses,public.flocks,public.task_templates,public.farm_events from authenticated;
revoke update on public.farm_records,public.task_completions from authenticated;
grant update(review_status,review_note,reviewed_at,reviewed_by) on public.farm_records to authenticated;
grant update(review_note,reviewed_at,reviewed_by) on public.task_completions to authenticated;
-- Use transfer RPC, not a direct house_id edit.
revoke update on public.flocks from authenticated;
grant update(name,breed,placement_date,initial_bird_count,current_bird_count,status,feed_grams,expected_lay_pct,closed_at) on public.flocks to authenticated;

-- Read staff directory only for managers; own membership is always visible.
drop policy if exists "members read membership" on public.farm_members;
create policy lf_member_read on public.farm_members for select to authenticated
using(public.is_farm_member(farm_id) and (user_id=auth.uid() or public.has_farm_role(farm_id,array['owner','supervisor']::public.farm_role[])));
drop policy if exists "members read assignments" on public.house_assignments;
create policy lf_assignment_read on public.house_assignments for select to authenticated
using(public.is_farm_member(farm_id) and (user_id=auth.uid() or public.has_farm_role(farm_id,array['owner','supervisor']::public.farm_role[])));
drop policy if exists "profiles readable by same farm members" on public.profiles;
create policy lf_profiles_read on public.profiles for select to authenticated
using(id=auth.uid() or exists(select 1 from public.farm_members m where m.user_id=profiles.id and public.has_farm_role(m.farm_id,array['owner','supervisor']::public.farm_role[])));
-- Attendants only read their active, assigned templates and events.
drop policy if exists "members read active task templates" on public.task_templates;
create policy lf_templates_read on public.task_templates for select to authenticated
using(public.is_farm_member(farm_id) and active and (assigned_staff_id is null or assigned_staff_id=auth.uid()) and (house_id is null or public.can_access_house(farm_id,house_id)));
drop policy if exists "members read events" on public.farm_events;
create policy lf_events_read on public.farm_events for select to authenticated
using(public.is_farm_member(farm_id) and (assigned_staff_id is null or assigned_staff_id=auth.uid()) and (house_id is null or public.can_access_house(farm_id,house_id)));
-- Keep helper requests within authorized pens and disallow forged task IDs.
drop policy if exists "staff create own help requests" on public.help_requests;
create policy lf_help_insert on public.help_requests for insert to authenticated
with check(public.is_farm_member(farm_id) and staff_id=auth.uid() and house_id is not null and public.can_access_house(farm_id,house_id) and status='open' and resolved_at is null
and (task_id is null or exists(select 1 from public.task_templates t where t.id=task_id and t.farm_id=help_requests.farm_id)));


drop policy if exists "attendants submit own farm records" on public.farm_records;
create policy lf_record_insert on public.farm_records for insert to authenticated
with check(public.is_farm_member(farm_id) and staff_id=auth.uid() and house_id is not null and public.can_access_house(farm_id,house_id));
drop policy if exists "attendants submit own task completions" on public.task_completions;
create policy lf_completion_insert on public.task_completions for insert to authenticated
with check(public.is_farm_member(farm_id) and staff_id=auth.uid() and house_id is not null and public.can_access_house(farm_id,house_id));
drop policy if exists "members read administrations" on public.event_administrations;
create policy lf_admin_read on public.event_administrations for select to authenticated
using(public.is_farm_member(farm_id) and exists(select 1 from public.farm_events e where e.id=event_id and e.farm_id=event_administrations.farm_id and (e.house_id is null or public.can_access_house(e.farm_id,e.house_id))));
drop policy if exists "staff record sales" on public.egg_sales;
create policy lf_sale_insert on public.egg_sales for insert to authenticated with check(recorded_by=auth.uid() and public.has_farm_role(farm_id,array['owner','supervisor']::public.farm_role[]));
drop policy if exists "staff record feed issues" on public.feed_inventory_transactions;
create policy lf_inventory_insert on public.feed_inventory_transactions for insert to authenticated with check(recorded_by=auth.uid() and public.has_farm_role(farm_id,array['owner','supervisor']::public.farm_role[]));

-- Existing owner and manager RLS policies remain. Guard new record scope and immutable staff metadata.
create or replace function public.lf_scope_ok(p_farm uuid,p_house uuid,p_flock uuid)
returns boolean language sql stable security definer set search_path=public as $$
 select p_house is not null and exists(select 1 from public.houses h where h.id=p_house and h.farm_id=p_farm and h.active)
 and (p_flock is null or exists(select 1 from public.flocks f where f.id=p_flock and f.farm_id=p_farm and f.house_id=p_house and f.status='active'));
$$;
create or replace function public.lf_farm_day(p_farm uuid)
returns date language sql stable security definer set search_path=public as $$
 select (now() at time zone coalesce((select timezone from public.farms where id=p_farm),'Africa/Lagos'))::date;
$$;

create or replace function public.lf_before_record()
returns trigger language plpgsql security definer set search_path=public as $$
declare lost integer; live integer; placement date; prefix text;
begin
 if tg_op='UPDATE' then new.reviewed_by:=auth.uid();new.reviewed_at:=now();return new; end if;
 if not public.lf_scope_ok(new.farm_id,new.house_id,new.flock_id) or not public.can_access_house(new.farm_id,new.house_id) then raise exception 'Invalid farm, house or flock'; end if;
 if new.record_date>public.lf_farm_day(new.farm_id) then raise exception 'Cannot submit a future record'; end if;
 new.staff_id:=auth.uid();new.submitted_at:=now();new.review_status:='pending';new.reviewed_by:=null;new.reviewed_at:=null;new.review_note:=null;
 if new.flock_id is not null then
 select placement_date into placement from public.flocks where id=new.flock_id;
 if new.record_date<placement then raise exception 'Record date precedes flock placement'; end if;
 new.flock_week:=(new.record_date-placement)/7;
 end if;
 prefix:=new.farm_id::text||'/'||new.house_id::text||'/'||new.staff_id::text||'/'||new.id::text||'/';
 if (new.photo_path is not null and left(new.photo_path,length(prefix))<>prefix) or (new.audio_path is not null and left(new.audio_path,length(prefix))<>prefix) then raise exception 'Invalid evidence path'; end if;
 if new.photo_path is not null and not exists(select 1 from storage.objects where bucket_id='layerfarm-evidence' and name=new.photo_path) then raise exception 'Photo upload is missing'; end if;
 if new.audio_path is not null and not exists(select 1 from storage.objects where bucket_id='layerfarm-evidence' and name=new.audio_path) then raise exception 'Voice upload is missing'; end if;
 if new.record_type='incident' then
  if new.photo_path is null or not exists(select 1 from storage.objects where bucket_id='layerfarm-evidence' and name=new.photo_path) then raise exception 'An uploaded photo is required'; end if;
  if coalesce(trim(new.details->>'description'),'')='' and (new.audio_path is null or not exists(select 1 from storage.objects where bucket_id='layerfarm-evidence' and name=new.audio_path)) then raise exception 'Enter a description or attach a voice note'; end if;
 end if;
 if new.record_type='health' then
  if new.flock_id is null then raise exception 'Choose the flock for mortality records'; end if;
  lost:=coalesce((new.details->>'dead')::int,0)+coalesce((new.details->>'culled')::int,0);
  if coalesce((new.details->>'dead')::int,0)<0 or coalesce((new.details->>'culled')::int,0)<0 then raise exception 'Bird counts cannot be negative'; end if;
  select current_bird_count into live from public.flocks where id=new.flock_id for update;
  if coalesce((new.details->>'sick')::int,0)<0 then raise exception 'Bird counts cannot be negative'; end if;
  if lost>live then raise exception 'Losses exceed the current live bird count'; end if;
  if lost>0 then update public.flocks set current_bird_count=current_bird_count-lost where id=new.flock_id; end if;
 end if;
 return new;
end $$;

drop trigger if exists lf_before_record on public.farm_records;
create trigger lf_before_record before insert or update on public.farm_records for each row execute function public.lf_before_record();

create or replace function public.lf_before_completion()
returns trigger language plpgsql security definer set search_path=public as $$
declare t public.task_templates%rowtype; wk int; d date;
begin
 if tg_op='UPDATE' then new.reviewed_by:=auth.uid();new.reviewed_at:=now();return new; end if;
 d:=public.lf_farm_day(new.farm_id); new.task_date:=d;
 select * into t from public.task_templates where id=new.task_id and farm_id=new.farm_id;
 if not found or not t.active or (t.house_id is not null and t.house_id is distinct from new.house_id) or (t.flock_id is not null and t.flock_id is distinct from new.flock_id) or (t.assigned_staff_id is not null and t.assigned_staff_id<>auth.uid()) then raise exception 'Task is not assigned to this context'; end if;
 if not public.lf_scope_ok(new.farm_id,new.house_id,new.flock_id) or not public.can_access_house(new.farm_id,new.house_id) then raise exception 'Invalid task context'; end if;
 if new.flock_id is not null then select (d-placement_date)/7 into wk from public.flocks where id=new.flock_id; end if;
 if (t.starts_on is not null and d<t.starts_on) or (t.ends_on is not null and d>t.ends_on) or
 (t.frequency='weekly' and extract(dow from d)::int<>coalesce(t.weekday,1)) or
 (t.frequency='once' and d<>coalesce(t.once_on,t.created_at::date)) or
 ((t.start_week is not null or t.end_week is not null or t.frequency='age_based') and (wk is null or wk<coalesce(t.start_week,0) or wk>coalesce(t.end_week,10000)))
 then raise exception 'Task is not due today'; end if;
 if new.status='completed' and t.required_record is not null and not exists(select 1 from public.farm_records r where r.id=new.record_id and r.staff_id=auth.uid() and r.farm_id=new.farm_id and r.house_id=new.house_id and r.flock_id is not distinct from new.flock_id and r.record_date=d and r.record_type=t.required_record) then raise exception 'Save the required farm record first'; end if;
 new.staff_id:=auth.uid();new.submitted_at:=now();new.task_title:=t.title;new.task_shift:=t.shift_label;new.reviewed_by:=null;new.reviewed_at:=null;new.review_note:=null;return new;
end $$;
drop trigger if exists lf_before_completion on public.task_completions;
create trigger lf_before_completion before insert or update on public.task_completions for each row execute function public.lf_before_completion();

create or replace function public.lf_before_event_admin()
returns trigger language plpgsql security definer set search_path=public as $$
declare e public.farm_events%rowtype;
begin
 select * into e from public.farm_events where id=new.event_id and farm_id=new.farm_id for update;
 if not found or e.status not in ('planned','overdue') or not public.is_farm_member(new.farm_id) or (e.house_id is not null and not public.can_access_house(e.farm_id,e.house_id)) or (e.assigned_staff_id is not null and e.assigned_staff_id<>auth.uid() and not public.has_farm_role(e.farm_id,array['owner','supervisor']::public.farm_role[])) then raise exception 'Event not available'; end if;
 if exists(select 1 from public.event_administrations where event_id=e.id) then raise exception 'Administration was already reported'; end if;
 new.administered_by:=auth.uid();new.administered_at:=now();return new;
end $$;
drop trigger if exists lf_before_event_admin on public.event_administrations;
create trigger lf_before_event_admin before insert on public.event_administrations for each row execute function public.lf_before_event_admin();

-- Prevent archiving an occupied house and invalid template/event scope.
create or replace function public.lf_guard_house()
returns trigger language plpgsql security definer set search_path=public as $$
begin
 if old.active and not new.active and exists(select 1 from public.flocks where house_id=old.id and status='active') then raise exception 'Close or transfer active flocks before archiving a house'; end if;
 return new;
end $$;
drop trigger if exists lf_guard_house on public.houses;
create trigger lf_guard_house before update on public.houses for each row execute function public.lf_guard_house();

create or replace function public.lf_guard_schedule()
returns trigger language plpgsql security definer set search_path=public as $$
begin
 if new.house_id is not null and not exists(select 1 from public.houses h where h.id=new.house_id and h.farm_id=new.farm_id) then raise exception 'Invalid house'; end if;
 if new.flock_id is not null and not exists(select 1 from public.flocks f where f.id=new.flock_id and f.farm_id=new.farm_id and f.house_id=new.house_id) then raise exception 'Choose the flock in its current house'; end if;
 if new.assigned_staff_id is not null and (tg_op='INSERT' or new.assigned_staff_id is distinct from old.assigned_staff_id) and not exists(select 1 from public.farm_members m where m.farm_id=new.farm_id and m.user_id=new.assigned_staff_id and m.active) then raise exception 'Assigned staff member is unavailable'; end if;
 if tg_table_name='farm_events' then
  if new.status='administered' and not exists(select 1 from public.event_administrations where event_id=new.id and farm_id=new.farm_id) then raise exception 'Record actual administration first'; end if;
 end if;
 return new;
end $$;
drop trigger if exists lf_guard_schedule on public.task_templates;
create trigger lf_guard_schedule before insert or update on public.task_templates for each row execute function public.lf_guard_schedule();
drop trigger if exists lf_guard_schedule on public.farm_events;
create trigger lf_guard_schedule before insert or update on public.farm_events for each row execute function public.lf_guard_schedule();

-- Private evidence: farm/house/uploader/record/file. Own evidence or manager only.
drop policy if exists "farm members upload evidence" on storage.objects;
drop policy if exists "farm members read permitted evidence" on storage.objects;
create or replace function public.lf_media_access(p_name text,p_write boolean)
returns boolean language plpgsql stable security definer set search_path=public as $$
declare parts text[]:=string_to_array(p_name,'/'); f uuid; h uuid; u uuid;
begin
 if cardinality(parts)<>5 then return false; end if;
 begin f:=parts[1]::uuid; h:=parts[2]::uuid; u:=parts[3]::uuid; exception when invalid_text_representation then return false; end;
 return public.is_farm_member(f) and (case when p_write then u=auth.uid() and public.can_access_house(f,h) else (u=auth.uid() or public.has_farm_role(f,array['owner','supervisor']::public.farm_role[])) end);
end $$;
drop policy if exists lf_evidence_insert on storage.objects;
create policy lf_evidence_insert on storage.objects for insert to authenticated with check(bucket_id='layerfarm-evidence' and public.lf_media_access(name,true));
drop policy if exists lf_evidence_read on storage.objects;
create policy lf_evidence_read on storage.objects for select to authenticated using(bucket_id='layerfarm-evidence' and public.lf_media_access(name,false));
update storage.buckets set allowed_mime_types=array['image/jpeg','image/png','image/webp','audio/webm','audio/mp4','audio/mpeg','audio/ogg','audio/wav'] where id='layerfarm-evidence';

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types) values
('lf-avatars','lf-avatars',false,3145728,array['image/jpeg','image/png','image/webp']),
('lf-branding','lf-branding',false,3145728,array['image/jpeg','image/png','image/webp']) on conflict(id) do nothing;
drop policy if exists lf_avatar_read on storage.objects;
create policy lf_avatar_read on storage.objects for select to authenticated using(bucket_id='lf-avatars' and (storage.foldername(name))[1]=auth.uid()::text);
drop policy if exists lf_avatar_write on storage.objects;
create policy lf_avatar_write on storage.objects for insert to authenticated with check(bucket_id='lf-avatars' and (storage.foldername(name))[1]=auth.uid()::text);
drop policy if exists lf_brand_read on storage.objects;
create policy lf_brand_read on storage.objects for select to authenticated using(bucket_id='lf-branding' and public.is_farm_member((storage.foldername(name))[1]::uuid));
drop policy if exists lf_brand_write on storage.objects;
create policy lf_brand_write on storage.objects for insert to authenticated with check(bucket_id='lf-branding' and public.has_farm_role((storage.foldername(name))[1]::uuid,array['owner']::public.farm_role[]));

-- Audit significant changes server-side. No passwords or invite hashes are logged.
create or replace function public.lf_audit_change()
returns trigger language plpgsql security definer set search_path=public as $$
declare j jsonb; oldj jsonb; fid uuid;
begin
 if tg_op='DELETE' then j:=to_jsonb(old); else j:=to_jsonb(new); end if;
 if tg_op='UPDATE' then oldj:=to_jsonb(old); end if;
 fid:=case when tg_table_name='farms' then (j->>'id')::uuid else (j->>'farm_id')::uuid end;
 insert into public.audit_log(farm_id,actor_id,action,table_name,row_id,details)
 values(fid,auth.uid(),tg_op,tg_table_name,(j->>'id')::uuid,jsonb_build_object('before',oldj,'after',j));
 if tg_op='DELETE' then return old; end if;return new;
end $$;
do $$ declare n text; begin
 foreach n in array array['farms','farm_members','houses','flocks','house_assignments','task_templates','task_completions','farm_records','farm_events','event_administrations','egg_sales','feed_inventory_transactions','help_requests'] loop
 execute format('drop trigger if exists lf_audit on public.%I',n);
 execute format('create trigger lf_audit after insert or update or delete on public.%I for each row execute function public.lf_audit_change()',n);
 end loop;
end $$;
revoke insert,update,delete on public.audit_log from authenticated,anon;
revoke update on public.egg_sales,public.feed_inventory_transactions from authenticated;
revoke update on public.help_requests from authenticated;
grant update(status,assigned_to,resolved_at,resolution_note) on public.help_requests to authenticated;
-- Preserve owner/manager access to historical evidence paths used by the previous version.
create policy lf_legacy_evidence_manager_read on storage.objects for select to authenticated
using(bucket_id='layerfarm-evidence' and cardinality(string_to_array(name,'/'))=3
and exists(select 1 from public.farms f where f.id::text=split_part(name,'/',1)
and public.has_farm_role(f.id,array['owner','supervisor']::public.farm_role[])));

-- Trigger helpers do not need to be callable from the browser.
revoke execute on function public.lf_before_record(),public.lf_before_completion(),public.lf_before_event_admin(),public.lf_guard_house(),public.lf_guard_schedule(),public.lf_audit_change() from public,anon,authenticated;
revoke execute on function public.lf_scope_ok(uuid,uuid,uuid),public.lf_farm_day(uuid),public.lf_media_access(text,boolean) from public,anon;
grant execute on function public.lf_media_access(text,boolean) to authenticated;
commit;
-- Refresh PostgREST schema cache.
notify pgrst,'reload schema';
