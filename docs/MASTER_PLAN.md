# DishBoard: master plan

Snapshot exported on 13 December 2026 from the live plan doc (https://claude.ai/artifact/XPUv9Q4Eg1LsFR8gUEuPBK). The live doc holds the two diagrams as drawings; text versions of both are included below. When the two differ, update this file in the same commit as the change.

## Vision and principles

Build the most dependable restaurant billing and management system for Indian restaurants, prove it at Meelad Restaurant in Kasaragod, then sell it as SaaS to restaurants and small cafes.

Nine principles guide every decision:

1. **Never lose an order.** An order is saved to the local database before the screen confirms it and before any printer is called.
2. **Service never waits for the internet.** Ordering, KOT printing and billing run on the restaurant's own network.
3. **Fast for people who use it all day.** The cashier works keyboard-first, and a waiter adds an item in two taps.
4. **One order model.** One table definition and one domain model for orders, with no parallel copies that drift apart.
5. **Money is exact.** Amounts are integer paise, and every tax, discount and split rule has automated tests.
6. **Every sensitive action is traceable.** Voids, discounts, reprints, price edits and refunds record who did what and when.
7. **Configurable without code.** Receipts, KOT layouts, tax, price categories and printer routing are settings, not releases.
8. **Small, boring parts.** Proven technology, small feature modules, and no file that does everything.
9. **Ship in slices.** Every phase ends with something Meelad can use and test.

These principles come from the TYM ERP experience: Firestore on Windows caused latency and sync edge cases, provider classes grew past 4,500 lines, and the same order existed in four different models.

## Scope

Version 1 is everything Meelad needs to run a full day of service on one counter PC and several waiter phones; everything else waits until after go-live.

| Area | In v1 (Meelad go-live) | Later |
| --- | --- | --- |
| Setup | Business registration, outlet profile, Back Office login on the counter PC | Multi-outlet, central menu, subscriptions |
| Menu | Categories, items, variants, add-ons, notes, out-of-stock toggle, printer routing, Excel import | Combos, recipes, scheduled menus |
| Pricing | Price categories by floor (AC, non-AC) and order type (dine-in, parcel, delivery) | Time-based and customer-based pricing |
| Tables | Floors, tables, live status, several open orders per table | Reservations, QR table ordering |
| Counter billing | Keyboard-first POS, discounts, charges, cash, UPI, card and split payments, reprint | Cash-drawer shifts, customer credit ledger |
| Table operations | Merge, split by item or amount, transfer, change table, hold | None planned |
| KOT and printing | Counter and kitchen printers over LAN, KOT batches, cancellation KOT, print queue with retry, template designer | Per-station printers, kitchen display screen |
| Waiter app | PIN login, table map, add items with notes, send KOT, request bill | Waiter-side payment, hub fallback on a phone |
| Customers | Capture name and phone on orders, customer list, order history | WhatsApp bills and campaigns, loyalty |
| Reports | Daily sales, item, category, payment mode, waiter, discounts and voids, Excel and PDF export | Owner mobile app, scheduled reports, profit and loss |
| Tax | Tax-ready data model with GST switched off, GST switch built in Phase 7 | GSTR exports |
| Cloud | Supabase backup, restore, remote report view | Aggregators (Swiggy, Zomato), online ordering |

**Not in v1:** inventory and purchasing, expenses and accounts, payroll and attendance, aggregator and online ordering, loyalty, multi-outlet, iOS, macOS and Linux counters, kitchen display.

## Architecture and tech stack

The counter PC is the live backbone of each restaurant: phones, printers and the local database all connect to it, and the cloud only receives a copy.

```text
Waiter phones (Android) --WiFi--> Counter PC (Windows app)
                                    |-- Counter app: POS billing and Back Office
                                    |-- Hub server: REST commands, WebSocket updates
                                    |-- Local database: SQLite via Drift, source of truth
                                    |-- Print queue ----LAN----> Counter printer (bills)
                                    |                    '-----> Kitchen printer (KOTs)
                                    '-- Sync outbox --internet--> Supabase cloud
                                                                  (Postgres, login, row-level security;
                                                                   backup and owner reports)
Owner view (web and phone, later) -------------------------------> Supabase cloud
```

Waiter phones send commands to the hub over WiFi and receive live updates back. Only the hub writes orders, prints KOTs and bills over the LAN, and uploads changes to Supabase whenever the internet is up.

| Layer | Choice | Why |
| --- | --- | --- |
| Apps | Flutter: Windows counter, Android waiter, web later | One language and codebase across every device |
| State | Riverpod | Explicit, testable dependencies instead of large coupled providers |
| Local database | SQLite through Drift | Reliable and fast, relational for reports, one file to back up |
| Phone to PC | Shelf HTTP server and WebSocket on the PC, mDNS discovery, QR pairing | Live service stays on the restaurant network |
| Printing | ESC/POS over LAN, receipts rendered as images | Prints Malayalam and custom layouts on any thermal printer |
| Cloud | Supabase: Postgres, auth, row-level security | Relational data suits reports and a multi-tenant SaaS |
| Sync | Outbox on the PC, one-way upload to Supabase in v1 | A single writer means no merge conflicts |
| Crash reports | Sentry or similar | Failures reach us before the owner calls |

## Domain model and data design

The data model is relational and tenant-ready from day one: every business row carries a business ID and an outlet ID, even though Meelad is a single outlet.

| Entity | What it holds |
| --- | --- |
| Business, Outlet | The company and each location; tax and invoice settings live on the outlet |
| Staff | Name, role (owner, manager, cashier, waiter), PIN hash, active flag |
| Device | Paired counter PC and waiter phones, token, last seen, revoked flag |
| Floor, Table | Floor such as AC or non-AC, table name, seats, manual block flag |
| Price category | A named price list tied to a floor or an order type |
| Menu category, Item, Variant, Add-on | Item with a price per price category, tax profile, printer route, stock flag |
| Tax profile | Rate, inclusive or exclusive, HSN code; inactive while GST is off |
| Customer | Name, phone, notes, consent flag, visit history |
| Order | Table, type, waiter, customer, status, itemised totals |
| Order item | Item, variant, quantity, price snapshot, note, status |
| KOT batch | One send to the kitchen: items, time, waiter, linked print job |
| Print job | Target printer, template, payload, status, attempts |
| Payment | Method, amount, reference; several rows per order for split payments |
| Invoice | Invoice number, order link, totals snapshot, status (issued or void) |
| Template | KOT and bill layouts as block definitions per printer |
| Audit log | Append-only record of sensitive actions |
| Sync outbox | Local changes not yet uploaded to the cloud |

**Lifecycles**

- **Order:** open, billed, paid, closed. An order can also be voided or merged into another order.
- **Order item:** draft, sent, served. An item can be cancelled from draft or sent; cancelling a sent item prints a cancellation KOT.
- **Table status is derived, never stored:** free (no open order), occupied (open orders), billed (every open order billed), blocked (set manually).
- **Print job:** queued, printing, printed. A failure moves to retrying and, after the limit, waits for a person to retry or abandon it.

**Rules**

- **Money** is integer paise. Totals store base amount, item discounts, order discount, charges, tax lines and round-off as separate fields, so switching GST on needs no data migration.
- **Price snapshots:** the price and tax on an order item are copied at send time, so later menu edits never change past orders.
- **Invoice numbers** run per outlet and Indian financial year (April to March), in a format set per outlet such as MR/2026-27/0001. The hub assigns them inside the billing transaction, with no gaps. A voided invoice keeps its number.
- **IDs** are UUIDs created on the device, so a retried command or upload cannot create a duplicate.
- **Time** is stored in UTC and shown in IST. The hub's clock is the reference, and a large drift raises a warning.
- **Deletion** is soft for anything an order refers to.

## Project setup

One monorepo holds the apps and shared packages, so the counter app and the waiter app always agree on the same models and hub protocol.

```text
dishboard/
  apps/
    counter/        Windows app: POS, Back Office and the hub server
    waiter/         Android app
    web_admin/      later: owner dashboard and SaaS admin
  packages/
    domain/         pure Dart: money, tax, order rules, state machines (no Flutter)
    data/           Drift tables, DAOs, migrations
    hub_protocol/   request, response and event types shared by phone and PC
    printing/       ESC/POS, receipt rendering, print queue
    sync/           outbox and Supabase upload
    ui_kit/         theme, shared widgets, keyboard shortcuts
  supabase/         migrations, row-level security policies, edge functions
  docs/             spec, decision records, runbooks
```

Packages are created when a phase needs them, not up front. Today the repo has `apps/counter`, `apps/waiter`, `packages/domain` and `packages/hub_protocol`.

**Tooling**

- Flutter stable, pinned per project, with strict lints and formatting enforced in CI.
- Riverpod for state, with feature controllers kept small and testable.
- Drift for the local database, with generated, type-checked queries and versioned migrations.
- Immutable models with generated copy and JSON code.
- Sentry or a similar service for crash reports on every app.
- Package versions and the monorepo tool are chosen at scaffold time after checking their current status.

**Standards**

- Four layers: screen, controller, domain, data. Screens never contain business rules.
- Domain code is plain Dart with no Flutter or database imports, which keeps the money logic fast to test.
- A feature folder owns its own screens, controllers and tests. A file passing about 400 lines is a signal to split it.
- Every non-obvious decision gets a short decision record in the docs folder.

**Workflow**

- Trunk-based: short-lived branches, small pull requests, conventional commit messages.
- CI on every push: analyze, format check, unit and widget tests, Windows build, Android build.
- Three environments: local (Supabase CLI), staging (a Supabase project for testing) and production.
- Semantic version numbers. The counter app ships as a Windows installer, the waiter app as an Android package.

## Roadmap

The build takes about 16 weeks in eight phases, followed by a three-week supervised pilot at Meelad. The dates assume one developer starting on 4 January 2027 and move as one block with the start date.

| Item | Start | End |
| --- | --- | --- |
| 0 Foundation | 4 Jan 2027 | 10 Jan |
| 1 Setup and menu | 11 Jan | 24 Jan |
| 2 Counter POS | 25 Jan | 14 Feb |
| Gate: counter can bill | 14 Feb | |
| 3 KOT and printers | 15 Feb | 28 Feb |
| 4 Table operations | 1 Mar | 14 Mar |
| 5 Waiter app | 15 Mar | 28 Mar |
| Gate: service rehearsal | 28 Mar | |
| 6 Customers and reports | 29 Mar | 11 Apr |
| 7 Sync and hardening | 12 Apr | 25 Apr |
| Gate: go-live ready | 25 Apr | |
| Meelad supervised pilot | 26 Apr | 16 May |
| 8 SaaS foundations | 17 May | 27 Jun |

Three gates decide whether to continue. A gate passes only when its test is met, and a slip moves the dates, never the test.

- **Counter can bill (14 Feb 2027):** a cashier completes dine-in, parcel and delivery bills with printed receipts, and the money tests pass.
- **Service rehearsal (28 Mar 2027):** five phones and both printers run a two-hour simulated service at Meelad with zero lost orders.
- **Go-live ready (25 Apr 2027):** every item on the pre-go-live checklist is done.

## Phase by phase detail

Each phase lists what is built and the test that proves it is done. Durations assume one developer working with Claude Code.

### Phase 0: Foundation (1 week)

- **Build:** spec and decision records; monorepo and CI; theme and design tokens; first Drift schema; a hub that starts, announces itself on the WiFi and answers a ping; a printer spike.
- **Printer spike:** print a test receipt, in English and Malayalam, on Meelad's exact printer models over LAN.
- **Done when:** CI builds Windows and Android; a phone finds the PC and gets a reply; both printers print a Malayalam test receipt.

### Phase 1: Setup and menu (2 weeks)

- **Build:** business registration and sign-in; outlet profile; Back Office shell; floors, tables and price categories; menu categories, items, variants, add-ons, printer routing and stock toggle; staff and PINs; Excel import for the menu.
- **Done when:** Meelad's real menu and tables are loaded, data survives a PC reboot, and a cashier login cannot open Back Office settings.

### Phase 2: Counter POS (3 weeks)

- **Build:** table map; order entry by search, short code and category grid; quantity and notes; discounts and charges; cash, UPI, card and split payments; bill rendering and printing; invoice numbering; order history and reprint; keyboard shortcut map.
- **Done when:** a cashier completes dine-in, parcel and delivery bills using only the keyboard; the money test suite passes; pulling the power mid-order loses nothing.

### Phase 3: KOT and printers (2 weeks)

- **Build:** printer setup and test print; routing rules; KOT batches; cancellation KOT; print queue with status, retry and reprint; printer health indicator; template designer version 1 with paper width, blocks, fonts, header, footer and live preview.
- **Done when:** unplugging the kitchen printer raises a warning and queued KOTs print when it returns; a 200-send soak test prints no KOT twice.

### Phase 4: Table operations (2 weeks)

- **Build:** several open orders per table; merge tables and orders; split by item and by amount; transfer items and whole tables; change table; hold and resume; permission checks and audit entries for each.
- **Done when:** totals, KOT history and table states stay consistent through every operation, including after a KOT has been sent.

### Phase 5: Waiter app (2 weeks)

- **Build:** QR pairing; PIN login; live table map; order entry with notes; send KOT; request bill; reconnect handling; hub-offline banner; device revoke.
- **Done when:** five phones order at the same time with no duplicates, and restarting the router mid-order recovers without double items.

### Phase 6: Customers and reports (2 weeks)

- **Build:** customer capture at order and billing; search, history and notes; consent flag; reports for daily sales, items, categories, payment modes, waiters, discounts and voids; Excel and PDF export; printed day-end summary.
- **Done when:** report totals equal the sum of invoices to the paisa, and the owner finds yesterday's sales in under 30 seconds.

### Phase 7: Sync and hardening (2 weeks)

- **Build:** outbox upload to Supabase with retry; restore onto a fresh PC; row-level security policies with tests; automatic local backups; audit log screens; GST switch end to end across items, bills and reports; crash reporting; Windows installer and update flow.
- **Done when:** a restore drill rebuilds a full day of data on a clean machine, bills are correct with GST off and on, and the installer works on a clean Windows PC.

### Pilot at Meelad (3 weeks)

Live service with a paper KOT backup, daily review and fixes. The details are in the pilot section.

### Phase 8: SaaS foundations (after the pilot)

Onboarding wizard, plans and subscriptions, license checks, fleet monitoring, web admin and multi-outlet. The scaling section covers it.

## Testing strategy

Most bugs that cost a restaurant money are in billing rules and printing, so those get the heaviest automated coverage, and everything else is proven by drills on real hardware.

| Layer | What it proves | How | Runs |
| --- | --- | --- | --- |
| Unit | Money, tax, discounts, splits, rounding, invoice numbers, state machines | Plain Dart tests, plus property-based cases for money | Every commit |
| Database | Queries and constraints; migrations upgrade from every earlier version | In-memory SQLite with Drift test tools | Every commit |
| Widget | Order entry, keyboard shortcuts, table map, Back Office forms | Flutter widget tests | Every commit |
| Receipt goldens | KOT and bill templates render correctly, including Malayalam | Golden image comparison | Every commit |
| Hub protocol | Commands, idempotent retries, live updates, device auth | In-process hub with fake phones | Every commit |
| Integration | Full flows on a Windows build with real phones | Flutter integration tests plus scripted runs | Nightly and before release |
| Hardware | Real printers on a real router | Test bench with Meelad's printer models | Each printing change |
| Chaos | WiFi drop, PC kill, printer off, internet off, disk full, clock jump | Scripted and manual | Before each release |
| Load | 10 phones, 300 orders an hour, 2,000 menu items | Simulated clients | Before go-live |
| Restore | A clean machine rebuilds the outlet from backup | Scripted drill | Monthly and before go-live |
| Tenant isolation | One business can never read another's rows | Database tests on every policy | Every migration |

The domain package targets at least 90 percent line coverage. Other packages have no fixed number, but every bug fix starts with a test that fails first.

**Pre-go-live checklist**

- [ ] No open severity 1 or 2 bugs
- [ ] Restore drill passed on a clean PC
- [ ] Two-hour simulated service with five phones and zero lost orders
- [ ] Printer drill passed: unplugged, out of paper, power-cycled
- [ ] Power-cut drill passed mid-order and mid-payment
- [ ] Router restart drill passed during service
- [ ] Owner approved the KOT and bill on real paper
- [ ] Invoice numbering verified across a day-end with voids
- [ ] Reports reconciled against invoices for three simulated days
- [ ] Windows sleep, updates and firewall configured
- [ ] Paper KOT books on site as backup
- [ ] Support channel and escalation contacts shared with the owner

## Fixing and maintenance

Every bug follows the same loop, and anything that stops billing or printing is fixed before anything else.

**Severity levels**

| Severity | Meaning | Target response |
| --- | --- | --- |
| 1 | Cannot take orders, print KOTs or bill; data at risk | Start within 1 hour in service hours; hotfix the same day |
| 2 | A major feature is broken but a workaround exists | Fix within 2 working days |
| 3 | Minor problem, no money or service impact | Next planned release |
| 4 | Cosmetic or wording | Backlog |

**The bug loop**

1. Reproduce from the logs and the audit trail.
2. Write a test that fails for the bug.
3. Fix it and run the full suites.
4. Release to Meelad first, then to everyone else.

**Visibility**

- Structured, rotating log files on the counter PC and on each phone, with sensitive data left out.
- Crash and error reports sent to the cloud when internet is available.
- A "send diagnostics" button in the apps that bundles recent logs, app version and printer status.
- A heartbeat from each counter PC to the cloud, so we see when a restaurant's hub is offline.

**Releases**

- Every release has a version, a changelog and a tested installer.
- The database is backed up automatically before any migration runs; migrations only move forward and are tested from every earlier version.
- Updates install outside service hours, and the previous installer is kept for a one-step rollback.
- Meelad is the first to receive each release, which makes it the canary for the SaaS clients that follow.

**Support**

- One WhatsApp group per client for quick questions, with a simple issue template: what happened, which table or bill, what time.
- Remote desktop access to the counter PC, with the owner's permission each time.
- A weekly review of crashes, failed prints and support requests, which feeds the next release.

## Reliability and operations

The counter PC is a single point of failure, so the plan assumes each failure below will happen and decides in advance what the system does.

| Failure | How it shows | What the system does | Recovery |
| --- | --- | --- | --- |
| Power cut or crash mid-order | App restarts | Database is in WAL mode with transactions, so confirmed work is intact; open orders reload | Reopen the app |
| Counter PC dies | Phones show a hub-offline banner | Orders cannot be taken until it returns | Restore the latest backup onto any Windows PC; target under 30 minutes |
| Internet down | Cloud status turns amber | Service continues; changes queue in the outbox | Automatic upload when back |
| WiFi or router restart | Phones show reconnecting | Phones keep unsent items and retry; the hub ignores duplicate commands | Automatic |
| Printer offline or out of paper | Printer status turns red; job stays queued | Retries with backoff; shows a warning at the counter | One-tap reprint after fixing |
| Double tap or retry | Same command arrives twice | Idempotency key makes the second one a no-op | None needed |
| Database corruption | Integrity check fails at start | Restores from the newest good local backup | Cloud restore if needed |
| Cloud sync failing | Outbox count keeps growing | Keeps retrying; alerts us through the heartbeat | We investigate |
| Wrong system clock | Clock drift warning | Blocks new invoices if the drift is large | Fix the clock |
| Windows update reboot | App closed unexpectedly | App starts with Windows and reopens the hub | Set active hours to avoid service time |

**Backups**

- A local database backup every 15 minutes, keeping the latest 48.
- A nightly copy to a second drive or USB stick, when the owner has one.
- Continuous upload to Supabase through the outbox.
- A restore drill every month, written as a one-page runbook.

**Hardware recommendations for each client**

- A small UPS for the PC, the router and the printers.
- A fixed address (DHCP reservation) for the PC and both printers.
- Windows set to never sleep, with update hours outside service time, and an SSD.
- A spare thermal printer roll box and a known-good spare printer cable for the kitchen.

## Security and privacy

Security here means three things: only paired devices can talk to the hub, staff can only do what their role allows, and one restaurant can never see another's data.

**Device and network**

- A waiter phone pairs once by scanning a QR code shown in Back Office. Pairing issues a device token, and the owner can revoke any device at any time.
- Every request to the hub carries the device token and is checked before any action.
- Staff sign in with a PIN, with a lockout after repeated wrong entries.
- Traffic on the restaurant network is plain HTTP in v1, so the token check and a router password matter. Encrypted local traffic is a candidate for a later release.

**Roles** (defaults, editable in Back Office)

| Permission | Owner | Manager | Cashier | Waiter |
| --- | --- | --- | --- | --- |
| Take orders and send KOT | Yes | Yes | Yes | Yes |
| Request a bill | Yes | Yes | Yes | Yes |
| Take payment and print bill | Yes | Yes | Yes | No |
| Apply discount | Yes | Yes | Up to a set limit | No |
| Cancel an item after KOT | Yes | Yes | Manager PIN | Manager PIN |
| Void or refund a bill | Yes | Yes | No | No |
| Edit menu and prices | Yes | Yes | No | No |
| View reports | Yes | Yes | Own shift only | No |
| Manage staff, printers and settings | Yes | No | No | No |

**Cloud**

- Supabase row-level security policies restrict every table by business ID, with automated tests that try to cross the boundary.
- The service-role key never ships inside an app; apps use the public key and the signed-in user's token.
- Secrets live in environment configuration and never in the repository.

**Customer data**

- Phone numbers are personal data. The app records consent when it captures them and shows a short notice at the counter.
- Customers can be exported or deleted on request.
- India's data protection law applies to this, so the exact obligations are checked against the current rules before the first paid client.

## Scaling

DishBoard grows in four stages, and each stage adds only what the previous one proved was missing.

| Stage | Size | What gets added |
| --- | --- | --- |
| 1 | Meelad, one outlet | A hardened v1; every manual step is written down for later automation |
| 2 | 5 to 10 restaurants | Repeatable installer and setup checklist, remote diagnostics, a heartbeat dashboard, a support routine |
| 3 | 50 to 200 outlets | Self-serve onboarding, plans and online billing, license checks, an update channel, tier flags (Lite, Restaurant, Pro), a web admin for support |
| 4 | Chains and integrations | Multi-outlet with a central menu (cloud to PC sync, possibly through a sync product), owner app, aggregator integrations, inventory, public API |

**Product tiers** share one codebase and are switched on by flags: Lite for cafes (quick-sale billing and reports), Restaurant (tables, waiters, KOT), Pro (multi-outlet, inventory, integrations).

**Technical scaling**

- Orders grow fastest. Index them by outlet and date from the start, and partition or archive by month in Supabase when volume requires it.
- The PC database keeps recent months only; older data lives in the cloud and reports for old ranges read from there.
- One Supabase project can host many restaurants through row-level security. Large chains can move to a dedicated project later.
- Upload batches are sized so the outbox drains quickly after a long internet outage.
- Per-restaurant usage (rows, storage) is tracked from the first client, so pricing rests on real cost.

**Operational scaling**

- Runbooks for the ten most common problems, a status page, and a one-page onboarding checklist.
- Hire support when it takes more than half of a working week, and add a second developer when planned work waits on one person.
- Never fork the code for one client; a client wish becomes a setting or a flag.

## Meelad pilot and go-live

Go-live is a supervised three-week run in which paper stays on the counter until the system has earned trust.

1. **Two weeks before opening:** visit the site. Check the router, both printers and the PC; fix addresses for all three; fit a UPS; install the app; load the menu, floors and tables.
2. **One week before:** train the cashier for two hours and the waiters for one hour, then run a dry service with mock orders and real printed KOTs.
3. **Opening days 1 and 2:** be on site, with the paper KOT book running in parallel.
4. **Days 3 to 7:** support remotely, hold a ten-minute call with the owner each day, and review the fix list every night.
5. **Weeks 2 and 3:** weekly review. Add small requests only if they do not touch the billing core.

**Success criteria**

- Zero lost orders.
- At least 99.5 percent of KOTs print on the first attempt or after an automatic retry.
- No severity 1 bug for 7 days in a row.
- A trained cashier bills a typical dine-in order in under 30 seconds.
- Day-end report totals match the cash and UPI the owner counts.
- Staff say they would not go back to paper.

**Exit and fallback.** The paper backup is retired after seven days in a row with no severity 1 bug and the print rate above. Until then, paper KOT books and a manual bill book stay on site, and the data can be exported at any time.

## Risks and mitigations

| Risk | Likelihood | Impact | Mitigation |
| --- | --- | --- | --- |
| Counter PC fails during service | Medium | High | UPS, frequent backups, restore runbook, paper fallback, hub fallback later |
| Printer model behaves differently than expected | Medium | High | Printer spike in Phase 0 on Meelad's exact models |
| Malayalam prints badly on thermal paper | Medium | Medium | Render receipts as images; test in the spike |
| WiFi dead zones or router client isolation | Medium | Medium | Site survey; pairing check shows a clear error |
| Scope creep from client requests | High | Medium | Phase gates; requests go to a list and are ranked after go-live |
| One developer is a bottleneck or burns out | High | High | Small modules, tests, written runbooks, realistic schedule with buffer |
| Sync or backup bugs lose data | Low | High | Outbox in the same transaction as the write; monthly restore drill |
| Staff do not adopt the system | Medium | High | On-site training, simple screens, a paper fallback during the pilot |
| Windows update or sleep interrupts service | Medium | Medium | Active hours, sleep disabled, start-with-Windows |
| GST rules or rates change | Medium | Low | Tax profiles are data, not code |
| Supabase pricing or terms change | Low | Medium | Standard Postgres underneath, so migration stays possible |
| Schedule slips | High | Medium | The roadmap carries slack; the pilot date moves, the checklist does not |

## Open decisions and next steps

The product is named **DishBoard**. These decisions still need an answer, and the first one sets the whole schedule.

1. **When does Meelad open?** The roadmap works backwards from that date.
2. **Which exact printer models** are the counter and kitchen printers, and are they 58 mm or 80 mm?
3. **What is the counter PC?** Windows version, memory and whether it has an SSD.
4. **Which languages on the bill and KOT?** English only, or English and Malayalam.
5. **Should the bill show a UPI QR** for Meelad's UPI ID?
6. **Pricing model** for later clients: per outlet, per terminal or by tier.
7. **When will Meelad need GST on bills?** The switch is built in Phase 7 either way.

**Next steps**

- [x] Name the product: DishBoard
- [x] Create the local repository and project skeleton
- [ ] Confirm printer models and PC specs with Meelad
- [ ] Run the printer spike on the real printers
- [ ] Write the detailed spec from this plan
- [ ] Start Phase 1: setup and menu
