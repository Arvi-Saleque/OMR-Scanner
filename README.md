# OMR স্ক্যানার (Flutter)

ফ্রি, অফলাইন MCQ উত্তরপত্র (OMR) স্ক্যানার। শিক্ষক শিট প্রিন্ট করবেন, শিক্ষার্থী শুধু বৃত্ত ভরাট করবে, ফোনের ক্যামেরা দিয়ে স্ক্যান করে নম্বর।

## Phase 1 এ যা আছে
- `lib/core/sheet_config.dart`: পরীক্ষার সেটিং (প্রশ্ন সংখ্যা, রোল ডিজিট, বিষয় কোড, সেট), QR payload
- `lib/core/sheet_layout.dart`: শিটের সব মাপ (mm)। প্রিন্ট আর স্ক্যান দুটোই এই এক জায়গা থেকে
- `lib/core/sheet_pdf.dart` + `lib/ui/text_rasterizer.dart`: A4 PDF শিট। বাংলা লেখা Flutter দিয়ে render হয় যাতে যুক্তাক্ষর ঠিক থাকে
- `lib/core/scan/`: স্ক্যানার, পুরোটা pure Dart (OpenCV লাগে না, APK হালকা)
  - `marker_detector.dart`: চার কোণার কালো বর্গ খোঁজা
  - `homography.dart`: ছবি সোজা করা (perspective warp)
  - `bubble_reader.dart`: timing mark দিয়ে প্রতি সারির উচ্চতা ঠিক করা, প্রতিটা গ্রুপ ±1.5mm local search, বৃত্তে কালির পরিমাণ মাপা, blank / multiple / uncertain চিহ্নিত করা
  - `omr_scanner.dart`: পুরো pipeline, উল্টো বা আড়াআড়ি ছবিও নিজে ঘুরিয়ে নেয়
- `lib/core/grading.dart`: answer key দিয়ে নম্বর (সেট অনুযায়ী, ঐচ্ছিক negative marking)

## চালানো
```
flutter pub get
flutter run                       # ফোনে: প্রশ্ন সংখ্যা বেছে শিট প্রিন্ট
flutter test                      # unit tests
dart run tool/make_sheet.dart sheet.pdf 40
```

## Scanner test (নকল ফোন-ছবি)
```
dart run tool/make_sheet.dart /tmp/s.pdf 40 && dart run tool/dump_layout.dart 40 > /tmp/l.json
python3 -I tool/synth/gen_photos.py /tmp/s.pdf /tmp/l.json /tmp/photos [N]
OMR_PHOTOS=/tmp/photos OMR_DEBUG_OUT=/tmp/dbg flutter test test/scanner_test.dart
```
(Python: opencv-python-headless, numpy, pymupdf)

## Phase 2 এ যা আছে
- পরীক্ষা তৈরি (প্রশ্ন সংখ্যা, সেট, রোলের ঘর), শিট প্রিন্ট, সেট অনুযায়ী সঠিক উত্তর দেওয়া
- ক্যামেরা স্ক্রিন: live frame এ চার কোণা খোঁজে, ৩ frame স্থির থাকলে নিজেই ছবি তোলে (বা হাতে বোতাম)
- রিভিউ স্ক্রিন: সোজা করা শিট, সবুজ = গণনা, কমলা = দেখে দিতে হবে; রোল/সেট ঠিক করা, সন্দেহজনক প্রশ্নে ক/খ/গ/ঘ/বাতিল বেছে দেওয়া, সাথে সাথে নম্বর

## Phase 3 এ যা আছে
- পরীক্ষা, answer key, রেজাল্ট ফোনে JSON ফাইলে সেভ হয় (app বন্ধ করলেও থাকে)
- রেজাল্ট রোল অনুযায়ী সাজানো; answer key পরে বদলালে সবার নম্বর আবার হিসাব হয়
- Excel (.xlsx: নম্বর + প্রতিটা প্রশ্নের উত্তর + answer key শিট) আর PDF ফলাফল, share sheet দিয়ে WhatsApp/Drive/Files এ
- ফলাফলে লম্বা চাপ দিলে মুছে ফেলা যায়, মেনু থেকে পরীক্ষা মোছা যায়

## APK
প্রতি push এ GitHub Actions APK বানায়: repo → Actions → Build APK → সর্বশেষ run → `omr-scanner-apk`। বেশিরভাগ ফোনে `app-arm64-v8a-release.apk`।

## Phase 4: প্রশ্নপত্রেই উত্তর (Effy Tech ওয়েবসাইটের সাথে)
শিক্ষক ওয়েবসাইটের প্রশ্ন সেট জেনারেটরে সেট বানিয়ে "সংরক্ষণ করো ও PDF নাও" চাপেন। ছাত্ররা প্রশ্নপত্রেই ক খ গ ঘ ভরাট করে আর উপরের তিন ঘরে রোল লেখে। অ্যাপে "প্রশ্নপত্র (অনলাইন)" ট্যাবে একই অ্যাকাউন্টে লগইন করে পরীক্ষা বেছে স্ক্যান করলে রেজাল্ট ওয়েবসাইটে চলে যায়।
- `lib/core/paper/`: প্রশ্নপত্র পড়া, পুরোটা pure Dart
  - `paper_layout.dart`: ওয়েবসাইটের রাখা পাতার মাপ (`qs_exam_sets.layout`, mm)
  - `code_strip.dart`: নিচের কোড স্ট্রিপ (পরীক্ষা কোড + সেট + CRC-6), ওয়েবসাইটের `scan.ts` এর মতোই
  - `paper_scanner.dart`: চার কোণা → স্ট্রিপ দেখে কোন দিক উপরে আর কোন সেট → পাতা সোজা → প্রতিটা ঘরে ছাপা কালির বাইরে কতটা কালি (blur এ না বদলানো গড় darkness) → board rule
  - `digit_reader.dart`: হাতে লেখা রোলের অঙ্ক, ছোট CNN (`assets/models/digits_cnn.bin`, `tool/digits/train.py` দিয়ে MNIST এ trained)। নিশ্চিত না হলে "রোল ভালোমতো পড়া যায়নি" দেখিয়ে শিক্ষককে টাইপ করতে বলে
- `lib/services/online_state.dart`: Supabase লগইন (শুধু `qs_teachers` এ থাকা শিক্ষক), পরীক্ষা নামিয়ে ফোনে রাখা (অফলাইনেও স্ক্যান), রেজাল্ট আপলোড; নেট না থাকলে এক মিনিট পর পর নিজে থেকে আবার চেষ্টা
- OMR শিট মোড আগের মতোই "OMR শিট" ট্যাবে

Build এ দরকার (GitHub → Settings → Secrets → Actions): `SUPABASE_URL`, `SUPABASE_ANON_KEY` (ওয়েবসাইটের `NEXT_PUBLIC_SUPABASE_URL` / `NEXT_PUBLIC_SUPABASE_ANON_KEY` এর মানই)। হাতে: `flutter run --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=...`

নকল ফোন-ছবি দিয়ে টেস্ট:
```
python3 -I tool/synth/gen_paper_photos.py page.jpg sets.json SET CODE /path/to/mnist /tmp/pp [N]
PAPER_PHOTOS=/tmp/pp flutter test test/paper_scanner_test.dart test/paper_review_screen_test.dart
```
(page.jpg = ওয়েবসাইটের বানানো পাতা, sets.json = ওয়েবসাইটের সেভ করা সেট)

## Phase 5: Shifat's Tale ওয়েবসাইটের সাথে OMR শিট
শিক্ষক Shifat's Tale ওয়েবসাইটে পরীক্ষার "OMR sheet" পাতায় প্রশ্ন সংখ্যা, সেট, সঠিক উত্তর, নম্বর আর রোলের অঙ্ক (৩, ৪ বা ৫) দেন, সেখান থেকেই শিট প্রিন্ট হয়। অ্যাপের "Shifat's Tale" ট্যাবে ফোনটা একবার জোড়া লাগাতে হয় (ওয়েবসাইট → OMR Scanner → Pair a phone এর কোড)। তারপর পরীক্ষা বেছে খাতা স্ক্যান করলে রোল মিলিয়ে নম্বর ওয়েবসাইটের রেজাল্টে চলে যায়; রোল না মিললে ওয়েবসাইটে ছাত্র বেছে দিতে হয়।
- অ্যাপ ওয়েবসাইটের ডাটাবেসে সরাসরি যায় না, শুধু `/api/omr/v1` (pair, exams, scans) ডাকে, জোড়া লাগানোর সময় পাওয়া device token দিয়ে। Token শুধু এই ফোনের ফাইলে থাকে; ওয়েবসাইটে ফোন সরিয়ে দিলে আর কাজ করে না।
- `lib/models/site_exam.dart`: ওয়েবসাইটের পরীক্ষা → `SheetConfig` (বিষয় কোড নেই, এক সেট হলে সেট কোডও নেই), ওয়েবসাইটের মতোই নম্বর হিসাব
- `lib/services/site_state.dart`: জোড়া লাগানো, পরীক্ষা নামানো (অফলাইনেও স্ক্যান), খাতা পাঠানো। প্রতিটা খাতার নিজের id থাকে, তাই আবার পাঠালেও দুবার গোনা হয় না; নেট না থাকলে এক মিনিট পর পর আবার চেষ্টা
- শিটের মাপ ওয়েবসাইটের `src/lib/omr/sheet-layout.ts` এ এই অ্যাপের `sheet_layout.dart` এর হুবহু অনুবাদ। `sheet_layout.dart` বদলালে `SheetConfig.layoutVersion` আর ওয়েবসাইটের ফাইল দুটোই বদলাতে হবে।

## Phase 6: হাতে লেখা রোল আর নম্বর → Excel
যেকোনো খাতায় একটা ছোট স্টিকার (৯৯ × ৩৮ মিমি): উপরে ৬ ঘরে রোল (ছাত্র লেখে), নিচে ৩ ঘরে প্রাপ্ত নম্বর (শিক্ষক লেখেন), ইংরেজি অঙ্কে, এক ঘরে একটা। ছাত্রের তালিকা লাগে না। অ্যাপের "হাতে লেখা নম্বর" ট্যাবে পরীক্ষা খুলে (নাম, চাইলে পূর্ণমান) স্টিকার স্ক্যান করলে প্রতিটা খাতার রোল আর নম্বর জমা হয়, একবারে Excel ফাইল পাঠানো যায়।
- স্টিকার প্রিন্ট: পরীক্ষার মেনু → A4 এ ১৪টা (২ × ৭ লেবেল শিটের মাপে, সাধারণ কাগজে কাটার দাগসহ), বা একটা স্টিকারের PDF (খাতার কভার পাতায় বসানোর জন্য)
- `lib/core/sticker/`: পুরোটা pure Dart, অফলাইনে ফোনেই চলে
  - `sticker_layout.dart`: স্টিকারের মাপ। চার কোণায় কালো চিহ্ন, উপরে ৩২ ঘরের কোড স্ট্রিপ (প্রশ্নপত্রের স্ট্রিপের মতোই, CRC-6)। সাধারণ স্টিকারে কোড `0xFFFFF`, সেট ৩; Shifat's Tale পরীক্ষার স্টিকারে সেই পরীক্ষার CQ স্ট্রিপ কোড, সেট ১ (পরের ধাপ)। ঘরের দাগ হালকা ধূসর, যাতে কলমের কালি থেকে আলাদা থাকে
  - `sticker_scanner.dart`: চার কোণা → স্ট্রিপ দেখে কোন দিক উপরে → প্রতিটা ঘর ছবি থেকে সোজা করে কাটা (দাগের ১ মিমি বাইরে পর্যন্ত, যাতে দাগ ছাড়িয়ে যাওয়া অঙ্ক কাটা না পড়ে) → ছায়া সমান করা → `digit_reader.dart` এর CNN
  - `sticker_values.dart`: ঘর থেকে রোল/নম্বর, আর কোন অবস্থায় রাখা যাবে না (লাল ঘর, মাঝে ফাঁকা ঘর, পূর্ণমানের বেশি, একই রোল আবার)
- মিলিয়ে দেখার পাতা: প্রতিটা ঘরের ছবির নিচে পড়া অঙ্ক; অ্যাপ নিশ্চিত না হলে ঘর লাল, চাপ দিলে ০-৯ বা "ঘর ফাঁকা"। সব ঠিক না হওয়া পর্যন্ত "রাখুন" বন্ধ থাকে। একই রোল আবার এলে আগেরটা মুছে নতুনটা রাখা যায়
- সোজা করা স্টিকারের ছবি প্রতিটা খাতার সাথে ফোনে থাকে, তালিকা থেকে খুলে নম্বর বদলানো বা মোছা যায়
- রং আর মাপ `lib/ui/theme/` (UI কিটের token), নতুন স্ক্রিন শুধু token দিয়ে; আলো আর অন্ধকার দুই মোড

নকল ফোন-ছবি দিয়ে টেস্ট (MNIST এর test সেটের হাতের লেখা, যা মডেল শেখার সময় দেখেনি):
```
dart run tool/dump_sticker_layout.dart > /tmp/sticker.json
python3 -I tool/synth/gen_sticker_photos.py /tmp/sticker.json /path/to/mnist /tmp/st 200
STICKER_PHOTOS=/tmp/st flutter test test/sticker_test.dart
```
`test/fixtures/sticker_*.jpg` দুটো এই generator এর ছবি (অঙ্কগুলো MNIST থেকে)।

## Phase 7: Shifat's Tale CQ খাতা (বৃত্তের স্ট্রিপ আর পরীক্ষার স্টিকার)
ওয়েবসাইটে যে পরীক্ষায় CQ স্ট্রিপ চালু, সেগুলো "ওয়েবসাইট" ট্যাবে "CQ খাতা" অংশে আসে (`GET /api/omr/v1/cq-exams`; পুরোনো ওয়েবসাইট 404 দিলে অংশটা দেখায় না)। পরীক্ষা খুলে "খাতা স্ক্যান" চাপলে একই ক্যামেরায় দুটোই চলে:
- **CQ স্ট্রিপ** (ওয়েবসাইটের ছাপা, রোলের প্রতিটা অঙ্কে ০-৯ বৃত্ত, নম্বরের শতক/দশক/একক আর অর্ধেক): স্ট্রিপের কোড (সেট ০) দেখে মিলিয়ে নেয় এটা এই পরীক্ষার কিনা
- **এই পরীক্ষার স্টিকার** (Phase 6 এর স্টিকার, কোড স্ট্রিপে পরীক্ষার CQ কোড আর সেট ১; পরীক্ষার মেনু থেকে প্রিন্ট) বা সাধারণ স্টিকার
- `lib/core/cq/`: pure Dart, অফলাইনে
  - `cq_strip_layout.dart`: ওয়েবসাইট যে `layout` পাঠায় (website এর `cqStripScanLayout`)
  - `cq_strip_scanner.dart`: চার কোণা → কোড → প্রতিটা সারি ±১ মিমি সরিয়ে ছাপা বৃত্তের সাথে মেলানো → বৃত্তের ভেতরের কতটা কলমে কালো (ভেতরের ধূসর অঙ্ক কালোর সীমার নিচে থাকে)। একটা ভরাট আর সারিতে আর কোনো দাগ নেই হলে তবেই অঙ্ক; হালকা ভরাট, অর্ধেক ভরাট, দুইটা, বা ভরাটের পাশে টিক হলে সারিটা লাল
  - `cq_values.dart`: ওয়েবসাইটের নিয়মে নম্বর (শতক·১০০ + দশক·১০ + একক + ½, ফাঁকা ঘর ০, কিছুই ভরাট না থাকলে নম্বর নেই); CQ পূর্ণমানের বেশি হলে অ্যাপেই আটকায়, রোল ব্যাচে না থাকলে ওয়েবসাইট আটকে রাখে
- মিলিয়ে দেখার পাতা: প্রতিটা সারির ছবি (পাশের হাতে লেখা অঙ্কসহ) আর পড়া অঙ্ক; চাপ দিলে ০-৯ বা "কিছু ভরাট নেই"। স্টিকারে রোল পরীক্ষার রোলের অঙ্কের চেয়ে লম্বা হলে আটকায়
- স্ক্যান ফোনে জমা থাকে, `POST /api/omr/v1/cq-scans` এ ৫০টা করে যায়, না গেলে প্রতি মিনিটে আবার চেষ্টা

নকল ফোন-ছবি দিয়ে টেস্ট (`test/fixtures/cq_strip_layout_6.json` ওয়েবসাইটের `buildCqStripLayout` / `cqStripScanLayout` থেকে নেওয়া):
```
python3 -I tool/synth/gen_cq_strip_photos.py test/fixtures/cq_strip_layout_6.json assets/fonts/NotoSansBengali-Regular.ttf /path/to/mnist /tmp/cq 300
CQ_PHOTOS=/tmp/cq flutter test test/cq_strip_test.dart
```
