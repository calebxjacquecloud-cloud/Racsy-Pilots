import type { VenueRow } from '../data';

/** Shared site root: the list of bars. Each bar's pages live under its own address. */
export function BarList({ venues }: { venues: VenueRow[] }) {
  return (
    <main className="min-h-dvh bg-bg text-ink grid place-items-center p-6">
      <div className="w-full max-w-md space-y-6">
        <h1 className="text-center text-4xl font-black tracking-tight">Racsy!</h1>
        <p className="text-center text-muted">Pick your bar for its bracket, check-in and leaderboard.</p>
        <ul className="space-y-3">
          {venues.map((v) => (
            <li key={v.id}>
              <a href={`/${v.slug}`} className="card block p-5 text-xl font-bold hover:border-brand">
                {v.name}
              </a>
            </li>
          ))}
        </ul>
        {!venues.length && <p className="text-center text-muted">No bars are open yet.</p>}
      </div>
    </main>
  );
}
