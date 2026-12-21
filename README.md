# CREDITWATCH — Token & Quota Monitor (Android)

**Author: Nazz**

One dashboard for AI API credits, quotas, rate limits and reset countdowns.
**No backend**: every request goes straight from the phone to the provider.

- Flutter (Dart 3.8+), Android 8.0+ (minSdk 26)
- `flutter_riverpod`, `dio`, `json_path`, `flutter_secure_storage`, `sqflite`,
  `workmanager`, `flutter_local_notifications`, `home_widget`

## Features

| PRD module | Where it lives |
|---|---|
| Presets: OpenAI, OpenRouter, DeepSeek, Anthropic, Gemini, Codex, Claude Pro / ChatGPT Plus web windows | `lib/data/presets/provider_presets.dart` |
| Custom Base URL (GET/POST, Bearer key, custom headers, JSON body) | `lib/features/add_endpoint/add_endpoint_screen.dart` |
| **Test Connection**: raw JSON, status, latency, response headers | same screen |
| JSONPath mapping (type a path, or pick a value from the response) with live preview | `lib/features/add_endpoint/widgets/json_mapper_preview.dart` |
| **Amount scale**: divide raw minor units (cents ÷100, micro-USDC ÷1,000,000, …), fixed or read live from a `decimals` field, with auto-suggestion | `lib/core/units/value_scale.dart` |
| Reset engine: header auto (`x-ratelimit-reset-*`, `anthropic-ratelimit-*-reset`, `retry-after`), fixed daily (UTC), rolling window + **Start Window** | `lib/core/network/header_parser.dart` |
| Dashboard: dark theme, badges, ping ms, green/yellow/red bar (<60 / 60–85 / >85 %), live countdown, pull-to-refresh (`Future.wait`) | `lib/features/dashboard/` |
| Background sync every 30/60 min, alerts at 80 % / 95 % and when an exhausted quota is available again | `lib/services/` |
| Android home-screen widget (top 4 profiles) | `android/app/src/main/kotlin/.../PulseWidgetProvider.kt` |
| Backup and restore as JSON (API keys excluded) | `lib/features/settings/backup_restore_screen.dart` |

## Amount scale (minor units)

Some billing APIs return integers in a minor unit, for example
`"spent_micro_usdc": 2497369` with `"decimals": 6`, which is **$2.497369**.
In **Edit Endpoint → JSONPath mapping → Amount scale**:

- pick a fixed scale (`Cents ÷ 100`, `Micro ÷ 1,000,000`, …), or
- pick **Auto · from response field** and point it at `$.decimals`, so the scale follows the provider.

After **Test Connection**, CREDITWATCH suggests a scale when the response has a `decimals`
field or names like `*_micro_*`, `*Micros`, `*_cents`. Usage, limit and balance read through
JSONPath are scaled; a budget typed into Total Limit (`50`, `RM200`) is not.
Several fields can be summed with a union path, e.g. Total Limit
`$['deposited_micro_usdc','stripe_credit_micro','promotional_credit_micro']`.

## Storage & security

- API keys: `flutter_secure_storage` (Android Keystore-backed encryption), keyed by profile id.
  They are never written to SQLite, backups or the widget.
- Profiles, mappings, settings and usage history (last 500 samples per profile) are kept in SQLite (`ai_pulse.db`).
- `allowBackup=false` plus data-extraction rules keep data out of cloud backup and device transfer.
- Cleartext HTTP is blocked (`usesCleartextTraffic=false`). For a LAN proxy over plain `http://`, add a network security config.

## Build

```bash
flutter pub get
flutter test
flutter build apk --release                 # universal APK
flutter build apk --release --split-per-abi # smaller per-ABI APKs
# output: build/app/outputs/flutter-apk/app-release.apk
```

Release builds are currently signed with the **debug key**, so they install for testing.
Before distributing, create a keystore and set `signingConfigs` in `android/app/build.gradle.kts`.

### Permissions (`android/app/src/main/AndroidManifest.xml`)

`INTERNET`, `ACCESS_NETWORK_STATE`, `POST_NOTIFICATIONS` (asked at runtime on Android 13+ via Settings → Allow),
`RECEIVE_BOOT_COMPLETED` (WorkManager reschedules after reboot), `WAKE_LOCK`.

Core library desugaring is enabled; `flutter_local_notifications` needs it.

## Known limitations

- **Web subscriptions (Claude Pro, ChatGPT Plus, Gemini, Codex)** have no public quota API. Those presets
  are manual rolling-window timers (tap **Start Window**). The optional WebView login extractor
  from the PRD is **not implemented**: scraping a logged-in session is fragile and risks breaking provider terms.
- **Anthropic / Gemini** keys don't expose credit balances. Those presets check rate-limit headers and connectivity only.
- **OpenAI** `/v1/dashboard/billing/usage` is a legacy endpoint and may reject normal project keys.
  `/v1/organization/costs` needs an admin key and returns time buckets, so map it with Custom Base URL.
- WorkManager runs no more often than every 15 minutes, and Android may defer jobs to save battery.
- Riverpod providers are written by hand. `riverpod_generator` was left out because its analyzer
  version crashes on Dart 3.13 dot-shorthand syntax.
