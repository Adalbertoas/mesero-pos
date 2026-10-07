import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mesero_pos/main.dart';

/// Deja que la app pregunte si el equipo esta activado. No se usa
/// pumpAndSettle: mientras pregunta hay un indicador girando, que nunca "asienta".
Future<void> arrancar(WidgetTester tester) async {
  // En las pruebas no hay almacen seguro del sistema: se simula vacio, que es
  // justo un equipo recien instalado.
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
    (_) async => null,
  );
  await tester.pumpWidget(const BarApp());
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  testWidgets('Un equipo sin activar no pide PIN: pide activarlo', (WidgetTester tester) async {
    await arrancar(tester);

    expect(find.text('Activar este equipo'), findsOneWidget);
    expect(find.byType(PinPad), findsNothing);

    await tester.ensureVisible(find.text('ACTIVAR ESTE EQUIPO'));
    await tester.tap(find.text('ACTIVAR ESTE EQUIPO'));
    await tester.pump();
    expect(find.text('Completa el nombre del equipo, el usuario y la contraseña'), findsOneWidget);
  });

  testWidgets('El teclado nunca muestra el PIN y solo deja entrar con 4 digitos', (WidgetTester tester) async {
    var pin = '';
    var entradas = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (c, set) => PinPad(pin: pin, onChanged: (v) => set(() => pin = v), onOk: () => entradas++),
          ),
        ),
      ),
    );

    for (final d in ['4', '8', '2']) {
      await tester.tap(find.widgetWithText(FilledButton, d));
      await tester.pump();
    }
    expect(pin, '482');
    expect(find.text('482'), findsNothing);
    expect(find.byKey(const ValueKey('punto-lleno-2')), findsOneWidget);

    // Con 3 digitos el boton de entrar no hace nada.
    await tester.tap(find.byIcon(Icons.check));
    await tester.pump();
    expect(entradas, 0);

    await tester.tap(find.widgetWithText(FilledButton, '6'));
    await tester.pump();
    await tester.tap(find.byIcon(Icons.check));
    expect(entradas, 1);

    await tester.tap(find.byIcon(Icons.backspace_outlined));
    await tester.pump();
    expect(pin, '482');
  });

  testWidgets('Sin sesión, la inactividad no cambia de pantalla', (WidgetTester tester) async {
    await arrancar(tester);

    await tester.pump(Duration(seconds: api.inactividadSeg + 1));

    expect(find.text('Activar este equipo'), findsOneWidget);
  });
}
