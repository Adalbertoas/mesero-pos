import 'dart:async';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:print_bluetooth_thermal/print_bluetooth_thermal.dart';

import 'api.dart';

/// Las impresoras térmicas baratas no traen bien las tildes ni la ñ: salen
/// símbolos raros. Se imprimen sin ellas, que se lee perfecto.
String sinAcentos(String s) {
  const de = 'áàäâéèëêíìïîóòöôúùüûñÁÀÄÂÉÈËÊÍÌÏÎÓÒÖÔÚÙÜÛÑ¿¡';
  const a = 'aaaaeeeeiiiioooouuuunAAAAEEEEIIIIOOOOUUUUN?!';
  final out = StringBuffer();
  for (final r in s.runes) {
    final c = String.fromCharCode(r);
    final i = de.indexOf(c);
    if (i >= 0) {
      out.write(a[i]);
    } else if (r >= 32 && r < 127) {
      out.write(c);
    } else if (c == '\n') {
      out.write(c);
    }
  }
  return out.toString();
}

/// Parte un texto en renglones de [ancho] caracteres, sin cortar palabras
/// salvo que una sola no quepa.
List<String> renglones(String texto, int ancho) {
  final out = <String>[];
  var actual = '';
  for (final palabra in texto.split(' ').where((p) => p.isNotEmpty)) {
    var p = palabra;
    while (p.length > ancho) {
      if (actual.isNotEmpty) {
        out.add(actual);
        actual = '';
      }
      out.add(p.substring(0, ancho));
      p = p.substring(ancho);
    }
    if (actual.isEmpty) {
      actual = p;
    } else if (actual.length + 1 + p.length <= ancho) {
      actual = '$actual $p';
    } else {
      out.add(actual);
      actual = p;
    }
  }
  if (actual.isNotEmpty) out.add(actual);
  return out;
}

String _hora(String iso) {
  final d = DateTime.tryParse(iso)?.toLocal();
  if (d == null) return '';
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  return '$h:${d.minute.toString().padLeft(2, '0')} ${d.hour < 12 ? 'AM' : 'PM'}';
}

/// La comanda en ESC/POS, que es lo que entienden casi todas las impresoras
/// térmicas Bluetooth. [columnas]: 32 para papel de 58 mm, 48 para 80 mm.
///
/// Lleva SOLO lo que se envió (o se canceló) en ese momento, grande y sin
/// precios: es para quien despacha, no para el cliente.
List<int> bytesDeComanda(Comanda c, {int columnas = 32, bool reimpresion = false}) {
  final b = <int>[];
  void cmd(List<int> x) => b.addAll(x);
  void linea([String t = '']) => b.addAll([...sinAcentos(t).codeUnits, 0x0A]);
  void centro() => cmd([0x1B, 0x61, 1]);
  void izquierda() => cmd([0x1B, 0x61, 0]);
  void negrita(bool si) => cmd([0x1B, 0x45, si ? 1 : 0]);
  // 0x00 normal · 0x01 doble alto · 0x11 doble alto y ancho.
  void tamano(int n) => cmd([0x1D, 0x21, n]);
  final raya = '-' * columnas;
  final cancelacion = c.tipo == 'cancelacion';

  cmd([0x1B, 0x40]); // reinicia la impresora
  centro();
  negrita(true);
  tamano(0x11);
  linea(cancelacion ? 'CANCELACION' : 'COMANDA');
  tamano(0x00);
  if (reimpresion) linea('** REIMPRESION **');
  linea();
  tamano(0x11);
  // A doble ancho caben la mitad de letras por renglón.
  for (final r in renglones(c.mesa.isEmpty ? 'Sin mesa' : c.mesa, columnas ~/ 2)) {
    linea(r);
  }
  tamano(0x00);
  negrita(false);
  izquierda();
  linea();
  final izq = '#${c.id}${c.orden != null ? '  Orden ${c.orden}' : ''}', der = _hora(c.fecha);
  final hueco = columnas - izq.length - der.length;
  linea(hueco > 0 ? '$izq${' ' * hueco}$der' : '$izq $der');
  if (c.mesera.isNotEmpty) linea('${cancelacion ? 'Pidio' : 'Mesera'}: ${c.mesera}');
  linea(raya);

  for (final l in c.lineas) {
    final cant = l.cantidad % 1 == 0 ? '${l.cantidad.toInt()}' : '${l.cantidad}';
    final texto = renglones('${cancelacion ? 'QUITAR ' : ''}$cant x ${l.nombre}', columnas);
    negrita(true);
    tamano(0x01);
    for (final r in texto) {
      linea(r);
    }
    tamano(0x00);
    negrita(false);
    if (l.nota.isNotEmpty) {
      for (final r in renglones('* ${l.nota}', columnas - 3)) {
        linea('   $r');
      }
    }
  }

  linea(raya);
  if (cancelacion) {
    if (c.autorizo.isNotEmpty) linea('Autorizo: ${c.autorizo}');
    if (c.motivo.isNotEmpty) {
      for (final r in renglones('Motivo: ${c.motivo}', columnas)) {
        linea(r);
      }
    }
  }
  // Avanza el papel hasta la cuchilla y corta (parcial: queda una pestaña para
  // que el ticket no se caiga). Las impresoras sin cuchilla solo avanzan.
  cmd([0x1D, 0x56, 0x42, 0x00]);
  return b;
}

/// Una hoja corta para comprobar que la impresora elegida responde.
List<int> bytesDePrueba(String equipo, {int columnas = 32}) => bytesDeComanda(
  Comanda(
    id: 0,
    tipo: 'orden',
    fecha: DateTime.now().toIso8601String(),
    mesa: 'PRUEBA',
    mesera: equipo,
    lineas: const [LineaComanda(1, 'Impresora lista', 'Asi salen las notas')],
  ),
  columnas: columnas,
);

/// La impresora de quien despacha. Se elige una vez y se recuerda. Puede ser:
/// - por WiFi (red): la usan varias tablets a la vez. Recibe los mismos bytes
///   ESC/POS por TCP, casi siempre en el puerto 9100.
/// - por Bluetooth: tiene que estar vinculada en los ajustes de la tablet, y
///   solo una tablet a la vez puede estar conectada.
class Impresora {
  static const _storage = FlutterSecureStorage();
  static const puertoComun = 9100;
  String tipo = 'bluetooth', mac = '', ip = '', nombre = '';
  int puerto = puertoComun, columnas = 32;
  Future<void> _cola = Future.value();

  bool get porRed => tipo == 'red';
  bool get elegida => porRed ? ip.isNotEmpty : mac.isNotEmpty;

  /// Cómo se le muestra a la persona: la IP (con puerto si no es el común) o la MAC.
  String get direccion => porRed ? (puerto == puertoComun ? ip : '$ip:$puerto') : mac;

  Future<void> cargar() async {
    try {
      tipo = await _storage.read(key: 'pos_impresora_tipo') ?? 'bluetooth';
      mac = await _storage.read(key: 'pos_impresora_mac') ?? '';
      ip = await _storage.read(key: 'pos_impresora_ip') ?? '';
      puerto = int.tryParse(await _storage.read(key: 'pos_impresora_puerto') ?? '') ?? puertoComun;
      nombre = await _storage.read(key: 'pos_impresora_nombre') ?? '';
      columnas = int.tryParse(await _storage.read(key: 'pos_impresora_columnas') ?? '') ?? 32;
    } catch (_) {}
  }

  /// Elige una impresora Bluetooth vinculada.
  Future<void> elegir(String nuevaMac, String nuevoNombre) async {
    if (porRed || nuevaMac != mac) await _soltarBluetooth();
    tipo = 'bluetooth';
    mac = nuevaMac;
    nombre = nuevoNombre;
    await _guardar();
  }

  /// Elige una impresora de red (WiFi o cable al router).
  Future<void> elegirRed(String nuevaIp, {int nuevoPuerto = puertoComun, String nuevoNombre = 'Impresora WiFi'}) async {
    // Si venía de Bluetooth, la suelta para que otra tablet la pueda usar.
    if (!porRed) await _soltarBluetooth();
    tipo = 'red';
    ip = nuevaIp;
    puerto = nuevoPuerto;
    nombre = nuevoNombre;
    await _guardar();
  }

  Future<void> _soltarBluetooth() async {
    try {
      await PrintBluetoothThermal.disconnect;
    } catch (_) {}
  }

  Future<void> ancho(int cols) async {
    columnas = cols;
    await _guardar();
  }

  Future<void> _guardar() async {
    try {
      await _storage.write(key: 'pos_impresora_tipo', value: tipo);
      await _storage.write(key: 'pos_impresora_mac', value: mac);
      await _storage.write(key: 'pos_impresora_ip', value: ip);
      await _storage.write(key: 'pos_impresora_puerto', value: '$puerto');
      await _storage.write(key: 'pos_impresora_nombre', value: nombre);
      await _storage.write(key: 'pos_impresora_columnas', value: '$columnas');
    } catch (_) {}
  }

  /// Pide el permiso de Bluetooth (Android 12 en adelante lo exige al usar).
  Future<bool> permiso() async {
    try {
      final r = await [Permission.bluetoothConnect, Permission.bluetoothScan].request();
      return r.values.every((s) => s.isGranted || s.isLimited);
    } catch (_) {
      return true; // plataformas donde no aplica
    }
  }

  /// Impresoras ya vinculadas con la tablet.
  Future<List<BluetoothInfo>> vinculadas() async {
    if (!await permiso()) throw const ApiException(0, 'Falta el permiso de Bluetooth para esta app.');
    if (!await PrintBluetoothThermal.bluetoothEnabled) throw const ApiException(0, 'El Bluetooth está apagado.');
    return PrintBluetoothThermal.pairedBluetooths;
  }

  /// Manda [bytes] a la impresora. Devuelve null si salió, o el motivo si no.
  /// Las impresiones van de una en una, en el orden en que se piden.
  Future<String?> imprimir(List<int> bytes) {
    final r = _cola.then((_) => _imprimir(bytes));
    _cola = r.then((_) {}, onError: (_) {});
    return r;
  }

  Future<String?> _imprimir(List<int> bytes) async {
    if (!elegida) return 'No hay impresora elegida.';
    if (porRed) return _imprimirRed(bytes);
    try {
      if (!await permiso()) return 'Falta el permiso de Bluetooth para esta app.';
      if (!await PrintBluetoothThermal.bluetoothEnabled) return 'El Bluetooth está apagado.';
      Future<bool> conectar() => PrintBluetoothThermal.connect(macPrinterAddress: mac).timeout(const Duration(seconds: 10));
      var lista = await PrintBluetoothThermal.connectionStatus || await conectar();
      if (!lista) return 'No se pudo conectar con $nombre. ¿Está encendida y cerca?';
      var salio = await PrintBluetoothThermal.writeBytes(bytes).timeout(const Duration(seconds: 10));
      if (!salio) {
        // La conexión puede haberse quedado colgada (la impresora se apagó y
        // volvió): se suelta y se intenta una vez más.
        await PrintBluetoothThermal.disconnect;
        lista = await conectar();
        salio = lista && await PrintBluetoothThermal.writeBytes(bytes).timeout(const Duration(seconds: 10));
      }
      return salio ? null : '$nombre no respondió.';
    } on TimeoutException {
      return '$nombre no responde. ¿Está encendida y cerca?';
    } catch (_) {
      return 'No se pudo imprimir en $nombre.';
    }
  }

  /// Por red: conecta, manda la comanda y suelta enseguida. La impresora
  /// atiende una conexión a la vez; si otra tablet está imprimiendo en ese
  /// momento no contesta, y se vuelve a intentar unas veces.
  Future<String?> _imprimirRed(List<int> bytes) async {
    Socket? s;
    for (var intento = 1; s == null; intento++) {
      try {
        s = await Socket.connect(ip, puerto, timeout: const Duration(seconds: 3));
      } catch (_) {
        if (intento == 4) return 'No se pudo conectar con $nombre ($direccion). ¿Está encendida y en el mismo WiFi?';
        await Future.delayed(Duration(milliseconds: 700 * intento));
      }
    }
    // Ya conectó: de aquí en adelante no se reintenta, para no imprimir la
    // comanda dos veces si la primera sí salió.
    try {
      // Algunas impresoras mandan su estado; se lee y se descarta.
      s.listen((_) {}, onError: (_) {}, cancelOnError: true);
      s.add(bytes);
      await s.flush().timeout(const Duration(seconds: 10));
      await s.close().timeout(const Duration(seconds: 5));
      return null;
    } on TimeoutException {
      return '$nombre ($direccion) no responde.';
    } catch (_) {
      return 'No se pudo imprimir en $nombre ($direccion).';
    } finally {
      s.destroy();
    }
  }

  /// Busca impresoras en la red de la tablet: prueba el puerto 9100 en las
  /// 254 direcciones de su subred, muchas a la vez. Tarda unos segundos.
  /// [progreso] va de 0 a 1.
  static Future<List<String>> buscarEnRed({void Function(double)? progreso}) async {
    final propias = <String>{};
    try {
      for (final i in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
        for (final a in i.addresses) {
          if (_privada(a.address)) propias.add(a.address);
        }
      }
    } catch (_) {}
    if (propias.isEmpty) throw const ApiException(0, 'La tablet no está conectada a ningún WiFi.');

    final candidatas = <String>{};
    for (final p in propias) {
      final base = p.substring(0, p.lastIndexOf('.') + 1);
      for (var n = 1; n <= 254; n++) {
        if (!propias.contains('$base$n')) candidatas.add('$base$n');
      }
    }
    final lista = candidatas.toList(), halladas = <String>[];
    var siguiente = 0, hechas = 0;
    Future<void> trabajador() async {
      while (siguiente < lista.length) {
        final ip = lista[siguiente++];
        if (await responde(ip, puertoComun, espera: const Duration(milliseconds: 900))) halladas.add(ip);
        progreso?.call(++hechas / lista.length);
      }
    }

    await Future.wait([for (var i = 0; i < 48; i++) trabajador()]);
    halladas.sort((a, b) => _ordenIp(a).compareTo(_ordenIp(b)));
    return halladas;
  }

  /// Si en [ip]:[puerto] hay algo escuchando (una impresora, casi seguro).
  static Future<bool> responde(String ip, int puerto, {Duration espera = const Duration(seconds: 3)}) async {
    try {
      final s = await Socket.connect(ip, puerto, timeout: espera);
      s.destroy();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Solo redes locales (WiFi o cable), no la de datos del celular.
  static bool _privada(String ip) {
    final p = ip.split('.').map(int.tryParse).toList();
    if (p.length != 4 || p.contains(null)) return false;
    return p[0] == 10 || (p[0] == 192 && p[1] == 168) || (p[0] == 172 && p[1]! >= 16 && p[1]! <= 31);
  }

  static int _ordenIp(String ip) => ip.split('.').fold(0, (n, x) => n * 256 + (int.tryParse(x) ?? 0));
}

/// Lee lo que escribe la persona: "192.168.1.50" o "192.168.1.50:9100".
/// Devuelve null si no es una IP válida.
({String ip, int puerto})? leerDireccion(String texto) {
  final t = texto.trim();
  final partes = t.split(':');
  if (partes.length > 2) return null;
  final ip = InternetAddress.tryParse(partes[0]);
  if (ip == null || ip.type != InternetAddressType.IPv4) return null;
  final puerto = partes.length == 2 ? int.tryParse(partes[1]) : Impresora.puertoComun;
  if (puerto == null || puerto < 1 || puerto > 65535) return null;
  return (ip: ip.address, puerto: puerto);
}
