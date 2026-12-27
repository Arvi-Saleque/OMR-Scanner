# OMR স্ক্যানার (Flutter app): notes for Claude sessions

This file is the hand-over for any Claude session that works on this app, or on another project that needs to work with it. The phone app scans printed answer sheets, question papers, CQ strips and handwritten stickers, fully offline, and sends results to websites. Its main partner is the Shifat's Tales website (`effytech10-bot/Shifats-Tale`, Next.js + Supabase), whose CLAUDE.md has the server side of the same story (database, API, run order of SQL). `README.md` here describes phases 1-7 in Bengali; this file covers everything up to PR #13.

Last checked against the code: `main` after PR #14 (2026-12-15). Play Store status and the steps left are in "Play Store release".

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

- `.github/workflows/build-apk.yml` runs on every push to `main` (not for `*.md`-only changes), every PR and by hand: `flutter analyze`, `flutter test`, then `flutter build apk --release --split-per-abi` with version `1.0.<run_number>`, `APP_BUILD=<run_number>` (shown on the home screen) and the repo secrets `SUPABASE_URL` / `SUPABASE_ANON_KEY`. Artifact `omr-scanner-apk`; most phones need `app-arm64-v8a-release.apk`. On `main` and by hand it also tries to build the Play AAB and upload it, but that route is not used: Play builds are made on the owner's PC (see "Play Store release"). The workflow's file name must never change: its run number is the Android versionCode.
- The owner installs APKs from Windows with `adb` over wireless debugging (APKs kept in their Downloads folder, `omr-scanner-apk`). Latest build mentioned: run 31 (Actions run 49254822361), which includes student mode.
- Cloud Claude sessions in this project had no Flutter / Dart SDK and relied on CI. Say so in the PR when that is the case.
- Scanner tests use synthetic phone photos made by Python scripts in `tool/synth/` (needs `opencv-python-headless`, `numpy`, `pymupdf`, and MNIST for handwriting); see README for the exact commands. Fixtures in `test/fixtures/` (sticker and CQ strip photos and the JSON they should read as; `cq_strip_layout_6.json` is copied from the website's layout functions).
- Digit model: `assets/models/digits_cnn.bin`, a small CNN trained on MNIST by `tool/digits/train.py`, read by `lib/core/paper/digit_reader.dart`.

## Google Play code (PR #13; the CI upload part is not used, see "Play Store release")

- Package name `com.effytech.omrscanner` (permanent once on Play), app name "OMR স্ক্যানার", Play App Signing (Google holds the app signing key; CI signs with the upload key).
- The Dart package name stays `omr_scanner` (imports); only the Android `applicationId`, `namespace` and the Kotlin package of `MainActivity` are `com.effytech.omrscanner` (changed in PR #14 before the first Play upload; earlier test APKs used `com.omrscanner.omr_scanner`, so those phones need one uninstall). CI step "Check the upload key" fails early with a plain message if the keystore secret, its password or alias is wrong.
- Secrets (GitHub > Settings > Secrets and variables > Actions): `UPLOAD_KEYSTORE_BASE64`, `UPLOAD_KEYSTORE_PASSWORD`, `UPLOAD_KEY_ALIAS`, `UPLOAD_KEY_PASSWORD` (upload key; without them release builds use the debug key and no AAB is made), `PLAY_SERVICE_ACCOUNT_JSON` (auto upload; without it the AAB is only an artifact), `META_APP_ID` + `META_CLIENT_TOKEN` (Meta app events; off without them), `GOOGLE_SERVICES_JSON` (Firebase; off without it), `SUPABASE_URL` / `SUPABASE_ANON_KEY`. Variables: `PLAY_TRACK` (default `alpha` = Closed testing; `production` later), `PLAY_RELEASE_STATUS` (default `completed`; `draft` while the app is still a draft on Play), `PLAY_UPDATE_PRIORITY` (0-5, default 2).
- `android/app/build.gradle.kts` reads the secrets from env vars or `android/key.properties`; the Firebase Gradle plugins are applied only when `android/app/google-services.json` exists (git-ignored, CI writes it). Meta settings are manifest placeholders + `resValue`s; `AutoLogMetaDataEnabled` is off so links and screen titles never reach Meta.
- Upload: `r0adkll/upload-google-play@v1`, release notes from `distribution/whatsnew/whatsnew-bn-BD` and `whatsnew-en-US` (edit them in a PR before a release worth describing; Play shows them to testers). Run the workflow by hand with an update priority of 4 or 5 to force an update.
- In-app updates: `lib/services/app_update.dart` (`AppUpdateGate` around `HomeScreen`) checks Play at start and on resume (every 6 h); priority 4-5 = required dialog with no "পরে". Works only for installs from Play.
- Analytics: `lib/services/analytics.dart` (`Analytics.init()` in `main`, `Analytics.event(name, params)`). Events now: `exam_created` (mode), `sheet_scanned` (mode: omr_sheet, question_paper, site_omr, site_cq, handwritten), `site_paired`, `student_signed_in`, `self_exam_submitted`, `app_update_accepted`. Never put names, rolls, marks, answers, emails, site addresses or photos in an event. New data sent anywhere means updating the privacy page (https://www.effytechbd.com/projects/effy-edu-omr-scanner/privacy-policy, repo Arvi-Saleque/Effy-Tech PR #131) and Play's Data safety form first.
- Store images: `tool/brand/make_icons.py` draws the launcher icon, the 512px Play icon and the 1024x500 feature graphic.

## Play Store release: where it stands and what is left (2026-12-15)

This is the hand-over for whichever session finishes the Play Store work. The owner wants every step given in chat, one small step at a time, in Bengali script; they reply "done" after each. PowerShell commands always use the full path to the tool (new PowerShell windows lose PATH).

### Decisions

- Builds are made on the owner's Windows PC and uploaded to Play by hand, the same way as their Amal Tracker app. The GitHub route was abandoned on 2026-12-15: the `UPLOAD_KEYSTORE_BASE64` secret never saved the right value (CI kept decoding a 2568-byte file, while the real keystore is 2562 bytes and its base64 is 3416 characters), so "Check the upload key" failed on runs 39 and 40. No Play service account, no CI upload. Keep `.github/workflows/build-apk.yml` (it still builds test APKs); do not delete it without asking.
- While the broken `UPLOAD_KEYSTORE_BASE64` secret exists, every CI run on `main` stops red at "Check the upload key". Deleting that secret (and the other `UPLOAD_*` secrets) makes CI green again with debug-signed test APKs. Not done yet; ask the owner.
- Package `com.effytech.omrscanner`. Play app name chosen in chat: "EffyEdu OMR Scanner". Developer account "Effy Tech" is a Personal account, so Play's rule of 12+ testers opted in for 14 days in a row applies before production. The owner's Roktosetu closed test has a tester list that can be reused.
- Privacy policy: https://www.effytechbd.com/projects/effy-edu-omr-scanner/privacy-policy (repo `Arvi-Saleque/Effy-Tech`, PR #131, merged). An older page https://shifatstales.com/privacy/omr-scanner (Shifats-Tale PR #37) still shows the old package name; whether to remove it is the owner's call.

### Play Console status

- Done: app created as `com.effytech.omrscanner`.
- In progress: App content > App access ("Add sign in details", texts below). The owner must first make two test accounts (a teacher and a student).
- Still to check or fill: the rest of App content (privacy policy URL, ads, content rating, target audience, news, advertising ID, data safety, government/financial/health), store listing, closed testing. Answers are under "Play Console answers" below; confirm with the owner what is already filled before repeating a form.
- Internal app sharing is refused until the app is published on some track ("needs to be published before you can use internal app sharing"). Until then the owner checks builds with a local APK over adb.

### The owner's PC

| What | Where |
| --- | --- |
| Repo clone | `D:\work\app development\OMR-Scanner` (pull `main` there) |
| Flutter | `D:\tools\flutter-3.50.2\bin\flutter.bat` (also `D:\tools\flutter-3.41.1-pinned`, too old for pubspec's Dart `^3.14.2`; do not use) |
| adb | `C:\Android\sdk\platform-tools\adb.exe` (copies also at `C:\Android\adb.exe` and `C:\AndroidSDK\platform-tools\adb.exe`) |
| keytool | `C:\Program Files\Android\Android Studio\jbr\bin\keytool.exe` (if missing there, search the PC for `keytool.exe`) |
| Upload keystore | `C:/Users/Arvi_Salek/Downloads/omr-release.jks`, alias `omr` |
| Signing config | `android\key.properties` (git-ignored): `storeFile`, `storePassword`, `keyAlias`, `keyPassword`, later `metaAppId`, `metaClientToken`. The owner typed the passwords themselves; never ask for them in chat. |

- The project is on D: and the pub cache on C:, which breaks Kotlin's incremental compile ("Could not close incremental caches"). The owner added `kotlin.incremental=false` to `android\gradle.properties` on the PC only. It is not committed: a matching commit would make their next `git pull` refuse over the local edit. If it is ever committed, first have them run `git checkout -- android\gradle.properties`.
- If `storeFile` in `key.properties` points at a missing file, the release build quietly signs with the debug key. Always run the keytool check below before a Play upload.

### Building on the PC

Version rule: every Play upload needs a higher build number. 1.0.41 (41) was built but never uploaded to Play. The next upload is 1.0.42 (42), then 43, 44 and so on; keep the name `1.0.N` with build number `N`.

PRs #16-#18 (student ID sign-in, centre codes, small stickers) changed no dependency, Android setting or dart-define, so these commands still hold. The next build must include the Supabase values so the "প্রশ্নপত্র (অনলাইন)" tab works for Play's reviewers. They come from Effy Tech's own Supabase project (ref `doinvqmxpdrmdqmbpovq`, the one in Effy-Tech's `.env.local.example`, holding `qs_teachers` and `qs_exam_sets`; not Musa sir's `musa-sir-coaching-dev`) > Project Settings > API (Project URL and the anon / publishable key). The owner types them into the command on their PC; they are not put in the repo or chat. Until Meta is set up, `META_ENABLED` stays `false`.

```powershell
cd "D:\work\app development\OMR-Scanner"
& "D:\tools\flutter-3.50.2\bin\flutter.bat" clean
& "D:\tools\flutter-3.50.2\bin\flutter.bat" build appbundle --release --build-name=1.0.42 --build-number=42 --dart-define=APP_BUILD=42 --dart-define=META_ENABLED=false --dart-define=SUPABASE_URL=<Project URL> --dart-define=SUPABASE_ANON_KEY=<anon key>
```

Output: `build\app\outputs\bundle\release\app-release.aab` (1.0.41 was 65.1 MB).

Test APKs for the owner's own phone (same version flags, then install the arm64 one):

```powershell
& "D:\tools\flutter-3.50.2\bin\flutter.bat" build apk --release --split-per-abi --build-name=1.0.42 --build-number=42 --dart-define=APP_BUILD=42 --dart-define=META_ENABLED=false --dart-define=SUPABASE_URL=<Project URL> --dart-define=SUPABASE_ANON_KEY=<anon key>
& "C:\Android\sdk\platform-tools\adb.exe" install -r build\app\outputs\flutter-apk\app-arm64-v8a-release.apk
```

Signing check before every Play upload. The first upload makes this certificate the app's upload key for good, so it must be the `omr` key, never "CN=Android Debug":

```powershell
& "C:\Program Files\Android\Android Studio\jbr\bin\keytool.exe" -printcert -jarfile build\app\outputs\bundle\release\app-release.aab
```

Phones that have an adb-installed APK must uninstall it once before installing from Play (Play re-signs with Google's key), and lose the app's local data then. The old test app `com.omrscanner.omr_scanner` is a separate app.

### App access: reviewer sign-in texts (English, under Play's 500 characters)

Where sign-in is needed: "OMR শিট" and "হাতে লেখা নম্বর" need none. "প্রশ্নপত্র (অনলাইন)" needs an Effy Tech teacher account (only teachers listed in `qs_teachers`). "আমি ছাত্র" (student mode, screen "ছাত্র লগইন") needs a Shifat's Tales student account (email or student ID, PR #16) plus the centre code SHIFAT or the site address (PR #17). The centre code is checked at `https://www.effytechbd.com/api/omr/centre/{CODE}` (list in Effy-Tech `src/lib/omr/centres.js`: SHIFAT = shifatstales.com, BASICMATH = basicmathkhl.com; Effy-Tech PR #142), so that route must be live for the reviewer. The "Shifat's Tale" tab pairs with a code shown on the website, which reviewers cannot get. Reviewers cannot create accounts, so the owner makes the two test accounts and types the email and password only into Play Console. The declaration checkbox ("Sign in details ... provide full access ...") is the owner's to tick or leave.

Set 1, Name `Teacher account` (438 characters):

```
Most of the app needs no sign-in: the "OMR শিট" (OMR sheet) and "হাতে লেখা নম্বর" (Handwritten marks) tabs scan printed sheets offline. Teacher login: open the "প্রশ্নপত্র (অনলাইন)" (Question papers online) tab, tap "লগইন" (Login), type the email and password above into "ইমেইল" (Email) and "পাসওয়ার্ড" (Password), tap "লগইন". The "Shifat's Tale" tab pairs only with partner coaching centres' websites, using a code shown to their staff.
```

Set 2, Name `Student account` (423 characters; since PR #16/#17 the field takes a centre code, and SHIFAT is Shifat's Tales):

```
Student mode: on the home screen tap "আমি ছাত্র" (I am a student). In "কোচিংয়ের কোড বা ওয়েবসাইট" (Centre code or website) type SHIFAT, in "ইমেইল বা স্টুডেন্ট আইডি" (Email or student ID) type the email above, in "পাসওয়ার্ড" (Password) the password, then tap "লগইন" (Login) and "হ্যাঁ" (Yes) to confirm the centre. "সেলফ পরীক্ষা" (Self exams) then lists practice exams. Scanning one needs its printed sheet with a QR code.
```

### Play Console answers (from the code; the owner reads and submits each form, since submitting is their declaration)

| Form | Answer |
| --- | --- |
| Privacy policy | https://www.effytechbd.com/projects/effy-edu-omr-scanner/privacy-policy |
| Ads | No ads |
| Content rating | Owner's email; category "Reference, News, or Educational" (or "All other app types"); No to violence, sexual content, gambling and the rest |
| Target audience | 13-15, 16-17, 18 and over (not under 13, which adds the Families policy) |
| News app | No |
| Advertising ID | Yes (Meta SDK and Firebase Analytics), purpose Analytics |
| Government, financial features, health | None |

Data safety: collects data Yes; encrypted in transit Yes (HTTPS); no account creation in the app (it signs in with website accounts); deletion by request through the contact on the privacy page. Photos are not declared: camera images are processed on the phone and never uploaded.

| Data type | Collected | Shared | Why |
| --- | --- | --- | --- |
| Personal info > Email address | Yes | No | Account management, App functionality |
| Personal info > User IDs (student ID for sign-in, since PR #16) | Yes | No | Account management, App functionality |
| App activity > Other user-generated content (scan results, marks) | Yes | No | App functionality |
| App activity > App interactions | Yes | Yes (Meta) | Analytics |
| App info and performance > Crash logs, Diagnostics | Yes | No | Analytics |
| Device or other IDs | Yes | Yes (Meta) | Analytics, Advertising or marketing |

A typed centre code goes to effytechbd.com on its own (no personal data) and needs no Data safety row. If new data is ever sent anywhere, update the privacy page and this form first. The privacy page lines for student ID and centre codes: Effy-Tech PR #146.

Store listing (Grow users > Store presence > Main store listing; Bengali first, then add English en-US under Store settings > Manage translations):

- Bengali short description: ফোনের ক্যামেরায় OMR শিট স্ক্যান করে সাথে সাথে নম্বর, ফলাফল Excel-এ।
- Bengali full description: OMR স্ক্যানার দিয়ে শিক্ষকরা ফোনের ক্যামেরাতেই MCQ পরীক্ষার OMR শিট দেখে নম্বর দিতে পারেন। আলাদা মেশিন বা স্ক্যানার লাগে না। যা যা করা যায়: অফলাইনে পরীক্ষা বানিয়ে উত্তরমালা দেওয়া, তারপর একটার পর একটা শিট স্ক্যান; রোল আর প্রাপ্ত নম্বর সাথে সাথে দেখা, শেষে Excel ফাইল; হাতে লেখা রোল আর নম্বরের খাতা স্ক্যান করে তালিকা বানানো; Shifat's Tale সাইটের সাথে QR দিয়ে জোড়া লাগিয়ে প্রশ্নপত্রের উত্তর আর CQ খাতার নম্বর সরাসরি সাইটে পাঠানো; ছাত্র মোডে নিজে নিজে পরীক্ষা দিয়ে ফলাফল দেখা। ক্যামেরার ছবি ফোনেই প্রক্রিয়া হয়, কোথাও আপলোড হয় না। নতুন আপডেট এলে অ্যাপ নিজেই জানাবে।
- English short description: Scan OMR answer sheets with your phone camera and get marks instantly.
- English full description: OMR Scanner lets teachers mark MCQ answer sheets with just a phone camera. No scanner or special machine needed. Create an exam offline, set the answer key, then scan sheets one after another; see roll and marks right away, export results to Excel; scan handwritten roll and marks sheets into a list; pair with the Shifat's Tale website by QR to send answers and CQ marks straight to the site; student mode for self exams. Camera photos are processed on the phone and never uploaded. The app tells you when an update is ready.
- Category Education. Icon 512x512 and feature graphic 1024x500: `tool/brand/make_icons.py` (copies in the project's shared files under `play-store/`). Phone screenshots: 2 or more, 4-6 is better, taken by the owner on their phone with demo data (home, making an exam, scanning, results, pairing, student mode). Contact email is shown publicly on Play; which one is the owner's choice.

### Remaining steps, in order

1. App access: the owner makes the test teacher and student accounts, then adds the two sign-in sets above.
2. The rest of App content and the store listing (answers above).
3. Build 1.0.42 with the Supabase values, run the keytool check, install the APK once on the owner's phone to confirm the online tab signs in.
4. Test and release > Testing > Closed testing > "Closed testing - Alpha": countries (Bangladesh, more if wanted), testers (an email list or Google Group with more than 12 people; the Roktosetu list can be reused), Create new release with Play App Signing (Google-generated key), upload the 1.0.42 `.aab`, release notes (one Bengali line such as "প্রথম টেস্ট সংস্করণ"), Next > Save > Send for review. Sending for review is the owner's step.
5. After review passes (the first one can take days), copy the opt-in link from the Testers tab and send it to testers; they tap "Become a tester" and install from Play. The 14 days count from the day 12 testers are opted in; testers really using the app and giving feedback helps the production application.
6. Meta: developers.facebook.com > Create app (linked to the business account that will run ads), privacy policy URL as above, Add platform > Android with package `com.effytech.omrscanner` and class `com.effytech.omrscanner.MainActivity` (no Facebook login, so key hashes can stay empty). Put the App ID and Client Token into `android\key.properties` as `metaAppId` and `metaClientToken`, and build with `--dart-define=META_ENABLED=true`. Switch the Meta app to Live before running ads. Events sent: Meta's own app open plus `exam_created`, `sheet_scanned`, `site_paired`, `student_signed_in`, `self_exam_submitted`, `app_update_accepted` (no names, rolls, marks or emails).
7. Firebase: console.firebase.google.com > Create a project (Analytics on) > add Android app `com.effytech.omrscanner` > download `google-services.json` into `android\app\` on the PC (git-ignored) > enable Crashlytics. The next build includes Analytics and Crashlytics automatically.
8. Every later update: raise the build number, build the AAB, keytool check, upload to the same closed-testing track. Installed testers see the in-app update prompt (only for installs from Play). Play's update priority can't be set by a hand upload in the Console, so the "required update" dialog (priority 4-5) needs the Play Developer API; without it every update shows the normal prompt with "পরে".
9. After 14 days with 12+ testers: Dashboard > Apply for production, answer Play's questions about the test, then release to production.
10. Not tested on a phone yet: the in-app update prompt, Meta events reaching Events Manager, Crashlytics reports, and the whole app with real printed paper.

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

- `POST /api/omr/v1/student/login { login, email?, password, deviceName }` (`login` = site email or student ID; `email` is also sent when it is an email, for websites without ID sign-in), `GET /student/me`, `POST /student/logout`.
- `GET /student/self-exams`, `GET /student/self-exams/:id` (the sheet's QR is `<origin>/student/self-exams/<id>`), `POST /student/self-exams/:id/attempts { clientId, answers }` (0-3 = ক-ঘ, -1 blank, -2 more than one; the site marks it and returns right answers), `GET /student/attempts/:id`.
- The answer key never comes to the phone; marking is on the server.

## Shared contracts with the website (change both repos together)

| App file | Website file | Version |
| --- | --- | --- |
| `lib/core/sheet_layout.dart` | `src/lib/omr/sheet-layout.ts` (line-for-line port) | `SheetConfig.layoutVersion` = `SHEET_LAYOUT_VERSION` = 1 |
| `lib/core/paper/code_strip.dart` | `src/lib/omr/code-strip.ts`, `src/features/question-sets/lib/scan.ts` | 32 cells: guard 1 0, 20-bit code, 2-bit set, CRC-6 (x^6 + x + 1), guard 0 1 |
| `lib/core/paper/paper_layout.dart` | `src/features/question-sets/lib/scan.ts` | |
| `lib/core/centre_code.dart` | Effy-Tech repo: `src/lib/omr/centres.js`, `src/app/api/omr/centre/[code]/route.js` | Centre codes (2026-12-24): `GET https://www.effytechbd.com/api/omr/centre/{CODE}` → `{ok, centre:{code,name,site}}`; manual pairing and Student login accept a code or an address; the QR path is unchanged |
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
- Google Play: see "Play Store release" for what is done and what is left. The old Claude Doc guide ("OMR স্ক্যানার: Google Play-তে তোলার গাইড") still names the old package and privacy URL and the abandoned GitHub upload; this file replaces it.
- Phones that had the APK from adb must uninstall it once before installing from Play (Play re-signs with Google's key); local data on the phone is lost then.

## For other projects that want to use this app

- Any website can work with the "Shifat's Tale" tab by serving the same `/api/omr/v1` contract (pair, me, exams, scans, cq-exams, cq-scans) and printing sheets with the same layout files. The app only needs the site's https address. A future multi-center version (Musa sir's coaching center, then a SaaS) is planned on the website side with an `org_id` per center; the app side would stay one tab talking to one site per pairing.
- To read sheets inside another Dart / Flutter project, copy `lib/core/` (pure Dart, no Flutter imports) together with the digit model asset.
- The offline modes ("OMR শিট", "হাতে লেখা নম্বর") need no server at all and export Excel / PDF through the share sheet.
