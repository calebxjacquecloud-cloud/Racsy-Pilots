create schema if not exists velvetbanjo;
grant usage on schema velvetbanjo to anon, authenticated, service_role;

create table velvetbanjo.players (like public.players including all);
create table velvetbanjo.tournaments (like public.tournaments including all);
create table velvetbanjo.entrants (like public.entrants including all);
create table velvetbanjo.tournament_events (like public.tournament_events including all);
create table velvetbanjo.matches (like public.matches including all);
create table velvetbanjo.seasons (like public.seasons including all);
create table velvetbanjo.host_login_attempts (like public.host_login_attempts including all);
create table velvetbanjo.checkin_attempts (like public.checkin_attempts including all);

alter table velvetbanjo.tournaments add constraint tournaments_champion_id_fkey foreign key (champion_id) references velvetbanjo.players(id) on delete set null;
alter table velvetbanjo.entrants add constraint entrants_tournament_id_fkey foreign key (tournament_id) references velvetbanjo.tournaments(id) on delete cascade;
alter table velvetbanjo.entrants add constraint entrants_player_id_fkey foreign key (player_id) references velvetbanjo.players(id) on delete restrict;
alter table velvetbanjo.tournament_events add constraint tournament_events_tournament_id_fkey foreign key (tournament_id) references velvetbanjo.tournaments(id) on delete cascade;
alter table velvetbanjo.matches add constraint matches_tournament_id_fkey foreign key (tournament_id) references velvetbanjo.tournaments(id) on delete cascade;
alter table velvetbanjo.matches add constraint matches_winner_id_fkey foreign key (winner_id) references velvetbanjo.players(id) on delete restrict;
alter table velvetbanjo.matches add constraint matches_loser_id_fkey foreign key (loser_id) references velvetbanjo.players(id) on delete restrict;

alter table velvetbanjo.players enable row level security;
alter table velvetbanjo.tournaments enable row level security;
alter table velvetbanjo.entrants enable row level security;
alter table velvetbanjo.tournament_events enable row level security;
alter table velvetbanjo.matches enable row level security;
alter table velvetbanjo.seasons enable row level security;
alter table velvetbanjo.host_login_attempts enable row level security;
alter table velvetbanjo.checkin_attempts enable row level security;

create policy "public read players" on velvetbanjo.players for select to anon, authenticated using (true);
create policy "public read tournaments" on velvetbanjo.tournaments for select to anon, authenticated using (true);
create policy "public read entrants" on velvetbanjo.entrants for select to anon, authenticated using (true);
create policy "public read events" on velvetbanjo.tournament_events for select to anon, authenticated using (true);
create policy "public read matches" on velvetbanjo.matches for select to anon, authenticated using (true);
create policy "public read seasons" on velvetbanjo.seasons for select to anon, authenticated using (true);

grant select on velvetbanjo.players, velvetbanjo.tournaments, velvetbanjo.entrants, velvetbanjo.tournament_events, velvetbanjo.matches, velvetbanjo.seasons to anon, authenticated;
grant all on all tables in schema velvetbanjo to service_role;
grant usage, select on all sequences in schema velvetbanjo to service_role;

create or replace function velvetbanjo.replace_matches(p_tournament uuid, p_rows jsonb)
 returns void language plpgsql security definer set search_path to 'velvetbanjo'
as $function$
begin
  delete from velvetbanjo.matches where tournament_id = p_tournament;
  insert into velvetbanjo.matches (tournament_id, match_id, bracket, round, winner_id, loser_id, kind, seq)
  select p_tournament, r.match_id, r.bracket, r.round, r.winner_id, r.loser_id, r.kind, r.seq
  from jsonb_to_recordset(coalesce(p_rows, '[]'::jsonb))
    as r(match_id text, bracket text, round int, winner_id uuid, loser_id uuid, kind text, seq int);
end;
$function$;

create or replace function velvetbanjo.write_events(p_tournament uuid, p_expected integer, p_from integer, p_events jsonb)
 returns integer language plpgsql security definer set search_path to 'velvetbanjo'
as $function$
declare
  current_count int;
begin
  perform 1 from velvetbanjo.tournaments where id = p_tournament for update;
  if not found then
    raise exception 'Tournament not found' using errcode = 'P0002';
  end if;
  select count(*) into current_count from velvetbanjo.tournament_events where tournament_id = p_tournament;
  if current_count <> p_expected then
    raise exception 'STALE: expected % events, found %', p_expected, current_count using errcode = 'P0001';
  end if;
  if p_from < 0 or p_from > current_count then
    raise exception 'Invalid event position %', p_from;
  end if;
  delete from velvetbanjo.tournament_events where tournament_id = p_tournament and seq >= p_from;
  insert into velvetbanjo.tournament_events (tournament_id, seq, event)
  select p_tournament, p_from + (t.ord - 1)::int, t.value
  from jsonb_array_elements(coalesce(p_events, '[]'::jsonb)) with ordinality as t(value, ord);
  return p_from + jsonb_array_length(coalesce(p_events, '[]'::jsonb));
end;
$function$;

alter publication supabase_realtime add table velvetbanjo.tournaments, velvetbanjo.entrants, velvetbanjo.tournament_events;

insert into storage.buckets (id, name, public) values ('velvetbanjo-avatars', 'velvetbanjo-avatars', true) on conflict (id) do nothing;

insert into public.pilots_venues (schema_name, brand, name, sort) values ('velvetbanjo', 'velvetbanjo', 'Velvet Banjo', 3) on conflict (schema_name) do nothing;
