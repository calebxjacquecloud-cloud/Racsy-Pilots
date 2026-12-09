-- Racsy shared layout: every venue's data in one "racsy" schema, told apart by venue_id.
-- Built beside the old per-bar schemas (public, buddies, velvetbanjo), which stay untouched
-- until each bar moves over (see racsy.copy_from_legacy) and are kept 30 days after that.
--
-- Security model (same as before, now per venue)
--   * Browsers (anon key) can only READ the public tables. No insert/update/delete policies.
--   * Every write goes through the server (Edge Function "racsy" with the service-role key),
--     which checks the venue's host PIN first and always scopes queries by venue_id.
--   * Host PINs are stored only as bcrypt hashes in racsy.venue_secrets (no API access).
--     Set one from the Supabase SQL editor: select racsy.set_host_pin('charlies', '<PIN>');
--   * Rate-limit logs, link requests and people are server-only.

create extension if not exists pgcrypto with schema extensions;

create schema if not exists racsy;
grant usage on schema racsy to anon, authenticated, service_role;

-- ------------------------------------------------------------------ venues
create table racsy.venues (
  id uuid primary key default gen_random_uuid(),
  slug text not null unique check (slug ~ '^[a-z0-9][a-z0-9-]{1,39}$'),
  name text not null check (char_length(name) between 1 and 80),
  -- Old per-bar schema this venue's history came from (null for venues that start here).
  legacy_schema text unique,
  -- Prefix for saved browser data and photo folders. Never change it for a live venue.
  storage_prefix text not null unique,
  -- Everything the website shows for this venue (logo, colors, schedule, wording). Public.
  branding jsonb not null default '{}'::jsonb,
  timezone text not null default 'America/Denver',
  -- Payments (not used yet): which payout account and fee settings apply. Public-safe values only.
  payouts jsonb not null default '{}'::jsonb,
  active boolean not null default true,
  sort int not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table racsy.venue_secrets (
  venue_id uuid primary key references racsy.venues(id) on delete cascade,
  host_pin_hash text,
  -- Bumped on every PIN change so old host sessions stop working.
  pin_version int not null default 1,
  updated_at timestamptz not null default now()
);

-- ------------------------------------------------------------------ people
-- One real person across venues (the All bars board links, later app sign-in and payments).
create table racsy.people (
  id uuid primary key default gen_random_uuid(),
  auth_user_id uuid unique,
  created_at timestamptz not null default now()
);

-- ----------------------------------------------------------------- players
create table racsy.players (
  id uuid primary key default gen_random_uuid(),
  venue_id uuid not null references racsy.venues(id) on delete restrict,
  person_id uuid references racsy.people(id) on delete set null,
  display_name text not null check (char_length(display_name) between 1 and 40),
  name_key text not null check (name_key <> ''),
  avatar text check (avatar is null or (char_length(avatar) <= 500 and (avatar ~ '^px:[0-9]{1,3}$' or avatar ~ '^https://'))),
  created_at timestamptz not null default now(),
  unique (venue_id, name_key),
  unique (id, venue_id)
);
create index players_person_idx on racsy.players (person_id) where person_id is not null;

-- ------------------------------------------------------------- tournaments
create table racsy.tournaments (
  id uuid primary key default gen_random_uuid(),
  venue_id uuid not null references racsy.venues(id) on delete restrict,
  date date not null,
  name text not null,
  status text not null default 'draft' check (status in ('draft', 'live', 'complete')),
  settings jsonb not null default '{}'::jsonb,
  -- Payments (not used yet): entry fee per player, in cents.
  buy_in_cents int check (buy_in_cents is null or buy_in_cents >= 0),
  currency text not null default 'usd' check (currency ~ '^[a-z]{3}$'),
  started_at timestamptz,
  completed_at timestamptz,
  champion_id uuid,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (id, venue_id),
  foreign key (champion_id, venue_id) references racsy.players(id, venue_id) on delete set null (champion_id)
);
create index tournaments_venue_date_idx on racsy.tournaments (venue_id, date desc);
create index tournaments_venue_status_idx on racsy.tournaments (venue_id, status);

create table racsy.entrants (
  tournament_id uuid not null,
  venue_id uuid not null,
  player_id uuid not null,
  seed int not null check (seed >= 1),
  final_place int check (final_place >= 1),
  created_at timestamptz not null default now(),
  primary key (tournament_id, player_id),
  foreign key (tournament_id, venue_id) references racsy.tournaments(id, venue_id) on delete cascade,
  foreign key (player_id, venue_id) references racsy.players(id, venue_id) on delete restrict
);
create index entrants_venue_player_idx on racsy.entrants (venue_id, player_id);

create table racsy.tournament_events (
  tournament_id uuid not null,
  venue_id uuid not null,
  seq int not null check (seq >= 0),
  event jsonb not null,
  created_at timestamptz not null default now(),
  primary key (tournament_id, seq),
  foreign key (tournament_id, venue_id) references racsy.tournaments(id, venue_id) on delete cascade
);

create table racsy.matches (
  tournament_id uuid not null,
  venue_id uuid not null,
  match_id text not null,
  bracket text not null check (bracket in ('W', 'L', 'GF')),
  round int not null,
  winner_id uuid not null,
  loser_id uuid not null,
  kind text not null check (kind in ('normal', 'walkover')),
  seq int not null,
  primary key (tournament_id, match_id),
  foreign key (tournament_id, venue_id) references racsy.tournaments(id, venue_id) on delete cascade,
  foreign key (winner_id, venue_id) references racsy.players(id, venue_id) on delete restrict,
  foreign key (loser_id, venue_id) references racsy.players(id, venue_id) on delete restrict
);
create index matches_venue_winner_idx on racsy.matches (venue_id, winner_id);
create index matches_venue_loser_idx on racsy.matches (venue_id, loser_id);

create table racsy.seasons (
  id uuid primary key default gen_random_uuid(),
  venue_id uuid not null references racsy.venues(id) on delete restrict,
  name text not null,
  start_date date not null,
  end_date date not null,
  check (end_date >= start_date)
);
create index seasons_venue_idx on racsy.seasons (venue_id, start_date desc);

-- --------------------------------------------------------- server-only logs
create table racsy.host_login_attempts (
  id bigint generated always as identity primary key,
  venue_id uuid not null references racsy.venues(id) on delete cascade,
  ip text not null,
  ok boolean not null,
  created_at timestamptz not null default now()
);
create index host_login_attempts_idx on racsy.host_login_attempts (venue_id, ip, created_at desc);

create table racsy.checkin_attempts (
  id bigint generated always as identity primary key,
  venue_id uuid not null references racsy.venues(id) on delete cascade,
  ip text not null,
  created_at timestamptz not null default now()
);
create index checkin_attempts_idx on racsy.checkin_attempts (venue_id, ip, created_at desc);

create table racsy.link_requests (
  id uuid primary key default gen_random_uuid(),
  from_player uuid not null references racsy.players(id) on delete cascade,
  to_player uuid not null references racsy.players(id) on delete cascade,
  status text not null default 'pending' check (status in ('pending', 'approved', 'rejected')),
  ip text,
  created_at timestamptz not null default now(),
  decided_at timestamptz,
  decided_by uuid references racsy.venues(id) on delete set null
);
create index link_requests_ip_idx on racsy.link_requests (ip, created_at desc);

-- ------------------------------------------------------- row level security
alter table racsy.venues enable row level security;
alter table racsy.venue_secrets enable row level security;
alter table racsy.people enable row level security;
alter table racsy.players enable row level security;
alter table racsy.tournaments enable row level security;
alter table racsy.entrants enable row level security;
alter table racsy.tournament_events enable row level security;
alter table racsy.matches enable row level security;
alter table racsy.seasons enable row level security;
alter table racsy.host_login_attempts enable row level security;
alter table racsy.checkin_attempts enable row level security;
alter table racsy.link_requests enable row level security;

create policy "public read venues" on racsy.venues for select to anon, authenticated using (active);
create policy "public read players" on racsy.players for select to anon, authenticated using (true);
create policy "public read tournaments" on racsy.tournaments for select to anon, authenticated using (true);
create policy "public read entrants" on racsy.entrants for select to anon, authenticated using (true);
create policy "public read events" on racsy.tournament_events for select to anon, authenticated using (true);
create policy "public read matches" on racsy.matches for select to anon, authenticated using (true);
create policy "public read seasons" on racsy.seasons for select to anon, authenticated using (true);
-- venue_secrets, people, logs and link_requests: no policies = no browser access.

revoke all on all tables in schema racsy from anon, authenticated;
grant select on racsy.venues, racsy.players, racsy.tournaments, racsy.entrants,
  racsy.tournament_events, racsy.matches, racsy.seasons to anon, authenticated;
-- payouts stays server-side even though the venue row is public.
revoke select on racsy.venues from anon, authenticated;
grant select (id, slug, name, storage_prefix, branding, timezone, active, sort) on racsy.venues to anon, authenticated;

grant all on all tables in schema racsy to service_role;
grant all on all sequences in schema racsy to service_role;
revoke all on racsy.venue_secrets from service_role;

-- -------------------------------------------------------- live updates
-- One public Broadcast topic per venue ("venue:<venue id>"). Screens refetch when a message
-- arrives. Broadcast (unlike table change feeds) also reports deletes per venue and is cheaper.
create or replace function racsy.notify(p_venue uuid, p_tournament uuid, p_what text)
returns void language plpgsql security definer set search_path = pg_catalog, racsy as $$
begin
  perform realtime.send(jsonb_build_object('tournament_id', p_tournament, 'what', p_what), 'change', 'venue:' || p_venue::text, false);
exception when others then
  -- Live updates must never block a write; screens also refresh on their own timer.
  null;
end $$;

create or replace function racsy.notify_row() returns trigger
language plpgsql security definer set search_path = pg_catalog, racsy as $$
begin
  if tg_table_name = 'tournaments' then
    if tg_op = 'DELETE' then perform racsy.notify(old.venue_id, old.id, 'tournaments');
    else perform racsy.notify(new.venue_id, new.id, 'tournaments'); end if;
  else
    if tg_op = 'DELETE' then perform racsy.notify(old.venue_id, old.tournament_id, tg_table_name);
    else perform racsy.notify(new.venue_id, new.tournament_id, tg_table_name); end if;
  end if;
  return null;
end $$;

create trigger tournaments_notify after insert or update or delete on racsy.tournaments
  for each row execute function racsy.notify_row();
create trigger entrants_notify after insert or update or delete on racsy.entrants
  for each row execute function racsy.notify_row();

-- ------------------------------------------------------ atomic event writes
-- Same as the old write_events, but the tournament must belong to p_venue.
create or replace function racsy.write_events(p_venue uuid, p_tournament uuid, p_expected int, p_from int, p_events jsonb)
returns int language plpgsql security definer set search_path = pg_catalog, racsy as $$
declare current_count int;
begin
  perform 1 from racsy.tournaments where id = p_tournament and venue_id = p_venue for update;
  if not found then raise exception 'Tournament not found' using errcode = 'P0002'; end if;
  select count(*) into current_count from racsy.tournament_events where tournament_id = p_tournament;
  if current_count <> p_expected then
    raise exception 'STALE: expected % events, found %', p_expected, current_count using errcode = 'P0001';
  end if;
  if p_from < 0 or p_from > current_count then raise exception 'Invalid event position %', p_from; end if;
  delete from racsy.tournament_events where tournament_id = p_tournament and seq >= p_from;
  insert into racsy.tournament_events (tournament_id, venue_id, seq, event)
  select p_tournament, p_venue, p_from + (t.ord - 1)::int, t.value
  from jsonb_array_elements(coalesce(p_events, '[]'::jsonb)) with ordinality as t(value, ord);
  perform racsy.notify(p_venue, p_tournament, 'tournament_events');
  return p_from + jsonb_array_length(coalesce(p_events, '[]'::jsonb));
end $$;

create or replace function racsy.replace_matches(p_venue uuid, p_tournament uuid, p_rows jsonb)
returns void language plpgsql security definer set search_path = pg_catalog, racsy as $$
begin
  perform 1 from racsy.tournaments where id = p_tournament and venue_id = p_venue for update;
  if not found then raise exception 'Tournament not found' using errcode = 'P0002'; end if;
  delete from racsy.matches where tournament_id = p_tournament;
  insert into racsy.matches (tournament_id, venue_id, match_id, bracket, round, winner_id, loser_id, kind, seq)
  select p_tournament, p_venue, r.match_id, r.bracket, r.round, r.winner_id, r.loser_id, r.kind, r.seq
  from jsonb_to_recordset(coalesce(p_rows, '[]'::jsonb))
    as r(match_id text, bracket text, round int, winner_id uuid, loser_id uuid, kind text, seq int);
end $$;

-- ----------------------------------------------------------------- host PIN
-- Run from the Supabase SQL editor only. The PIN is hashed here and never stored in plain text.
create or replace function racsy.set_host_pin(p_slug text, p_pin text)
returns text language plpgsql security definer set search_path = pg_catalog, racsy, extensions as $$
declare v uuid;
begin
  if p_pin is null or p_pin !~ '^[0-9]{4,12}$' then raise exception 'Use a PIN of 4 to 12 digits'; end if;
  select id into v from racsy.venues where slug = p_slug;
  if v is null then raise exception 'No venue %', p_slug; end if;
  insert into racsy.venue_secrets (venue_id, host_pin_hash, pin_version, updated_at)
  values (v, extensions.crypt(p_pin, extensions.gen_salt('bf', 10)), 1, now())
  on conflict (venue_id) do update
    set host_pin_hash = excluded.host_pin_hash, pin_version = racsy.venue_secrets.pin_version + 1, updated_at = now();
  return 'PIN saved for ' || p_slug;
end $$;

-- Server-side check. Returns the venue and its PIN version when the PIN matches, else no row.
create or replace function racsy.check_host_pin(p_slug text, p_pin text)
returns table (venue_id uuid, pin_version int)
language sql stable security definer set search_path = pg_catalog, racsy, extensions as $$
  select s.venue_id, s.pin_version
  from racsy.venues v join racsy.venue_secrets s on s.venue_id = v.id
  where v.slug = p_slug and v.active and s.host_pin_hash is not null
    and s.host_pin_hash = extensions.crypt(coalesce(p_pin, ''), s.host_pin_hash);
$$;

-- Lets the server confirm a host session is still current (PIN not changed since).
create or replace function racsy.pin_version(p_venue uuid)
returns int language sql stable security definer set search_path = pg_catalog, racsy as $$
  select pin_version from racsy.venue_secrets where venue_id = p_venue;
$$;

-- ------------------------------------------------------------ All bars board
create or replace function racsy.leaderboard()
returns table (person_key text, venue text, player_id uuid, display_name text, avatar text, titles int, games_won int, games_played int, tournaments int)
language sql stable security definer set search_path = pg_catalog, racsy as $$
  with done as (select id from racsy.tournaments where status = 'complete'),
  e as (
    select en.player_id, count(*)::int n, (count(*) filter (where en.final_place = 1))::int titles
    from racsy.entrants en join done on done.id = en.tournament_id group by en.player_id
  ),
  w as (select m.winner_id pid, count(*)::int n from racsy.matches m join done on done.id = m.tournament_id where m.kind = 'normal' group by 1),
  l as (select m.loser_id pid, count(*)::int n from racsy.matches m join done on done.id = m.tournament_id where m.kind = 'normal' group by 1)
  select coalesce(p.person_id::text, v.slug || ':' || p.id::text), v.slug, p.id, p.display_name, p.avatar,
         e.titles, coalesce(w.n, 0), coalesce(w.n, 0) + coalesce(l.n, 0), e.n
  from racsy.players p
  join racsy.venues v on v.id = p.venue_id and v.active
  join e on e.player_id = p.id
  left join w on w.pid = p.id
  left join l on l.pid = p.id
  order by v.sort, p.display_name;
$$;

create or replace function racsy.request_link(p_from_player uuid, p_to_player uuid, p_ip text)
returns uuid language plpgsql security definer set search_path = pg_catalog, racsy as $$
declare rid uuid; fv uuid; tv uuid;
begin
  select venue_id into fv from racsy.players where id = p_from_player;
  select venue_id into tv from racsy.players where id = p_to_player;
  if fv is null or tv is null then raise exception 'Player not found' using errcode = 'P0002'; end if;
  if fv = tv then raise exception 'Pick a different bar' using errcode = 'P0001'; end if;
  if (select count(*) from racsy.link_requests where ip = p_ip and created_at > now() - interval '1 hour') >= 10 then
    raise exception 'Too many link requests from this phone. Try again later.' using errcode = 'P0001';
  end if;
  select id into rid from racsy.link_requests
   where status = 'pending' and from_player = p_from_player and to_player = p_to_player;
  if rid is not null then return rid; end if;
  insert into racsy.link_requests (from_player, to_player, ip) values (p_from_player, p_to_player, p_ip) returning id into rid;
  return rid;
end $$;

create or replace function racsy.pending_links(p_venue uuid)
returns table (id uuid, from_venue text, from_name text, to_venue text, to_name text, created_at timestamptz)
language sql stable security definer set search_path = pg_catalog, racsy as $$
  select r.id, fv.slug, fp.display_name, tv.slug, tp.display_name, r.created_at
  from racsy.link_requests r
  join racsy.players fp on fp.id = r.from_player join racsy.venues fv on fv.id = fp.venue_id
  join racsy.players tp on tp.id = r.to_player join racsy.venues tv on tv.id = tp.venue_id
  where r.status = 'pending' and p_venue in (fp.venue_id, tp.venue_id)
  order by r.created_at;
$$;

create or replace function racsy.decide_link(p_id uuid, p_approve boolean, p_venue uuid)
returns void language plpgsql security definer set search_path = pg_catalog, racsy as $$
declare r racsy.link_requests; fp racsy.players; tp racsy.players; person uuid;
begin
  select * into r from racsy.link_requests where id = p_id for update;
  if not found or r.status <> 'pending' then raise exception 'This request was already handled' using errcode = 'P0001'; end if;
  select * into fp from racsy.players where id = r.from_player;
  select * into tp from racsy.players where id = r.to_player;
  if p_venue not in (fp.venue_id, tp.venue_id) then raise exception 'This request is for another bar' using errcode = 'P0001'; end if;
  update racsy.link_requests set status = case when p_approve then 'approved' else 'rejected' end, decided_at = now(), decided_by = p_venue where id = p_id;
  if not p_approve then return; end if;
  person := coalesce(fp.person_id, tp.person_id);
  if person is null then insert into racsy.people default values returning id into person; end if;
  -- Merge the other player's group into this person.
  if tp.person_id is not null and tp.person_id <> person then
    update racsy.players set person_id = person where person_id = tp.person_id;
  end if;
  update racsy.players set person_id = person where id in (fp.id, tp.id);
end $$;

create or replace function racsy.unlink(p_venue uuid, p_player uuid)
returns void language sql security definer set search_path = pg_catalog, racsy as $$
  update racsy.players set person_id = null where id = p_player and venue_id = p_venue;
$$;

-- ------------------------------------------------- moving a bar over (one time)
-- Copies one old per-bar schema into racsy for its venue. Run once per bar on move day,
-- after its last tournament night and before its site switches. Refuses to run twice.
create or replace function racsy.copy_from_legacy(p_slug text)
returns jsonb language plpgsql security definer set search_path = pg_catalog, racsy as $$
declare v racsy.venues; s text; res jsonb;
begin
  select * into v from racsy.venues where slug = p_slug;
  if v.id is null or v.legacy_schema is null then raise exception 'No venue % with an old schema', p_slug; end if;
  s := v.legacy_schema;
  if exists (select 1 from racsy.players where venue_id = v.id) or exists (select 1 from racsy.tournaments where venue_id = v.id) then
    raise exception 'Venue % already has data in racsy', p_slug;
  end if;
  -- People first, from the All bars links (person ids are kept).
  insert into racsy.people (id, created_at)
  select distinct person_id, min(created_at) over (partition by person_id) from public.pilots_links where venue = s
  on conflict (id) do nothing;
  execute format($q$
    insert into racsy.players (id, venue_id, person_id, display_name, name_key, avatar, created_at)
    select p.id, $1, k.person_id, p.display_name, p.name_key, p.avatar, p.created_at
    from %1$I.players p left join public.pilots_links k on k.venue = %1$L and k.player_id = p.id;
    insert into racsy.tournaments (id, venue_id, date, name, status, settings, started_at, completed_at, champion_id, created_at, updated_at)
    select id, $1, date, name, status, settings, started_at, completed_at, champion_id, created_at, updated_at from %1$I.tournaments;
    insert into racsy.entrants (tournament_id, venue_id, player_id, seed, final_place, created_at)
    select tournament_id, $1, player_id, seed, final_place, created_at from %1$I.entrants;
    insert into racsy.tournament_events (tournament_id, venue_id, seq, event, created_at)
    select tournament_id, $1, seq, event, created_at from %1$I.tournament_events;
    insert into racsy.matches (tournament_id, venue_id, match_id, bracket, round, winner_id, loser_id, kind, seq)
    select tournament_id, $1, match_id, bracket, round, winner_id, loser_id, kind, seq from %1$I.matches;
    insert into racsy.seasons (id, venue_id, name, start_date, end_date)
    select id, $1, name, start_date, end_date from %1$I.seasons;
  $q$, s) using v.id;
  res := racsy.compare_with_legacy(p_slug);
  if not (res->>'match')::boolean then raise exception 'Copy check failed for %: %', p_slug, res; end if;
  return res;
end $$;

-- Row counts and a content fingerprint for one venue, old schema vs racsy. "match" must be true.
create or replace function racsy.compare_with_legacy(p_slug text)
returns jsonb language plpgsql stable security definer set search_path = pg_catalog, racsy as $$
declare v racsy.venues; old_fp jsonb; new_fp jsonb;
begin
  select * into v from racsy.venues where slug = p_slug;
  if v.legacy_schema is null then raise exception 'No venue % with an old schema', p_slug; end if;
  execute format($q$ select jsonb_build_object(
    'players', (select count(*) from %1$I.players),
    'players_md5', (select md5(coalesce(string_agg(id::text||display_name||name_key||coalesce(avatar,''), ',' order by id), '')) from %1$I.players),
    'tournaments', (select count(*) from %1$I.tournaments),
    'tournaments_md5', (select md5(coalesce(string_agg(id::text||status||coalesce(champion_id::text,'')||settings::text, ',' order by id), '')) from %1$I.tournaments),
    'entrants', (select count(*) from %1$I.entrants),
    'entrants_md5', (select md5(coalesce(string_agg(tournament_id::text||player_id::text||seed||coalesce(final_place,0), ',' order by tournament_id, player_id), '')) from %1$I.entrants),
    'events', (select count(*) from %1$I.tournament_events),
    'events_md5', (select md5(coalesce(string_agg(tournament_id::text||seq||event::text, ',' order by tournament_id, seq), '')) from %1$I.tournament_events),
    'matches', (select count(*) from %1$I.matches),
    'matches_md5', (select md5(coalesce(string_agg(tournament_id::text||match_id||winner_id::text||loser_id::text||seq, ',' order by tournament_id, match_id), '')) from %1$I.matches),
    'seasons', (select count(*) from %1$I.seasons)) $q$, v.legacy_schema) into old_fp;
  select jsonb_build_object(
    'players', (select count(*) from racsy.players where venue_id = v.id),
    'players_md5', (select md5(coalesce(string_agg(id::text||display_name||name_key||coalesce(avatar,''), ',' order by id), '')) from racsy.players where venue_id = v.id),
    'tournaments', (select count(*) from racsy.tournaments where venue_id = v.id),
    'tournaments_md5', (select md5(coalesce(string_agg(id::text||status||coalesce(champion_id::text,'')||settings::text, ',' order by id), '')) from racsy.tournaments where venue_id = v.id),
    'entrants', (select count(*) from racsy.entrants where venue_id = v.id),
    'entrants_md5', (select md5(coalesce(string_agg(tournament_id::text||player_id::text||seed||coalesce(final_place,0), ',' order by tournament_id, player_id), '')) from racsy.entrants where venue_id = v.id),
    'events', (select count(*) from racsy.tournament_events where venue_id = v.id),
    'events_md5', (select md5(coalesce(string_agg(tournament_id::text||seq||event::text, ',' order by tournament_id, seq), '')) from racsy.tournament_events where venue_id = v.id),
    'matches', (select count(*) from racsy.matches where venue_id = v.id),
    'matches_md5', (select md5(coalesce(string_agg(tournament_id::text||match_id||winner_id::text||loser_id::text||seq, ',' order by tournament_id, match_id), '')) from racsy.matches where venue_id = v.id),
    'seasons', (select count(*) from racsy.seasons where venue_id = v.id)) into new_fp;
  return jsonb_build_object('venue', p_slug, 'match', old_fp = new_fp, 'old', old_fp, 'new', new_fp);
end $$;

-- Rollback: copies everything a venue did in racsy back into its old schema, so the old
-- site can be switched back on with no lost results. Only rows changed in racsy are touched.
create or replace function racsy.copy_to_legacy(p_slug text)
returns jsonb language plpgsql security definer set search_path = pg_catalog, racsy as $$
declare v racsy.venues; s text;
begin
  select * into v from racsy.venues where slug = p_slug;
  if v.legacy_schema is null then raise exception 'No venue % with an old schema', p_slug; end if;
  s := v.legacy_schema;
  execute format($q$
    insert into %1$I.players (id, display_name, name_key, avatar, created_at)
    select id, display_name, name_key, avatar, created_at from racsy.players where venue_id = $1
    on conflict (id) do update set display_name = excluded.display_name, name_key = excluded.name_key, avatar = excluded.avatar;
    insert into %1$I.tournaments (id, date, name, status, settings, started_at, completed_at, champion_id, created_at, updated_at)
    select id, date, name, status, settings, started_at, completed_at, champion_id, created_at, updated_at from racsy.tournaments where venue_id = $1
    on conflict (id) do update set date = excluded.date, name = excluded.name, status = excluded.status, settings = excluded.settings,
      started_at = excluded.started_at, completed_at = excluded.completed_at, champion_id = excluded.champion_id, updated_at = excluded.updated_at;
    delete from %1$I.tournaments o where not exists (select 1 from racsy.tournaments t where t.id = o.id and t.venue_id = $1);
    delete from %1$I.entrants o where not exists (select 1 from racsy.entrants e where e.tournament_id = o.tournament_id and e.player_id = o.player_id);
    insert into %1$I.entrants (tournament_id, player_id, seed, final_place, created_at)
    select tournament_id, player_id, seed, final_place, created_at from racsy.entrants where venue_id = $1
    on conflict (tournament_id, player_id) do update set seed = excluded.seed, final_place = excluded.final_place;
    delete from %1$I.tournament_events;
    insert into %1$I.tournament_events (tournament_id, seq, event, created_at)
    select tournament_id, seq, event, created_at from racsy.tournament_events where venue_id = $1;
    delete from %1$I.matches;
    insert into %1$I.matches (tournament_id, match_id, bracket, round, winner_id, loser_id, kind, seq)
    select tournament_id, match_id, bracket, round, winner_id, loser_id, kind, seq from racsy.matches where venue_id = $1;
    insert into %1$I.seasons (id, name, start_date, end_date)
    select id, name, start_date, end_date from racsy.seasons where venue_id = $1
    on conflict (id) do update set name = excluded.name, start_date = excluded.start_date, end_date = excluded.end_date;
  $q$, s) using v.id;
  return racsy.compare_with_legacy(p_slug);
end $$;

-- ------------------------------------------------------------- permissions
revoke execute on all functions in schema racsy from public, anon, authenticated;
grant execute on function racsy.write_events(uuid, uuid, int, int, jsonb), racsy.replace_matches(uuid, uuid, jsonb),
  racsy.check_host_pin(text, text), racsy.pin_version(uuid), racsy.leaderboard(), racsy.request_link(uuid, uuid, text),
  racsy.pending_links(uuid), racsy.decide_link(uuid, boolean, uuid), racsy.unlink(uuid, uuid),
  racsy.compare_with_legacy(text) to service_role;
-- set_host_pin, copy_from_legacy, copy_to_legacy and notify: SQL editor (postgres) only.
revoke execute on function racsy.set_host_pin(text, text), racsy.copy_from_legacy(text), racsy.copy_to_legacy(text),
  racsy.notify(uuid, uuid, text) from service_role;

-- ---------------------------------------------------------------- photos
-- One bucket for new player photos, a folder per venue slug. Old bucket URLs keep working.
do $$
begin
  if exists (select 1 from information_schema.schemata where schema_name = 'storage') then
    insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
    values ('player-photos', 'player-photos', true, 262144, array['image/jpeg', 'image/png', 'image/webp'])
    on conflict (id) do nothing;
  end if;
end;
$$;

-- ---------------------------------------------------------------- venues
-- The three pilot bars. Branding is filled in by scripts/venue-branding.ts from src/brands.ts.
insert into racsy.venues (slug, name, legacy_schema, storage_prefix, sort) values
  ('charlies', 'Charlie''s', 'public', 'charlies-bse', 1),
  ('buddies', 'BUDDIES', 'buddies', 'buddies', 2),
  ('velvetbanjo', 'Velvet Banjo', 'velvetbanjo', 'velvetbanjo', 3)
on conflict (slug) do nothing;
