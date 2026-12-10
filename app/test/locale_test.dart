// The app speaks Indian English: date pickers type and show dates day first.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/test_app.dart';

void main() {
  testWidgets('dates in pickers are DD/MM/YYYY', (tester) async {
    await pumpOptiBook(tester);
    await tester.pumpAndSettle();
    final context = tester.element(find.byType(Scaffold).first);
    final l = MaterialLocalizations.of(context);
    expect(Localizations.localeOf(context).toString(), 'en_IN');
    expect(l.formatCompactDate(DateTime(1992, 3, 14)), '14/3/1992', reason: 'day first');
    expect(l.dateHelpText, 'dd/mm/yyyy', reason: 'the hint when typing a date in a picker');
    expect(l.parseCompactDate('14/03/1992'), DateTime(1992, 3, 14));
  });
}
