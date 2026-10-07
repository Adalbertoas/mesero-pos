import 'dart:convert';
import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

const posApiUrl = String.fromEnvironment(
  'POS_API_URL',
  defaultValue: 'https://barsistem.aquinosr12.workers.dev',
);

class ApiException implements Exception {
  const ApiException(this.code, this.message);
  final int code;
  final String message;
  @override
  String toString() => message;
}

double _d(Object? v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
bool _truthy(Object? v) => v == true || (v is num && v > 0);

class Product {
  const Product({
    required this.id,
    required this.name,
    required this.category,
    required this.price,
    required this.itbis,
    this.ml = 0,
    this.outOfStock = false,
  });

  /// El precio es el propio del local si existe; si no, el general. Sin ITBIS.
  factory Product.fromJson(Map<String, dynamic> j, Object? sucursalId) {
    final propio = (j['preciosPorSucursal'] as Map?)?['$sucursalId'];
    final sinStock = j['sinStock'] == true;
    return Product(
      id: j['id'],
      name: '${j['nombre'] ?? ''}',
      category: '${j['categoria'] ?? ''}'.trim().isEmpty
          ? 'Sin categoria'
          : '${j['categoria']}'.trim(),
      price: propio != null ? _d(propio) : _d(j['venta']),
      itbis: _truthy(j['itbis']),
      ml: j['granel'] == true && !sinStock ? _d(j['contenidoMl']) : 0,
      outOfStock: !sinStock && _d(j['stock']) <= 0,
    );
  }
  final Object? id;
  final String name, category;
  final double price, ml;
  final bool itbis, outOfStock;
}

/// Una línea de consumo, con las mismas cuentas que hace la pantalla web.
class Line {
  Line(
    this.name,
    this.price, {
    this.qty = 1,
    this.itbis = false,
    this.ml = 0,
    this.discountType = 'ninguno',
    this.discountValue = 0,
  });
  factory Line.of(Product p) => Line(p.name, p.price, itbis: p.itbis, ml: p.ml);
  factory Line.fromJson(Map<String, dynamic> j) => Line(
    '${j['nombre'] ?? ''}',
    _d(j['precio']),
    qty: j['cantidad'] is num ? j['cantidad'] as num : 0,
    itbis: _truthy(j['itbis']),
    ml: _d(j['ml']),
    discountType: '${j['descuentoTipo'] ?? 'ninguno'}',
    discountValue: _d(j['descuentoValor']),
  );
  final String name, discountType;
  final double price, ml, discountValue;
  final bool itbis;
  num qty;

  double get base => price * qty;
  double get discount => switch (discountType) {
    'porcentaje' => min(base, base * discountValue / 100),
    'monto' => min(base, discountValue),
    _ => 0,
  };
  double get net => base - discount;
  double tax(double rate) => itbis ? net * rate : 0;

  Map<String, dynamic> toJson() => {
    'nombre': name,
    'precio': price,
    'cantidad': qty,
    if (ml > 0) 'ml': ml,
    'itbis': itbis,
    'descuentoTipo': 'ninguno',
    'descuentoValor': 0,
  };
}

/// Una mesa tal como la guarda el servidor. Se conserva el JSON original para
/// devolverlo intacto salvo lo que la app cambia.
class Mesa {
  Mesa(this.id, this.raw) {
    final c = raw['clientes'];
    if (c is! List || c.isEmpty) {
      raw['clientes'] = [
        {
          'id': int.parse('${id}01'),
          'nombre': '',
          'consumido': raw.remove('consumido') ?? [],
          'pagos': [],
        },
      ];
    }
  }
  final int id;
  final Map<String, dynamic> raw;

  num get numero => raw['numero'] is num ? raw['numero'] as num : id;
  bool get esMesa => (raw['tipo'] ?? 'mesa') == 'mesa';
  List<Map<String, dynamic>> get clientes =>
      (raw['clientes'] as List).cast<Map<String, dynamic>>();
  Map<String, dynamic>? cliente(Object? clienteId) =>
      clientes.where((c) => c['id'] == clienteId).firstOrNull;
  String etiqueta(Map<String, dynamic> c) {
    final nombre = '${c['nombre'] ?? ''}'.trim();
    return nombre.isEmpty ? 'Puesto ${clientes.indexOf(c) + 1}' : nombre;
  }

  static List<Line> lineas(Map<String, dynamic> c) => [
    for (final x in (c['consumido'] as List?) ?? const [])
      Line.fromJson((x as Map).cast<String, dynamic>()),
  ];
  double total(double rate) => clientes
      .expand(lineas)
      .fold<double>(0, (s, l) => s + l.net + l.tax(rate));
  bool get abierta =>
      raw['activa'] == true ||
      clientes.any((c) => ((c['consumido'] as List?) ?? const []).isNotEmpty);

  /// Suma [nuevas] a la cuenta del puesto. Devuelve false si el puesto ya no
  /// existe. Igual que la web: junta con una línea existente del mismo
  /// producto, salvo que la cuenta ya tenga abonos.
  bool agregar(Object? clienteId, List<Line> nuevas) {
    final c = cliente(clienteId);
    if (c == null) return false;
    final consumido = (c['consumido'] ??= []) as List;
    final conAbonos = ((c['pagos'] as List?) ?? const []).isNotEmpty;
    for (final l in nuevas) {
      final igual = conAbonos
          ? null
          : consumido
                .cast<Map>()
                .where((x) => x['nombre'] == l.name && _d(x['ml']) == l.ml)
                .firstOrNull;
      if (igual != null) {
        igual['cantidad'] = (igual['cantidad'] as num? ?? 0) + l.qty;
      } else {
        consumido.add(l.toJson());
      }
    }
    raw['activa'] = true;
    return true;
  }
}

class Barsistem {
  Barsistem({http.Client? client}) : _client = client ?? http.Client();
  final http.Client _client;
  static const _storage = FlutterSecureStorage();
  static const _userKey = 'barsistem_ultimo_usuario';

  String? token;
  Map<String, dynamic>? usuario;
  double itbisRate = .18;

  bool get loggedIn => token != null;
  String get nombre => '${usuario?['nombre'] ?? ''}';
  Object? get sucursalId => usuario?['sucursalId'];

  Future<dynamic> _send(
    String method,
    String path, {
    Object? body,
    String? bearer,
  }) async {
    final req = http.Request(method, Uri.parse('$posApiUrl$path'))
      ..headers['Content-Type'] = 'application/json';
    final t = bearer ?? token;
    if (t != null) req.headers['Authorization'] = 'Bearer $t';
    if (body != null) req.body = jsonEncode(body);
    final r = await http.Response.fromStream(
      await _client.send(req).timeout(const Duration(seconds: 20)),
    );
    dynamic data;
    try {
      data = jsonDecode(utf8.decode(r.bodyBytes));
    } on FormatException {
      data = null;
    }
    if (r.statusCode >= 400) {
      throw ApiException(
        r.statusCode,
        data is Map && data['error'] != null
            ? '${data['error']}'
            : 'Error ${r.statusCode}',
      );
    }
    return data;
  }

  /// El servidor decide el local por el usuario, así que la app solo admite
  /// usuarios atados a uno.
  Future<void> login(String user, String password) async {
    final d =
        await _send(
              'POST',
              '/api/auth/login',
              body: {'usuario': user, 'password': password},
            )
            as Map<String, dynamic>;
    final u = d['usuario'] as Map<String, dynamic>;
    if (u['sucursalId'] == null) {
      try {
        await _send('POST', '/api/auth/logout', bearer: '${d['token']}');
      } catch (_) {}
      throw const ApiException(
        403,
        'Este usuario no está asignado a un local. Usa un usuario de sucursal.',
      );
    }
    token = '${d['token']}';
    usuario = u;
    try {
      await _storage.write(key: _userKey, value: user);
    } catch (_) {}
  }

  Future<void> logout() async {
    final t = token;
    token = null;
    usuario = null;
    if (t != null) await _send('POST', '/api/auth/logout', bearer: t);
  }

  Future<String?> lastUser() async {
    try {
      return await _storage.read(key: _userKey);
    } catch (_) {
      return null;
    }
  }

  Future<void> cargarConfig() async {
    final c = await _send('GET', '/api/config');
    final pct = c is Map ? c['itbisPct'] : null;
    if (pct is num && pct >= 0) itbisRate = pct / 100;
  }

  Future<List<Product>> productos() async {
    final l = await _send('GET', '/api/inventario') as List;
    return [
      for (final x in l)
        Product.fromJson((x as Map).cast<String, dynamic>(), sucursalId),
    ];
  }

  Future<Map<int, Mesa>> mesas() async {
    final m = await _send('GET', '/api/mesas');
    return {
      if (m is Map)
        for (final e in m.entries)
          if (e.value is Map && int.tryParse('${e.key}') != null)
            int.parse('${e.key}'): Mesa(
              int.parse('${e.key}'),
              (e.value as Map).cast<String, dynamic>(),
            ),
    };
  }

  Future<void> guardarMesa(Mesa m) => _send(
    'PATCH',
    '/api/mesas',
    body: {
      'cambiadas': {'${m.id}': m.raw},
      'eliminadas': <int>[],
    },
  );

  Future<Map<String, dynamic>> cambios() async {
    final c = await _send('GET', '/api/cambios');
    return c is Map ? c.cast<String, dynamic>() : {};
  }
}
