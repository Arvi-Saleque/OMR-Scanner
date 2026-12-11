import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'services/app_state.dart';
import 'services/online_state.dart';
import 'services/site_state.dart';
import 'ui/screens/home_screen.dart';
import 'ui/text_rasterizer.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  await AppState.instance.load();
  await OnlineState.instance.load();
  await SiteState.instance.load();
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
