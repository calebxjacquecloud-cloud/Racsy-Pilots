/** Racsy! Pilots all-bars leaderboard: one person across every pilot bar (plain logic, no I/O). */

export interface AllBarsVenue {
  schema_name: string;
  brand: string;
  name: string;
}

/** One player at one bar, as returned by public.pilots_leaderboard(). */
export interface AllBarsRow {
  person_key: string;
  venue: string;
  player_id: string;
  display_name: string;
  avatar: string | null;
  titles: number;
  games_won: number;
  games_played: number;
  tournaments: number;
}

export interface AllBarsData {
  /** This site's venue (schema). */
  here: string;
  venues: AllBarsVenue[];
  rows: AllBarsRow[];
}

export interface LinkRequest {
  id: string;
  from_venue: string;
  from_name: string | null;
  to_venue: string;
  to_name: string | null;
  created_at: string;
}

export type AllBarsMetric = 'titles' | 'games';

export interface AllBarsPerson {
  key: string;
  name: string;
  avatar: string | null;
  /** Venues this person has played at, in the order of the venue list. */
  venues: string[];
  records: AllBarsRow[];
  titles: number;
  gamesWon: number;
  gamesPlayed: number;
  tournaments: number;
  rank: number;
}

/** Combines each person's records across bars. Their name is the one from the bar they've played most. */
export function groupPeople(rows: AllBarsRow[], venueOrder: string[] = []): AllBarsPerson[] {
  const byKey = new Map<string, AllBarsRow[]>();
  for (const r of rows) byKey.set(r.person_key, [...(byKey.get(r.person_key) ?? []), r]);
  const order = (v: string) => {
    const i = venueOrder.indexOf(v);
    return i < 0 ? venueOrder.length : i;
  };
  return [...byKey.entries()].map(([key, records]) => {
    const main = [...records].sort((a, b) => b.games_played - a.games_played || b.tournaments - a.tournaments)[0];
    return {
      key,
      name: main.display_name,
      avatar: main.avatar ?? records.find((r) => r.avatar)?.avatar ?? null,
      venues: [...new Set(records.map((r) => r.venue))].sort((a, b) => order(a) - order(b)),
      records,
      titles: records.reduce((n, r) => n + r.titles, 0),
      gamesWon: records.reduce((n, r) => n + r.games_won, 0),
      gamesPlayed: records.reduce((n, r) => n + r.games_played, 0),
      tournaments: records.reduce((n, r) => n + r.tournaments, 0),
      rank: 0,
    };
  });
}

/**
 * Sorts by the chosen metric (ties broken by the other one, then name) and numbers the list.
 * Equal values share a rank: 1, 2, 2, 4.
 */
export function rankPeople(people: AllBarsPerson[], metric: AllBarsMetric): AllBarsPerson[] {
  const main = (p: AllBarsPerson) => (metric === 'titles' ? p.titles : p.gamesWon);
  const other = (p: AllBarsPerson) => (metric === 'titles' ? p.gamesWon : p.titles);
  const sorted = [...people].sort((a, b) => main(b) - main(a) || other(b) - other(a) || a.name.localeCompare(b.name));
  return sorted.map((p, i) => ({ ...p, rank: i > 0 && main(sorted[i - 1]) === main(p) ? 0 : i + 1 })).map((p, i, list) => {
    if (p.rank) return p;
    let j = i;
    while (j > 0 && !list[j].rank) j--;
    return { ...p, rank: list[j].rank };
  });
}
