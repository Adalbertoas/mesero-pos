import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:mesero_pos/api.dart';

Map<String, dynamic> mesaJson() => {
  'id': 5,
  'numero': 5,
  'tipo': 'mesa',
  'activa': false,
  'posicion': {'top': 260, 'left': 140},
  'clientes': [
    {'id': 501, 'nombre': '', 'consumido': [], 'pagos': []},
  ],
};

void main() {
  test('El precio del local gana al general y el ITBIS acepta 18 o true', () {
    final p = Product.fromJson({
      'id': 108,
      'nombre': 'CERVEZA',
      'categoria': 'Cervezas',
      'venta': 190.68,
      'itbis': 18,
      'stock': 0,
      'preciosPorSucursal': {'7': 200},
    }, 7);
    expect(p.price, 200);
    expect(p.itbis, isTrue);
    expect(p.outOfStock, isTrue);
    expect(
      Product.fromJson({'id': 1, 'venta': 190.68, 'itbis': true}, 9).price,
      190.68,
    );
  });

  test('Agregar junta con la línea existente y abre la mesa', () {
    final m = Mesa(5, mesaJson());
    final cerveza = Line('CERVEZA', 200, itbis: true);
    expect(m.agregar(501, [cerveza]), isTrue);
    expect(m.agregar(501, [Line('CERVEZA', 200, qty: 2, itbis: true)]), isTrue);

    final consumido = m.clientes.first['consumido'] as List;
    expect(consumido, hasLength(1));
    expect(consumido.first['cantidad'], 3);
    expect(m.raw['activa'], isTrue);
    expect(m.total(.18), closeTo(708, 1e-9));
  });

  test('Con abonos no junta, y un puesto que ya no existe se rechaza', () {
    final json = mesaJson();
    (json['clientes'] as List).first
      ..['consumido'] = <dynamic>[
        {'nombre': 'CERVEZA', 'precio': 200, 'cantidad': 1, 'itbis': true},
      ]
      ..['pagos'] = [
        {'monto': 100, 'metodoPago': 'efectivo'},
      ];
    final m = Mesa(5, json);
    expect(m.agregar(501, [Line('CERVEZA', 200, itbis: true)]), isTrue);
    expect(m.clientes.first['consumido'], hasLength(2));
    expect(m.agregar(999, [Line('CERVEZA', 200)]), isFalse);
  });

  test('Guardar manda solo la mesa cambiada, con el token', () async {
    late http.Request sent;
    final api = Barsistem(
      client: MockClient((r) async {
        sent = r;
        return http.Response('{}', 200);
      }),
    )..token = 'abc';
    final m = Mesa(5, mesaJson())..agregar(501, [Line('RON', 350)]);
    await api.guardarMesa(m);

    expect(sent.method, 'PATCH');
    expect(sent.url.path, '/api/mesas');
    expect(sent.headers['Authorization'], 'Bearer abc');
    final body = jsonDecode(sent.body) as Map<String, dynamic>;
    expect(body['eliminadas'], isEmpty);
    expect(body['cambiadas'].keys, ['5']);
    expect(body['cambiadas']['5']['posicion'], {'top': 260, 'left': 140});
    expect(body['cambiadas']['5']['clientes'][0]['consumido'][0], {
      'nombre': 'RON',
      'precio': 350.0,
      'cantidad': 1,
      'itbis': false,
      'descuentoTipo': 'ninguno',
      'descuentoValor': 0,
    });
  });

  test('Los errores del servidor llegan con su mensaje', () async {
    final api = Barsistem(
      client: MockClient(
        (_) async => http.Response.bytes(
          utf8.encode('{"error":"Sesion no valida o expirada."}'),
          401,
        ),
      ),
    );
    expect(
      api.mesas(),
      throwsA(
        isA<ApiException>()
            .having((e) => e.code, 'code', 401)
            .having(
              (e) => e.message,
              'message',
              'Sesion no valida o expirada.',
            ),
      ),
    );
  });
}
