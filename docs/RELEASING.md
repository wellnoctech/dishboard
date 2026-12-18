# Releasing and updating DishBoard

Two kinds of apps, two update paths. Neither may ever interrupt service.

| App | Who has it | How it gets updates |
|---|---|---|
| Counter (Windows) | One PC per restaurant | Installer from our own download page; the app checks, downloads, verifies and installs itself |
| Waiter (Android / iOS) | Phones | Play Store / App Store (TestFlight / internal testing until approved) |

## Version rule

- App version `MAJOR.MINOR.PATCH+BUILD` in each app's `pubspec.yaml`; one git tag `vX.Y.Z` releases both.
- The phone-to-counter **protocol version** (`hub_protocol/ping.dart`) is separate. The counter serves phones from `minPhoneProtocolVersion` up to its own version, so a phone whose store review is a few days late keeps working. Raise the minimum only when an old phone truly cannot work, and only after the new phone app is live in both stores.
- Release order for a protocol change: (1) ship the new phone apps to the stores, (2) wait for approval, (3) ship the counter. Never the other way round.

## Counter (Windows)

1. Tag `vX.Y.Z` -> GitHub Actions builds `flutter build windows --release`, wraps it with Inno Setup into `DishBoard-Setup-X.Y.Z.exe`, computes its SHA-256 and publishes `latest.json` next to it.
2. `latest.json` is served from our own domain (e.g. `downloads.<domain>/counter/latest.json`), with GitHub Releases as the file store. The app holds a list of manifest URLs so the domain can be added without a reinstall.
3. In the app: check at start and every few hours; owner or manager sees "Update available". Install only when no open orders and no unprinted jobs; else offer "tonight". Before installing it takes a database backup, then runs the installer silently and restarts.
4. The installer never touches `%APPDATA%\DishBoard` (the database lives there), so an update cannot lose data.
5. Code-sign the installer with an OV/EV certificate or Azure Trusted Signing; without it Windows SmartScreen warns on every download.
6. Rollout: Meelad first (stable channel after a day), then everyone. `latest.json` carries `minSupported` so a broken release can be withdrawn by publishing the previous one.

`latest.json`:
```json
{ "version": "0.2.0", "build": 12, "url": "https://.../DishBoard-Setup-0.2.0.exe",
  "sha256": "...", "notes": "What changed", "minSupported": "0.1.0", "published": "2027-01-10" }
```

## Waiter app (stores)

- **Android**: Play Console, internal testing -> closed -> production. Sign with Play App Signing; keep the upload keystore backed up outside the repo and in GitHub Secrets only. CI builds an `.aab` and uploads it (fastlane supply or `r0adkll/upload-google-play`).
- **iOS**: App Store Connect via TestFlight -> App Review. CI on a macOS runner with an App Store Connect API key and signing through fastlane match.
- Updates are the stores' job. The app only needs to tell the user clearly when the counter says "phone app too old" (already done in `RemoteHubApi.ping`).
- Review risks to prepare for: Apple wants a way to try the app without a counter (a demo hub or a reviewer note and video); iOS needs the Local Network permission text and an ATS local-networking exception because the hub speaks plain HTTP on the LAN; Android needs the cleartext allowance for LAN. Both are on the SECURITY.md list (pinned certificate at pairing).
- Until approved: Android APK (signed, from the GitHub Release) for sideloading, TestFlight for iPhones.

## Website

Domain + static host (Cloudflare Pages or similar): landing page, download button pointing at the latest installer, store badges, and the `counter/latest.json` manifest. Keep the manifest path stable forever.

## Secrets (GitHub repository secrets, never in the repo)

`ANDROID_KEYSTORE_B64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`, `PLAY_SERVICE_ACCOUNT_JSON`, `APP_STORE_CONNECT_KEY_ID`, `APP_STORE_CONNECT_ISSUER_ID`, `APP_STORE_CONNECT_KEY_B64`, `MATCH_PASSWORD`, `WINDOWS_SIGNING_*`. The repository is public, so none of these may ever be committed.

## How to cut a release

1. Bump `version:` in `apps/counter/pubspec.yaml` and `apps/waiter/pubspec.yaml` to the same `X.Y.Z`.
2. Commit, then `git tag -a vX.Y.Z -m "What changed, in plain words"` and `git push origin vX.Y.Z`. The tag message becomes the "what's new" text owners see.
3. The `Release` workflow checks the versions match the tag, runs every test, builds the Windows installer and the signed Android APK/AAB, and publishes a GitHub Release with `latest.json`. A tag with a dash (`v0.2.0-rc1`) is a pre-release that counters do not pick up.
4. Counters find it on their next check (Back Office > App updates > Check for updates).

One-time setup: create the Android upload keystore (`keytool -genkey -v -keystore upload.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload`), back it up somewhere safe outside the repo, and add `ANDROID_KEYSTORE_B64` (`base64 -i upload.jks`), `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD` under Settings > Secrets and variables > Actions. The workflow refuses to publish without them, so a debug-signed app can never ship.

Windows notes: the installer is per-user (no administrator prompt, so silent updates work) and the first run may show a Windows Firewall prompt for the phone connection; allow it on private networks.

## Build order

1. Protocol version window and version shown in the app. **Done.**
2. `latest.json` format, update checker, verified download and install flow (`packages/updater`, Back Office > App updates). **Done.**
3. Inno Setup script and the tag-triggered workflow (`apps/counter/installer`, `.github/workflows/release.yml`). **Written, not yet run on GitHub.**
4. Android signing and Play internal testing; then iOS TestFlight.
5. Website and domain.


## Release notes

Before tagging, add a `## x.y.z` section at the top of `CHANGELOG.md` in plain
words (what a restaurant owner would care about). The pipeline publishes that
section as the GitHub release notes and as the "what's new" text in the
counter's App updates screen. With no section it falls back to the tag message.

## Download page

`docs/index.html` is the public download page (GitHub Pages, https://wellnoctech.github.io/dishboard/). Its buttons use
`releases/latest/download/DishBoard-Setup.exe` and `DishBoard-Waiter.apk`: the release workflow adds these fixed-name
copies to every release, so the page never needs editing. They exist from the first release made after this was added.
