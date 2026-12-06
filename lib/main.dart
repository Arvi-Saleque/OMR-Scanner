import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import 'core/sheet_config.dart';
import 'core/sheet_layout.dart';
import 'core/sheet_pdf.dart';
import 'ui/text_rasterizer.dart';

void main() => runApp(const OmrApp());

class OmrApp extends StatelessWidget {
  const OmrApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'OMR স্ক্যানার',
        theme: ThemeData(
          colorSchemeSeed: const Color(0xFFD6336C),
          fontFamily: banglaFontFamily,
        ),
        home: const HomeScreen(),
      );
}

/// Phase 1 home: generate and print a sheet. Scanning UI comes in phase 2.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _questions = 40;

  Future<void> _printSheet() async {
    final config = SheetConfig(
      examId: 'DEMO01',
      institution: 'নমুনা উচ্চ বিদ্যালয়',
      examTitle: 'অর্ধবার্ষিক পরীক্ষা ২০২৬',
      subject: 'গণিত',
      className: 'দশম',
      questionCount: _questions,
    );
    final regular = pw.Font.ttf(await rootBundle.load('assets/fonts/NotoSansBengali-Regular.ttf'));
    final bold = pw.Font.ttf(await rootBundle.load('assets/fonts/NotoSansBengali-Bold.ttf'));
    await Printing.layoutPdf(
      name: 'omr-sheet',
      onLayout: (_) => buildSheetPdf(SheetLayout(config),
          regular: regular, bold: bold, rasterize: rasterizeLabel),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('OMR স্ক্যানার')),
        body: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('প্রশ্ন সংখ্যা: $_questions'),
              Slider(
                value: _questions.toDouble(),
                min: 5,
                max: SheetConfig.maxQuestions.toDouble(),
                divisions: 19,
                onChanged: (v) => setState(() => _questions = v.round()),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _printSheet,
                icon: const Icon(Icons.print),
                label: const Text('উত্তরপত্র প্রিন্ট করুন'),
              ),
            ],
          ),
        ),
      );
}
