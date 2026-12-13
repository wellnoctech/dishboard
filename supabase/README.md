# Supabase

The cloud side of DishBoard: accounts and login, the replica of each restaurant's data, and the owner's remote reports. It is never part of the live order flow.

## Status

- Project: to be created (name `dishboard`). Record the project reference and region here once it exists, never the keys.
- Migrations: none yet. The first migration (businesses, outlets, memberships and row-level security) lands in Phase 1.

## Rules

- Every table carries `business_id`, and most carry `outlet_id`.
- Row-level security is on for every table, and each policy has a test that tries to cross the tenant boundary.
- The service-role key is never placed in an app or in this repository. Apps use the public (anon) key plus the signed-in user's token.
- Secrets live in local `.env` files, which are git-ignored, and in the hosting provider's secret store.
