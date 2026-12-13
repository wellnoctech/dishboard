# Security notes

What is protected today, and what the dedicated security phase still has to do.

## In place

- Staff PINs are salted and hashed (4000 SHA-256 rounds). Five wrong PINs lock sign-in for a minute.
- Phones pair once with a single-use code that expires; the hub stores only a SHA-256 hash of each device token and can revoke a phone.
- Every action is permission-checked on the hub, never only in the UI.
- Commands carry an id, so a retried request is applied once.
- No keys or passwords are in the repository. The Supabase service-role key is never used by any app.

## To do in the security phase

- Apply `supabase/migrations/0001_init.sql` and write tests that try to cross restaurant boundaries.
- Cloud sync credentials are saved in the local settings table in plain text. Move them to the OS secure store (Windows Credential Manager via `flutter_secure_storage`).
- LAN traffic is plain HTTP. Add a per-install self-signed certificate pinned at pairing time, then drop the Android cleartext allowance.
- Pairing codes are short. Add rate limiting on `/api/pair`.
- Encrypt the local backups, and add a restore check to the daily backup.
- Review the Windows installer signing and the auto-update channel.
