# DishBoard

Restaurant billing and management for Indian restaurants and cafes. First client: Meelad Restaurant, Kasaragod.

The counter PC is the live hub. Waiter phones connect to it over the restaurant WiFi, it prints KOTs and bills to LAN thermal printers, and it uploads a copy of everything to Supabase in the background. Service never waits for the internet.

## Repository layout

| Path | What it is |
| --- | --- |
| `apps/counter` | Windows app: POS, Back Office and the hub server (macOS runner kept for development) |
| `apps/waiter` | Android waiter app |
| `packages/domain` | Pure Dart: money, tax, order rules, permissions |
| `packages/data` | SQLite database (Drift) and the repositories that own every business rule |
| `packages/hub_protocol` | Request, response and event types, `HubApi`, pairing and discovery |
| `packages/hub` | The hub: permission-checked API, HTTP and WebSocket server |
| `packages/hub_client` | Phone side of the hub API (HTTP with retries, live events) |
| `packages/printing` | ESC/POS builder, receipts and the durable print queue |
| `packages/sync` | Outbox uploader to Supabase |
| `packages/ui` | Screens shared by counter and waiter: tables, order, payment, PIN |
| `supabase/` | Cloud project notes and migrations |
| `docs/` | Master plan and decision records |

See [docs/MASTER_PLAN.md](docs/MASTER_PLAN.md).

## Getting started

Requires Flutter 3.50 stable (Dart 3.14) or newer. Material widgets come from the `material_ui` package.

```bash
flutter pub get          # resolves the whole workspace from the repo root
flutter analyze
for p in domain data printing sync hub_protocol hub hub_client; do (cd packages/$p && dart test); done
for d in packages/ui apps/counter apps/waiter; do (cd $d && flutter test); done
cd apps/counter && flutter run -d macos     # or -d windows on a Windows machine
cd apps/waiter && flutter run               # Android device or emulator
```

After changing a Drift table in `packages/data`, regenerate with
`dart run build_runner build --delete-conflicting-outputs` inside that package. The generated file is committed.

## Using it

1. Run the counter app. The first launch offers **New account** (email and password, creates the cloud account and restaurant), **I have an account**, or **No cloud**. It then asks for the restaurant name and an owner PIN, and can load a sample menu.
2. Back Office: menu, floors and tables, printers, staff, billing and tax, cloud copy and **Switch business** (archives this restaurant so the computer can be used for another account).
3. Back Office > Waiter phones shows a QR code. In the waiter app tap Scan QR, then sign in with a PIN.
4. Printers: LAN thermal printers (raw TCP, port 9100) or USB / installed printers. For USB, install the printer in Windows first (a Generic / Text Only driver is fine) and pick it in Back Office > Printers; DishBoard sends raw ESC/POS through the Windows print spooler (macOS and Linux use CUPS `lp -o raw`). Use Test print to check each one.

## Working agreements

- Money is integer paise. Never use floating point for amounts.
- Domain code stays plain Dart, with no Flutter or database imports.
- Every bug fix starts with a failing test.
- Decisions that are not obvious get a record in `docs/adr/`.
