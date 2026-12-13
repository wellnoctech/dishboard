# Supabase

The cloud side of DishBoard: accounts and login, the replica of each restaurant's data, and the owner's remote reports. It is never part of the live order flow.

## Status

- Project reference: `xhiahqajthqwobeckrwj` (organisation DishBoard, region South Asia / Mumbai, `ap-south-1`). No keys are recorded in this repository.
- Migration `migrations/0001_init.sql` defines `restaurants`, `members` and a generic `records` replica table with membership-based row-level security, plus a `daily_sales` view. It has **not been applied yet**. Apply it in the SQL editor, then create the owner account and fill the Cloud screen in Back Office.
- A dedicated security phase (policy tests, key handling, rate limits) comes after the features.

## Rules

- Every table carries `business_id`, and most carry `outlet_id`.
- Row-level security is on for every table, and each policy has a test that tries to cross the tenant boundary.
- The service-role key is never placed in an app or in this repository. Apps use the public (anon) key plus the signed-in user's token.
- Secrets live in local `.env` files, which are git-ignored, and in the hosting provider's secret store.
