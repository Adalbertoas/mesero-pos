import 'dart:async';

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

/// La impresora Bluetooth de quien despacha. Se elige una vez (tiene que estar
/// vinculada en los ajustes de Bluetooth de la tablet) y se recuerda.
class Impresora {
  static const _storage = FlutterSecureStorage();
  String mac = '', nombre = '';
  int columnas = 32;
  Future<void> _cola = Future.value();

  bool get elegida => mac.isNotEmpty;

  Future<void> cargar() async {
    try {
      mac = await _storage.read(key: 'pos_impresora_mac') ?? '';
      nombre = await _storage.read(key: 'pos_impresora_nombre') ?? '';
      columnas = int.tryParse(await _storage.read(key: 'pos_impresora_columnas') ?? '') ?? 32;
    } catch (_) {}
  }

  Future<void> elegir(String nuevaMac, String nuevoNombre) async {
    if (nuevaMac != mac) {
      try {
        await PrintBluetoothThermal.disconnect;
      } catch (_) {}
    }
    mac = nuevaMac;
    nombre = nuevoNombre;
    await _guardar();
  }

  Future<void> ancho(int cols) async {
    columnas = cols;
    await _guardar();
  }

  Future<void> _guardar() async {
    try {
      await _storage.write(key: 'pos_impresora_mac', value: mac);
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
}
