import 'dart:async';

import 'package:facebook_app_events/facebook_app_events.dart';
import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';

import '../app_build.dart';

/// Usage numbers and crash reports for the Play Store build.
///
/// - Firebase Analytics + Crashlytics: on only when the build had a
///   google-services.json (CI writes it from the GOOGLE_SERVICES_JSON
///   secret). Without it [init] quietly leaves Firebase off.
/// - Meta (Facebook) app events: on only when the build had the Meta app ID
///   and client token (`--dart-define=META_ENABLED=true`). Installs and app
///   opens are logged by the Meta SDK itself; [event] adds a few of our own
///   so ads can be measured against real use.
///
/// Never send names, rolls, marks, answers, emails, site addresses or
/// photos here: only event names and small counts / mode names.
class Analytics {
  Analytics._();

  static const bool metaEnabled = bool.fromEnvironment('META_ENABLED');

  static bool _firebase = false;
  static FacebookAppEvents? _meta;

  /// Call once in main() before runApp. Never throws.
  static Future<void> init() async {
    if (metaEnabled) _meta = FacebookAppEvents();
    if (kIsWeb) return;
    try {
      await Firebase.initializeApp();
      _firebase = true;
    } catch (_) {
      return; // no google-services.json in this build
    }
    try {
      final crashlytics = FirebaseCrashlytics.instance;
      await crashlytics.setCrashlyticsCollectionEnabled(!kDebugMode);
      await crashlytics.setCustomKey('build', appBuild);
      final previous = FlutterError.onError;
      FlutterError.onError = (details) {
        crashlytics.recordFlutterFatalError(details);
        previous?.call(details);
      };
      PlatformDispatcher.instance.onError = (error, stack) {
        crashlytics.recordError(error, stack, fatal: true);
        return true;
      };
      await FirebaseAnalytics.instance.setAnalyticsCollectionEnabled(!kDebugMode);
    } catch (_) {
      // Analytics must never stop the app.
    }
  }

  /// Logs one usage event to Firebase and Meta (whichever are on).
  /// [name]: lower_snake_case, at most 40 characters. [params]: only
  /// strings and numbers, nothing about a person.
  static void event(String name, [Map<String, Object>? params]) {
    if (_firebase) {
      unawaited(FirebaseAnalytics.instance.logEvent(name: name, parameters: params).catchError((_) {}));
    }
    final meta = _meta;
    if (meta != null) {
      unawaited(meta.logEvent(name: name, parameters: params).catchError((_) {}));
    }
  }

  /// A caught error worth seeing in Crashlytics (the app carried on).
  static void recordError(Object error, StackTrace stack, {String? reason}) {
    if (!_firebase) return;
    unawaited(FirebaseCrashlytics.instance.recordError(error, stack, reason: reason).catchError((_) {}));
  }
}
