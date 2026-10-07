import 'dart:async';

import 'package:flutter/material.dart';
import 'api.dart';

void main() => runApp(const BarApp());

const navy = Color(0xff101a22),
    panel = Color(0xff1b2933),
    gold = Color(0xffe1b94d),
    green = Color(0xff58a881),
    red = Color(0xffd56f64),
    blue = Color(0xff669dcf);
const idleSeconds = int.fromEnvironment('POS_IDLE_SECONDS', defaultValue: 60);
String money(num n) => 'RD\$ ${n.toStringAsFixed(2)}';
String qtyText(num n) => n % 1 == 0 ? '${n.toInt()}' : '$n';

final navKey = GlobalKey<NavigatorState>();
final api = Barsistem();

/// Vuelve al inicio de sesión de inmediato; el cierre en el servidor no debe
/// impedir el bloqueo si la red falla.
Future<void> lockSession() async {
  if (!api.loggedIn) return;
  final cierre = api.logout();
  navKey.currentState?.pushAndRemoveUntil(
    MaterialPageRoute(builder: (_) => const LoginPage()),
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
  return 'No se pudo conectar al servidor.';
}

IconData iconFor(String category) {
  final c = category.toLowerCase();
  if (c.contains('cerve')) return Icons.sports_bar;
  if (c.contains('coct') || c.contains('trago')) return Icons.local_bar;
  if (c.contains('comida') || c.contains('cocina') || c.contains('picad')) {
    return Icons.restaurant;
  }
  if (c.contains('refresc') || c.contains('agua') || c.contains('jugo')) {
    return Icons.local_drink;
  }
  return Icons.liquor;
}

class BarApp extends StatelessWidget {
  const BarApp({super.key});
  @override
  Widget build(BuildContext c) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: navy,
      colorScheme: ColorScheme.fromSeed(
        seedColor: gold,
        brightness: Brightness.dark,
        surface: panel,
      ),
      appBarTheme: const AppBarTheme(backgroundColor: navy),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: gold,
          foregroundColor: navy,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: const TextStyle(fontWeight: FontWeight.bold),
        ),
      ),
    ),
    navigatorKey: navKey,
    builder: (_, child) => IdleGuard(onLock: lockSession, child: child!),
    home: const LoginPage(),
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
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => const TablesPage()),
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

  InputDecoration field(String label, IconData icon) => InputDecoration(
    labelText: label,
    prefixIcon: Icon(icon),
    filled: true,
    fillColor: panel,
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide.none,
    ),
  );

  @override
  Widget build(BuildContext c) => Scaffold(
    body: Center(
      child: SingleChildScrollView(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.point_of_sale_rounded, size: 58, color: gold),
                const SizedBox(height: 12),
                const Text(
                  'BARSISTEM',
                  style: TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 2,
                  ),
                ),
                const Text(
                  'POS • BAR • RESTAURANTE',
                  style: TextStyle(color: gold, letterSpacing: 1.5),
                ),
                const SizedBox(height: 34),
                const Text(
                  'Iniciar sesión',
                  style: TextStyle(fontSize: 21, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 18),
                TextField(
                  controller: user,
                  autocorrect: false,
                  textInputAction: TextInputAction.next,
                  decoration: field('Usuario', Icons.person_outline),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: password,
                  obscureText: true,
                  onSubmitted: (_) => login(),
                  decoration: field('Contraseña', Icons.lock_outline),
                ),
                if (error.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      error,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: red),
                    ),
                  ),
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: FilledButton(
                    onPressed: busy ? null : login,
                    child: busy
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(strokeWidth: 3),
                          )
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
/// hojas y diálogos.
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
    _timer = Timer(const Duration(seconds: idleSeconds), _lock);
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

class TablesPage extends StatefulWidget {
  const TablesPage({super.key});
  @override
  State<TablesPage> createState() => _TablesState();
}

class _TablesState extends State<TablesPage> {
  String filter = 'Todas', error = '';
  bool loading = true;
  List<Mesa> mesas = [];
  List<Product> products = [];
  Map<String, dynamic> seen = {};
  Timer? poll;

  @override
  void initState() {
    super.initState();
    load();
    poll = Timer.periodic(const Duration(seconds: 15), (_) => check());
  }

  @override
  void dispose() {
    poll?.cancel();
    super.dispose();
  }

  List<Mesa> sorted(Map<int, Mesa> m) =>
      m.values.where((x) => x.esMesa).toList()
        ..sort((a, b) => a.numero.compareTo(b.numero));

  Future<void> load() async {
    setState(() {
      loading = true;
      error = '';
    });
    try {
      try {
        await api.cargarConfig();
      } on ApiException catch (e) {
        if (e.code == 401) rethrow;
      }
      final p = await api.productos(), m = await api.mesas();
      if (!mounted) return;
      setState(() {
        products = p;
        mesas = sorted(m);
      });
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  /// Sondeo: solo vuelve a pedir la tabla cuyo contador cambió.
  Future<void> check() async {
    final state = WidgetsBinding.instance.lifecycleState;
    if (loading || (state != null && state != AppLifecycleState.resumed)) {
      return;
    }
    try {
      final now = await api.cambios();
      if (now['mesas'] != seen['mesas']) {
        final m = await api.mesas();
        if (mounted) setState(() => mesas = sorted(m));
      }
      if (now['inventario'] != seen['inventario']) {
        final p = await api.productos();
        if (mounted) setState(() => products = p);
      }
      seen = now;
    } catch (e) {
      errorText(e);
    }
  }

  Future<void> open(Mesa t) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => InvoicePage(mesa: t, products: products),
      ),
    );
    if (!mounted) return;
    try {
      final m = await api.mesas();
      if (mounted) setState(() => mesas = sorted(m));
    } catch (e) {
      errorText(e);
    }
  }

  @override
  Widget build(BuildContext c) {
    final shown = mesas
        .where((t) => filter == 'Todas' || label(t.abierta) == filter)
        .toList();
    return Scaffold(
      appBar: AppBar(
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'MONACO BAR',
              style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1.5),
            ),
            Text(
              'MESERAS · SOLO ÓRDENES',
              style: TextStyle(color: gold, fontSize: 10, letterSpacing: 1.2),
            ),
          ],
        ),
        actions: [
          IconButton(
            onPressed: loading ? null : load,
            icon: const Icon(Icons.refresh),
          ),
          TextButton.icon(
            onPressed: lockSession,
            icon: const Icon(Icons.lock_outline),
            label: const Text('SALIR / BLOQUEAR'),
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            margin: const EdgeInsets.fromLTRB(16, 6, 16, 0),
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              color: const Color(0xff223440),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                const Icon(Icons.badge_outlined, color: gold),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    'Turno de ${api.nombre}',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                const Text(
                  'EN TURNO',
                  style: TextStyle(
                    color: gold,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 5),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Plano de mesas',
                    style: TextStyle(fontSize: 23, fontWeight: FontWeight.bold),
                  ),
                ),
                Text(
                  '${mesas.where((t) => t.abierta).length} activas',
                  style: const TextStyle(color: gold),
                ),
              ],
            ),
          ),
          SizedBox(
            height: 38,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: ['Todas', 'Abierta', 'Libre']
                  .map(
                    (s) => Padding(
                      padding: const EdgeInsets.only(right: 7),
                      child: ChoiceChip(
                        label: Text(s),
                        selected: filter == s,
                        onSelected: (_) => setState(() => filter = s),
                      ),
                    ),
                  )
                  .toList(),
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
                          child: Text(
                            error,
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: red),
                          ),
                        ),
                        FilledButton(
                          onPressed: load,
                          child: const Text('REINTENTAR'),
                        ),
                      ],
                    ),
                  )
                : mesas.isEmpty
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'Este local no tiene mesas guardadas. Crea el plano en la pantalla web.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white54),
                      ),
                    ),
                  )
                : GridView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 7, 16, 13),
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 170,
                          mainAxisExtent: 128,
                          crossAxisSpacing: 9,
                          mainAxisSpacing: 9,
                        ),
                    itemCount: shown.length,
                    itemBuilder: (_, i) =>
                        TableTile(shown[i], () => open(shown[i])),
                  ),
          ),
        ],
      ),
    );
  }
}

String label(bool abierta) => abierta ? 'Abierta' : 'Libre';
Color color(bool abierta) => abierta ? blue : green;

class TableTile extends StatelessWidget {
  const TableTile(this.t, this.tap, {super.key});
  final Mesa t;
  final VoidCallback tap;
  @override
  Widget build(BuildContext c) {
    final x = color(t.abierta);
    return Material(
      color: panel,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: tap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: x.withValues(alpha: .75)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.table_restaurant, color: x, size: 20),
                  const Spacer(),
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(color: x, shape: BoxShape.circle),
                  ),
                ],
              ),
              const Spacer(),
              const Text(
                'MESA',
                style: TextStyle(
                  fontSize: 10,
                  color: Colors.white60,
                  letterSpacing: 1,
                ),
              ),
              Text(
                qtyText(t.numero),
                style: const TextStyle(
                  fontSize: 32,
                  height: 1,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                t.abierta ? money(t.total(api.itbisRate)) : 'TOCAR PARA ABRIR',
                style: TextStyle(
                  fontSize: 11,
                  color: x,
                  fontWeight: FontWeight.bold,
                ),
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

class InvoicePage extends StatefulWidget {
  const InvoicePage({super.key, required this.mesa, required this.products});
  final Mesa mesa;
  final List<Product> products;
  @override
  State<InvoicePage> createState() => _InvoiceState();
}

class _InvoiceState extends State<InvoicePage> {
  String cat = 'Todos', search = '';
  late Mesa mesa = widget.mesa;
  late Object? clienteId = mesa.clientes.first['id'];
  final pending = <Line>[];
  bool busy = false;

  Map<String, dynamic> get cliente => mesa.cliente(clienteId)!;
  int get pendingCount => pending.fold<int>(0, (s, l) => s + l.qty.toInt());
  double get total => [
    ...Mesa.lineas(cliente),
    ...pending,
  ].fold<double>(0, (s, l) => s + l.net + l.tax(api.itbisRate));

  void snack(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  void add(Product p) => setState(() {
    final l = pending
        .where((x) => x.name == p.name && x.ml == p.ml)
        .firstOrNull;
    if (l == null) {
      pending.add(Line.of(p));
    } else {
      l.qty++;
    }
  });

  /// Vuelve a leer la mesa antes de escribir para no pisar lo que caja u otra
  /// mesera hayan cambiado mientras tanto.
  Future<void> send() async {
    if (busy || pending.isEmpty) return;
    setState(() => busy = true);
    try {
      final fresh = (await api.mesas())[mesa.id];
      if (fresh == null) {
        throw const ApiException(409, 'Esta mesa ya no existe en el plano.');
      }
      if (!fresh.agregar(clienteId, pending)) {
        if (mounted) {
          setState(() {
            mesa = fresh;
            clienteId = fresh.clientes.first['id'];
          });
        }
        throw const ApiException(
          409,
          'Ese puesto ya fue cobrado o movido. Revisa la cuenta y envía otra vez.',
        );
      }
      await api.guardarMesa(fresh);
      if (!mounted) return;
      setState(() {
        mesa = fresh;
        pending.clear();
      });
      snack('Orden añadida a la cuenta de la mesa ${qtyText(mesa.numero)}');
    } catch (e) {
      if (mounted) snack(errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> leave() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Hay productos sin enviar'),
        content: const Text(
          'Si sales ahora se pierden los productos que no enviaste.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Seguir aquí'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Salir sin enviar'),
          ),
        ],
      ),
    );
    if (ok == true && mounted) {
      setState(pending.clear);
      Navigator.pop(context);
    }
  }

  InvoicePanel panelFor(VoidCallback onSend) => InvoicePanel(
    title: mesa.etiqueta(cliente),
    sent: Mesa.lineas(cliente),
    pending: pending,
    busy: busy,
    changed: () => setState(() {}),
    send: onSend,
  );

  void sheet() => showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (c) => FractionallySizedBox(
      heightFactor: .88,
      child: panelFor(() {
        Navigator.pop(c);
        send();
      }),
    ),
  );

  @override
  Widget build(BuildContext c) {
    final cats = [
      'Todos',
      ...{for (final p in widget.products) p.category}.toList()..sort(),
    ];
    final list = widget.products
        .where(
          (p) =>
              (cat == 'Todos' || p.category == cat) &&
              p.name.toLowerCase().contains(search.toLowerCase()),
        )
        .toList();
    return PopScope(
      canPop: pending.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) leave();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            'Mesa ${qtyText(mesa.numero)} · ${mesa.etiqueta(cliente)}',
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          actions: [
            IconButton(
              onPressed: sheet,
              icon: Badge(
                isLabelVisible: pending.isNotEmpty,
                label: Text('$pendingCount'),
                child: const Icon(Icons.receipt_long),
              ),
            ),
          ],
        ),
        body: LayoutBuilder(
          builder: (c, b) {
            final wide = b.maxWidth > 850;
            final menu = Column(
              children: [
                if (mesa.clientes.length > 1)
                  SizedBox(
                    height: 48,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
                      children: mesa.clientes
                          .map(
                            (x) => Padding(
                              padding: const EdgeInsets.only(right: 7),
                              child: ChoiceChip(
                                avatar: const Icon(
                                  Icons.person_outline,
                                  size: 18,
                                ),
                                label: Text(mesa.etiqueta(x)),
                                selected: x['id'] == clienteId,
                                onSelected: (_) =>
                                    setState(() => clienteId = x['id']),
                              ),
                            ),
                          )
                          .toList(),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: TextField(
                    onChanged: (v) => setState(() => search = v),
                    decoration: InputDecoration(
                      hintText: 'Buscar producto',
                      prefixIcon: const Icon(Icons.search),
                      filled: true,
                      fillColor: panel,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                SizedBox(
                  height: 42,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    children: cats
                        .map(
                          (x) => Padding(
                            padding: const EdgeInsets.only(right: 7),
                            child: ChoiceChip(
                              label: Text(x),
                              selected: cat == x,
                              onSelected: (_) => setState(() => cat = x),
                            ),
                          ),
                        )
                        .toList(),
                  ),
                ),
                Expanded(
                  child: GridView.builder(
                    padding: const EdgeInsets.all(14),
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 180,
                          mainAxisExtent: 128,
                          mainAxisSpacing: 10,
                          crossAxisSpacing: 10,
                        ),
                    itemCount: list.length,
                    itemBuilder: (_, i) =>
                        ProductTile(list[i], () => add(list[i])),
                  ),
                ),
              ],
            );
            return wide
                ? Row(
                    children: [
                      Expanded(child: menu),
                      SizedBox(width: 360, child: panelFor(send)),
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
                            padding: const EdgeInsets.all(14),
                            child: Row(
                              children: [
                                Badge(
                                  isLabelVisible: pending.isNotEmpty,
                                  label: Text('$pendingCount'),
                                  child: const Icon(
                                    Icons.receipt_long,
                                    color: gold,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    busy
                                        ? 'Enviando…'
                                        : '$pendingCount artículos por enviar',
                                  ),
                                ),
                                Text(
                                  money(total),
                                  style: const TextStyle(
                                    color: gold,
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                  ),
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
      ),
    );
  }
}

class ProductTile extends StatelessWidget {
  const ProductTile(this.p, this.tap, {super.key});
  final Product p;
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
                CircleAvatar(
                  backgroundColor: gold.withValues(alpha: .15),
                  child: Icon(iconFor(p.category), color: gold),
                ),
                const Spacer(),
                if (p.outOfStock)
                  const Text(
                    'AGOTADO',
                    style: TextStyle(
                      color: red,
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
              ],
            ),
            const Spacer(),
            Text(
              p.name,
              style: const TextStyle(fontWeight: FontWeight.bold),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            Text(
              money(p.price),
              style: const TextStyle(color: gold, fontWeight: FontWeight.bold),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Cuenta de un puesto: lo que ya está en el servidor (solo lectura) y lo que
/// falta por enviar.
class InvoicePanel extends StatefulWidget {
  const InvoicePanel({
    super.key,
    required this.title,
    required this.sent,
    required this.pending,
    required this.busy,
    required this.changed,
    required this.send,
  });
  final String title;
  final List<Line> sent, pending;
  final bool busy;
  final VoidCallback changed, send;
  @override
  State<InvoicePanel> createState() => _InvoicePanelState();
}

class _InvoicePanelState extends State<InvoicePanel> {
  void edit(VoidCallback f) {
    setState(f);
    widget.changed();
  }

  @override
  Widget build(BuildContext c) {
    final all = [...widget.sent, ...widget.pending];
    final sub = all.fold<double>(0, (s, l) => s + l.net),
        tax = all.fold<double>(0, (s, l) => s + l.tax(api.itbisRate));
    final count = widget.pending.fold<int>(0, (s, l) => s + l.qty.toInt());
    return Container(
      color: panel,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'CUENTA ABIERTA',
                    style: TextStyle(
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1,
                    ),
                  ),
                ),
                Text(widget.title, style: const TextStyle(color: gold)),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: all.isEmpty
                ? const Center(
                    child: Text(
                      'Toca un producto para agregarlo',
                      style: TextStyle(color: Colors.white54),
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.all(12),
                    children: [
                      for (final l in widget.sent) sentLine(l),
                      for (final l in widget.pending) pendingLine(l),
                    ],
                  ),
          ),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: Color(0xff334954))),
            ),
            child: Column(
              children: [
                amount('Subtotal', sub),
                amount('ITBIS', tax),
                const SizedBox(height: 4),
                Row(
                  children: [
                    const Text(
                      'TOTAL',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const Spacer(),
                    Text(
                      money(sub + tax),
                      style: const TextStyle(
                        color: gold,
                        fontSize: 23,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ],
                ),
                if (widget.pending.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: widget.busy ? null : widget.send,
                      icon: const Icon(Icons.send),
                      label: Text(
                        widget.busy ? 'ENVIANDO…' : 'ENVIAR $count A LA CUENTA',
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget amount(String name, double n) => Row(
    children: [
      Text(name, style: const TextStyle(color: Colors.white60)),
      const Spacer(),
      Text(money(n), style: const TextStyle(color: Colors.white60)),
    ],
  );

  Widget sentLine(Line l) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 7),
    child: Row(
      children: [
        const Icon(Icons.check_circle, color: green, size: 18),
        const SizedBox(width: 8),
        Expanded(child: Text('${qtyText(l.qty)} × ${l.name}')),
        Text(money(l.net), style: const TextStyle(color: gold)),
      ],
    ),
  );

  Widget pendingLine(Line l) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Divider(),
      Row(
        children: [
          Expanded(
            child: Text(
              l.name,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          Text(money(l.net), style: const TextStyle(color: gold)),
        ],
      ),
      Row(
        children: [
          IconButton(
            onPressed: l.qty <= 1 ? null : () => edit(() => l.qty--),
            icon: const Icon(Icons.remove_circle_outline),
          ),
          Text(
            qtyText(l.qty),
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
          ),
          IconButton(
            onPressed: () => edit(() => l.qty++),
            icon: const Icon(Icons.add_circle_outline),
          ),
          const Spacer(),
          const Text(
            'POR ENVIAR',
            style: TextStyle(
              color: gold,
              fontSize: 10,
              fontWeight: FontWeight.bold,
            ),
          ),
          IconButton(
            onPressed: () => edit(() => widget.pending.remove(l)),
            icon: const Icon(Icons.delete_outline),
          ),
        ],
      ),
    ],
  );
}
