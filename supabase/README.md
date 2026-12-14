# Supabase

The cloud side of DishBoard: accounts and login, the replica of each restaurant's data, and the owner's remote reports. It is never part of the live order flow.

## Status

- Project reference: `xhiahqajthqwobeckrwj` (organisation DishBoard, region South Asia / Mumbai, `ap-south-1`). No keys are recorded in this repository.
- Migrations `0001` to `0003` are **applied**: `restaurants`, `members`, a generic `records` replica table with membership-based row-level security, the `register_restaurant` function (a signed-in owner creates their restaurant and becomes its member) and table grants for signed-in users.
- Apps use the project URL and the **publishable** key (`sb_publishable_...`), which are safe to ship and live in `apps/counter/lib/src/cloud_defaults.dart` and `packages/sync/tool/live_check.dart`. The secret key is never used by any app and must never be committed.
- To switch cloud copy on: create the owner's login in Authentication > Users (Add user, with a password only the owner knows, "auto confirm" ticked), then enter that email and password in the counter's Back Office > Cloud and backups. The restaurant is created in the cloud automatically.
- To check the connection from a terminal: `cd packages/sync && DISHBOARD_EMAIL=... DISHBOARD_PASSWORD=... dart run tool/live_check.dart` (connection) or `tool/live_sync.dart` (real menu data through the sync worker).
- A dedicated security phase (policy tests, key handling, rate limits) comes after the features.

## Rules

- Every table carries `business_id`, and most carry `outlet_id`.
- Row-level security is on for every table, and each policy has a test that tries to cross the tenant boundary.
- The service-role key is never placed in an app or in this repository. Apps use the public (anon) key plus the signed-in user's token.
- Secrets live in local `.env` files, which are git-ignored, and in the hosting provider's secret store.
