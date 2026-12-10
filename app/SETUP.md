# OptiBook app: setup, builds and backend runbook

## Environments

| Flavor | Firebase project | Android package | App name | Use |
|---|---|---|---|---|
| `dev` | `optibook-4fe9f` | `com.optibook.optibook.dev` | OptiBook Dev | Development, fake data |
| `prod` | `optibook-prod` (Firestore in **asia-south1**, delete-protected) | `com.optibook.optibook` | OptiBook | Real shops |

Both can be installed on one phone side by side. A build without a flavor (web) talks to **dev** unless you pass `--dart-define=FLAVOR=prod`, so real data can't be reached by accident.

```sh
# Always pass the flavor's App Check token file, or App Check (once enforced) refuses the build.
flutter run --flavor dev --dart-define-from-file=app_check.dev.json                   # day-to-day
flutter run --flavor prod --release --dart-define-from-file=app_check.prod.json       # check against prod
flutter build apk --flavor dev --release --dart-define-from-file=app_check.dev.json   # test build for our phones
flutter build apk --flavor prod --release --dart-define-from-file=app_check.prod.json # APK for the shops
flutter run -d chrome --web-port 5000                                                 # web, local (port allowed on the dev key)
flutter build web --dart-define=FLAVOR=dev                                            # web
```

**APK size.** Scan Rx bundles Google's text-recognition model (about 12 MB per phone type), so one APK for every phone type is about 95 MB. Add `--split-per-abi` to the `build apk` commands and send shops `app-arm64-v8a-…-release.apk` (about 38 MB): every phone from the last several years is arm64. The `-dontwarn` lines for ML Kit in `android/app/proguard-rules.pro` are needed for release builds.

Per-flavor Firebase config, regenerated with FlutterFire CLI if a project changes:

```sh
flutterfire configure --project=optibook-4fe9f --platforms=android,web --android-package-name=com.optibook.optibook.dev --android-out=android/app/src/dev/google-services.json --out=lib/firebase_options_dev.dart --yes
flutterfire configure --project=optibook-prod  --platforms=android,web --android-package-name=com.optibook.optibook     --android-out=android/app/src/prod/google-services.json --out=lib/firebase_options_prod.dart --yes
```

These files are identifiers, not secrets (Google designs them to ship inside the app). What protects the data is the security rules, App Check and the API-key restrictions below.

## Release signing

- **Upload key:** `C:\Users\saksh\.optibook-keys\optibook-upload.jks` (alias `upload`, RSA 4096, valid until ~2054).
- **Passwords:** `android/key.properties` (git-ignored). A copy is in `C:\Users\saksh\.optibook-keys\key.properties.backup`.
- **Back both up now** to a password manager or encrypted drive. The app is shared as an APK (not through Google Play), so **this key is the app's permanent identity**. If it's lost, installed copies can't be updated: every shop would have to uninstall and reinstall, losing anything not yet synced.
- Prod release builds refuse to build without `key.properties`. Dev release builds use the debug key.
- The prod Firebase app carries only release fingerprints. Google allows a package + SHA-1 pair in one OAuth client worldwide, and the debug key with `com.optibook.optibook` is already taken by the dev project's original app registration. So debug builds of prod can't use Google sign-in; use `--release` or email sign-in.
- Upload key fingerprints (registered on the prod Firebase app):
  - SHA-1 `9A:4B:8E:D7:5B:97:42:C5:3B:CD:6E:D0:6E:E9:D2:30:71:4A:F1:85`
  - SHA-256 `F2:BF:B0:FA:B6:A6:7C:0C:AC:6A:36:4D:6C:90:46:7B:42:60:10:0C:66:94:AE:52:CE:39:8F:FF:CF:6E:28:9F`
- R8 (shrink + obfuscate) is on for release builds. App-specific keep rules go in `android/app/proguard-rules.pro`.

## Security rules

`firebase/firestore.rules` (v2) validates every write: allowed keys, types and sizes; audit stamps (`updatedBy` = the caller, `updatedAt` = server time, `createdBy` fixed); counters only `+1`; permanent bill/Rx numbers; shop setup as one atomic batch by a verified account, one shop per account. The app's forms enforce the same limits (`kMaxBill*` in `bill.dart`, input lengths), so a save is never refused after the fact.

```sh
# Test (emulator), then deploy to both projects
firebase emulators:exec --only firestore --project demo-optibook "npm --prefix firebase/rules-test test"
firebase deploy --only firestore --project optibook-4fe9f
firebase deploy --only firestore --project optibook-prod
```

**Bill versions (29 Nov 2026).** Bill edits must now raise `version` by exactly one, and payments are stored as a map keyed by payment id. App versions from before this change don't send `version`, so **their bill edits are refused under the new rules**. Deploy the rules to a project only together with installing the new app on every phone that uses it. Deployed to dev on 29 Nov 2026 and to **prod on 10 Dec 2026**, with the first GitHub release APK (which was refused until then; see "Troubleshooting" below).

**Every release: deploy the rules to prod together with the APK.** Whenever `firebase/firestore.rules` has changed since the last prod deploy, run `firebase deploy --only firestore --project optibook-prod` before or right after installing the new release APK. To check, run `git diff --stat <last release tag> HEAD -- firebase` and note the deploy date here.

| Prod deploy | Rules as of | With release |
|---|---|---|
| 10 Dec 2026 | `9402af0` (unchanged since `ddc0633`, 8 Dec) | v1.0.1, v1.0.2 |
| **Pending** | customers' `birthday` field (birthday wishes) | the next release: **deploy before installing it**, or customers with a date of birth are refused |

## Troubleshooting

### "…wasn't saved: the cloud refused it" (release APK only, dev works)

**What it means.** Firestore answered `permission-denied` or `invalid-argument`, so the security rules refused the write. The text comes from `WriteFailure.message` in `lib/data/sync_status.dart`. It is not a network problem; offline writes just queue and sync later.

**Most likely cause: prod rules are older than the app.** The rules list exactly which fields each document may have (`d.keys().hasOnly([...])`). When the app starts saving a new field, the old rules refuse the whole document. Dev usually gets the new rules first, so dev works and prod doesn't.

- *Seen 10 Dec 2026:* the release APK built by GitHub Actions couldn't add customers or orders. The app now writes `dob` on customers and `version` plus a payments map on bills, but prod was still on the 28 Nov rules. **Fix:** `firebase deploy --only firestore --project optibook-prod`. No rebuild needed.
- Quick test: `git diff <commit of last prod deploy> HEAD -- firebase/firestore.rules`. Any added key in a `hasOnly` list means prod needs a deploy.

**Other causes, in order of likelihood:**
1. **App Check enforced, token not accepted.** The prod APK sends the debug token from `app_check.prod.json` (in CI, from the `APP_CHECK_PROD_JSON` secret). If the token isn't registered on the prod app in the console (App Check → Apps → ⋮ → Manage debug tokens), or the secret was saved with the wrong text, every read and write fails, not only some. Signs: lists stay empty or show only cached data; logcat shows `Error getting App Check token`.
2. **Wrong account or shop.** The rules need the caller to be a member of the shop (`member(shopId)`). Signing in with a different account, or a stale shop on the phone, gives the same message. Signing out and in again fixes a stale shop.
3. **A value out of range.** The forms enforce the same limits as the rules, so this is rare. Compare the saved document with the matching `...Ok(d)` function in `firebase/firestore.rules`.

### Google Drive won't connect (release APK only, dev works)

Photos go to the owner's own Drive through Google sign-in with the `drive.file` scope (`lib/data/photos/photo_cloud.dart`). Dev and prod are separate Google Cloud projects, so **everything Drive needs must be set up in each project**.

- *Seen 10 Dec 2026:* the GitHub release APK (v1.0.1) couldn't connect Drive. Its signature was checked and is right: SHA-1 `9a4b8ed7…af185`, the same as the Android OAuth client in the prod `google-services.json`. So the cause was the prod Cloud project, not the build: its consent screen was already *In production / External*, but **Data Access listed no scopes**, because the Drive API wasn't enabled there. **Fix:** enable the Drive API (step 1), add `drive.file` (step 3). Drive connected straight after, with no rebuild.
- Since 10 Dec the message after a failed Connect names the reason, for example `(providerConfigurationError: …)`. It also goes to [Crashlytics (prod)](https://console.firebase.google.com/project/optibook-prod/crashlytics) as "Drive connect failed".

Check, for **optibook-prod**:
1. **Google Drive API is enabled:** [APIs → Google Drive API (prod)](https://console.cloud.google.com/apis/library/drive.googleapis.com?project=optibook-prod) → **Enable**. Without it, Connect may succeed but every upload fails ("Upload paused") with `Drive error 403 … accessNotConfigured`.
2. **The OAuth consent screen lets you in:** [Google Auth Platform → Audience (prod)](https://console.cloud.google.com/auth/audience?project=optibook-prod). If the status is **Testing**, only listed test users can connect; anyone else gets Google's "Access blocked" page. Add the shop owners' Gmail addresses as test users, or click **Publish app**. `drive.file` is a non-sensitive scope, so publishing needs no Google review.
3. **The scope is listed:** [Data access (prod)](https://console.cloud.google.com/auth/scopes?project=optibook-prod) → *Add or remove scopes* → `.../auth/drive.file`.
4. **The Android OAuth client matches the APK:** `apksigner verify --print-certs OptiBook-vX.apk` gives the SHA-1. It must be on the prod Firebase Android app (Project settings → Your apps).

Compare with the dev project, where Drive works: [Audience (dev)](https://console.cloud.google.com/auth/audience?project=optibook-4fe9f), [Drive API (dev)](https://console.cloud.google.com/apis/library/drive.googleapis.com?project=optibook-4fe9f).

**Reading the phone's log** (phone on wireless debugging, same Wi-Fi):
```powershell
adb connect <ip:port>
adb logcat | Select-String -Pattern "Firestore|PERMISSION_DENIED|AppCheck"
```
`PERMISSION_DENIED` together with `Missing or insufficient permissions` means the rules refused it. Look for `AppCheck` lines in the same log to tell the token problem apart from a rules problem.

**Live check** with only the public API key (what an attacker has). It creates a throwaway account, tries 8 attacks, then deletes the account. The last run (28 Nov 2026, dev) refused all 8. The script is kept outside the repo; ask Claude to re-run it after any rules change.

## Crash reports (Crashlytics)

The app sends crash and error reports to Firebase Crashlytics in each flavor's own project (free on Spark). Reports hold the error, stack trace, phone model and the shop/user ids, never customer names, mobile numbers, eye powers or amounts (see `lib/core/telemetry.dart`). Open **Crashlytics** in each project's console once to see them: [dev](https://console.firebase.google.com/project/optibook-4fe9f/crashlytics), [prod](https://console.firebase.google.com/project/optibook-prod/crashlytics). Mention crash reporting in the privacy policy (Phase 4).

## Console steps only the project owner can do

Do these in order. ☐ marks what is still open on **28 Nov 2026**.

### 1. Prod sign-in providers ✅ (28 Nov 2026; prod config regenerated)
[Authentication → Sign-in method (prod)](https://console.firebase.google.com/project/optibook-prod/authentication/providers)
1. Enable **Google** (set the support email) and **Email/Password**.
2. Re-run the prod `flutterfire configure` command above. The prod `google-services.json` currently has no OAuth client, because Firebase creates one only when Google sign-in is enabled.
3. Copy the new web client ID (`client_type: 3` in that file) into `Flavor.prod.googleWebClientId` in `lib/core/flavor.dart` (needed only for web).

### 2. Password policy and email-enumeration protection ✅ (both projects, 28 Nov 2026; weak password refused in a live test)
Authentication → Settings:
- **Password policy:** require a minimum of 8 characters, lowercase, and a numeric character; set it to *enforce*. The app already asks for 8+ characters with letters and numbers.
- **User actions → Email enumeration protection:** on. It is usually on by default for new projects, so check rather than assume.
- **Sign-up quota:** about 100 sign-ups per hour, counted per IP address. This slows anyone scripting fake accounts; a real shop never comes close.
- Enforcement mode **Require enforcement** (not "Notify"), minimum length 8, numeric character required. Leave "Force upgrade on sign-in" off.

### 3. App Check ◐ (28 Nov 2026: Play Integrity registered on prod; debug tokens added, prod "release APK", dev "dev phones". 10 Dec 2026: release APKs from GitHub carry the prod token (secret `APP_CHECK_PROD_JSON`). Next: watch metrics for a week with the pilot shop, then enforce)
The app is shared as an APK, not through Google Play, so it can't use Play Integrity. Instead each flavor has one **debug token** (a secret UUID) compiled into its builds, in the git-ignored files `app_check.dev.json` and `app_check.prod.json`. Back those up with the signing key.
1. **Prod:** [App Check (prod)](https://console.firebase.google.com/project/optibook-prod/appcheck) → **Apps** → the **⋮** menu next to *OptiBook Android* → **Manage debug tokens** → **Add debug token**. Name it `shop APK` and paste the value from `app_check.prod.json`. Save.
   - If the ⋮ menu isn't there yet, first click **Register** on the app and choose Play Integrity (it does no harm), then come back.
2. **Dev:** the same in [App Check (dev)](https://console.firebase.google.com/project/optibook-4fe9f/appcheck) for *OptiBook Dev Android*, with the value from `app_check.dev.json`.
3. Rebuild and reinstall the apps with the commands at the top of this file (always with `--dart-define-from-file`). GitHub release builds do this themselves (INSTALL.md, section 5). If you change the prod token, update the `APP_CHECK_PROD_JSON` secret too (`tool/set-release-secrets.ps1`).
4. Wait about a week, then open **App Check → APIs → Cloud Firestore**. When verified requests are close to 100%, click **Enforce**. Do dev first, then prod. Enforcing earlier blocks any phone still on an old build.
5. **Limits of this approach:** the token is inside the APK, so someone who gets the APK file can extract it. Share the APK only with your shops. If it leaks, delete the token in the console, put a new UUID in the json file, and reinstall on the shops' phones. If you publish on Google Play later, build with `--dart-define=APP_CHECK=play` and register Play Integrity instead; that is much stronger.
6. **Web:** create a reCAPTCHA v3 key and build with `--dart-define=RECAPTCHA_SITE_KEY=…`. Web is unprotected by App Check until then.

### 4. Restrict the API keys ✅ (both projects, 28 Nov 2026; PC scripts blocked on all four keys in a live test)
[Google Cloud → APIs & Services → Credentials](https://console.cloud.google.com/apis/credentials?project=optibook-prod)
- **Android key:** Application restriction *Android apps* → add `com.optibook.optibook` with the upload-key SHA-1 and the Play App Signing SHA-1. For dev, use `com.optibook.optibook.dev` with the debug SHA-1 (`69:9F:03:23:4F:0A:A4:2F:D9:33:83:0D:D0:40:5A:EC:74:6D:E7:BB`).
- **Browser key:** *Websites* → prod: `https://optibook-prod.firebaseapp.com/*` and `https://optibook-prod.web.app/*` only (add your own domain later). Dev: `https://optibook-4fe9f.firebaseapp.com/*`, `https://optibook-4fe9f.web.app/*` and `http://localhost:5000/*`. Wildcard ports aren't accepted, so run web locally with `flutter run -d chrome --web-port 5000`.
- **API restrictions** (both keys): Cloud Firestore API, Identity Toolkit API, Token Service API, Firebase Installations API, Firebase App Check API. Add others only if a feature needs them.
- Test sign-in and a bill save on a phone right after each change. A wrong SHA breaks sign-in.

### 5. Plan: stay on Spark (free) ✅ decided 28 Nov 2026
No card, no Blaze. On Spark, going over a daily quota is **refused, never billed**, so a surprise bill is impossible. What that means in practice:
- **Risk:** if the shared daily quota (50,000 reads, 20,000 writes, 1 GiB stored) runs out, every shop's saves fail until midnight Pacific time (about 1:30 PM IST). The defences are the rules v2 checks, the **sign-up quota** (step 2), and **App Check enforcement** (step 3).
- **Not available on Spark:** Cloud Functions (so no server-side per-shop write limits, server-assigned invoice numbers or scheduled backups), budget alerts, and Firestore managed exports.
- **Watch usage by hand:** open [Firestore → Usage (prod)](https://console.firebase.google.com/project/optibook-prod/firestore/databases/-default-/usage) once a week. If reads pass about 35,000 a day, revisit the plan.

### 6. Google Play: not planned (28 Nov 2026)
The app is shared as a signed APK (`flutter build apk --flavor prod --release ...`). Shops install it with "Install unknown apps" allowed for the app they open it with (Files, WhatsApp). To publish later: create the Play Console app, enroll in Play App Signing, add the Play signing SHA-1/SHA-256 to the prod Firebase app and the Android API key, then switch App Check to Play Integrity (step 3, point 5).

## Device data and privacy

- **Sign-out** wipes this phone: the Firestore offline cache (`terminate` + `clearPersistence`), the photo folders (`rx_photos`, `drive_photos`), the upload queue and the Drive folder ids. Before signing out, Settings warns if changes or photos haven't reached the cloud yet.
- Backups are off: `allowBackup=false` and `data_extraction_rules.xml` keep customer data out of Google cloud backups and device-to-device transfers.
- **Settings → Privacy → Hide in recent apps** sets `FLAG_SECURE`: it blanks the app in the task switcher and blocks screenshots. Off by default, because shops often screenshot bills.
