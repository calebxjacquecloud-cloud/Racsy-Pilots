-- Buddies Thursday Pool moves into Racsy Pilots as its own schema (Dec 6 2026).
create schema if not exists buddies;
grant usage on schema buddies to anon, authenticated, service_role;

create table buddies.players (like public.players including all);
create table buddies.tournaments (like public.tournaments including all);
create table buddies.entrants (like public.entrants including all);
create table buddies.tournament_events (like public.tournament_events including all);
create table buddies.matches (like public.matches including all);
create table buddies.seasons (like public.seasons including all);
create table buddies.host_login_attempts (like public.host_login_attempts including all);
create table buddies.checkin_attempts (like public.checkin_attempts including all);

alter table buddies.tournaments add constraint tournaments_champion_id_fkey foreign key (champion_id) references buddies.players(id) on delete set null;
alter table buddies.entrants add constraint entrants_tournament_id_fkey foreign key (tournament_id) references buddies.tournaments(id) on delete cascade;
alter table buddies.entrants add constraint entrants_player_id_fkey foreign key (player_id) references buddies.players(id) on delete restrict;
alter table buddies.tournament_events add constraint tournament_events_tournament_id_fkey foreign key (tournament_id) references buddies.tournaments(id) on delete cascade;
alter table buddies.matches add constraint matches_tournament_id_fkey foreign key (tournament_id) references buddies.tournaments(id) on delete cascade;
alter table buddies.matches add constraint matches_winner_id_fkey foreign key (winner_id) references buddies.players(id) on delete restrict;
alter table buddies.matches add constraint matches_loser_id_fkey foreign key (loser_id) references buddies.players(id) on delete restrict;

alter table buddies.players enable row level security;
alter table buddies.tournaments enable row level security;
alter table buddies.entrants enable row level security;
alter table buddies.tournament_events enable row level security;
alter table buddies.matches enable row level security;
alter table buddies.seasons enable row level security;
alter table buddies.host_login_attempts enable row level security;
alter table buddies.checkin_attempts enable row level security;

create policy "public read players" on buddies.players for select to anon, authenticated using (true);
create policy "public read tournaments" on buddies.tournaments for select to anon, authenticated using (true);
create policy "public read entrants" on buddies.entrants for select to anon, authenticated using (true);
create policy "public read events" on buddies.tournament_events for select to anon, authenticated using (true);
create policy "public read matches" on buddies.matches for select to anon, authenticated using (true);
create policy "public read seasons" on buddies.seasons for select to anon, authenticated using (true);

grant select on buddies.players, buddies.tournaments, buddies.entrants, buddies.tournament_events, buddies.matches, buddies.seasons to anon, authenticated;
grant all on all tables in schema buddies to service_role;
grant usage, select on all sequences in schema buddies to service_role;

create or replace function buddies.replace_matches(p_tournament uuid, p_rows jsonb)
 returns void language plpgsql security definer set search_path to 'buddies'
as $function$
begin
  delete from buddies.matches where tournament_id = p_tournament;
  insert into buddies.matches (tournament_id, match_id, bracket, round, winner_id, loser_id, kind, seq)
  select p_tournament, r.match_id, r.bracket, r.round, r.winner_id, r.loser_id, r.kind, r.seq
  from jsonb_to_recordset(coalesce(p_rows, '[]'::jsonb))
    as r(match_id text, bracket text, round int, winner_id uuid, loser_id uuid, kind text, seq int);
end;
$function$;

create or replace function buddies.write_events(p_tournament uuid, p_expected integer, p_from integer, p_events jsonb)
 returns integer language plpgsql security definer set search_path to 'buddies'
as $function$
declare
  current_count int;
begin
  perform 1 from buddies.tournaments where id = p_tournament for update;
  if not found then
    raise exception 'Tournament not found' using errcode = 'P0002';
  end if;
  select count(*) into current_count from buddies.tournament_events where tournament_id = p_tournament;
  if current_count <> p_expected then
    raise exception 'STALE: expected % events, found %', p_expected, current_count using errcode = 'P0001';
  end if;
  if p_from < 0 or p_from > current_count then
    raise exception 'Invalid event position %', p_from;
  end if;
  delete from buddies.tournament_events where tournament_id = p_tournament and seq >= p_from;
  insert into buddies.tournament_events (tournament_id, seq, event)
  select p_tournament, p_from + (t.ord - 1)::int, t.value
  from jsonb_array_elements(coalesce(p_events, '[]'::jsonb)) with ordinality as t(value, ord);
  return p_from + jsonb_array_length(coalesce(p_events, '[]'::jsonb));
end;
$function$;

alter publication supabase_realtime add table buddies.tournaments, buddies.entrants, buddies.tournament_events;

insert into storage.buckets (id, name, public) values ('buddies-avatars', 'buddies-avatars', true) on conflict (id) do nothing;
