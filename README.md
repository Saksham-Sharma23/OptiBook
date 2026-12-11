# OptiBook

A mobile app for optical shops that replaces the paper notebook: customers, eye prescriptions, prescription photos and a bill book, saved to the cloud and usable offline.

One app serves many shops. Each shop signs in with Google and sees only its own data. Prescription photos are stored in the **shop owner's own Google Drive**, not on our servers.

---

## Features

| Area | What it does |
|---|---|
| **Home** | Today's sales and collection, pending dues, orders ready and in progress, recent orders; ☰ side menu and a round + for a new order |
| **Customers** | Search, add/edit with a duplicate-mobile check, profile with call/WhatsApp, total spent, balance, full history |
| **Orders** | Open orders grouped by what to do first (ready, late, due today…); New order with customer, **Amount**, eye power, items, delivery and advance (terms start switched off); Send to lab → Mark ready → Deliver, which makes it the bill; **Order lenses**: the power as the wholesaler stocks it (same-sign, cross powers flagged, the axis to fit at), sent on WhatsApp or copied |
| **Prescriptions** | OD/OS power grid: SPH/CYL/ADD with a big Minus / Plus and no scrolling (or a number pad), AXIS on a protractor dial with −5…+5, typing and one-tap 5° picks; VA, IPD, doctor or in-shop, photos, reading power, comparison with the last visit |
| **Bills** | Delivered orders (All · Unpaid · Paid), discount ₹/%, advance and instalments, previous-due warning, Mark as paid, PDF download/share/print |
| **Customer messages** | "Order ready" and payment reminder on WhatsApp, by first name and without bill numbers, in Friendly / Short / Formal / Hindi or the owner's own words |
| **Tools** | Power calculator (supplier form, transposition, reading power, spherical equivalent; lens choice with price in trial), price list, shop details and numbering |
| **Search & lists** | Search every customer, bill and Rx by any name word (two words find the right person even with a common surname), a mobile number however it's typed (`+91 98765 43210`), or the bill/Rx number; lists load 50 at a time |
| **Trash** | Deleting moves records to Trash (with Undo); restore within 30 days, then they are removed for good |
| **Export** | Excel file of customers, prescriptions, bills, items and payments, shared from the phone or saved with a JSON backup to `OptiBook / Exports` in Drive |
| **Account** | Google or email sign-in, shop setup, app lock (fingerprint / phone PIN, asks after 1, 5 or 15 minutes away), light/dark theme, demo mode with sample data, **Delete shop and account** |
| **Offline** | Works without internet; data syncs when back online. Bills/Rx made offline get a temporary number (`INV-T-7F3K`) that becomes permanent on reconnect |
| **Scan Rx** | Photograph a printed prescription slip: the power (SPH, CYL, AXIS, ADD, vision, PD) is read on the phone with Google ML Kit, filled in and highlighted for checking. Also on the power calculator |
| **Photos** | Uploaded in the background to `OptiBook / Prescriptions / {Customer (mobile)} /` in the owner's Drive, cached on the phone |

---

## Tech stack

| Layer | Choice |
|---|---|
| App | Flutter 3.50 (Android first; web later), Riverpod, go_router, `material_ui`, Inter font, our own **Clarity** design system (`lib/core/clarity.dart`) |
| Database + login | Firebase Authentication + Cloud Firestore (Spark/free plan), region `asia-south1` (Mumbai) |
| Photos | Google Drive REST API, `drive.file` scope (the app only sees files it created) |
| PDF / sharing | `pdf`, `printing`, `share_plus`, `url_launcher` |
| Device | `image_picker`, `flutter_image_compress`, `local_auth`, `shared_preferences`, `google_mlkit_text_recognition` (Latin model, offline) |

---

## Repository layout

```
OptiBook/
├── README.md
├── .github/workflows/release.yml  Builds the signed prod APK when a v* tag is pushed
├── design/                        Copy of the design canvas and the logo (SVG/PNG)
├── docs/                          Planning and design documents
└── app/                           Flutter project
    ├── lib/
    │   ├── core/                  Clarity design system, theme (light/dark), motion, router, formatting, optics maths, config
    │   ├── data/
    │   │   ├── models/            Customer, Prescription, Bill, ShopSettings (plain Dart, toMap/fromMap)
    │   │   ├── repositories/      Interfaces + memory (demo) and Firestore implementations
    │   │   ├── auth/              Google/email sign-in, shop onboarding, auth state
    │   │   ├── photos/            Google Drive client and upload queue
    │   │   ├── providers.dart     The one place that chooses demo data vs Firestore
    │   │   └── background_sync.dart  Finalises offline numbers, uploads queued photos
    │   ├── features/              Screens: dashboard, customers, prescriptions, billing, calculator, settings, auth, lock
    │   └── widgets/               Shared UI: page scaffold, grouped lists, power grid, photos, pickers
    ├── firebase/
    │   ├── firestore.rules        Security rules (deployed by CLI)
    │   ├── firestore.indexes.json
    │   └── rules-test/            Rule tests against the Firestore emulator (Node)
    ├── test/                      Unit, widget, repository, auth and screenshot tests
    └── assets/fonts/              Inter (also embedded in PDF bills for the ₹ sign)
```

**Architecture:** screens → Riverpod providers → repository interfaces → (in-memory demo | Firestore). Screens never call Firebase directly. With no signed-in shop the app runs on demo data; signing in switches it to Firestore for that shop.

**Data layout:** everything lives under `shops/{shopId}/{customers|prescriptions|bills|counters|trash}`, so one rule protects a whole shop. Photos are referenced as `drive:{fileId}` on the prescription.

---

## Getting started

### Prerequisites
- Flutter 3.50+ (`flutter doctor` clean; Android SDK licences accepted)
- Java 17+ (for the Firestore emulator)
- Node.js 20+ and the Firebase CLI: `npm install -g firebase-tools`
- FlutterFire CLI: `dart pub global activate flutterfire_cli`

### Run the app
```bash
cd app
flutter pub get
flutter run            # on a connected Android phone or emulator
```
No Firebase account is needed to look around: on the sign-in screen choose **Explore with sample data**.

To build the dev or prod APK and install it on a phone, see [INSTALL.md](INSTALL.md).

### Release an APK for the shops
```bash
git tag v1.0.3 && git push origin v1.0.3
```
GitHub Actions builds the signed prod APK and attaches it to **Releases** (about 10 minutes). If `app/firebase/` changed since the last release, deploy the rules to prod too. Details in [INSTALL.md](INSTALL.md), section 5.

### Connect your own Firebase project
The repo is configured for the dev project `optibook-4fe9f`. To use another project:

1. In the [Firebase console](https://console.firebase.google.com): create a project; create a **Firestore** database (`asia-south1`, production mode); enable **Google** and **Email/Password** sign-in.
2. Enable the **Google Drive API** for the project in Google Cloud.
3. From `app/`:
   ```bash
   firebase login
   flutterfire configure --project=<project-id> --platforms=android,web \
     --android-package-name=com.optibook.optibook --out=lib/firebase_options_dev.dart
   firebase apps:android:sha:create <android-app-id> <your-debug-SHA-1> --project <project-id>
   firebase deploy --only firestore:rules,firestore:indexes --project <project-id>
   ```
4. Put the project's **web OAuth client ID** (`client_type 3` in the flavor's `google-services.json`) into `googleWebClientId` in [app/lib/core/flavor.dart](app/lib/core/flavor.dart) (used on web only), and update [app/.firebaserc](app/.firebaserc).
5. In Google Cloud for the project, enable the **Google Drive API** and add the `.../auth/drive.file` scope under Google Auth Platform → Data Access, or Drive won't connect.

> A package name + signing key can be registered for Google sign-in in **one** Google Cloud project at a time. When moving projects, delete the Android OAuth client in the old project first.

---

## Testing

```bash
cd app
flutter analyze                         # static checks
flutter test test/*.dart                # unit, widget, repository and auth tests (237, Dec 2026)

# Security rules on the Firestore emulator
firebase emulators:exec --only firestore --project demo-optibook \
  "npm --prefix firebase/rules-test test"

# Render every screen to PNG for visual review (writes test/screenshots/out/).
# The saved images predate the Clarity redesign, so these fail until regenerated.
flutter test test/screenshots --update-goldens
```

Repository tests use `fake_cloud_firestore`; auth tests use a fake auth service; the rule tests run on the real emulator (shop isolation, owner vs staff, deactivated members, invites).

---

## Notes

- **Windows:** `kotlin.incremental=false` is set in `app/android/gradle.properties` because the project and the pub cache are on different drives.
- **Free tier:** all shops share one project's Spark limits (~50k reads/day). Screens use targeted queries (recent, dues, open orders, today) so the app never downloads every bill. Plan to move to Blaze at around 10 shops.
- **Privacy:** we hold shops' customer data, so a privacy policy, data export and "delete my shop" are part of go-live. No ads or tracking SDKs.

---

## Documentation

| Document | Covers |
|---|---|
| [docs/FDD.md](docs/FDD.md) | Functional design: users, workflow, every feature (FR-IDs), business rules (BR-IDs), status and backlog |
| [docs/TDD.md](docs/TDD.md) | Technical design: architecture, data model, sync and numbering, security rules, build and release, known issues |
| [INSTALL.md](INSTALL.md) | Build the dev and prod APKs, release from GitHub, install them on a phone |
| [app/SETUP.md](app/SETUP.md) | Environments, signing, security rules, console steps, **troubleshooting** ("the cloud refused it", Drive won't connect) |
| [docs/PROJECT_GUIDE.md](docs/PROJECT_GUIDE.md) | What we're building, features, review of the Optic Tool app |
| [docs/DEVELOPMENT_PLAN.md](docs/DEVELOPMENT_PLAN.md) | Stack, architecture, all phases with status |
| [docs/BACKEND_PLAN.md](docs/BACKEND_PLAN.md) | Backend design: data model, rules, Drive photos, Scan Rx, phases B0–B8 |
| [docs/BACKEND_INTEGRATION.md](docs/BACKEND_INTEGRATION.md) | The repository contract the UI relies on |
| [docs/LOGIN_AND_DATA_OPTIONS.md](docs/LOGIN_AND_DATA_OPTIONS.md) | Login and storage options considered |
| [docs/AUDIT_AND_PLAN.md](docs/AUDIT_AND_PLAN.md) | Audit of what's needed to make it sellable |
| [docs/FEATURES.md](docs/FEATURES.md) | Feature list: what's live, waiting on a branch, being built, planned or an idea, and known bugs, traced to the FDD and TDD |
