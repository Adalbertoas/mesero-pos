import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:mesero_pos/api.dart';

Map<String, dynamic> ordenJson({String estado = 'ocupada', Object? factura}) => {
  'id': 1791387492847534,
  'numero': 4,
  'tipo': 'mesa',
  'etiqueta': 'Mesa 4',
  'estado': estado,
  'total': 799,
  'orden': 12,
  'meseraId': 7,
  'meseraNombre': 'Cristina',
  'abiertaEn': '2026-10-07T20:35:00.000Z',
  'factura': factura,
  'totales': {'subtotal': 720, 'descuento': 20, 'itbis': 99, 'total': 799},
  'puestos': [
    {
      'id': 401,
      'nombre': 'Puesto 1',
      'lineas': [
        {'indice': 0, 'nombre': 'Presidente', 'precio': 150, 'cantidad': 2, 'nota': '', 'importe': 300, 'descuento': 20},
        {'indice': 1, 'nombre': 'Mojito', 'precio': 250, 'cantidad': 1, 'nota': 'Sin hielo', 'importe': 250, 'descuento': 0},
      ],
    },
  ],
};

void main() {
  test('La orden se lee con los totales del servidor', () {
    final o = Orden.fromJson(ordenJson());
    expect(o.mesa.id, 1791387492847534); // los ids son marcas de tiempo largas
    expect(o.mesa.etiqueta, 'Mesa 4');
    expect(o.mesa.meseraNombre, 'Cristina');
    expect(o.subtotal, 700); // ya con el descuento de linea
    expect(o.itbis, 99);
    expect(o.total, 799);
    expect(o.tieneEnviado, isTrue);
    expect(o.pendienteDeCobro, isFalse);
    expect(o.facturada, isFalse);
    expect(o.puestos.single.lineas.first.neto, 280);
    expect(o.puestos.single.lineas.last.nota, 'Sin hielo');
    expect(Orden.fromJson(ordenJson(estado: 'pendiente_cobro', factura: {'total': 799})).pendienteDeCobro, isTrue);
  });

  test('Una mesa libre o recien pagada cuenta como libre; un cliente sin mesa se reconoce', () {
    MesaPos m(String estado, [String tipo = 'mesa']) =>
        MesaPos.fromJson({'id': 1, 'tipo': tipo, 'etiqueta': 'X', 'estado': estado, 'total': 0});
    expect(m('libre').libre, isTrue);
    expect(m('pagada').libre, isTrue);
    expect(m('ocupada').libre, isFalse);
    expect(m('ocupada', 'cliente').esCliente, isTrue);
    expect(m('ocupada').orden, isNull);
  });

  test('Lo que se envia no lleva precios: solo producto, cantidad y nota', () async {
    late Map<String, dynamic> enviado;
    final api = Barsistem(
      client: MockClient((req) async {
        expect(req.url.path, '/api/pos/enviar');
        enviado = jsonDecode(req.body) as Map<String, dynamic>;
        return http.Response(jsonEncode({'ok': true, 'orden': ordenJson()}), 200);
      }),
    )..token = 't';
    const p = Producto(id: 9, nombre: 'Mojito', categoria: 'Tragos', precio: 250, itbis: true);
    final o = await api.enviar(5, 401, [Borrador(p, cantidad: 2, nota: 'Sin hielo')], reabrir: true);

    expect(o.total, 799);
    expect(enviado['mesaId'], 5);
    expect(enviado['clienteId'], 401);
    expect(enviado['reabrir'], isTrue);
    expect(enviado['lineas'], [
      {'productoId': 9, 'cantidad': 2, 'nota': 'Sin hielo'},
    ]);
    expect(req0(enviado).contains('precio'), isFalse);
  });

  test('Cancelar manda la linea tal como se ve, y el PIN del supervisor', () async {
    late Map<String, dynamic> cuerpo;
    final api = Barsistem(
      client: MockClient((req) async {
        cuerpo = jsonDecode(req.body) as Map<String, dynamic>;
        return http.Response(jsonEncode({'ok': true, 'orden': ordenJson()}), 200);
      }),
    )..token = 't';
    final l = Orden.fromJson(ordenJson()).puestos.single.lineas.last;
    await api.cancelar(5, 401, l, 1, '7391', 'Se equivoco');
    expect(cuerpo['indice'], 1);
    expect(cuerpo['cantidad'], 1);
    expect(cuerpo['pin'], '7391');
    expect(cuerpo['firma'], {'nombre': 'Mojito', 'precio': 250.0, 'cantidad': 1, 'nota': 'Sin hielo'});
  });

  test('Un rechazo trae su motivo y, si es un bloqueo, cuanto falta', () async {
    final api = Barsistem(
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({'error': 'Demasiados intentos.', 'codigo': 'bloqueado', 'segundos': 30}),
          429,
        ),
      ),
    );
    await expectLater(
      api.entrarConPin('1234'),
      throwsA(
        isA<ApiException>()
            .having((e) => e.code, 'code', 429)
            .having((e) => e.codigo, 'codigo', 'bloqueado')
            .having((e) => e.segundos, 'segundos', 30),
      ),
    );
    expect(api.loggedIn, isFalse);
  });

  test('El PIN abre sesion con el usuario, su rol y sus permisos', () async {
    final api = Barsistem(
      client: MockClient((req) async {
        expect(req.url.path, '/api/auth/pin');
        expect((jsonDecode(req.body) as Map)['pin'], '4826');
        return http.Response(
          jsonEncode({
            'token': 'abc',
            'usuario': {'id': 7, 'nombre': 'Cristina', 'rol': 'mesera', 'rolLabel': 'Mesera', 'permisosPos': ['pos.ordenar']},
          }),
          200,
        );
      }),
    );
    await api.entrarConPin('4826');
    expect(api.loggedIn, isTrue);
    expect(api.nombre, 'Cristina');
    expect(api.rol, 'Mesera');
    expect(api.puedeAutorizar, isFalse);
  });

  test('El estado trae mesas, catalogo y la configuracion del servidor', () async {
    final api = Barsistem(
      client: MockClient(
        (_) async => http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'usuario': {'id': 7, 'nombre': 'Cristina', 'rolLabel': 'Mesera', 'permisosPos': ['pos.ordenar']},
              'config': {'moneda': 'RD\$', 'itbisPct': 18, 'inactividadSeg': 45},
              'categorias': ['Cervezas', 'Tragos'],
              'productos': [
                {'id': 1, 'nombre': 'Presidente', 'categoria': 'Cervezas', 'precio': 150, 'itbis': true, 'agotado': true},
              ],
              'mesas': [
                {'id': 1, 'tipo': 'cliente', 'etiqueta': 'Juan Pérez', 'estado': 'ocupada', 'total': 354},
              ],
            }),
          ),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        ),
      ),
    )..token = 't';
    final e = await api.estado();
    expect(api.itbisRate, closeTo(.18, 1e-9));
    expect(api.inactividadSeg, 45);
    expect(e.categorias, ['Cervezas', 'Tragos']);
    expect(e.productos.single.agotado, isTrue);
    expect(e.mesas.single.etiqueta, 'Juan Pérez');
    expect(e.mesas.single.esCliente, isTrue);
  });

  test('El borrador es de cada empleada y de cada mesa', () {
    final api = Barsistem(client: MockClient((_) async => http.Response('{}', 200)));
    const p = Producto(id: 1, nombre: 'Presidente', categoria: 'Cervezas', precio: 150, itbis: true);
    api.usuario = {'id': 7};
    api.borradorDe(4).add(Borrador(p, cantidad: 2));
    expect(api.tieneBorrador(4), isTrue);
    expect(api.tieneBorrador(5), isFalse);
    expect(api.borradorDe(4).single.neto, 300);
    expect(api.borradorDe(4).single.itbisCon(.18), closeTo(54, 1e-9));

    // Entra otra mesera en el mismo equipo: no ve lo de la anterior.
    api.usuario = {'id': 8};
    expect(api.tieneBorrador(4), isFalse);
    // Y al volver la primera, lo suyo sigue ahi.
    api.usuario = {'id': 7};
    expect(api.borradorDe(4).single.cantidad, 2);
  });
}

String req0(Map<String, dynamic> m) => jsonEncode(m);
