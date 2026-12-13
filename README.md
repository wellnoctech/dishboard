# DishBoard

Restaurant billing and management for Indian restaurants and cafes. First client: Meelad Restaurant, Kasaragod.

The counter PC is the live hub. Waiter phones connect to it over the restaurant WiFi, it prints KOTs and bills to LAN thermal printers, and it uploads a copy of everything to Supabase in the background. Service never waits for the internet.

## Repository layout

| Path | What it is |
| --- | --- |
| `apps/counter` | Windows app: POS, Back Office and the hub server (macOS runner kept for development) |
| `apps/waiter` | Android waiter app |
| `packages/domain` | Pure Dart: money, tax, order rules, state machines |
| `packages/hub_protocol` | Request, response and event types shared by phone and PC |
| `supabase/` | Cloud project notes, migrations and policies |
| `docs/` | Master plan, decision records, runbooks |

More packages (`data`, `printing`, `sync`, `ui_kit`) are added when a phase needs them. See [docs/MASTER_PLAN.md](docs/MASTER_PLAN.md).

## Getting started

Requires Flutter 3.50 stable (Dart 3.14) or newer. Material widgets come from the `material_ui` package.

```bash
flutter pub get          # resolves the whole workspace from the repo root
flutter analyze
(cd packages/domain && dart test)
(cd packages/hub_protocol && dart test)
(cd apps/counter && flutter test)
cd apps/counter && flutter run -d macos     # or -d windows on a Windows machine
cd apps/waiter && flutter run               # Android device or emulator
```

## Working agreements

- Money is integer paise. Never use floating point for amounts.
- Domain code stays plain Dart, with no Flutter or database imports.
- Every bug fix starts with a failing test.
- Decisions that are not obvious get a record in `docs/adr/`.
