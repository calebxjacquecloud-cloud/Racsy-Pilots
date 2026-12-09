-- Fake test data for Racsy Test, shaped like live (no real players).
select setseed(0.42);
do $$
declare
  v record; i int; t int; p uuid; tid uuid; n int; r int; k int; seqn int; evn int;
  ids uuid[]; alive uuid[]; nxt uuid[]; a uuid; b uuid; w uuid; l uuid;
  places jsonb; d date; started timestamptz; names text[] := array['Ace','Bank','Cue','Draw','Eight','Felt','Ghost','Hustle','Iron','Jump','Kick','Lag','Masse','Nine','Off','Pocket','Quick','Rail','Spin','Tip','Up','Vee','Wedge','X','Yard','Zip'];
begin
  for v in select * from (values ('public',24,3,false,date '2026-11-18'),('buddies',22,4,true,date '2026-11-13'),('velvetbanjo',8,0,false,date '2026-12-06')) x(s,np,nt,live,d0) loop
    ids := '{}';
    for i in 1..v.np loop
      p := gen_random_uuid(); ids := ids || p;
      execute format('insert into %I.players (id, display_name, name_key, created_at, avatar) values ($1,$2,$3,$4,$5)', v.s)
        using p, names[i] || ' ' || initcap(v.s), lower(names[i] || v.s), v.d0::timestamptz + interval '1 hour' + i * interval '1 minute',
        case i % 3 when 0 then null when 1 then 'px:' || i else 'https://example.invalid/test-avatars/' || p || '.jpg' end;
    end loop;
    for t in 1..v.nt + (case when v.live then 1 else 0 end) loop
      tid := gen_random_uuid(); d := v.d0 + (t - 1) * 7; started := d::timestamptz + interval '26 hours';
      n := case when t = v.nt + 1 then 9 when t % 2 = 0 then 8 else 16 end;
      select array_agg(x order by random()) into alive from (select unnest(ids) x order by random() limit n) s;
      if t = v.nt + 1 then
        execute format('insert into %I.tournaments (id,date,name,status,settings,created_at,updated_at) values ($1,$2,$3,''live'',$4,$5,$5)', v.s)
          using tid, d, 'Test Night · ' || to_char(d,'Mon FMDD'), '{"format":"single","tables":1,"randomSeeding":true,"grandFinalReset":true}'::jsonb, started - interval '1 hour';
        for i in 1..n loop
          execute format('insert into %I.entrants (tournament_id,player_id,seed,created_at) values ($1,$2,$3,$4)', v.s) using tid, alive[i], i, started - interval '30 minutes' + i * interval '1 minute';
        end loop;
        continue;
      end if;
      execute format('insert into %I.tournaments (id,date,name,status,settings,started_at,created_at,updated_at) values ($1,$2,$3,''live'',$4,$5,$6,$6)', v.s)
        using tid, d, 'Test Night · ' || to_char(d,'Mon FMDD'), '{"format":"single","tables":1,"randomSeeding":true,"grandFinalReset":true}'::jsonb, started, started - interval '1 hour';
      places := '{}';
      for i in 1..n loop
        execute format('insert into %I.entrants (tournament_id,player_id,seed,created_at) values ($1,$2,$3,$4)', v.s) using tid, alive[i], i, started - interval '30 minutes' + i * interval '1 minute';
      end loop;
      r := 0; seqn := 0; evn := 0;
      while array_length(alive,1) > 1 loop
        r := r + 1; nxt := '{}';
        for k in 1..array_length(alive,1)/2 loop
          a := alive[2*k-1]; b := alive[2*k];
          if random() < 0.5 then w := a; l := b; else w := b; l := a; end if;
          nxt := nxt || w; seqn := seqn + 1;
          execute format('insert into %I.matches (tournament_id,match_id,bracket,round,winner_id,loser_id,kind,seq) values ($1,$2,''W'',$3,$4,$5,''normal'',$6)', v.s)
            using tid, 'W'||r||'-'||k, r, w, l, seqn;
          if random() < 0.25 then
            execute format('insert into %I.tournament_events (tournament_id,seq,event,created_at) values ($1,$2,$3,$4)', v.s)
              using tid, evn, jsonb_build_object('now',true,'type','queue','matchId','W'||r||'-'||k), started + evn * interval '5 minutes';
            evn := evn + 1;
          end if;
          execute format('insert into %I.tournament_events (tournament_id,seq,event,created_at) values ($1,$2,$3,$4)', v.s)
            using tid, evn, jsonb_build_object('type','result','winner',w,'matchId','W'||r||'-'||k), started + evn * interval '5 minutes';
          evn := evn + 1;
          places := places || jsonb_build_object(l::text, array_length(alive,1)/2 + 1);
        end loop;
        alive := nxt;
      end loop;
      places := places || jsonb_build_object(alive[1]::text, 1);
      execute format('update %I.entrants e set final_place = (($2)->>e.player_id::text)::int where tournament_id = $1', v.s) using tid, places;
      execute format('update %I.tournaments set status=''complete'', champion_id=$2, completed_at=$3, updated_at=$3 where id=$1', v.s)
        using tid, alive[1], started + evn * interval '5 minutes';
    end loop;
  end loop;
  -- Cross-bar links: first 9 test players at Charlie's linked to first 9 at Buddies.
  insert into public.pilots_links (venue, player_id, person_id, created_at)
  select x.venue, x.id, x.person, now() from (
    with c as (select id, row_number() over (order by created_at) rn from public.players),
         bd as (select id, row_number() over (order by created_at) rn from buddies.players),
         pr as (select rn, gen_random_uuid() person from generate_series(1,9) rn)
    select 'public' venue, c.id, pr.person from c join pr using (rn)
    union all select 'buddies', bd.id, pr.person from bd join pr using (rn)) x;
end $$;
select 'public' s, (select count(*) from public.players) p, (select count(*) from public.tournaments) t, (select count(*) from public.entrants) e, (select count(*) from public.matches) m, (select count(*) from public.tournament_events) ev
union all select 'buddies', (select count(*) from buddies.players), (select count(*) from buddies.tournaments), (select count(*) from buddies.entrants), (select count(*) from buddies.matches), (select count(*) from buddies.tournament_events)
union all select 'velvetbanjo', (select count(*) from velvetbanjo.players), (select count(*) from velvetbanjo.tournaments), (select count(*) from velvetbanjo.entrants), (select count(*) from velvetbanjo.matches), (select count(*) from velvetbanjo.tournament_events)
union all select 'links', (select count(*) from public.pilots_links), null, null, null, null;
