import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'services/analytics.dart';
import 'services/app_state.dart';
import 'services/app_update.dart';
import 'services/hand_state.dart';
import 'services/online_state.dart';
import 'services/site_state.dart';
import 'services/student_state.dart';
import 'ui/screens/home_screen.dart';
import 'ui/theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  await Analytics.init();
  await AppState.instance.load();
  await OnlineState.instance.load();
  await SiteState.instance.load();
  await HandState.instance.load();
  await StudentState.instance.load();
  runApp(const OmrApp());
}

class OmrApp extends StatelessWidget {
  const OmrApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'OMR স্ক্যানার',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        home: const AppUpdateGate(child: HomeScreen()),
      );
}
