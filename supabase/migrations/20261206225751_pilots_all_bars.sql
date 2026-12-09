-- Racsy! Pilots: all-bars leaderboard and player links across bars.
-- Lives in public with a pilots_ prefix; only the Netlify functions (secret key) can use it.

create table if not exists public.pilots_venues (
  schema_name text primary key,
  brand text not null,
  name text not null,
  sort int not null default 0
);
insert into public.pilots_venues (schema_name, brand, name, sort) values
  ('public', 'charlies', 'Charlie''s', 1),
  ('buddies', 'buddies', 'BUDDIES', 2)
on conflict (schema_name) do nothing;

-- One person across bars: every linked (venue, player) shares a person_id.
create table if not exists public.pilots_links (
  venue text not null references public.pilots_venues (schema_name),
  player_id uuid not null,
  person_id uuid not null,
  created_at timestamptz not null default now(),
  primary key (venue, player_id)
);

create table if not exists public.pilots_link_requests (
  id uuid primary key default gen_random_uuid(),
  from_venue text not null references public.pilots_venues (schema_name),
  from_player uuid not null,
  to_venue text not null references public.pilots_venues (schema_name),
  to_player uuid not null,
  status text not null default 'pending' check (status in ('pending', 'approved', 'rejected')),
  ip text,
  created_at timestamptz not null default now(),
  decided_at timestamptz,
  decided_by text
);

alter table public.pilots_venues enable row level security;
alter table public.pilots_links enable row level security;
alter table public.pilots_link_requests enable row level security;
revoke all on public.pilots_venues, public.pilots_links, public.pilots_link_requests from anon, authenticated;
grant all on public.pilots_venues, public.pilots_links, public.pilots_link_requests to service_role;

-- Name of a player at a venue (null if there is no such player).
create or replace function public.pilots_player_name(p_venue text, p_player uuid)
returns text language plpgsql stable security definer set search_path = pg_catalog, public as $$
declare n text;
begin
  if not exists (select 1 from public.pilots_venues where schema_name = p_venue) then return null; end if;
  execute format('select display_name from %I.players where id = $1', p_venue) into n using p_player;
  return n;
end $$;

-- One row per (bar, player) who finished at least one tournament, with their person key.
create or replace function public.pilots_leaderboard()
returns table (person_key text, venue text, player_id uuid, display_name text, avatar text, titles int, games_won int, games_played int, tournaments int)
language plpgsql stable security definer set search_path = pg_catalog, public as $$
declare v record;
begin
  for v in select schema_name from public.pilots_venues order by sort loop
    return query execute format($q$
      with done as (select id from %1$I.tournaments where status = 'complete'),
      e as (
        select en.player_id, count(*)::int as n, (count(*) filter (where en.final_place = 1))::int as titles
        from %1$I.entrants en join done on done.id = en.tournament_id group by en.player_id
      ),
      w as (select m.winner_id as pid, count(*)::int as n from %1$I.matches m join done on done.id = m.tournament_id where m.kind = 'normal' group by m.winner_id),
      l as (select m.loser_id as pid, count(*)::int as n from %1$I.matches m join done on done.id = m.tournament_id where m.kind = 'normal' group by m.loser_id)
      select coalesce(k.person_id::text, %2$L || ':' || p.id::text), %2$L::text, p.id, p.display_name, p.avatar,
             e.titles, coalesce(w.n, 0), coalesce(w.n, 0) + coalesce(l.n, 0), e.n
      from %1$I.players p
      join e on e.player_id = p.id
      left join w on w.pid = p.id
      left join l on l.pid = p.id
      left join public.pilots_links k on k.venue = %2$L and k.player_id = p.id
    $q$, v.schema_name, v.schema_name);
  end loop;
end $$;

-- A player asks to link their record at another bar. Checks both players exist; 10 per hour per address.
create or replace function public.pilots_request_link(p_from_venue text, p_from_player uuid, p_to_venue text, p_to_player uuid, p_ip text)
returns uuid language plpgsql security definer set search_path = pg_catalog, public as $$
declare rid uuid;
begin
  if p_from_venue = p_to_venue then raise exception 'Pick a different bar' using errcode = 'P0001'; end if;
  if public.pilots_player_name(p_from_venue, p_from_player) is null or public.pilots_player_name(p_to_venue, p_to_player) is null then
    raise exception 'Player not found' using errcode = 'P0002';
  end if;
  if (select count(*) from public.pilots_link_requests where ip = p_ip and created_at > now() - interval '1 hour') >= 10 then
    raise exception 'Too many link requests from this phone. Try again later.' using errcode = 'P0001';
  end if;
  select id into rid from public.pilots_link_requests
   where status = 'pending' and from_venue = p_from_venue and from_player = p_from_player and to_venue = p_to_venue and to_player = p_to_player;
  if rid is not null then return rid; end if;
  insert into public.pilots_link_requests (from_venue, from_player, to_venue, to_player, ip)
  values (p_from_venue, p_from_player, p_to_venue, p_to_player, p_ip) returning id into rid;
  return rid;
end $$;

-- Pending requests that involve a venue, with names, for that venue's host.
create or replace function public.pilots_pending(p_venue text)
returns table (id uuid, from_venue text, from_name text, to_venue text, to_name text, created_at timestamptz)
language sql stable security definer set search_path = pg_catalog, public as $$
  select r.id, r.from_venue, public.pilots_player_name(r.from_venue, r.from_player), r.to_venue, public.pilots_player_name(r.to_venue, r.to_player), r.created_at
  from public.pilots_link_requests r
  where r.status = 'pending' and (r.from_venue = p_venue or r.to_venue = p_venue)
  order by r.created_at;
$$;

-- A host of one of the two bars approves or rejects. Approving merges both into one person.
create or replace function public.pilots_decide(p_id uuid, p_approve boolean, p_venue text)
returns void language plpgsql security definer set search_path = pg_catalog, public as $$
declare r public.pilots_link_requests; a uuid; b uuid; person uuid;
begin
  select * into r from public.pilots_link_requests where id = p_id for update;
  if not found or r.status <> 'pending' then raise exception 'This request was already handled' using errcode = 'P0001'; end if;
  if p_venue not in (r.from_venue, r.to_venue) then raise exception 'This request is for another bar' using errcode = 'P0001'; end if;
  update public.pilots_link_requests set status = case when p_approve then 'approved' else 'rejected' end, decided_at = now(), decided_by = p_venue where id = p_id;
  if not p_approve then return; end if;
  select person_id into a from public.pilots_links where venue = r.from_venue and player_id = r.from_player;
  select person_id into b from public.pilots_links where venue = r.to_venue and player_id = r.to_player;
  person := coalesce(a, b, gen_random_uuid());
  if b is not null and b <> person then update public.pilots_links set person_id = person where person_id = b; end if;
  insert into public.pilots_links (venue, player_id, person_id) values (r.from_venue, r.from_player, person)
    on conflict (venue, player_id) do update set person_id = excluded.person_id;
  insert into public.pilots_links (venue, player_id, person_id) values (r.to_venue, r.to_player, person)
    on conflict (venue, player_id) do update set person_id = excluded.person_id;
end $$;

-- Undo a link (host): the player goes back to separate per-bar records.
create or replace function public.pilots_unlink(p_venue text, p_player uuid)
returns void language sql security definer set search_path = pg_catalog, public as $$
  delete from public.pilots_links where venue = p_venue and player_id = p_player;
$$;

revoke execute on function public.pilots_player_name(text, uuid), public.pilots_leaderboard(), public.pilots_request_link(text, uuid, text, uuid, text),
  public.pilots_pending(text), public.pilots_decide(uuid, boolean, text), public.pilots_unlink(text, uuid) from public, anon, authenticated;
grant execute on function public.pilots_player_name(text, uuid), public.pilots_leaderboard(), public.pilots_request_link(text, uuid, text, uuid, text),
  public.pilots_pending(text), public.pilots_decide(uuid, boolean, text), public.pilots_unlink(text, uuid) to service_role;
