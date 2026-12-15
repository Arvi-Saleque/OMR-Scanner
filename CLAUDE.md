# OMR স্ক্যানার (Flutter app): notes for Claude sessions

This file is the hand-over for any Claude session that works on this app, or on another project that needs to work with it. The phone app scans printed answer sheets, question papers, CQ strips and handwritten stickers, fully offline, and sends results to websites. Its main partner is the Shifat's Tales website (`effytech10-bot/Shifats-Tale`, Next.js + Supabase), whose CLAUDE.md has the server side of the same story (database, API, run order of SQL). `README.md` here describes phases 1-7 in Bengali; this file covers everything up to PR #13.

Last checked against the code: branch `feat/play-release` (PR #13, 2026-12-15).

## Ground rules

- The owner merges every PR themselves. Open PRs, never merge them. GitHub accounts `Arvi-Saleque` and `effytechbd` are both the owner's.
- All UI text is Bengali (Bangla script, font Noto Sans Bengali bundled in `assets/fonts/`). Code and comments are English.
- UI follows the owner's UI kit (`Arvi-Saleque/uiux-kit`): colors, spacing and type only from `lib/ui/theme/` (`app_colors.dart`, `app_tokens.dart`, `app_theme.dart`, `status_colors.dart`) and shared widgets in `lib/ui/widgets/kit.dart`; light and dark mode; 48dp tap targets; must run well on low-end phones.
- Scanning is pure Dart (no OpenCV, no network). Keep it that way so the APK stays small and scanning works offline.
- Any change to a printed layout must change the matching website file in the same breath (see "Shared contracts").
- Never put secret values in code, docs, PRs or chat. Since PR #13 the upload key, Play service account, Meta and Firebase config live only in GitHub Actions secrets (or a git-ignored `android/key.properties` on a developer's computer). The old `omr-release.jks` and its passwords are still in git history before PR #13; never copy them anywhere.

## Build, test, install

```bash
flutter pub get
flutter analyze
flutter test
flutter run --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=...   # Supabase only for the Effy Tech tab
```

- `.github/workflows/build-apk.yml` runs on every push to `main` (not for `*.md`-only changes), every PR and by hand: `flutter analyze`, `flutter test`, then `flutter build apk --release --split-per-abi` with version `1.0.<run_number>`, `APP_BUILD=<run_number>` (shown on the home screen) and the repo secrets `SUPABASE_URL` / `SUPABASE_ANON_KEY`. Artifact `omr-scanner-apk`; most phones need `app-arm64-v8a-release.apk`. On `main` and by hand it also builds the Play AAB and uploads it to Google Play (see "Google Play"). The workflow's file name must never change: its run number is the Android versionCode.
- The owner installs APKs from Windows with `adb` over wireless debugging (APKs kept in their Downloads folder, `omr-scanner-apk`). Latest build mentioned: run 31 (Actions run 49254822361), which includes student mode.
- Cloud Claude sessions in this project had no Flutter / Dart SDK and relied on CI. Say so in the PR when that is the case.
- Scanner tests use synthetic phone photos made by Python scripts in `tool/synth/` (needs `opencv-python-headless`, `numpy`, `pymupdf`, and MNIST for handwriting); see README for the exact commands. Fixtures in `test/fixtures/` (sticker and CQ strip photos and the JSON they should read as; `cq_strip_layout_6.json` is copied from the website's layout functions).
- Digit model: `assets/models/digits_cnn.bin`, a small CNN trained on MNIST by `tool/digits/train.py`, read by `lib/core/paper/digit_reader.dart`.

## Google Play (PR #13)

- Package name `com.effytech.omrscanner` (permanent once on Play), app name "OMR স্ক্যানার", Play App Signing (Google holds the app signing key; CI signs with the upload key).
- The Dart package name stays `omr_scanner` (imports); only the Android `applicationId`, `namespace` and the Kotlin package of `MainActivity` are `com.effytech.omrscanner` (changed in PR #14 before the first Play upload; earlier test APKs used `com.omrscanner.omr_scanner`, so those phones need one uninstall). CI step "Check the upload key" fails early with a plain message if the keystore secret, its password or alias is wrong.
- Secrets (GitHub > Settings > Secrets and variables > Actions): `UPLOAD_KEYSTORE_BASE64`, `UPLOAD_KEYSTORE_PASSWORD`, `UPLOAD_KEY_ALIAS`, `UPLOAD_KEY_PASSWORD` (upload key; without them release builds use the debug key and no AAB is made), `PLAY_SERVICE_ACCOUNT_JSON` (auto upload; without it the AAB is only an artifact), `META_APP_ID` + `META_CLIENT_TOKEN` (Meta app events; off without them), `GOOGLE_SERVICES_JSON` (Firebase; off without it), `SUPABASE_URL` / `SUPABASE_ANON_KEY`. Variables: `PLAY_TRACK` (default `alpha` = Closed testing; `production` later), `PLAY_RELEASE_STATUS` (default `completed`; `draft` while the app is still a draft on Play), `PLAY_UPDATE_PRIORITY` (0-5, default 2).
- `android/app/build.gradle.kts` reads the secrets from env vars or `android/key.properties`; the Firebase Gradle plugins are applied only when `android/app/google-services.json` exists (git-ignored, CI writes it). Meta settings are manifest placeholders + `resValue`s; `AutoLogMetaDataEnabled` is off so links and screen titles never reach Meta.
- Upload: `r0adkll/upload-google-play@v1`, release notes from `distribution/whatsnew/whatsnew-bn-BD` and `whatsnew-en-US` (edit them in a PR before a release worth describing; Play shows them to testers). Run the workflow by hand with an update priority of 4 or 5 to force an update.
- In-app updates: `lib/services/app_update.dart` (`AppUpdateGate` around `HomeScreen`) checks Play at start and on resume (every 6 h); priority 4-5 = required dialog with no "পরে". Works only for installs from Play.
- Analytics: `lib/services/analytics.dart` (`Analytics.init()` in `main`, `Analytics.event(name, params)`). Events now: `exam_created` (mode), `sheet_scanned` (mode: omr_sheet, question_paper, site_omr, site_cq, handwritten), `site_paired`, `student_signed_in`, `self_exam_submitted`, `app_update_accepted`. Never put names, rolls, marks, answers, emails, site addresses or photos in an event. New data sent anywhere means updating the privacy page (https://www.effytechbd.com/projects/effy-edu-omr-scanner/privacy-policy, repo Arvi-Saleque/Effy-Tech PR #131) and Play's Data safety form first.
- Store images: `tool/brand/make_icons.py` draws the launcher icon, the 512px Play icon and the 1024x500 feature graphic.

## The app's modes (home screen tabs)

| Tab / entry | What it does | Data |
| --- | --- | --- |
| "প্রশ্নপত্র (অনলাইন)" | Scan Effy Tech question papers (answers marked on the question paper itself) and upload results | Effy Tech's own Supabase project (login, only teachers in `qs_teachers`; sets from `qs_exam_sets`), `lib/services/online_state.dart`, `lib/models/online_exam.dart` |
| "OMR শিট" | Offline: make an exam, print OMR sheets, scan, grade, export Excel / PDF | `lib/services/app_state.dart` |
| "Shifat's Tale" | Pair with the website, download OMR and CQ exams, scan OMR sheets, CQ strips and exam stickers, send results | `lib/services/site_state.dart`, `lib/models/site_exam.dart`, `site_cq_exam.dart` |
| "হাতে লেখা নম্বর" | Handwritten roll / marks stickers on any answer script, scanned to an Excel file; no student list | `lib/services/hand_state.dart`, `lib/models/hand_exam.dart` |
| "আমি ছাত্র" (student mode) | A student signs in with their Shifat's Tales account, opens a self exam (from its QR), scans the last-page OMR sheet, gets marks and right answers at once | `lib/services/student_state.dart`, `lib/models/self_exam.dart`, `lib/ui/screens/student/` |

Each state class saves to its own JSON file in the app's private storage after every change (`omr_data.json`, `omr_online.json`, `omr_site.json`, `omr_hand.json`, `omr_student.json`), so nothing is lost when the app closes. Unsent scans retry every minute.

## Features and the PR that added each

| PR | What |
| --- | --- |
| (phases 1-3, before PRs) | OMR sheet PDF, pure-Dart scanner (markers, homography, bubble reader with timing marks), grading, review screen, JSON storage, Excel / PDF export |
| #1 | Question-paper mode: scan Effy Tech question papers and upload results |
| #2 | Question paper: bent pages, inside-circle marks, camera fix |
| #3 | Only a full fill is an answer; any other mark cancels |
| #4 | Review: right answers green, wrong ones red beside the right one |
| #5 | Options whose circle never printed; dark fills on blurry photos |
| #6 | Google ML Kit document scanner flow; papers with few answers no longer read blank |
| #7 | "Shifat's Tale" tab: pair with the website and send OMR scans (website PR #2) |
| #8 | Handwritten roll and marks sticker, scanned to Excel |
| #9 | Shifat's Tale CQ strips and exam stickers, sent to the website (website PRs #20, #22) |
| #10 | Pair a phone by scanning the website's QR code (website PR #25) |
| #11 | Student mode: sign in, scan self-exam sheets, marks at once (website PR #29) |
| #13 | Google Play: secrets-based signing, AAB + auto upload, in-app updates, Meta app events, Firebase Analytics/Crashlytics, new icon and app name (website PR #37: privacy page) |

## Code map

| Area | Files |
| --- | --- |
| OMR sheet | `lib/core/sheet_config.dart` (exam settings, `layoutVersion`), `sheet_layout.dart` (all sizes in mm, used by both print and scan), `sheet_pdf.dart` + `lib/ui/text_rasterizer.dart` (Bengali text rendered by Flutter so conjuncts are right) |
| Scanner core | `lib/core/scan/`: `marker_detector.dart` (four corner squares), `homography.dart`, `bubble_reader.dart` (timing marks, ±1.5 mm local search, ink ratio, blank / multiple / uncertain), `omr_scanner.dart` (pipeline, rotates upside-down or sideways photos), `coded_corners.dart`, `gray_image.dart` |
| Question papers | `lib/core/paper/`: `paper_layout.dart` (page layout in mm from the website), `code_strip.dart` (32-cell strip, CRC-6), `paper_scanner.dart`, `digit_reader.dart` (handwritten roll digits) |
| Stickers | `lib/core/sticker/`: `sticker_layout.dart`, `sticker_pdf.dart`, `sticker_scanner.dart`, `sticker_values.dart` |
| CQ strips | `lib/core/cq/`: `cq_strip_layout.dart` (layout sent by the website), `cq_strip_scanner.dart`, `cq_values.dart`, `cq_photo.dart` |
| Grading and export | `lib/core/grading.dart`, `result_export.dart`, `hand_export.dart`, `xlsx_writer.dart` |
| Pairing | `lib/core/pairing_qr.dart`, `lib/ui/screens/pair_qr_scan_screen.dart` (uses `mobile_scanner`), `lib/services/device_name.dart` |
| Camera and photos | `lib/ui/screens/scan_screen.dart` (live corner finding, auto-capture after 3 steady frames), `lib/services/doc_scanner.dart` (ML Kit document scanner), `lib/services/scan_service.dart` (reads off the UI thread) |
| Review screens | `review_screen.dart`, `paper_review_screen.dart`, `sticker_review_screen.dart`, `cq_review_screen.dart`, `widgets/digit_pad.dart` |
| Site screens | `site_view.dart`, `site_exam_screen.dart`, `site_cq_exam_screen.dart` |
| Student screens | `lib/ui/screens/student/`: login, home, self exam, QR scan, result |

## Talking to the Shifat's Tales website

The app never touches the website's database. It calls the site's `/api/omr/v1/*` routes over https only (`SiteState` adds `https://` to a typed address and refuses plain http). The site's answers carry `OMR_API_VERSION` (1); `siteApiVersion = 1` in `site_state.dart` is what the app understands, and the app reacts when the site reports a newer version. Bump both together on breaking changes.

Teacher phone (device token from pairing, sent as `Authorization: Bearer omr_...`):

1. Teacher opens `/teacher/omr` on the site → "Pair a phone" shows a QR: `omrscanner://pair?site=<url-encoded https origin>&code=<8 chars>`. The app's "Scan QR" reads it (or the code is typed). The code is valid 10 minutes, one use.
2. `POST /api/omr/v1/pair { code, deviceName }` → device token, shown once, kept only in `omr_site.json`. Revoking the phone on the site stops it.
3. `GET /api/omr/v1/exams` and `GET /api/omr/v1/cq-exams` (a 404 from an older site just hides the CQ section) → exams kept on the phone, so scanning works offline.
4. `POST /api/omr/v1/scans` and `POST /api/omr/v1/cq-scans`, up to 50 per call. Each scan has its own `clientScanId`, so a retry is never counted twice. The site matches the roll to a student and writes MCQ marks or CQ marks; scans it cannot match wait for the teacher on the site.

Student mode (token `stu_...`):

- `POST /api/omr/v1/student/login { email, password, deviceName }`, `GET /student/me`, `POST /student/logout`.
- `GET /student/self-exams`, `GET /student/self-exams/:id` (the sheet's QR is `<origin>/student/self-exams/<id>`), `POST /student/self-exams/:id/attempts { clientId, answers }` (0-3 = ক-ঘ, -1 blank, -2 more than one; the site marks it and returns right answers), `GET /student/attempts/:id`.
- The answer key never comes to the phone; marking is on the server.

## Shared contracts with the website (change both repos together)

| App file | Website file | Version |
| --- | --- | --- |
| `lib/core/sheet_layout.dart` | `src/lib/omr/sheet-layout.ts` (line-for-line port) | `SheetConfig.layoutVersion` = `SHEET_LAYOUT_VERSION` = 1 |
| `lib/core/paper/code_strip.dart` | `src/lib/omr/code-strip.ts`, `src/features/question-sets/lib/scan.ts` | 32 cells: guard 1 0, 20-bit code, 2-bit set, CRC-6 (x^6 + x + 1), guard 0 1 |
| `lib/core/paper/paper_layout.dart` | `src/features/question-sets/lib/scan.ts` | |
| `lib/core/cq/cq_strip_layout.dart` | `src/lib/omr/cq-strip-layout.ts` (`cqStripScanLayout`) | 1 |
| `lib/core/sticker/sticker_layout.dart` | `src/lib/omr/sticker-layout.ts` | `stickerLayoutVersion` = 1 |
| `lib/core/pairing_qr.dart` | `src/lib/omr/pairing-qr.ts` | |
| `lib/models/self_exam.dart` | `src/lib/practice/self-exam.ts`, `src/lib/practice/student-api.ts` | |

Code strip meanings: question paper = exam code + set; CQ strip = the exam's CQ strip code, set 0; exam sticker = the same CQ code, set 1; generic sticker = code 0xFFFFF, set 3.

Sizes: OMR sheet A4, up to 100 questions, 4 options, 1-4 sets (ক খ গ ঘ), roll 3-6 digits on Shifat's Tales (the app itself reads 1-10). CQ strip 194 × 62 mm, 4 per A4; marks = hundreds·100 + tens·10 + ones + ½. Sticker 99 × 38 mm, 14 per A4 (2 × 7), English digits, 6 roll boxes and 3 marks boxes, light grey box lines so pen ink stands apart. Self-exam sheet = the site's OMR sheet with a 3-digit roll box (not read) and a QR in place of the code.

## Tested so far, and open items (as of 2026-12-15)

- Synthetic photo results: stickers 95.6% of digits read sure and right, 4.2% shown red for the teacher, 0.15% wrong but sure (8→5, 9→7), no blank box read as a digit; CQ strips 2617 of 2617 rows right over 300 photos.
- Nothing has been tested on a real phone with real printed paper, real pens and a real camera: OMR sheets from the site, CQ strips, stickers, QR pairing, student mode. The owner has a test checklist and will test before using it with classes.
- Student mode has no tap-to-answer grid (the website has one); offered, not decided.
- `README.md` stops at phase 7; QR pairing (PR #10) and student mode (PR #11) are only described here.
- The app version in `pubspec.yaml` stays `1.0.0+1`; CI sets the real version from the run number.
- Google Play (2026-12-15): PR #13 built in CI only (no secrets set yet, Firebase path checked with a throwaway config). Not yet done by the owner: the GitHub secrets, creating the app in Play Console, the first AAB upload by hand, store listing, Data safety, content rating, 12+ testers for 14 days (personal account rule), Meta app and Firebase project. Not tested on a phone: in-app update prompt, Meta events reaching Events Manager, Crashlytics reports. Guide for the owner: Claude Doc "OMR স্ক্যানার: Google Play-তে তোলার গাইড".
- Phones that had the APK from adb must uninstall it once before installing from Play (Play re-signs with Google's key); local data on the phone is lost then.

## For other projects that want to use this app

- Any website can work with the "Shifat's Tale" tab by serving the same `/api/omr/v1` contract (pair, me, exams, scans, cq-exams, cq-scans) and printing sheets with the same layout files. The app only needs the site's https address. A future multi-center version (Musa sir's coaching center, then a SaaS) is planned on the website side with an `org_id` per center; the app side would stay one tab talking to one site per pairing.
- To read sheets inside another Dart / Flutter project, copy `lib/core/` (pure Dart, no Flutter imports) together with the digit model asset.
- The offline modes ("OMR শিট", "হাতে লেখা নম্বর") need no server at all and export Excel / PDF through the share sheet.
