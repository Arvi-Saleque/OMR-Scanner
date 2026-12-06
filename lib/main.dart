import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'ui/screens/home_screen.dart';
import 'ui/text_rasterizer.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  runApp(const OmrApp());
}

class OmrApp extends StatelessWidget {
  const OmrApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'OMR স্ক্যানার',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          colorSchemeSeed: const Color(0xFFD6336C),
          fontFamily: banglaFontFamily,
        ),
        home: const HomeScreen(),
      );
}
