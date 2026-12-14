import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';

/// A name for this phone on the website's phone list, from its maker and
/// model ("Samsung SM-A155F"). Empty when the phone doesn't say.
Future<String> defaultDeviceName() async {
  try {
    if (defaultTargetPlatform == TargetPlatform.android) {
      final a = await DeviceInfoPlugin().androidInfo;
      return phoneName(a.manufacturer, a.model);
    }
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      final i = await DeviceInfoPlugin().iosInfo;
      return i.name.trim().isNotEmpty ? i.name.trim() : i.model;
    }
  } catch (_) {
    // No name is fine: the teacher can type one.
  }
  return '';
}

/// "samsung" + "SM-A155F" -> "Samsung SM-A155F"; "Xiaomi" + "Xiaomi 13" -> "Xiaomi 13".
@visibleForTesting
String phoneName(String maker, String model) {
  final m = maker.trim();
  final mo = model.trim();
  if (mo.isEmpty) return m.isEmpty ? '' : _cap(m);
  if (m.isEmpty || mo.toLowerCase().startsWith(m.toLowerCase())) return mo;
  final name = '${_cap(m)} $mo';
  return name.length > 60 ? name.substring(0, 60) : name;
}

String _cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
