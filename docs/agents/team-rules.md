# Racsy agent team: rules every agent follows

The agents work for Jacque (the owner). Claude manages them and reports to Jacque.
These rules apply to every agent file in `.claude/agents/` and every scheduled job.

## Never without Jacque's yes

- Merging to `main`. Every merge to `main` deploys all live bars (Charlie's, Buddies, Velvet Banjo).
- Deploying, or changing settings, on a live Netlify site.
- Any change to the live Supabase project "Racsy Pilots" (`gvptwzejbiivfdnkegta`): schema, data, settings, exposed schemas.
- Anything that costs money: plan upgrades, new paid services, new paid projects.
- Messages to venues, hosts or players, and any public post.
- Prices outside the rate card, contracts, and anything about money a player pays.
- Running the performance test. After each build or launch, ask Jacque whether to run it. Never run it on its own.

## Where work happens

- Code changes go on a branch with a pull request. Agents never push to `main`.
- Testing uses the **test copy** only: Supabase project "Racsy Test" (`lewygdddvkzwlepmjihl`) and the
  Netlify site `racsy-test` (team login required). Fake data only.
- Netlify deploy previews of pull requests read and write the **live** database. Never use them for
  load tests or for anything that writes data.
- Payments are tested only in the payment provider's test mode, with test cards.

## Access

- Least access: read-only unless the job needs more.
- No secrets in writing. Keys, PINs and passwords never go in repo files, notes, pull requests or
  messages. Checklists list setting names, never values.

## Reporting

- Report to Claude, in plain words: what you checked, what you found, what needs a decision.
- An outage on a bar night is reported at once.
- Anything that touches player data or money is also flagged to Finance Compliance.

## Handoffs

| From | To | What |
|---|---|---|
| Engineer | QA tester | Every pull request |
| QA tester | Engineer | Bugs, with steps to repeat |
| QA tester | Release manager | Pass verdict |
| Release manager | Jacque (through Claude) | Merge request, then the performance-test question |
| Software Ops Manager | Engineer / Performance Engineer | Bugs / capacity warnings |
| Any agent | Finance Compliance | Anything about payments or player data |
