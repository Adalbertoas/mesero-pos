import 'dart:async';

import 'package:flutter/material.dart';
import 'api.dart';
import 'printer.dart';

void main() => runApp(const BarApp());

const navy = Color(0xff101a22),
    panel = Color(0xff1b2933),
    gold = Color(0xffe1b94d),
    green = Color(0xff58a881),
    red = Color(0xffd56f64),
    blue = Color(0xff669dcf),
    amber = Color(0xffcf9a4e);
String money(num n) => '${api.moneda} ${n.toStringAsFixed(2)}';
String qtyText(num n) => n % 1 == 0 ? '${n.toInt()}' : '$n';
String hora(DateTime? d) {
  if (d == null) return '';
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  return '$h:${d.minute.toString().padLeft(2, '0')} ${d.hour < 12 ? 'AM' : 'PM'}';
}

final navKey = GlobalKey<NavigatorState>();
final avisos = GlobalKey<ScaffoldMessengerState>();
final api = Barsistem();
final impresora = Impresora();

/// Imprime una comanda en la impresora de quien despacha. La orden ya está
/// guardada en el servidor cuando se llega aquí: si la impresora falla (sin
/// papel, apagada, lejos) no se pierde nada, y se avisa con un botón para
/// volver a intentarlo.
Future<bool> imprimirComanda(Comanda c, {bool reimpresion = false}) async {
  final m = avisos.currentState;
  if (!impresora.elegida) {
    m?.showSnackBar(
      SnackBar(
        content: const Text('Comanda sin imprimir: no hay impresora elegida.'),
        duration: const Duration(seconds: 6),
        action: SnackBarAction(
          label: 'ELEGIR',
          onPressed: () => navKey.currentState?.push(MaterialPageRoute(builder: (_) => const PrinterPage())),
        ),
      ),
    );
    return false;
  }
  final error = await impresora.imprimir(bytesDeComanda(c, columnas: impresora.columnas, reimpresion: reimpresion));
  if (error == null) return true;
  m?.showSnackBar(
    SnackBar(
      content: Text('Comanda #${c.id} SIN IMPRIMIR. $error'),
      backgroundColor: red,
      duration: const Duration(seconds: 12),
      action: SnackBarAction(
        label: 'REIMPRIMIR',
        textColor: Colors.white,
        onPressed: () => imprimirComanda(c, reimpresion: true),
      ),
    ),
  );
  return false;
}

/// Imprime la comanda que dejó la última operación, si dejó alguna.
void imprimirPendiente() {
  final c = api.tomarComanda();
  if (c != null) imprimirComanda(c);
}

/// BLOQUEAR: vuelve al PIN de inmediato; el cierre en el servidor no debe
/// impedir el bloqueo si la red falla. Lo que quedó sin enviar no se pierde.
Future<void> lockSession() async {
  if (!api.loggedIn) return;
  final cierre = api.logout();
  navKey.currentState?.pushAndRemoveUntil(
    MaterialPageRoute(builder: (_) => const StartPage()),
    (_) => false,
  );
  try {
    await cierre;
  } catch (_) {}
}

/// Mensaje para mostrar. Un 401 significa sesión vencida: vuelve al inicio.
String errorText(Object e) {
  if (e is ApiException) {
    if (e.code == 401 && api.loggedIn) lockSession();
    return e.message;
  }
  return 'No se pudo conectar al servidor ($posApiUrl).';
}

String estadoLabel(String e) => switch (e) {
  'ocupada' => 'OCUPADA',
  'cuenta_solicitada' => 'CUENTA SOLICITADA',
  'pendiente_cobro' => 'PENDIENTE DE COBRO',
  'pagada' => 'PAGADA',
  _ => 'LIBRE',
};
Color estadoColor(String e) => switch (e) {
  'ocupada' => gold,
  'cuenta_solicitada' => amber,
  'pendiente_cobro' => blue,
  'pagada' => green,
  _ => Colors.white38,
};

IconData iconFor(String category) {
  final c = category.toLowerCase();
  if (c.contains('cerve')) return Icons.sports_bar;
  if (c.contains('coct') || c.contains('trago')) return Icons.local_bar;
  if (c.contains('comida') || c.contains('cocina') || c.contains('picad') || c.contains('boquita')) {
    return Icons.restaurant;
  }
  if (c.contains('refresc') || c.contains('agua') || c.contains('jugo')) {
    return Icons.local_drink;
  }
  return Icons.liquor;
}

InputDecoration campo(String label, IconData icon) => InputDecoration(
  labelText: label,
  prefixIcon: Icon(icon),
  filled: true,
  fillColor: panel,
  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
);

class BarApp extends StatelessWidget {
  const BarApp({super.key});
  @override
  Widget build(BuildContext c) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: navy,
      colorScheme: ColorScheme.fromSeed(seedColor: gold, brightness: Brightness.dark, surface: panel),
      appBarTheme: const AppBarTheme(backgroundColor: navy),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: gold,
          foregroundColor: navy,
          minimumSize: const Size(48, 52),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          textStyle: const TextStyle(fontWeight: FontWeight.bold),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 52),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          textStyle: const TextStyle(fontWeight: FontWeight.bold),
        ),
      ),
    ),
    navigatorKey: navKey,
    scaffoldMessengerKey: avisos,
    builder: (_, child) => IdleGuard(onLock: lockSession, child: child!),
    home: const StartPage(),
  );
}

/// Decide por dónde se entra: un equipo activado pide el PIN; uno nuevo tiene
/// que activarlo antes un administrador.
class StartPage extends StatefulWidget {
  const StartPage({super.key});
  @override
  State<StartPage> createState() => _StartState();
}

class _StartState extends State<StartPage> {
  bool? activado;
  @override
  void initState() {
    super.initState();
    impresora.cargar();
    comprobar();
  }

  Future<void> comprobar() async {
    final a = await api.equipoActivado();
    if (mounted) setState(() => activado = a);
  }

  @override
  Widget build(BuildContext c) => switch (activado) {
    null => const Scaffold(body: Center(child: CircularProgressIndicator(color: gold))),
    true => PinPage(alDesactivar: comprobar),
    false => ActivatePage(alActivar: comprobar),
  };
}

class Marca extends StatelessWidget {
  const Marca({super.key});
  @override
  Widget build(BuildContext c) => const Column(
    children: [
      Image(image: AssetImage('assets/icono.png'), width: 84, height: 84),
      SizedBox(height: 8),
      Text('BARSISTEM', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w900, letterSpacing: 2)),
      Text('POS TOUCH', style: TextStyle(color: gold, letterSpacing: 1.5)),
    ],
  );
}

/// Teclado numérico. El PIN nunca se pinta: solo puntos.
class PinPad extends StatelessWidget {
  const PinPad({super.key, required this.pin, required this.onChanged, required this.onOk, this.enabled = true});
  final String pin;
  final ValueChanged<String> onChanged;
  final VoidCallback onOk;
  final bool enabled;

  Widget tecla(Widget child, VoidCallback? tap, {Color? fondo, Color? color}) => Padding(
    padding: const EdgeInsets.all(5),
    child: SizedBox(
      height: 68,
      child: FilledButton(
        onPressed: enabled ? tap : null,
        style: FilledButton.styleFrom(
          backgroundColor: fondo ?? panel,
          foregroundColor: color ?? Colors.white,
          textStyle: const TextStyle(fontSize: 28, fontWeight: FontWeight.w600),
        ),
        child: child,
      ),
    ),
  );

  @override
  Widget build(BuildContext c) {
    Widget digito(String d) => Expanded(
      child: tecla(Text(d), pin.length < 6 ? () => onChanged(pin + d) : null),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < (pin.length < 4 ? 4 : pin.length); i++)
              Container(
                key: i < pin.length ? ValueKey('punto-lleno-$i') : null,
                margin: const EdgeInsets.all(8),
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: i < pin.length ? gold : Colors.transparent,
                  border: Border.all(color: i < pin.length ? gold : Colors.white38, width: 2),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        for (final fila in const [['1', '2', '3'], ['4', '5', '6'], ['7', '8', '9']])
          Row(children: [for (final d in fila) digito(d)]),
        Row(
          children: [
            Expanded(
              child: tecla(
                const Icon(Icons.backspace_outlined),
                pin.isEmpty ? null : () => onChanged(pin.substring(0, pin.length - 1)),
                fondo: navy,
              ),
            ),
            digito('0'),
            Expanded(
              child: tecla(const Icon(Icons.check, size: 32), pin.length >= 4 ? onOk : null, fondo: gold, color: navy),
            ),
          ],
        ),
      ],
    );
  }
}

class PinPage extends StatefulWidget {
  const PinPage({super.key, required this.alDesactivar});
  final VoidCallback alDesactivar;
  @override
  State<PinPage> createState() => _PinState();
}

class _PinState extends State<PinPage> {
  String pin = '', error = '';
  bool busy = false;
  DateTime? bloqueadoHasta;
  Timer? reloj;

  int get espera {
    final h = bloqueadoHasta;
    if (h == null) return 0;
    final s = h.difference(DateTime.now()).inSeconds + 1;
    return s > 0 ? s : 0;
  }

  @override
  void dispose() {
    reloj?.cancel();
    super.dispose();
  }

  Future<void> entrar() async {
    if (busy || pin.length < 4) return;
    setState(() {
      busy = true;
      error = '';
    });
    try {
      await api.entrarConPin(pin);
      if (!mounted) return;
      Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const TablesPage()));
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.codigo == 'terminal') {
        // El administrador desactivó este equipo: hay que activarlo de nuevo.
        await api.olvidarEquipo();
        widget.alDesactivar();
        return;
      }
      setState(() {
        pin = '';
        if (e.codigo == 'bloqueado') {
          bloqueadoHasta = DateTime.now().add(Duration(seconds: e.segundos));
          reloj?.cancel();
          reloj = Timer.periodic(const Duration(seconds: 1), (t) {
            if (!mounted || espera == 0) t.cancel();
            if (mounted) setState(() {});
          });
        } else {
          error = e.message;
        }
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          pin = '';
          error = errorText(e);
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext c) {
    final e = espera;
    final mensaje = e > 0
        ? 'Demasiados intentos. Espera ${e >= 60 ? '${(e / 60).ceil()} min' : '$e s'}.'
        : error.isNotEmpty
        ? error
        : busy
        ? 'Comprobando…'
        : 'Ingresa tu PIN';
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Column(
              children: [
                const Marca(),
                const SizedBox(height: 18),
                Text(
                  mensaje,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 17,
                    color: e > 0 || error.isNotEmpty ? red : Colors.white70,
                    fontWeight: e > 0 || error.isNotEmpty ? FontWeight.bold : FontWeight.normal,
                  ),
                ),
                const SizedBox(height: 8),
                PinPad(
                  pin: pin,
                  enabled: !busy && e == 0,
                  onChanged: (v) => setState(() {
                    pin = v;
                    error = '';
                  }),
                  onOk: entrar,
                ),
                const SizedBox(height: 10),
                TextButton(
                  onPressed: () => Navigator.push(c, MaterialPageRoute(builder: (_) => const LoginPage())),
                  child: const Text('Entrar con usuario y contraseña'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Un equipo nuevo no puede pedir PIN hasta que un administrador lo activa.
class ActivatePage extends StatefulWidget {
  const ActivatePage({super.key, required this.alActivar});
  final VoidCallback alActivar;
  @override
  State<ActivatePage> createState() => _ActivateState();
}

class _ActivateState extends State<ActivatePage> {
  final nombre = TextEditingController(text: 'Tablet barra'),
      user = TextEditingController(),
      password = TextEditingController();
  List<Local>? locales;
  int? localId;
  String error = '';
  bool busy = false;

  @override
  void dispose() {
    nombre.dispose();
    user.dispose();
    password.dispose();
    super.dispose();
  }

  Future<void> activar() async {
    if (busy) return;
    if (nombre.text.trim().isEmpty || user.text.trim().isEmpty || password.text.isEmpty) {
      setState(() => error = 'Completa el nombre del equipo, el usuario y la contraseña');
      return;
    }
    if (locales != null && localId == null) {
      setState(() => error = 'Elige en qué local está este equipo');
      return;
    }
    setState(() {
      busy = true;
      error = '';
    });
    try {
      await api.activarEquipo(
        usuario: user.text.trim(),
        password: password.text,
        nombre: nombre.text.trim(),
        sucursalId: localId,
      );
      widget.alActivar();
    } on ElegirLocal catch (e) {
      if (mounted) setState(() => locales = e.locales);
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext c) => Scaffold(
    body: Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            children: [
              const Marca(),
              const SizedBox(height: 20),
              const Text('Activar este equipo', style: TextStyle(fontSize: 21, fontWeight: FontWeight.bold)),
              const SizedBox(height: 6),
              const Text(
                'Todavía no está autorizado para pedir PIN. Un administrador lo activa una sola vez.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white60),
              ),
              const SizedBox(height: 16),
              TextField(controller: nombre, decoration: campo('Nombre del equipo', Icons.tablet_android)),
              const SizedBox(height: 10),
              if (locales != null) ...[
                DropdownButtonFormField<int>(
                  initialValue: localId,
                  decoration: campo('Local donde está', Icons.store_outlined),
                  items: [for (final l in locales!) DropdownMenuItem(value: l.id, child: Text(l.nombre))],
                  onChanged: (v) => setState(() => localId = v),
                ),
                const SizedBox(height: 10),
              ],
              TextField(
                controller: user,
                autocorrect: false,
                textInputAction: TextInputAction.next,
                decoration: campo('Usuario administrador', Icons.person_outline),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: password,
                obscureText: true,
                onSubmitted: (_) => activar(),
                decoration: campo('Contraseña', Icons.lock_outline),
              ),
              if (error.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(error, textAlign: TextAlign.center, style: const TextStyle(color: red)),
                ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: busy ? null : activar,
                  child: Text(busy ? 'ACTIVANDO…' : 'ACTIVAR ESTE EQUIPO'),
                ),
              ),
              TextButton(
                onPressed: () => Navigator.push(c, MaterialPageRoute(builder: (_) => const LoginPage())),
                child: const Text('Entrar con usuario y contraseña'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});
  @override
  State<LoginPage> createState() => _LoginState();
}

class _LoginState extends State<LoginPage> {
  final user = TextEditingController(), password = TextEditingController();
  String error = '';
  bool busy = false;

  @override
  void initState() {
    super.initState();
    api.lastUser().then((u) {
      if (mounted && u != null && user.text.isEmpty) user.text = u;
    });
  }

  @override
  void dispose() {
    user.dispose();
    password.dispose();
    super.dispose();
  }

  Future<void> login() async {
    if (busy) return;
    if (user.text.trim().isEmpty || password.text.isEmpty) {
      setState(() => error = 'Escribe tu usuario y contraseña');
      return;
    }
    setState(() {
      busy = true;
      error = '';
    });
    try {
      await api.login(user.text.trim(), password.text);
      if (!mounted) return;
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (_) => const TablesPage()),
        (_) => false,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        password.clear();
        error = errorText(e);
      });
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext c) => Scaffold(
    appBar: AppBar(),
    body: Center(
      child: SingleChildScrollView(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Marca(),
                const SizedBox(height: 28),
                const Text('Iniciar sesión', style: TextStyle(fontSize: 21, fontWeight: FontWeight.bold)),
                const SizedBox(height: 18),
                TextField(
                  controller: user,
                  autocorrect: false,
                  textInputAction: TextInputAction.next,
                  decoration: campo('Usuario', Icons.person_outline),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: password,
                  obscureText: true,
                  onSubmitted: (_) => login(),
                  decoration: campo('Contraseña', Icons.lock_outline),
                ),
                if (error.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(error, textAlign: TextAlign.center, style: const TextStyle(color: red)),
                  ),
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: busy ? null : login,
                    child: busy
                        ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 3))
                        : const Text('ENTRAR'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// Reinicia el contador con cada toque. El bloqueo no modifica ninguna cuenta.
/// Envuelve al Navigator completo para ver los toques de todas las pantallas,
/// hojas y diálogos. El tiempo lo dicta la configuración del servidor.
class IdleGuard extends StatefulWidget {
  const IdleGuard({super.key, required this.child, required this.onLock});
  final Widget child;
  final Future<void> Function() onLock;
  @override
  State<IdleGuard> createState() => _IdleGuardState();
}

class _IdleGuardState extends State<IdleGuard> with WidgetsBindingObserver {
  Timer? _timer;
  bool _locking = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _reset();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _reset();
    } else {
      _timer?.cancel();
    }
  }

  void _reset() {
    _timer?.cancel();
    _timer = Timer(Duration(seconds: api.inactividadSeg), _lock);
  }

  Future<void> _lock() async {
    if (_locking) return;
    _locking = true;
    try {
      await widget.onLock();
    } finally {
      _locking = false;
    }
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerDown: (_) => _reset(),
    onPointerMove: (_) => _reset(),
    child: widget.child,
  );
}

/// AUTORIZACIÓN DE SUPERVISOR. Quien ya puede autorizar confirma con un toque;
/// el resto necesita el PIN de un supervisor. Devuelve null si se cancela.
Future<({String pin, String motivo})?> pedirAutorizacion(BuildContext context, String titulo, String detalle) {
  var pin = '', motivo = '';
  const motivos = ['Error al tomar la orden', 'El cliente cambió de idea', 'Producto agotado'];
  return showDialog<({String pin, String motivo})>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(
        title: Text(api.puedeAutorizar ? titulo : 'AUTORIZACIÓN DE SUPERVISOR'),
        content: SizedBox(
          width: 340,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(api.puedeAutorizar ? detalle : '$titulo: $detalle', style: const TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final m in motivos)
                      ChoiceChip(
                        label: Text(m),
                        selected: motivo == m,
                        onSelected: (_) => set(() => motivo = motivo == m ? '' : m),
                      ),
                  ],
                ),
                if (!api.puedeAutorizar) ...[
                  const SizedBox(height: 12),
                  const Text('PIN del supervisor', style: TextStyle(color: Colors.white70)),
                  PinPad(
                    pin: pin,
                    onChanged: (v) => set(() => pin = v),
                    onOk: () => Navigator.pop(c, (pin: pin, motivo: motivo)),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('No cancelar')),
          if (api.puedeAutorizar)
            FilledButton(
              onPressed: () => Navigator.pop(c, (pin: '', motivo: motivo)),
              child: const Text('Confirmar'),
            ),
        ],
      ),
    ),
  );
}

class TablesPage extends StatefulWidget {
  const TablesPage({super.key});
  @override
  State<TablesPage> createState() => _TablesState();
}

class _TablesState extends State<TablesPage> {
  String filter = 'Todas', error = '';
  bool loading = true;
  Estado estado = const Estado([], [], []);
  String vistas = '';
  Timer? poll;

  @override
  void initState() {
    super.initState();
    load();
    poll = Timer.periodic(const Duration(seconds: 5), (_) => check());
  }

  @override
  void dispose() {
    poll?.cancel();
    super.dispose();
  }

  void snack(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> load({bool silencioso = false}) async {
    if (!silencioso) {
      setState(() {
        loading = true;
        error = '';
      });
    }
    try {
      final e = await api.estado();
      if (mounted) {
        setState(() {
          estado = e;
          error = '';
        });
      }
    } catch (e) {
      if (mounted && !silencioso) setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  /// Sondeo: solo vuelve a pedir la pantalla si algo cambió en el servidor.
  Future<void> check() async {
    final state = WidgetsBinding.instance.lifecycleState;
    if (loading || !api.loggedIn || (state != null && state != AppLifecycleState.resumed)) return;
    try {
      final c = await api.cambios();
      final ahora = '${c['mesas']}|${c['inventario']}|${c['config']}';
      if (ahora != vistas) {
        vistas = ahora;
        await load(silencioso: true);
      }
    } catch (e) {
      errorText(e);
    }
  }

  Future<void> open(MesaPos t, {Orden? orden}) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => OrderPage(mesa: t, estado: estado, inicial: orden)),
    );
    if (mounted) await load(silencioso: true);
  }

  Future<void> nuevaMesa() async {
    final nombre = TextEditingController();
    final tipo = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Nueva mesa'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Se agrega al plano del local con el número que sigue. Caja también la verá.'),
            const SizedBox(height: 12),
            TextField(
              controller: nombre,
              maxLength: 24,
              textCapitalization: TextCapitalization.words,
              decoration: campo('Nombre (opcional): VIP, Terraza…', Icons.label_outline),
            ),
          ],
        ),
        actions: [
          OutlinedButton(onPressed: () => Navigator.pop(c, 'silla'), child: const Text('SILLA DE BARRA')),
          FilledButton(onPressed: () => Navigator.pop(c, 'mesa'), child: const Text('MESA')),
        ],
      ),
    );
    if (tipo == null || !mounted) return;
    try {
      final m = await api.crearMesa(tipo, nombre: nombre.text.trim());
      if (!mounted) return;
      snack('${m.etiqueta} creada');
      await open(m);
    } catch (e) {
      if (mounted) snack(errorText(e));
    }
  }

  Future<void> nuevoCliente() async {
    final nombre = TextEditingController();
    final n = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Cliente sin mesa'),
        content: TextField(
          controller: nombre,
          autofocus: true,
          maxLength: 40,
          textCapitalization: TextCapitalization.words,
          decoration: campo('Nombre del cliente', Icons.person_outline),
          onSubmitted: (v) => Navigator.pop(c, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(c, nombre.text), child: const Text('ABRIR CUENTA')),
        ],
      ),
    );
    if (n == null || n.trim().isEmpty || !mounted) return;
    try {
      final o = await api.crearCliente(n.trim());
      if (mounted) await open(o.mesa, orden: o);
    } catch (e) {
      if (mounted) snack(errorText(e));
    }
  }

  @override
  Widget build(BuildContext c) {
    final mesas = estado.mesas;
    final shown = mesas.where((t) => switch (filter) {
      'Mías' => t.meseraId == api.usuarioId && !t.libre,
      'Libres' => t.libre,
      _ => true,
    }).toList();
    return Scaffold(
      appBar: AppBar(
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('MONACO BAR', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1.5)),
            Text('POS TOUCH · SOLO ÓRDENES', style: TextStyle(color: gold, fontSize: 10, letterSpacing: 1.2)),
          ],
        ),
        actions: [
          IconButton(onPressed: loading ? null : load, icon: const Icon(Icons.refresh)),
          IconButton(
            tooltip: 'Impresora y comandas',
            onPressed: () => Navigator.push(c, MaterialPageRoute(builder: (_) => const PrinterPage())),
            icon: const Icon(Icons.print_outlined),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilledButton.icon(
              onPressed: lockSession,
              style: FilledButton.styleFrom(backgroundColor: red.withValues(alpha: .25), foregroundColor: Colors.white),
              icon: const Icon(Icons.lock_outline),
              label: const Text('BLOQUEAR'),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            margin: const EdgeInsets.fromLTRB(16, 6, 16, 0),
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(color: const Color(0xff223440), borderRadius: BorderRadius.circular(12)),
            child: Row(
              children: [
                const Icon(Icons.badge_outlined, color: gold),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    'Te damos la bienvenida, ${api.nombre}',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                Text(
                  api.rol.toUpperCase(),
                  style: const TextStyle(color: gold, fontSize: 11, fontWeight: FontWeight.bold),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
            child: Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: nuevoCliente,
                    icon: const Icon(Icons.person_add_alt),
                    label: const Text('CLIENTE SIN MESA'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: nuevaMesa,
                    icon: const Icon(Icons.add),
                    label: const Text('NUEVA MESA'),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(
            height: 46,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                for (final s in const ['Todas', 'Mías', 'Libres'])
                  Padding(
                    padding: const EdgeInsets.only(right: 7),
                    child: ChoiceChip(
                      label: Text(s),
                      selected: filter == s,
                      onSelected: (_) => setState(() => filter = s),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: loading && mesas.isEmpty
                ? const Center(child: CircularProgressIndicator(color: gold))
                : error.isNotEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(error, textAlign: TextAlign.center, style: const TextStyle(color: red)),
                        ),
                        FilledButton(onPressed: load, child: const Text('REINTENTAR')),
                      ],
                    ),
                  )
                : shown.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        mesas.isEmpty
                            ? 'Este local todavía no tiene mesas. Crea la primera con NUEVA MESA, o ábrele cuenta a un CLIENTE SIN MESA.'
                            : 'No hay nada en "$filter".',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white54),
                      ),
                    ),
                  )
                : GridView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 7, 16, 13),
                    gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 190,
                      mainAxisExtent: 132,
                      crossAxisSpacing: 9,
                      mainAxisSpacing: 9,
                    ),
                    itemCount: shown.length,
                    itemBuilder: (_, i) => TableTile(shown[i], () => open(shown[i])),
                  ),
          ),
        ],
      ),
    );
  }
}

class TableTile extends StatelessWidget {
  const TableTile(this.t, this.tap, {super.key});
  final MesaPos t;
  final VoidCallback tap;
  @override
  Widget build(BuildContext c) {
    final x = estadoColor(t.estado);
    return Material(
      color: t.libre ? panel : Color.alphaBlend(x.withValues(alpha: .10), panel),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: tap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: x.withValues(alpha: .8), width: 1.5),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(t.esCliente ? Icons.person_outline : Icons.table_restaurant, color: x, size: 20),
                  const SizedBox(width: 6),
                  if (t.esCliente)
                    const Text('SIN MESA', style: TextStyle(fontSize: 10, color: Colors.white60, letterSpacing: 1)),
                  const Spacer(),
                  if (api.tieneBorrador(t.id))
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(color: amber, borderRadius: BorderRadius.circular(9)),
                      child: const Text(
                        'SIN ENVIAR',
                        style: TextStyle(fontSize: 9, color: navy, fontWeight: FontWeight.bold),
                      ),
                    ),
                ],
              ),
              const Spacer(),
              Text(
                t.etiqueta,
                style: TextStyle(fontSize: t.esCliente ? 18 : 22, height: 1.1, fontWeight: FontWeight.w900),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 4),
              Text(
                estadoLabel(t.estado),
                style: TextStyle(fontSize: 10, color: x, fontWeight: FontWeight.bold, letterSpacing: .5),
              ),
              if (t.total > 0)
                Text(
                  '${money(t.total)}${t.meseraNombre.isEmpty ? '' : ' · ${t.meseraNombre}'}',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class OrderPage extends StatefulWidget {
  const OrderPage({super.key, required this.mesa, required this.estado, this.inicial});
  final MesaPos mesa;
  final Estado estado;
  final Orden? inicial;
  @override
  State<OrderPage> createState() => _OrderState();
}

class _OrderState extends State<OrderPage> {
  String cat = 'Todos', search = '';
  Orden? orden;
  int? puestoId;
  bool busy = false;
  // La misma lista que guarda `api`: por eso sobrevive al bloqueo.
  late final List<Borrador> pending = api.borradorDe(widget.mesa.id);

  int get mesaId => widget.mesa.id;
  String get etiqueta => orden?.mesa.etiqueta ?? widget.mesa.etiqueta;
  Puesto? get puesto {
    final o = orden;
    if (o == null || o.puestos.isEmpty) return null;
    return o.puestos.where((p) => p.id == puestoId).firstOrNull ?? o.puestos.first;
  }

  int get pendingCount => pending.fold<int>(0, (s, l) => s + l.cantidad);

  @override
  void initState() {
    super.initState();
    orden = widget.inicial;
    if (orden == null) cargar();
  }

  void snack(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> cargar() async {
    try {
      final o = await api.orden(mesaId);
      if (mounted) setState(() => orden = o);
    } catch (e) {
      if (!mounted) return;
      snack(errorText(e));
      if (e is ApiException && e.codigo == 'ajena') Navigator.pop(context);
    }
  }

  /// Corre una operación contra el servidor, una a la vez. Devuelve si salió bien.
  Future<bool> hacer(Future<void> Function() f) async {
    if (busy) return false;
    setState(() => busy = true);
    try {
      await f();
      return true;
    } on ApiException catch (e) {
      if (mounted) snack(errorText(e));
      // La cuenta cambió por debajo: se trae lo que hay ahora.
      if (e.codigo == 'cambio' || e.codigo == 'catalogo') await cargar();
      // Otra persona tomó esta mesa mientras tanto: ya no es de esta pantalla.
      // Lo que no se envió se queda guardado para ponerlo en otra mesa.
      if (e.codigo == 'ajena' && mounted) Navigator.pop(context);
      return false;
    } catch (e) {
      if (mounted) snack(errorText(e));
      return false;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void add(Producto p) => setState(() {
    final l = pending.where((x) => x.producto.id == p.id && x.nota.isEmpty).firstOrNull;
    if (l == null) {
      pending.add(Borrador(p));
    } else {
      l.cantidad++;
    }
  });

  Future<void> send() async {
    if (busy || pending.isEmpty) return;
    var reabrir = false;
    if (orden?.pendienteDeCobro ?? false) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Cuenta pendiente de cobro'),
          content: const Text(
            'Esta cuenta ya pidió cobro. Si agregas productos vuelve a quedar ABIERTA y habrá que solicitar el cobro otra vez.',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('No agregar')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Agregar igual')),
          ],
        ),
      );
      if (ok != true) return;
      reabrir = true;
    }
    final ok = await hacer(() async {
      final o = await api.enviar(mesaId, puesto?.id, List.of(pending), reabrir: reabrir);
      pending.clear();
      orden = o;
    });
    // La comanda: solo lo que se acaba de enviar, no la cuenta entera.
    if (ok) imprimirPendiente();
    if (ok && mounted) {
      snack('Orden enviada · $etiqueta');
      Navigator.pop(context); // Enviar y seguir atendiendo.
    }
  }

  Future<void> nota(Borrador l) async {
    const rapidas = ['Sin hielo', 'Poco azúcar', 'Bien frío', 'Para llevar', 'Sin limón'];
    final texto = TextEditingController(text: l.nota);
    final n = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Nota · ${l.producto.nombre}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final r in rapidas) ActionChip(label: Text(r), onPressed: () => Navigator.pop(c, r)),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: texto,
              maxLength: 80,
              decoration: campo('Otra indicación', Icons.edit_note),
              onSubmitted: (v) => Navigator.pop(c, v),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, ''), child: const Text('Quitar nota')),
          FilledButton(onPressed: () => Navigator.pop(c, texto.text), child: const Text('Guardar')),
        ],
      ),
    );
    if (n != null && mounted) setState(() => l.nota = n.trim());
  }

  /// Quitar algo que ya se envió no es un toque más: lo permite un supervisor.
  Future<void> cancelar(LineaOrden l) async {
    final p = puesto;
    if (p == null) return;
    var cuantas = l.cantidad.toInt();
    if (cuantas > 1) {
      final elegido = await showDialog<int>(
        context: context,
        builder: (c) => SimpleDialog(
          title: Text('Cancelar ${l.nombre}'),
          children: [
            SimpleDialogOption(onPressed: () => Navigator.pop(c, 1), child: const Text('Quitar 1')),
            SimpleDialogOption(
              onPressed: () => Navigator.pop(c, cuantas),
              child: Text('Eliminar los $cuantas'),
            ),
          ],
        ),
      );
      if (elegido == null || !mounted) return;
      cuantas = elegido;
    }
    final a = await pedirAutorizacion(context, 'Cancelar producto enviado', '$cuantas × ${l.nombre}');
    if (a == null) return;
    final vacia = orden?.puestos.fold<int>(0, (s, x) => s + x.lineas.length) == 1 && cuantas == l.cantidad;
    final ok = await hacer(() async => orden = await api.cancelar(mesaId, p.id, l, cuantas, a.pin, a.motivo));
    // Quien despacha tiene que enterarse de que ya no va.
    if (ok) imprimirPendiente();
    if (!ok || !mounted) return;
    snack('Cancelado: $cuantas × ${l.nombre}');
    // La cuenta de un cliente sin mesa desaparece al quedarse vacía.
    if (vacia && widget.mesa.esCliente) Navigator.pop(context);
  }

  Future<void> anular() async {
    final a = await pedirAutorizacion(context, 'Anular la orden completa', '$etiqueta · ${money(orden?.total ?? 0)}');
    if (a == null) return;
    final ok = await hacer(() => api.anular(mesaId, a.pin, a.motivo));
    if (ok) imprimirPendiente();
    if (ok && mounted) {
      snack('Orden anulada · $etiqueta');
      Navigator.pop(context);
    }
  }

  /// Ponerle nombre a la mesa ("VIP"), o corregir el de un cliente sin mesa.
  Future<void> ponerNombre() async {
    final m = orden?.mesa ?? widget.mesa;
    final texto = TextEditingController(text: m.esCliente ? m.etiqueta : m.nombre);
    final n = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(m.esCliente ? 'Nombre del cliente' : 'Nombre de la mesa ${m.numero}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!m.esCliente)
              Text(
                'Con nombre, así se verá aquí, en caja y en la factura. Sin nombre vuelve a ser "Mesa ${m.numero}".',
                style: const TextStyle(color: Colors.white70),
              ),
            const SizedBox(height: 12),
            TextField(
              controller: texto,
              autofocus: true,
              maxLength: m.esCliente ? 40 : 24,
              textCapitalization: TextCapitalization.words,
              decoration: campo(m.esCliente ? 'Nombre del cliente' : 'VIP, Terraza, Cumpleaños…', Icons.label_outline),
              onSubmitted: (v) => Navigator.pop(c, v),
            ),
          ],
        ),
        actions: [
          if (!m.esCliente) TextButton(onPressed: () => Navigator.pop(c, ''), child: const Text('Quitar nombre')),
          FilledButton(onPressed: () => Navigator.pop(c, texto.text), child: const Text('Guardar')),
        ],
      ),
    );
    if (n == null || !mounted) return;
    if (m.esCliente && n.trim().isEmpty) return;
    final ok = await hacer(() async => orden = await api.renombrar(mesaId, n.trim()));
    if (ok && mounted) snack('Ahora se llama $etiqueta');
  }

  bool faltaEnviar() {
    if (pending.isEmpty) return false;
    snack('Envía primero los productos que faltan.');
    return true;
  }

  Future<void> solicitarCobro() async {
    if (faltaEnviar()) return;
    final ok = await hacer(() async => orden = await api.solicitarCobro(mesaId));
    if (ok && mounted) {
      snack('Cobro solicitado · $etiqueta · ${money(orden?.total ?? 0)}');
      Navigator.pop(context);
    }
  }

  /// CREAR FACTURA: la prepara y la muestra. No cobra; eso es de caja.
  Future<void> crearFactura() async {
    if (faltaEnviar()) return;
    if (!await hacer(() async => orden = await api.factura(mesaId)) || !mounted) return;
    final o = orden!;
    final pedir = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Factura · ${o.mesa.etiqueta}'),
        content: SizedBox(
          width: 360,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Factura preparada. Todavía NO está pagada: el cobro lo registra caja.',
                  style: TextStyle(color: Colors.white70),
                ),
                const Divider(),
                for (final l in o.puestos.expand((p) => p.lineas))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      children: [
                        Expanded(child: Text('${qtyText(l.cantidad)}x ${l.nombre}')),
                        Text(money(l.neto)),
                      ],
                    ),
                  ),
                const Divider(),
                importe('SUBTOTAL', o.subtotal),
                importe('IMPUESTOS', o.itbis),
                Row(
                  children: [
                    const Text('TOTAL', style: TextStyle(fontWeight: FontWeight.bold)),
                    const Spacer(),
                    Text(
                      money(o.total),
                      style: const TextStyle(color: gold, fontSize: 22, fontWeight: FontWeight.w900),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cerrar')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('SOLICITAR COBRO')),
        ],
      ),
    );
    if (pedir == true && mounted) await solicitarCobro();
  }

  Future<void> cambiarMesa() async {
    final libres = widget.estado.mesas
        .where((m) => m.libre && m.tipo != 'billar' && !m.esCliente && m.id != mesaId)
        .toList();
    final destino = await showDialog<MesaPos>(
      context: context,
      builder: (c) => SimpleDialog(
        title: Text('Pasar $etiqueta a…'),
        children: libres.isEmpty
            ? [const Padding(padding: EdgeInsets.all(24), child: Text('No hay mesas libres.'))]
            : [
                for (final m in libres)
                  SimpleDialogOption(onPressed: () => Navigator.pop(c, m), child: Text(m.etiqueta)),
              ],
      ),
    );
    if (destino == null) return;
    final ok = await hacer(() async {
      await api.mover(mesaId, destino.id);
      // Lo que estaba sin enviar se va con la cuenta.
      api.borradorDe(destino.id).addAll(pending);
      pending.clear();
    });
    if (ok && mounted) {
      snack('Cuenta pasada a ${destino.etiqueta}');
      Navigator.pop(context);
    }
  }

  static Widget importe(String name, double n) => Row(
    children: [
      Text(name, style: const TextStyle(color: Colors.white60)),
      const Spacer(),
      Text(money(n), style: const TextStyle(color: Colors.white60)),
    ],
  );

  Widget cuenta({VoidCallback? cerrar}) {
    final o = orden;
    final sent = puesto?.lineas ?? const <LineaOrden>[];
    final sub = (o?.subtotal ?? 0) + pending.fold<double>(0, (s, l) => s + l.neto);
    final tax = (o?.itbis ?? 0) + pending.fold<double>(0, (s, l) => s + l.itbisCon(api.itbisRate));
    final enviado = o?.tieneEnviado ?? false;
    void y(Future<void> Function() f) {
      cerrar?.call();
      f();
    }

    return Container(
      color: panel,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    enviado && o?.mesa.orden != null ? 'ORDEN #${o!.mesa.orden}' : 'ORDEN NUEVA',
                    style: const TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1),
                  ),
                ),
                Text(
                  enviado ? estadoLabel(o!.mesa.estado) : 'LIBRE',
                  style: TextStyle(
                    color: estadoColor(enviado ? o!.mesa.estado : 'libre'),
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: o == null
                ? const Center(child: CircularProgressIndicator(color: gold))
                : sent.isEmpty && pending.isEmpty
                ? const Center(
                    child: Text('Toca un producto para agregarlo', style: TextStyle(color: Colors.white54)),
                  )
                : ListView(
                    padding: const EdgeInsets.all(12),
                    children: [
                      for (final l in sent) sentLine(l),
                      for (final l in pending) pendingLine(l),
                    ],
                  ),
          ),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: const BoxDecoration(border: Border(top: BorderSide(color: Color(0xff334954)))),
            child: Column(
              children: [
                importe('SUBTOTAL', sub),
                importe('IMPUESTOS', tax),
                const SizedBox(height: 4),
                Row(
                  children: [
                    const Text('TOTAL', style: TextStyle(fontWeight: FontWeight.bold)),
                    const Spacer(),
                    Text(
                      money(sub + tax),
                      style: const TextStyle(color: gold, fontSize: 23, fontWeight: FontWeight.w900),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  height: 62,
                  child: FilledButton.icon(
                    onPressed: busy || pending.isEmpty ? null : () => y(send),
                    icon: const Icon(Icons.send),
                    label: Text(busy ? 'ENVIANDO…' : 'ENVIAR ORDEN', style: const TextStyle(fontSize: 18)),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: busy || !enviado ? null : () => y(crearFactura),
                        child: const Text('CREAR FACTURA', textAlign: TextAlign.center),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: busy || !enviado || (o?.pendienteDeCobro ?? false) ? null : () => y(solicitarCobro),
                        style: OutlinedButton.styleFrom(foregroundColor: gold),
                        child: const Text('SOLICITAR COBRO', textAlign: TextAlign.center),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget sentLine(LineaOrden l) => InkWell(
    onTap: busy ? null : () => cancelar(l),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        children: [
          const Icon(Icons.check_circle, color: green, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${qtyText(l.cantidad)} × ${l.nombre}'),
                if (l.nota.isNotEmpty) Text(l.nota, style: const TextStyle(color: amber, fontSize: 12)),
              ],
            ),
          ),
          Text(money(l.neto), style: const TextStyle(color: gold)),
          const SizedBox(width: 6),
          const Icon(Icons.remove_circle_outline, color: Colors.white38, size: 20),
        ],
      ),
    ),
  );

  Widget pendingLine(Borrador l) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Divider(),
      Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l.producto.nombre, style: const TextStyle(fontWeight: FontWeight.bold)),
                if (l.nota.isNotEmpty) Text(l.nota, style: const TextStyle(color: amber, fontSize: 12)),
              ],
            ),
          ),
          Text(money(l.neto), style: const TextStyle(color: gold)),
        ],
      ),
      Row(
        children: [
          IconButton(
            iconSize: 30,
            onPressed: l.cantidad <= 1 ? null : () => setState(() => l.cantidad--),
            icon: const Icon(Icons.remove_circle_outline),
          ),
          Text('${l.cantidad}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
          IconButton(
            iconSize: 30,
            onPressed: () => setState(() => l.cantidad++),
            icon: const Icon(Icons.add_circle_outline),
          ),
          TextButton.icon(
            onPressed: () => nota(l),
            icon: const Icon(Icons.edit_note),
            label: const Text('NOTA'),
          ),
          const Spacer(),
          IconButton(
            iconSize: 28,
            onPressed: () => setState(() => pending.remove(l)),
            icon: const Icon(Icons.delete_outline, color: red),
          ),
        ],
      ),
    ],
  );

  void sheet() => showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => FractionallySizedBox(
        heightFactor: .9,
        // Lo que se toca dentro de la hoja también cambia esta pantalla.
        child: Listener(
          onPointerUp: (_) => Future.microtask(() {
            if (c.mounted) set(() {});
          }),
          child: cuenta(cerrar: () => Navigator.pop(c)),
        ),
      ),
    ),
  ).then((_) {
    if (mounted) setState(() {});
  });

  @override
  Widget build(BuildContext c) {
    final productos = widget.estado.productos;
    final cats = ['Todos', ...widget.estado.categorias];
    final list = productos
        .where((p) => (cat == 'Todos' || p.categoria == cat) && p.nombre.toLowerCase().contains(search.toLowerCase()))
        .toList();
    final o = orden;
    return Scaffold(
      appBar: AppBar(
        title: Text(etiqueta, style: const TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          IconButton(
            onPressed: sheet,
            icon: Badge(
              isLabelVisible: pending.isNotEmpty,
              label: Text('$pendingCount'),
              child: const Icon(Icons.receipt_long),
            ),
          ),
          PopupMenuButton<String>(
            onSelected: (v) => switch (v) {
              'nombre' => ponerNombre(),
              'mover' => cambiarMesa(),
              'comandas' => Navigator.push(c, MaterialPageRoute(builder: (_) => PrinterPage(mesaId: mesaId, titulo: etiqueta))),
              _ => anular(),
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'nombre', child: Text('Poner nombre')),
              const PopupMenuItem(value: 'comandas', child: Text('Reimprimir comandas')),
              PopupMenuItem(value: 'mover', enabled: o?.tieneEnviado ?? false, child: const Text('Cambiar de mesa')),
              PopupMenuItem(value: 'anular', enabled: o?.tieneEnviado ?? false, child: const Text('Anular la orden')),
            ],
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (c, b) {
          final wide = b.maxWidth > 850;
          final menu = Column(
            children: [
              if (o != null && o.puestos.length > 1)
                SizedBox(
                  height: 52,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
                    children: [
                      for (final x in o.puestos)
                        Padding(
                          padding: const EdgeInsets.only(right: 7),
                          child: ChoiceChip(
                            avatar: const Icon(Icons.person_outline, size: 18),
                            label: Text(x.nombre),
                            selected: x.id == puesto?.id,
                            onSelected: (_) => setState(() => puestoId = x.id),
                          ),
                        ),
                    ],
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
                child: TextField(
                  onChanged: (v) => setState(() => search = v),
                  decoration: InputDecoration(
                    hintText: 'Buscar producto',
                    prefixIcon: const Icon(Icons.search),
                    filled: true,
                    fillColor: panel,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  ),
                ),
              ),
              SizedBox(
                height: 50,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  children: [
                    for (final x in cats)
                      Padding(
                        padding: const EdgeInsets.only(right: 7),
                        child: ChoiceChip(
                          label: Text(x.toUpperCase()),
                          selected: cat == x,
                          onSelected: (_) => setState(() => cat = x),
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: GridView.builder(
                  padding: const EdgeInsets.all(14),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 180,
                    mainAxisExtent: 132,
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                  ),
                  itemCount: list.length,
                  itemBuilder: (_, i) => ProductTile(list[i], () => add(list[i])),
                ),
              ),
            ],
          );
          return wide
              ? Row(
                  children: [
                    Expanded(child: menu),
                    SizedBox(width: 380, child: cuenta()),
                  ],
                )
              : Column(
                  children: [
                    Expanded(child: menu),
                    Material(
                      color: const Color(0xff223440),
                      child: InkWell(
                        onTap: sheet,
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Row(
                            children: [
                              Badge(
                                isLabelVisible: pending.isNotEmpty,
                                label: Text('$pendingCount'),
                                child: const Icon(Icons.receipt_long, color: gold),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  busy
                                      ? 'Enviando…'
                                      : pending.isEmpty
                                      ? 'Ver la cuenta'
                                      : '$pendingCount por enviar · toca para ENVIAR',
                                ),
                              ),
                              Text(
                                money((o?.total ?? 0) + pending.fold<double>(0, (s, l) => s + l.neto + l.itbisCon(api.itbisRate))),
                                style: const TextStyle(color: gold, fontSize: 18, fontWeight: FontWeight.bold),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                );
        },
      ),
    );
  }
}

class ProductTile extends StatelessWidget {
  const ProductTile(this.p, this.tap, {super.key});
  final Producto p;
  final VoidCallback tap;
  @override
  Widget build(BuildContext c) => Material(
    color: panel,
    borderRadius: BorderRadius.circular(13),
    child: InkWell(
      onTap: tap,
      borderRadius: BorderRadius.circular(13),
      child: Padding(
        padding: const EdgeInsets.all(11),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(iconFor(p.categoria), color: gold, size: 22),
                const Spacer(),
                if (p.agotado)
                  const Text(
                    'SIN EXISTENCIA',
                    style: TextStyle(color: amber, fontSize: 9, fontWeight: FontWeight.bold),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Expanded(child: NombreCompleto(p.nombre)),
            Text(money(p.precio), style: const TextStyle(color: gold, fontWeight: FontWeight.bold)),
          ],
        ),
      ),
    ),
  );
}

/// Nombre de producto que siempre se ve completo: usa el espacio que tenga y,
/// si no cabe, achica la letra en vez de cortarlo con "…".
class NombreCompleto extends StatelessWidget {
  const NombreCompleto(this.texto, {super.key});
  final String texto;
  @override
  Widget build(BuildContext c) => LayoutBuilder(
    builder: (c, box) {
      final escala = MediaQuery.textScalerOf(c);
      var size = 15.0;
      TextStyle style() => TextStyle(fontWeight: FontWeight.bold, fontSize: size, height: 1.1);
      while (size > 9) {
        final tp = TextPainter(
          text: TextSpan(text: texto, style: style()),
          textDirection: TextDirection.ltr,
          textScaler: escala,
        )..layout(maxWidth: box.maxWidth);
        final cabe = tp.height <= box.maxHeight && !tp.didExceedMaxLines;
        tp.dispose();
        if (cabe) break;
        size -= 0.5;
      }
      return Align(
        alignment: Alignment.bottomLeft,
        child: Text(texto, style: style()),
      );
    },
  );
}

/// Impresora de comandas: cuál es, y reimprimir las recientes (se acabó el
/// papel, se perdió el ticket). Con [mesaId] muestra solo las de esa mesa.
class PrinterPage extends StatefulWidget {
  const PrinterPage({super.key, this.mesaId, this.titulo = ''});
  final int? mesaId;
  final String titulo;
  @override
  State<PrinterPage> createState() => _PrinterState();
}

class _PrinterState extends State<PrinterPage> {
  List<({String nombre, String mac})>? encontradas;
  List<String>? enRed;
  double? buscandoRed;
  List<Comanda>? comandas;
  String error = '';
  bool busy = false;
  final imprimiendo = <int>{};

  @override
  void initState() {
    super.initState();
    cargarComandas();
  }

  void snack(String text) => avisos.currentState?.showSnackBar(SnackBar(content: Text(text)));

  Future<void> cargarComandas() async {
    if (!api.loggedIn) return;
    try {
      final l = await api.comandas(mesaId: widget.mesaId);
      if (mounted) setState(() => comandas = l);
    } catch (e) {
      if (mounted) setState(() => comandas = []);
    }
  }

  Future<void> buscarRed() async {
    setState(() {
      busy = true;
      error = '';
      encontradas = null;
      enRed = null;
      buscandoRed = 0;
    });
    try {
      final l = await Impresora.buscarEnRed(
        progreso: (p) {
          if (mounted) setState(() => buscandoRed = p);
        },
      );
      if (mounted) setState(() => enRed = l);
    } on ApiException catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (_) {
      if (mounted) setState(() => error = 'No se pudo buscar en la red WiFi.');
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          buscandoRed = null;
        });
      }
    }
  }

  Future<void> elegirRed(String ip, int puerto) async {
    await impresora.elegirRed(ip, nuevoPuerto: puerto);
    if (!mounted) return;
    setState(() {
      enRed = null;
      error = '';
    });
    snack('Impresora WiFi elegida (${impresora.direccion}). Imprime una prueba para confirmar.');
  }

  Future<void> escribirIp() async {
    final campo = TextEditingController(text: impresora.porRed ? impresora.direccion : '');
    String? aviso;
    final d = await showDialog<({String ip, int puerto})>(
      context: context,
      builder: (dc) => StatefulBuilder(
        builder: (dc, setD) {
          void aceptar() {
            final d = leerDireccion(campo.text);
            if (d == null) {
              setD(() => aviso = 'Escribe una IP como 192.168.1.50');
            } else {
              Navigator.pop(dc, d);
            }
          }

          return AlertDialog(
            title: const Text('IP de la impresora'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: campo,
                  autofocus: true,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(hintText: '192.168.1.50', errorText: aviso),
                  onSubmitted: (_) => aceptar(),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Sale en la hoja de configuración: apaga la impresora y préndela con el botón FEED apretado.',
                  style: TextStyle(color: Colors.white60, fontSize: 13),
                ),
              ],
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dc), child: const Text('CANCELAR')),
              FilledButton(onPressed: aceptar, child: const Text('USAR')),
            ],
          );
        },
      ),
    );
    campo.dispose();
    if (d == null || !mounted) return;
    setState(() => busy = true);
    final ok = await Impresora.responde(d.ip, d.puerto);
    if (!mounted) return;
    setState(() => busy = false);
    await elegirRed(d.ip, d.puerto);
    if (!ok) snack('Ojo: ${impresora.direccion} no respondió ahora. Quedó guardada; revisa que esté encendida y en el mismo WiFi.');
  }

  Future<void> buscar() async {
    setState(() {
      busy = true;
      error = '';
      enRed = null;
    });
    try {
      final l = await impresora.vinculadas();
      if (mounted) setState(() => encontradas = [for (final b in l) (nombre: b.name, mac: b.macAdress)]);
    } on ApiException catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (_) {
      if (mounted) setState(() => error = 'No se pudo leer el Bluetooth de este equipo.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> probar() async {
    setState(() => busy = true);
    final e = await impresora.imprimir(bytesDePrueba(api.nombre.isEmpty ? 'POS Touch' : api.nombre, columnas: impresora.columnas));
    if (!mounted) return;
    setState(() => busy = false);
    snack(e ?? 'Prueba enviada a ${impresora.nombre}.');
  }

  Future<void> reimprimir(Comanda c) async {
    setState(() => imprimiendo.add(c.id));
    final ok = await imprimirComanda(c, reimpresion: true);
    if (!mounted) return;
    setState(() => imprimiendo.remove(c.id));
    if (ok) snack('Comanda #${c.id} reimpresa.');
  }

  @override
  Widget build(BuildContext c) {
    final lista = comandas;
    return Scaffold(
      appBar: AppBar(title: Text(widget.mesaId == null ? 'Impresora y comandas' : 'Comandas · ${widget.titulo}')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: panel, borderRadius: BorderRadius.circular(14)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      impresora.elegida ? (impresora.porRed ? Icons.wifi : Icons.bluetooth) : Icons.print,
                      color: impresora.elegida ? gold : Colors.white38,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            impresora.elegida ? impresora.nombre : 'Sin impresora elegida',
                            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                          ),
                          if (impresora.elegida)
                            Text(
                              '${impresora.porRed ? 'WiFi' : 'Bluetooth'} · ${impresora.direccion}',
                              style: const TextStyle(color: Colors.white60, fontSize: 13),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                const Text(
                  'La impresora de quien despacha. Por WiFi la pueden usar varias tablets a la vez. '
                  'Por Bluetooth solo una, y tiene que estar vinculada antes en los ajustes de la tablet.',
                  style: TextStyle(color: Colors.white60),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    FilledButton.icon(
                      onPressed: busy ? null : buscarRed,
                      icon: const Icon(Icons.wifi_find),
                      label: const Text('BUSCAR EN WIFI'),
                    ),
                    OutlinedButton.icon(
                      onPressed: busy ? null : escribirIp,
                      icon: const Icon(Icons.edit),
                      label: const Text('ESCRIBIR IP'),
                    ),
                    OutlinedButton.icon(
                      onPressed: busy ? null : buscar,
                      icon: const Icon(Icons.bluetooth_searching),
                      label: const Text('BLUETOOTH'),
                    ),
                    OutlinedButton.icon(
                      onPressed: busy || !impresora.elegida ? null : probar,
                      icon: const Icon(Icons.receipt_long),
                      label: const Text('IMPRIMIR PRUEBA'),
                    ),
                    SegmentedButton<int>(
                      segments: const [
                        ButtonSegment(value: 32, label: Text('58 mm')),
                        ButtonSegment(value: 48, label: Text('80 mm')),
                      ],
                      selected: {impresora.columnas},
                      onSelectionChanged: (s) async {
                        await impresora.ancho(s.first);
                        if (mounted) setState(() {});
                      },
                    ),
                  ],
                ),
                if (error.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(error, style: const TextStyle(color: red)),
                  ),
                if (buscandoRed != null) ...[
                  const Divider(height: 24),
                  const Text('Buscando impresoras en el WiFi…', style: TextStyle(color: Colors.white70)),
                  const SizedBox(height: 8),
                  LinearProgressIndicator(value: buscandoRed, color: gold),
                ],
                if (enRed != null) ...[
                  const Divider(height: 24),
                  if (enRed!.isEmpty)
                    const Text(
                      'No se encontró ninguna impresora en este WiFi. Revisa que esté encendida y en la misma red, '
                      'o usa ESCRIBIR IP.',
                      style: TextStyle(color: Colors.white70),
                    ),
                  for (final ip in enRed!)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        impresora.porRed && impresora.ip == ip && impresora.puerto == Impresora.puertoComun
                            ? Icons.check_circle
                            : Icons.wifi,
                        color: gold,
                      ),
                      title: Text('Impresora en $ip'),
                      subtitle: const Text('Toca para usarla'),
                      onTap: () => elegirRed(ip, Impresora.puertoComun),
                    ),
                ],
                if (encontradas != null) ...[
                  const Divider(height: 24),
                  if (encontradas!.isEmpty)
                    const Text(
                      'No hay ningún dispositivo vinculado. Enciende la impresora, vincúlala en Ajustes → Bluetooth y vuelve aquí.',
                      style: TextStyle(color: Colors.white70),
                    ),
                  for (final b in encontradas!)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        !impresora.porRed && b.mac == impresora.mac ? Icons.check_circle : Icons.bluetooth,
                        color: gold,
                      ),
                      title: Text(b.nombre.isEmpty ? b.mac : b.nombre),
                      subtitle: Text(b.mac),
                      onTap: () async {
                        await impresora.elegir(b.mac, b.nombre.isEmpty ? b.mac : b.nombre);
                        if (mounted) setState(() => encontradas = null);
                      },
                    ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              const Expanded(
                child: Text('Comandas recientes', style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
              ),
              IconButton(onPressed: cargarComandas, icon: const Icon(Icons.refresh)),
            ],
          ),
          if (lista == null)
            const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator(color: gold)))
          else if (lista.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('Todavía no hay comandas.', style: TextStyle(color: Colors.white54)),
            ),
          for (final x in lista ?? const <Comanda>[])
            Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: panel,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: (x.tipo == 'cancelacion' ? red : Colors.white24).withValues(alpha: .6)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${x.tipo == 'cancelacion' ? 'CANCELACIÓN · ' : ''}${x.mesa}',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                            color: x.tipo == 'cancelacion' ? red : null,
                          ),
                        ),
                        Text(
                          '#${x.id} · ${hora(DateTime.tryParse(x.fecha)?.toLocal())} · ${x.mesera}',
                          style: const TextStyle(color: Colors.white60, fontSize: 12),
                        ),
                        const SizedBox(height: 4),
                        for (final l in x.lineas)
                          Text('${qtyText(l.cantidad)} × ${l.nombre}${l.nota.isEmpty ? '' : '  (${l.nota})'}'),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: imprimiendo.contains(x.id) ? null : () => reimprimir(x),
                    icon: const Icon(Icons.print_outlined),
                    label: Text(imprimiendo.contains(x.id) ? '…' : 'REIMPRIMIR'),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
