-- Only the server (secret key) may call the venue write functions.
-- Postgres lets everyone run new functions by default. This was fixed by hand on the live
-- database on Dec 9 2026; this file records it so a fresh database gets the same lock.
-- Safe to run again: it only repeats grants that are already in place.
revoke execute on function buddies.write_events(uuid, integer, integer, jsonb), buddies.replace_matches(uuid, jsonb) from public, anon, authenticated;
grant execute on function buddies.write_events(uuid, integer, integer, jsonb), buddies.replace_matches(uuid, jsonb) to service_role;
revoke execute on function velvetbanjo.write_events(uuid, integer, integer, jsonb), velvetbanjo.replace_matches(uuid, jsonb) from public, anon, authenticated;
grant execute on function velvetbanjo.write_events(uuid, integer, integer, jsonb), velvetbanjo.replace_matches(uuid, jsonb) to service_role;
