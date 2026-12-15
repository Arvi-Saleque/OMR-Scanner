import 'dart:async';
import 'dart:io';

import 'package:in_app_update/in_app_update.dart';
import 'package:material_ui/material_ui.dart';

import 'analytics.dart';

/// Tells people with the Play Store copy of the app that a newer version is
/// out, using Google Play's In-App Updates.
///
/// Checked when the app starts and again when it comes back to the front
/// (at most every 6 hours). Only works for installs from Google Play: on an
/// APK installed by hand (adb) Play answers with an error, which is ignored.
///
/// Update priority (0-5) is set per release by CI (`PLAY_UPDATE_PRIORITY`):
/// 4 or 5 = the update is required (no "পরে" button); lower = optional.
class AppUpdateGate extends StatefulWidget {
  const AppUpdateGate({super.key, required this.child});

  final Widget child;

  @override
  State<AppUpdateGate> createState() => _AppUpdateGateState();
}

class _AppUpdateGateState extends State<AppUpdateGate> with WidgetsBindingObserver {
  static const _recheckAfter = Duration(hours: 6);

  DateTime? _lastCheck;
  bool _busy = false;
  StreamSubscription<InstallStatus>? _installSub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _installSub?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    final last = _lastCheck;
    if (last == null || DateTime.now().difference(last) > _recheckAfter) _check();
  }

  Future<void> _check() async {
    if (_busy || !Platform.isAndroid) return;
    _busy = true;
    _lastCheck = DateTime.now();
    try {
      final info = await InAppUpdate.checkForUpdate();
      if (!mounted) return;
      if (info.installStatus == InstallStatus.downloaded) {
        _askToRestart();
        return;
      }
      if (info.updateAvailability == UpdateAvailability.developerTriggeredUpdateInProgress) {
        await InAppUpdate.performImmediateUpdate();
        return;
      }
      if (info.updateAvailability != UpdateAvailability.updateAvailable) return;
      final required = info.updatePriority >= 4;
      final go = await _askToUpdate(required: required);
      if (!mounted) return;
      if (go != true) return;
      Analytics.event('app_update_accepted', {'priority': info.updatePriority});
      if (info.immediateUpdateAllowed) {
        await InAppUpdate.performImmediateUpdate();
      } else if (info.flexibleUpdateAllowed) {
        _installSub ??= InAppUpdate.installUpdateListener.listen((s) {
          if (s == InstallStatus.downloaded && mounted) _askToRestart();
        });
        await InAppUpdate.startFlexibleUpdate();
      }
    } catch (_) {
      // Not installed from Play, no Play Store, offline: nothing to do.
    } finally {
      _busy = false;
    }
  }

  Future<bool?> _askToUpdate({required bool required}) => showDialog<bool>(
        context: context,
        barrierDismissible: !required,
        builder: (c) => PopScope(
          canPop: !required,
          child: AlertDialog(
            icon: const Icon(Icons.system_update_outlined),
            title: const Text('নতুন আপডেট এসেছে'),
            content: Text(required
                ? 'এই আপডেটটা জরুরি। অ্যাপ চালিয়ে যেতে আপডেট করে নিন।'
                : 'অ্যাপের নতুন ভার্সন Play Store-এ এসেছে। আপডেট করলে নতুন সুবিধা আর ঠিক করা সমস্যাগুলো পাবেন।'),
            actions: [
              if (!required) TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('পরে')),
              FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('আপডেট করুন')),
            ],
          ),
        ),
      );

  void _askToRestart() {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger.showSnackBar(SnackBar(
      duration: const Duration(days: 1),
      content: const Text('আপডেট নামানো শেষ। চালু করতে আবার খুলুন।'),
      action: SnackBarAction(label: 'এখনই', onPressed: () => InAppUpdate.completeFlexibleUpdate()),
    ));
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
