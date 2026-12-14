-- CampusFlow lift-only schema for project jucuuxcwbyqgclyimskt.
-- Safe to apply to a new/empty project. This creates no parking, auth,
-- profile, alerts, or unrelated campus-zone tables and does not DROP data.

create table if not exists public.lift_status (
  lift_id text primary key check (lift_id ~ '^lift_[1-6]$'),
  name text not null unique,
  current_floor smallint not null default 0 check (current_floor between -1 and 10),
  direction text not null default 'idle' check (direction in ('up', 'down', 'idle')),
  inside_count integer not null default 0 check (inside_count >= 0),
  active boolean not null default true,
  source text not null default 'demo' check (source in ('demo', 'camera', 'sensor')),
  updated_at timestamptz not null default now()
);

create table if not exists public.lift_floor_queues (
  floor_number smallint primary key check (floor_number between -1 and 10),
  up_count integer not null default 0 check (up_count >= 0),
  down_count integer not null default 0 check (down_count >= 0),
  source text not null default 'demo' check (source in ('demo', 'camera', 'sensor')),
  updated_at timestamptz not null default now()
);

insert into public.lift_status (lift_id, name)
values ('lift_1','Lift 1'),('lift_2','Lift 2'),('lift_3','Lift 3'),
       ('lift_4','Lift 4'),('lift_5','Lift 5'),('lift_6','Lift 6')
on conflict (lift_id) do nothing;

insert into public.lift_floor_queues (floor_number)
select floor_no::smallint from generate_series(-1, 10) as floor_no
on conflict (floor_number) do nothing;

alter table public.lift_status enable row level security;
alter table public.lift_floor_queues enable row level security;

revoke update on table public.lift_status from anon, authenticated;
revoke update on table public.lift_floor_queues from anon, authenticated;
grant select on public.lift_status to anon, authenticated;
grant update (current_floor, direction, inside_count, updated_at)
  on public.lift_status to anon, authenticated;
grant update (up_count, down_count, updated_at)
  on public.lift_floor_queues to anon, authenticated;

drop policy if exists "Public can read active lift status" on public.lift_status;
create policy "Public can read active lift status"
  on public.lift_status for select to anon, authenticated using (active);

drop policy if exists "Demo clients can update demo lift status" on public.lift_status;
create policy "Demo clients can update demo lift status"
  on public.lift_status for update to anon, authenticated
  using (active and source = 'demo' and lift_id = 'lift_1')
  with check (active and source = 'demo' and lift_id = 'lift_1');

drop policy if exists "Public can read lift floor queues" on public.lift_floor_queues;
create policy "Public can read lift floor queues"
  on public.lift_floor_queues for select to anon, authenticated using (true);

drop policy if exists "Demo clients can update demo lift queues" on public.lift_floor_queues;
create policy "Demo clients can update demo lift queues"
  on public.lift_floor_queues for update to anon, authenticated
  using (source = 'demo')
  with check (source = 'demo');

do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'lift_status'
  ) then
    alter publication supabase_realtime add table public.lift_status;
  end if;
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'lift_floor_queues'
  ) then
    alter publication supabase_realtime add table public.lift_floor_queues;
  end if;
end $$;
