# CLAUDE.md

Guidance for Claude Code when working in this repository.

## What this is

DishBoard is a restaurant billing and management system (Flutter + Supabase). It is a clean successor to TYM ERP (`tym1new`), built local-first around a counter-PC hub. Read `docs/MASTER_PLAN.md` before making design decisions.

## Architecture in one paragraph

The Windows counter app runs the hub: a local server (HTTP + WebSocket) in front of a SQLite database (Drift). Waiter phones pair with it over the restaurant WiFi. The hub is the only writer of orders, KOT print jobs and invoice numbers. A sync outbox uploads changes to Supabase in the background; the cloud is a replica and the owner's remote view, never part of the live order flow.

## Commands

- `flutter pub get` from the repo root resolves the whole Dart workspace.
- `flutter analyze` and `dart format .` from the root.
- `dart test` inside `packages/*`, `flutter test` inside `apps/*`.
- `cd apps/counter && flutter run -d macos` (development) or `-d windows`.
- `cd apps/waiter && flutter run` for the Android app.

## Rules

- **Money:** integer paise only. Totals keep base amount, discounts, charges, tax lines and round-off as separate fields.
- **Layers:** screen, controller, domain, data. Screens contain no business rules.
- **Domain package:** plain Dart, no Flutter, no database imports. It carries the heaviest tests.
- **IDs:** UUIDs created on the device; commands are idempotent so retries are safe.
- **One writer:** only the hub writes live order data. Phones send commands; they never write the database.
- **Files:** a file approaching 400 lines should be split. No provider or controller that does everything.
- **Tests:** every bug fix starts with a failing test. Receipt layouts have golden tests.
- **Decisions:** write a short record in `docs/adr/` for anything non-obvious.
- **Packages** are created when a phase needs them, not ahead of time.

## Git

Trunk-based with small commits and conventional messages (`feat:`, `fix:`, `chore:`, `docs:`, `test:`). The remote repository is created and pushed by the owner; keep history local and tidy until then.
