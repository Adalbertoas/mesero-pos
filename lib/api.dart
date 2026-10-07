import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

/// Servidor de Barsistem. Se cambia al compilar:
/// `--dart-define=POS_API_URL=http://127.0.0.1:3001` para el de pruebas.
const posApiUrl = String.fromEnvironment(
  'POS_API_URL',
  defaultValue: 'https://barsistem.aquinosr12.workers.dev',
);

class ApiException implements Exception {
  const ApiException(this.code, this.message, {this.codigo = '', this.segundos = 0});
  final int code;
  final String message;

  /// Por qué dijo que no el servidor: 'pin', 'bloqueado', 'terminal',
  /// 'pendiente_cobro', 'cambio', 'autorizacion'…
  final String codigo;

  /// Cuánto falta de un bloqueo por intentos fallidos.
  final int segundos;
  @override
  String toString() => message;
}

double _d(Object? v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
int _i(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;
String _s(Object? v) => v == null ? '' : '$v';

/// Un producto del catálogo, con el precio que pone el servidor.
class Producto {
  const Producto({
    required this.id,
    required this.nombre,
    required this.categoria,
    required this.precio,
    required this.itbis,
    this.agotado = false,
  });
  factory Producto.fromJson(Map<String, dynamic> j) => Producto(
    id: _i(j['id']),
    nombre: _s(j['nombre']),
    categoria: _s(j['categoria']).isEmpty ? 'Otros' : _s(j['categoria']),
    precio: _d(j['precio']),
    itbis: j['itbis'] == true,
    agotado: j['agotado'] == true,
  );
  final int id;
  final String nombre, categoria;
  final double precio;
  final bool itbis, agotado;
}

/// Una mesa (o la cuenta de un cliente sin mesa) tal como la resume el servidor.
class MesaPos {
  const MesaPos({
    required this.id,
    required this.tipo,
    required this.etiqueta,
    required this.estado,
    required this.total,
    this.numero = 0,
    this.nombre = '',
    this.orden,
    this.meseraId,
    this.meseraNombre = '',
    this.abiertaEn,
  });
  factory MesaPos.fromJson(Map<String, dynamic> j) => MesaPos(
    id: _i(j['id']),
    tipo: _s(j['tipo']),
    etiqueta: _s(j['etiqueta']),
    estado: _s(j['estado']),
    total: _d(j['total']),
    numero: _i(j['numero']),
    nombre: _s(j['nombre']),
    orden: j['orden'] == null ? null : _i(j['orden']),
    meseraId: j['meseraId'] == null ? null : _i(j['meseraId']),
    meseraNombre: _s(j['meseraNombre']),
    abiertaEn: DateTime.tryParse(_s(j['abiertaEn']))?.toLocal(),
  );
  final int id;

  /// 'mesa', 'silla', 'billar', 'directa' (la barra) o 'cliente' (sin mesa).
  final String tipo, etiqueta;

  /// 'libre', 'ocupada', 'cuenta_solicitada', 'pendiente_cobro' o 'pagada'.
  final String estado;
  final double total;

  /// El número de la mesa en el local, y el nombre que se le haya puesto
  /// ("VIP"); vacío si se llama por su número.
  final int numero;
  final String nombre;
  final int? orden, meseraId;
  final String meseraNombre;
  final DateTime? abiertaEn;

  bool get esCliente => tipo == 'cliente';
  bool get libre => estado == 'libre' || estado == 'pagada';
}

/// Una línea que ya está en el servidor.
class LineaOrden {
  const LineaOrden({
    required this.indice,
    required this.nombre,
    required this.precio,
    required this.cantidad,
    required this.nota,
    required this.neto,
  });
  factory LineaOrden.fromJson(Map<String, dynamic> j) => LineaOrden(
    indice: _i(j['indice']),
    nombre: _s(j['nombre']),
    precio: _d(j['precio']),
    cantidad: j['cantidad'] is num ? j['cantidad'] as num : 0,
    nota: _s(j['nota']),
    neto: _d(j['importe']) - _d(j['descuento']),
  );
  final int indice;
  final String nombre, nota;
  final double precio, neto;
  final num cantidad;

  /// La línea tal como se ve aquí. Si la cuenta cambió, el servidor se niega
  /// a cancelar en vez de quitar otra cosa.
  Map<String, dynamic> get firma => {
    'nombre': nombre,
    'precio': precio,
    'cantidad': cantidad,
    'nota': nota,
  };
}

class Puesto {
  const Puesto(this.id, this.nombre, this.lineas);
  factory Puesto.fromJson(Map<String, dynamic> j) => Puesto(_i(j['id']), _s(j['nombre']), [
    for (final l in (j['lineas'] as List?) ?? const [])
      LineaOrden.fromJson((l as Map).cast<String, dynamic>()),
  ]);
  final int id;
  final String nombre;
  final List<LineaOrden> lineas;
}

/// La orden completa de una mesa, con los totales que calcula el servidor.
class Orden {
  const Orden({
    required this.mesa,
    required this.puestos,
    required this.subtotal,
    required this.itbis,
    required this.total,
    required this.facturada,
  });
  factory Orden.fromJson(Map<String, dynamic> j) {
    final t = (j['totales'] as Map?)?.cast<String, dynamic>() ?? const {};
    return Orden(
      mesa: MesaPos.fromJson(j),
      puestos: [
        for (final p in (j['puestos'] as List?) ?? const [])
          Puesto.fromJson((p as Map).cast<String, dynamic>()),
      ],
      subtotal: _d(t['subtotal']) - _d(t['descuento']),
      itbis: _d(t['itbis']),
      total: _d(t['total']),
      facturada: j['factura'] != null,
    );
  }
  final MesaPos mesa;
  final List<Puesto> puestos;
  final double subtotal, itbis, total;
  final bool facturada;

  bool get tieneEnviado => puestos.any((p) => p.lineas.isNotEmpty);
  bool get pendienteDeCobro => mesa.estado == 'pendiente_cobro';
}

class LineaComanda {
  const LineaComanda(this.cantidad, this.nombre, this.nota);
  final num cantidad;
  final String nombre, nota;
}

/// Lo que se imprime para quien despacha: SOLO lo que se envió (o se canceló)
/// en ese momento, no la cuenta entera. Sin precios.
class Comanda {
  const Comanda({
    required this.id,
    required this.tipo,
    required this.fecha,
    required this.mesa,
    required this.lineas,
    this.orden,
    this.mesera = '',
    this.autorizo = '',
    this.motivo = '',
  });
  factory Comanda.fromJson(Map<String, dynamic> j) => Comanda(
    id: _i(j['id']),
    tipo: _s(j['tipo']),
    fecha: _s(j['fecha']),
    mesa: _s(j['mesa']),
    orden: j['orden'] == null ? null : _i(j['orden']),
    mesera: _s(j['mesera']),
    autorizo: _s(j['autorizo']),
    motivo: _s(j['motivo']),
    lineas: [
      for (final l in (j['lineas'] as List?) ?? const [])
        LineaComanda((l as Map)['cantidad'] is num ? l['cantidad'] as num : 0, _s(l['nombre']), _s(l['nota'])),
    ],
  );
  final int id;

  /// 'orden' o 'cancelacion'.
  final String tipo, fecha, mesa, mesera, autorizo, motivo;
  final int? orden;
  final List<LineaComanda> lineas;
}

/// Algo que la mesera tocó y todavía no envió. Solo vive en este equipo.
class Borrador {
  Borrador(this.producto, {this.cantidad = 1, this.nota = ''});
  final Producto producto;
  int cantidad;
  String nota;
  double get neto => producto.precio * cantidad;
  double itbisCon(double tasa) => producto.itbis ? neto * tasa : 0;
  Map<String, dynamic> toJson() => {
    'productoId': producto.id,
    'cantidad': cantidad,
    'nota': nota,
  };
}

/// Todo lo que pinta la pantalla de mesas, de una sola llamada.
class Estado {
  const Estado(this.mesas, this.productos, this.categorias);
  final List<MesaPos> mesas;
  final List<Producto> productos;
  final List<String> categorias;
}

/// Un local donde puede estar el equipo, cuando el negocio tiene varios.
class Local {
  const Local(this.id, this.nombre);
  final int id;
  final String nombre;
}

/// El negocio tiene varios locales: hay que decir en cuál está este equipo.
class ElegirLocal implements Exception {
  const ElegirLocal(this.locales);
  final List<Local> locales;
}

class Barsistem {
  Barsistem({http.Client? client}) : _client = client ?? http.Client();
  final http.Client _client;
  static const _storage = FlutterSecureStorage();
  static const _userKey = 'barsistem_ultimo_usuario';
  // El secreto que identifica a este equipo como POS Touch. Lo entrega el
  // servidor una sola vez, al activarlo un administrador; sin él el PIN no
  // entra. No es una sesión: no da acceso a nada por sí solo.
  static const _equipoKey = 'barsistem_pos_equipo';

  String? token;
  Map<String, dynamic>? usuario;
  double itbisRate = .18;
  String moneda = 'RD\$';
  int inactividadSeg = 60;

  /// Lo que cada empleada dejó sin enviar, por mesa. Sobrevive al bloqueo:
  /// al volver con su PIN sigue donde estaba.
  final Map<int, Map<int, List<Borrador>>> borradores = {};
  List<Borrador> borradorDe(int mesaId) =>
      (borradores[usuarioId] ??= {})[mesaId] ??= <Borrador>[];
  bool tieneBorrador(int mesaId) => borradores[usuarioId]?[mesaId]?.isNotEmpty ?? false;

  bool get loggedIn => token != null;
  int get usuarioId => _i(usuario?['id']);
  String get nombre => _s(usuario?['nombre']);
  String get rol => _s(usuario?['rolLabel']).isEmpty ? _s(usuario?['rol']) : _s(usuario?['rolLabel']);
  bool get puedeAutorizar => ((usuario?['permisosPos'] as List?) ?? const []).contains('pos.autorizar');

  Future<dynamic> _send(String method, String path, {Object? body, String? bearer}) async {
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
      final m = data is Map ? data : const {};
      throw ApiException(
        r.statusCode,
        m['error'] != null ? '${m['error']}' : 'Error ${r.statusCode}',
        codigo: _s(m['codigo']),
        segundos: _i(m['segundos']),
      );
    }
    return data;
  }

  // ---------- el equipo ----------
  Future<String?> _secreto() async {
    try {
      return await _storage.read(key: _equipoKey);
    } catch (_) {
      return null;
    }
  }

  Future<bool> equipoActivado() async => (await _secreto() ?? '').isNotEmpty;

  Future<void> olvidarEquipo() async {
    try {
      await _storage.delete(key: _equipoKey);
    } catch (_) {}
  }

  /// Activa ESTE equipo. Lo hace un administrador, una vez: se abre una sesión
  /// solo para esto, se pide el secreto del equipo y se cierra.
  Future<void> activarEquipo({
    required String usuario,
    required String password,
    required String nombre,
    int? sucursalId,
  }) async {
    final s = await _send('POST', '/api/auth/login', body: {'usuario': usuario, 'password': password}) as Map;
    final t = '${s['token']}';
    try {
      var local = sucursalId;
      if (local == null) {
        final todas = (await _send('GET', '/api/sucursales', bearer: t) as List).cast<Map>();
        final locales = [
          for (final x in todas)
            if (x['activa'] == true && x['tipo'] != 'almacen') Local(_i(x['id']), _s(x['nombre'])),
        ];
        if (locales.length > 1) throw ElegirLocal(locales);
        if (locales.isNotEmpty) local = locales.first.id;
      }
      final alta = await _send(
        'POST',
        '/api/pos/terminales${local != null ? '?sucursal=$local' : ''}',
        bearer: t,
        body: {'nombre': nombre},
      ) as Map;
      await _storage.write(key: _equipoKey, value: '${alta['terminal']}');
    } finally {
      try {
        await _send('POST', '/api/auth/logout', bearer: t);
      } catch (_) {}
    }
  }

  // ---------- sesión ----------
  /// Entrar con el PIN. El PIN no se guarda en ningún sitio de este lado.
  Future<void> entrarConPin(String pin) async {
    final d = await _send('POST', '/api/auth/pin', body: {'pin': pin, 'terminal': await _secreto() ?? ''}) as Map;
    token = '${d['token']}';
    usuario = (d['usuario'] as Map).cast<String, dynamic>();
  }

  Future<void> login(String user, String password) async {
    final d = await _send('POST', '/api/auth/login', body: {'usuario': user, 'password': password}) as Map;
    token = '${d['token']}';
    usuario = (d['usuario'] as Map).cast<String, dynamic>();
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

  // ---------- la pantalla ----------
  Future<Estado> estado() async {
    final d = (await _send('GET', '/api/pos/estado') as Map).cast<String, dynamic>();
    final c = (d['config'] as Map?) ?? const {};
    itbisRate = _d(c['itbisPct']) / 100;
    if (_s(c['moneda']).isNotEmpty) moneda = _s(c['moneda']);
    if (_i(c['inactividadSeg']) >= 15) inactividadSeg = _i(c['inactividadSeg']);
    // El servidor manda el usuario con su rol legible y sus permisos del POS.
    if (d['usuario'] is Map) usuario = (d['usuario'] as Map).cast<String, dynamic>();
    return Estado(
      [for (final m in (d['mesas'] as List?) ?? const []) MesaPos.fromJson((m as Map).cast<String, dynamic>())],
      [for (final p in (d['productos'] as List?) ?? const []) Producto.fromJson((p as Map).cast<String, dynamic>())],
      [for (final x in (d['categorias'] as List?) ?? const []) '$x'],
    );
  }

  /// La comanda que dejó la última operación (enviar o cancelar). Quien la
  /// imprime la recoge con [tomarComanda], una sola vez.
  Comanda? _comanda;
  Comanda? tomarComanda() {
    final c = _comanda;
    _comanda = null;
    return c;
  }

  void _guardarComanda(dynamic d) {
    final c = d is Map ? d['comanda'] : null;
    _comanda = c is Map ? Comanda.fromJson(c.cast<String, dynamic>()) : null;
  }

  Orden _orden(dynamic d) {
    _guardarComanda(d);
    return Orden.fromJson(((d as Map)['orden'] as Map).cast<String, dynamic>());
  }

  /// Comandas recientes del local, para reimprimir.
  Future<List<Comanda>> comandas({int? mesaId}) async {
    final l = await _send('GET', '/api/pos/comandas${mesaId != null ? '?mesaId=$mesaId' : ''}');
    return [for (final c in (l as List?) ?? const []) Comanda.fromJson((c as Map).cast<String, dynamic>())];
  }

  Future<Orden> orden(int mesaId) async =>
      Orden.fromJson((await _send('GET', '/api/pos/orden?mesa=$mesaId') as Map).cast<String, dynamic>());

  // ---------- lo que hace la mesera ----------
  // Ninguna de estas llamadas manda precios ni totales: solo qué producto y
  // cuántos. El precio lo pone el servidor.
  Future<Orden> enviar(int mesaId, int? clienteId, List<Borrador> lineas, {bool reabrir = false}) async =>
      _orden(await _send('POST', '/api/pos/enviar', body: {
        'mesaId': mesaId,
        'clienteId': clienteId,
        'lineas': [for (final l in lineas) l.toJson()],
        'reabrir': reabrir,
      }));

  /// Cancela unidades de algo ya enviado. `pin` es el del supervisor.
  Future<Orden> cancelar(int mesaId, int clienteId, LineaOrden l, int cantidad, String pin, String motivo) async =>
      _orden(await _send('POST', '/api/pos/cancelar', body: {
        'mesaId': mesaId,
        'clienteId': clienteId,
        'indice': l.indice,
        'firma': l.firma,
        'cantidad': cantidad,
        'pin': pin,
        'motivo': motivo,
      }));

  Future<void> anular(int mesaId, String pin, String motivo) async => _guardarComanda(
    await _send('POST', '/api/pos/cancelar', body: {'mesaId': mesaId, 'todo': true, 'pin': pin, 'motivo': motivo}),
  );

  Future<Orden> factura(int mesaId) async => _orden(await _send('POST', '/api/pos/factura', body: {'mesaId': mesaId}));

  Future<Orden> solicitarCobro(int mesaId) async =>
      _orden(await _send('POST', '/api/pos/solicitar-cobro', body: {'mesaId': mesaId}));

  Future<Orden> mover(int mesaId, int destinoId) async =>
      _orden(await _send('POST', '/api/pos/mover', body: {'mesaId': mesaId, 'destinoId': destinoId}));

  Future<MesaPos> crearMesa(String tipo, {String nombre = ''}) async => MesaPos.fromJson(
    ((await _send('POST', '/api/pos/mesas', body: {'tipo': tipo, 'nombre': nombre}) as Map)['mesa'] as Map)
        .cast<String, dynamic>(),
  );

  /// Le pone nombre a una mesa ('' se lo quita) o corrige el de un cliente sin mesa.
  Future<Orden> renombrar(int mesaId, String nombre) async =>
      _orden(await _send('POST', '/api/pos/renombrar', body: {'mesaId': mesaId, 'nombre': nombre}));

  Future<Orden> crearCliente(String nombre) async =>
      _orden(await _send('POST', '/api/pos/clientes', body: {'nombre': nombre}));

  Future<Map<String, dynamic>> cambios() async {
    final c = await _send('GET', '/api/cambios');
    return c is Map ? c.cast<String, dynamic>() : {};
  }
}
