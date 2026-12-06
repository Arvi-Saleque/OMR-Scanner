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

## পরের ধাপ
- Phase 2: ক্যামেরা স্ক্রিন (চার কোণা দেখা গেলে অটো ছবি) + রিভিউ স্ক্রিন
- Phase 3: Exam তৈরি, answer key, রেজাল্ট লিস্ট, CSV/PDF export (drift/SQLite)
- Phase 4: Supabase sync
