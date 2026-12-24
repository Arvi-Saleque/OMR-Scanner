import 'package:material_ui/material_ui.dart';

import '../../core/centre_code.dart';
import '../../services/centre_lookup.dart';

/// The website address to use for what the person typed: the address itself,
/// or, for a centre code such as "BASICMATH", that centre's site once they
/// confirm its name. Null when they say it is not their centre.
/// Throws [CentreLookupException] when the code cannot be checked.
Future<String?> resolveSiteInput(BuildContext context, String input) async {
  final code = centreCodeOf(input);
  if (code == null) return input;
  final centre = await lookupCentre(code);
  if (!context.mounted) return null;
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(centre.name),
      content: Text('${centre.host}\n\nএই কোচিংয়ের সাথে যুক্ত হবেন?'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('না')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('হ্যাঁ')),
      ],
    ),
  );
  return ok == true ? centre.site : null;
}
