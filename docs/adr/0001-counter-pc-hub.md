# 0001. The counter PC is the live hub

Status: accepted, 13 December 2026

## Context

TYM ERP used Firestore as the primary database, including on Windows. That caused desktop latency and offline-sync edge cases, and it needed workarounds such as a local cache, periodic sync and manual archiving. The first DishBoard client, Meelad Restaurant, has one billing counter PC, a kitchen printer and a counter printer on the LAN, and waiters ordering from phones on the same WiFi.

## Decision

The Windows counter app runs a hub: a local HTTP and WebSocket server in front of a SQLite database (Drift). Waiter phones discover it with mDNS, pair once with a QR code, and send commands to it. The hub alone writes orders, assigns invoice numbers, queues print jobs and prints over the LAN. A sync outbox, written in the same transaction as each change, uploads to Supabase in the background. In v1 the upload is one way, so the cloud is a replica and the owner's remote view.

## Consequences

- Ordering, KOT printing and billing keep working with no internet.
- One writer means no merge conflicts for live orders.
- Only the hub prints, so a retry cannot produce a duplicate KOT.
- If the counter PC is down, waiters cannot order. Mitigations are a UPS, frequent local backups, a documented restore, and later a phone acting as a fallback hub.
- Menu edits made in the cloud or on a phone will need a cloud-to-PC pull in a later release. The outbox design does not block adopting a sync product such as PowerSync then.
- A browser-only version is not possible for the live side, because browsers cannot run a server or open raw printer connections. A web app is planned for Back Office views and owner reports only.
