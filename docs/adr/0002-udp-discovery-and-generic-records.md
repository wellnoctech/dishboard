# 0002: UDP discovery and a generic cloud records table

Status: accepted

## Context

Phones need to find the counter PC on the restaurant WiFi, and the cloud copy must keep working while the local schema changes often during early development.

## Decision

- **Discovery** uses a UDP broadcast on port 8788 that the hub answers with its name and HTTP port, instead of mDNS. mDNS is unreliable on some Android versions and on Windows without extra services, and the broadcast is about fifty lines of plain Dart. Pairing still goes through the QR code (`dishboard://pair?host=..&port=..&code=..`), so discovery is only a convenience when typing an address.
- **Cloud copy** is one `records` table (restaurant, entity, id, JSON, updated time) fed from the local sync outbox, rather than a mirror of every local table. New local tables or columns need no cloud migration. Reports that need typed columns are built as views on top of it.

## Consequences

- The cloud schema stays small, and uploads are idempotent upserts.
- Cloud queries on nested data use JSON operators until a view is added.
- Networks that block broadcast traffic fall back to the QR code or manual address.
