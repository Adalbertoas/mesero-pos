import 'package:flutter_test/flutter_test.dart';

import 'package:mesero_pos/main.dart';

void main() {
  testWidgets('Pide usuario y contraseña antes de entrar', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const BarApp());

    expect(find.text('Iniciar sesión'), findsOneWidget);

    await tester.ensureVisible(find.text('ENTRAR'));
    await tester.tap(find.text('ENTRAR'));
    await tester.pump();

    expect(find.text('Escribe tu usuario y contraseña'), findsOneWidget);
  });

  testWidgets('Sin sesión, la inactividad no cambia de pantalla', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const BarApp());

    await tester.pump(const Duration(seconds: idleSeconds + 1));

    expect(find.text('Iniciar sesión'), findsOneWidget);
  });
}
