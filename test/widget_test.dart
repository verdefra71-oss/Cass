import 'package:flutter_test/flutter_test.dart';
import 'package:gestione_familiare/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Gestione Familiare starts', (tester) async {
    SharedPreferences.setMockInitialValues({'movimenti': '[]'});
    await tester.pumpWidget(const GestioneFamiliareApp());
    await tester.pumpAndSettle();
    expect(find.text('Gestione Familiare'), findsOneWidget);
  });
}
