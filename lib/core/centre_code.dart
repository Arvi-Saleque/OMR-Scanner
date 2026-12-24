/// Centre codes (2026-12-24): a teacher or Student types a short code such as
/// "BASICMATH" instead of the coaching centre's whole website address. The app
/// asks Effy Tech's website which site the code belongs to. The list lives in
/// the Effy-Tech repo, `src/lib/omr/centres.js`; that site answers
/// GET /api/omr/centre/{code} with {"ok":true,"centre":{"code","name","site"}}.
library;

/// The only place the app asks about centre codes.
const centreLookupHost = 'www.effytechbd.com';

class Centre {
  final String code;
  final String name;
  final String site;
  const Centre(this.code, this.name, this.site);

  String get host => Uri.parse(site).host;
}

/// "basic-math" -> "BASICMATH"; null when the text is an address, not a code.
/// A website address always has a dot or "://"; a code never does.
String? centreCodeOf(String input) {
  final s = input.trim();
  if (s.isEmpty || s.contains('.') || s.contains('/') || s.contains(':')) return null;
  final code = s.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
  return RegExp(r'^[A-Z0-9]{3,16}$').hasMatch(code) ? code : null;
}

/// The centre in a lookup answer, or null if the answer is not one the app
/// can trust: it must name the code asked for and a plain https site.
Centre? parseCentreAnswer(String code, Map<String, dynamic> json) {
  if (json['ok'] != true || json['centre'] is! Map) return null;
  final c = (json['centre'] as Map).cast<String, dynamic>();
  final name = c['name'], site = c['site'];
  if (c['code'] != code || name is! String || name.trim().isEmpty || site is! String) return null;
  final u = Uri.tryParse(site);
  if (u == null || u.scheme != 'https' || u.host.isEmpty || u.userInfo.isNotEmpty || (u.path.isNotEmpty && u.path != '/') || u.hasQuery || u.hasFragment) return null;
  return Centre(code, name.trim(), Uri(scheme: 'https', host: u.host).toString());
}
