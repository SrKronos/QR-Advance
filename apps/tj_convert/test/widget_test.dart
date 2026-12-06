import 'package:flutter_test/flutter_test.dart';
import 'package:tj_convert/main.dart';

void main() {
  testWidgets('la pantalla inicial arranca con el selector de archivo', (tester) async {
    await tester.pumpWidget(const TjConvertApp());
    expect(find.text('TJ-CORE'), findsOneWidget);
    expect(find.text('Seleccionar archivo'), findsOneWidget);
  });
}
