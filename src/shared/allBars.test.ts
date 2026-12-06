import { describe, expect, it } from 'vitest';
import { groupPeople, rankPeople, type AllBarsRow } from './allBars';

const row = (o: Partial<AllBarsRow>): AllBarsRow => ({
  person_key: 'x', venue: 'public', player_id: 'p', display_name: 'X', avatar: null, titles: 0, games_won: 0, games_played: 0, tournaments: 1, ...o,
});

describe('all-bars leaderboard', () => {
  const rows = [
    row({ person_key: 'iggy', venue: 'buddies', display_name: 'Iggy', titles: 2, games_won: 12, games_played: 15 }),
    row({ person_key: 'alec', venue: 'buddies', display_name: 'Alec', titles: 1, games_won: 9, games_played: 14 }),
    row({ person_key: 'alec', venue: 'public', display_name: 'Alec B', titles: 1, games_won: 4, games_played: 8 }),
    row({ person_key: 'public:z', venue: 'public', display_name: 'Z', titles: 0, games_won: 13, games_played: 20 }),
  ];

  it('combines a linked person across bars and keeps the name from their main bar', () => {
    const alec = groupPeople(rows, ['public', 'buddies']).find((p) => p.key === 'alec')!;
    expect(alec.name).toBe('Alec');
    expect(alec.titles).toBe(2);
    expect(alec.gamesWon).toBe(13);
    expect(alec.venues).toEqual(['public', 'buddies']);
  });

  it('ranks by tournaments won, ties broken by win %, with shared ranks', () => {
    const list = rankPeople(groupPeople(rows), 'titles');
    // Alec and Iggy both have 2 titles; Iggy wins more often (12/15 vs 13/22).
    expect(list.map((p) => [p.name, p.rank])).toEqual([['Iggy', 1], ['Alec', 1], ['Z', 3]]);
  });

  it('ranks by win % and leaves players under the minimum unranked', () => {
    const few = row({ person_key: 'new', venue: 'public', display_name: 'New', games_won: 3, games_played: 3 });
    const list = rankPeople(groupPeople([...rows, few]), 'winPct');
    // Iggy 80%, Z 65%, Alec 59%; New is 3/3 but has fewer than 4 games.
    expect(list.map((p) => [p.name, p.rank])).toEqual([['Iggy', 1], ['Z', 2], ['Alec', 3], ['New', 0]]);
  });
});
