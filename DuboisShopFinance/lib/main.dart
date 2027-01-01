import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart'
    show databaseFactoryFfi, sqfliteFfiInit;
import 'financial_math.dart';

const _seedShops = ['Dubois Shop', 'Junction Shop', 'Kale 2', 'Kale Main', 'Lolupe Shop'];
final _money = NumberFormat.currency(locale: 'en_KE', symbol: 'KSh ', decimalDigits: 2);
final _date = DateFormat('yyyy-MM-dd');

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!kIsWeb && Platform.isWindows) {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  }
  await FinanceDb.instance.database;
  runApp(const ShopFinanceApp());
}

class FinanceDb {
  FinanceDb._();
  static final instance = FinanceDb._();
  Database? _db;

  Future<Database> get database async {
    if (_db != null) return _db!;
    final path = Platform.isWindows
        ? p.join((await getApplicationSupportDirectory()).path, 'duboiz_shop_finance.db')
        : p.join(await getDatabasesPath(), 'duboiz_shop_finance.db');
    _db = await openDatabase(path, version: 2, onCreate: (db, _) async {
      await db.execute('CREATE TABLE shops(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL UNIQUE, active INTEGER NOT NULL DEFAULT 1, opening_balance REAL NOT NULL DEFAULT 0)');
      await db.execute('CREATE TABLE daily_records(id INTEGER PRIMARY KEY AUTOINCREMENT, shop_id INTEGER NOT NULL, date TEXT NOT NULL, sales REAL NOT NULL, cash_added REAL NOT NULL, expenses REAL NOT NULL, profit_rate REAL NOT NULL, note TEXT, created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP, FOREIGN KEY(shop_id) REFERENCES shops(id), UNIQUE(shop_id,date))');
      await db.execute('CREATE TABLE settings(key TEXT PRIMARY KEY, value TEXT NOT NULL)');
      await db.execute('CREATE TABLE administrator(id INTEGER PRIMARY KEY CHECK(id=1), salt TEXT NOT NULL, password_hash TEXT NOT NULL)');
      for (final shop in _seedShops) {
        await db.insert('shops', {'name': shop});
      }
      await db.insert('settings', {'key': 'profit_rate', 'value': '0.25'});
    }, onUpgrade: (db, oldVersion, newVersion) async {
      if (oldVersion < 2) {
        await db.execute('ALTER TABLE shops ADD COLUMN opening_balance REAL NOT NULL DEFAULT 0');
        await db.execute('CREATE TABLE settings(key TEXT PRIMARY KEY, value TEXT NOT NULL)');
        await db.execute('CREATE TABLE administrator(id INTEGER PRIMARY KEY CHECK(id=1), salt TEXT NOT NULL, password_hash TEXT NOT NULL)');
        await db.insert('settings', {'key': 'profit_rate', 'value': '0.25'});
      }
    });
    return _db!;
  }

  Future<bool> hasAdmin() async =>
      (await (await database).query('administrator', limit: 1)).isNotEmpty;
  Future<void> setAdmin(String salt, String hash) async {
    await (await database).insert('administrator', {'id': 1, 'salt': salt, 'password_hash': hash}, conflictAlgorithm: ConflictAlgorithm.replace);
  }
  Future<Map<String, Object?>?> admin() async {
    final rows = await (await database).query('administrator', limit: 1);
    return rows.isEmpty ? null : rows.first;
  }
  Future<List<Map<String, Object?>>> shops({bool includeInactive = false}) =>
      (database).then((db) => db.query('shops', where: includeInactive ? null : 'active=1', orderBy: 'name'));
  Future<void> saveShop({int? id, required String name, double opening = 0}) async {
    final db = await database;
    if (id == null) {
      await db.insert('shops', {'name': name.trim(), 'opening_balance': opening});
    } else {
      await db.update('shops', {'name': name.trim(), 'opening_balance': opening}, where: 'id=?', whereArgs: [id]);
    }
  }
  Future<void> deactivateShop(int id) async {
    await (await database).update('shops', {'active': 0}, where: 'id=?', whereArgs: [id]);
  }
  Future<double> profitRate() async {
    final rows = await (await database).query('settings', where: 'key=?', whereArgs: ['profit_rate']);
    return rows.isEmpty ? .25 : double.tryParse(rows.first['value'] as String) ?? .25;
  }
  Future<void> setProfitRate(double rate) async {
    await (await database).insert(
        'settings', {'key': 'profit_rate', 'value': rate.toString()},
        conflictAlgorithm: ConflictAlgorithm.replace);
  }
  Future<List<Map<String, Object?>>> records(int shopId, {String? from, String? to}) async {
    final clauses = <String>['shop_id=?'];
    final args = <Object?>[shopId];
    if (from != null) { clauses.add('date>=?'); args.add(from); }
    if (to != null) { clauses.add('date<=?'); args.add(to); }
    return (await database).query('daily_records', where: clauses.join(' AND '), whereArgs: args, orderBy: 'date DESC');
  }
  Future<void> saveRecord(Map<String, Object?> row) async {
    await (await database).insert('daily_records', row, conflictAlgorithm: ConflictAlgorithm.replace);
  }
}

String _pbkdf2(Map<String, String> input) {
  final key = utf8.encode(input['password']!);
  final salt = base64Url.decode(input['salt']!);
  final initial = Uint8List(salt.length + 4)..setRange(0, salt.length, salt);
  initial[initial.length - 1] = 1;
  var u = Uint8List.fromList(Hmac(sha256, key).convert(initial).bytes);
  final result = Uint8List.fromList(u);
  for (var i = 1; i < 120000; i++) {
    u = Uint8List.fromList(Hmac(sha256, key).convert(u).bytes);
    for (var j = 0; j < result.length; j++) {
      result[j] ^= u[j];
    }
  }
  return base64Url.encode(result);
}

Future<String> _passwordHash(String password, String salt) =>
    compute(_pbkdf2, {'password': password, 'salt': salt});

class ShopFinanceApp extends StatelessWidget {
  const ShopFinanceApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Dubois Shop Finance',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff315bea)), useMaterial3: true),
        home: const GatePage(),
      );
}

class GatePage extends StatefulWidget {
  const GatePage({super.key});
  @override State<GatePage> createState() => _GatePageState();
}

class _GatePageState extends State<GatePage> {
  bool? configured;
  bool unlocked = false;
  @override void initState() { super.initState(); _check(); }
  Future<void> _check() async { final value = await FinanceDb.instance.hasAdmin(); if (mounted) setState(() => configured = value); }
  @override Widget build(BuildContext context) {
    if (configured == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    if (unlocked) return DashboardPage(logout: () => setState(() => unlocked = false));
    return LoginPage(
      alreadyConfigured: configured!,
      onLogin: () => setState(() { configured = true; unlocked = true; }),
    );
  }
}

class LoginPage extends StatefulWidget {
  final VoidCallback onLogin;
  final bool alreadyConfigured;
  const LoginPage({super.key, required this.onLogin, required this.alreadyConfigured});
  @override State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final password = TextEditingController();
  final confirm = TextEditingController();
  bool busy = false, obscure = true;
  int failures = 0;
  String? error;
  @override void dispose() { password.dispose(); confirm.dispose(); super.dispose(); }

  Future<void> submit() async {
    final value = password.text;
    if (value.length < 10) { setState(() => error = 'Use at least 10 characters.'); return; }
    if (!widget.alreadyConfigured && confirm.text != value) { setState(() => error = 'Passwords do not match.'); return; }
    setState(() { busy = true; error = null; });
    try {
      if (!widget.alreadyConfigured) {
        final salt = base64Url.encode(List<int>.generate(16, (_) => Random.secure().nextInt(256)));
        await FinanceDb.instance.setAdmin(salt, await _passwordHash(value, salt));
        widget.onLogin();
      } else {
        final admin = await FinanceDb.instance.admin();
        final hash = await _passwordHash(value, admin!['salt'] as String);
        if (_constantTimeEquals(hash, admin['password_hash'] as String)) {
          failures = 0;
          widget.onLogin();
        } else {
          failures++;
          setState(() => error = failures >= 5 ? 'Too many attempts. Wait 30 seconds.' : 'Incorrect password.');
          if (failures >= 5) { await Future<void>.delayed(const Duration(seconds: 30)); failures = 0; }
        }
      }
    } catch (e) {
      setState(() => error = 'Could not verify credentials: $e');
    } finally { if (mounted) setState(() => busy = false); }
  }
  @override Widget build(BuildContext context) => Scaffold(
    body: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 420), child: Card(margin: const EdgeInsets.all(24), child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [
      const Icon(Icons.storefront, size: 48), const SizedBox(height: 12),
      Text(widget.alreadyConfigured ? 'Administrator login' : 'Set administrator password', style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 18),
      TextField(controller: password, obscureText: obscure, decoration: InputDecoration(labelText: 'Password', border: const OutlineInputBorder(), suffixIcon: IconButton(icon: Icon(obscure ? Icons.visibility : Icons.visibility_off), onPressed: () => setState(() => obscure = !obscure)))),
      if (!widget.alreadyConfigured) ...[const SizedBox(height: 12), TextField(controller: confirm, obscureText: true, decoration: const InputDecoration(labelText: 'Confirm password', border: OutlineInputBorder()))],
      if (error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(error!, style: const TextStyle(color: Colors.red))),
      const SizedBox(height: 18), SizedBox(width: double.infinity, child: FilledButton(onPressed: busy ? null : submit, child: Text(busy ? 'Please wait…' : widget.alreadyConfigured ? 'Unlock' : 'Create administrator'))),
    ]))))),
  );
}

bool _constantTimeEquals(String a, String b) {
  var difference = a.length ^ b.length;
  final length = max(a.length, b.length);
  for (var i = 0; i < length; i++) {
    difference |= (i < a.length ? a.codeUnitAt(i) : 0) ^
        (i < b.length ? b.codeUnitAt(i) : 0);
  }
  return difference == 0;
}

class DashboardPage extends StatefulWidget {
  final VoidCallback logout;
  const DashboardPage({super.key, required this.logout});
  @override State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  List<Map<String, Object?>> shops = [], rows = [];
  int? selected;
  bool loading = true;
  double rate = .25;
  @override void initState() { super.initState(); _load(); }
  Future<void> _load() async {
    final all = await FinanceDb.instance.shops();
    final r = await FinanceDb.instance.profitRate();
    if (!mounted) return;
    setState(() {
      shops = all;
      rate = r;
      if (selected == null || !all.any((shop) => shop['id'] == selected)) {
        selected = all.isEmpty ? null : all.first['id'] as int;
      }
    });
    await _loadRows();
  }
  Future<void> _loadRows() async {
    final id = selected;
    final r = id == null ? <Map<String, Object?>>[] : await FinanceDb.instance.records(id);
    if (mounted) setState(() { rows = r; loading = false; });
  }
  double sum(String key) => rows.fold<double>(0, (v, r) => v + ((r[key] as num?)?.toDouble() ?? 0));
  double get profit => rows.fold<double>(0, (v, r) => v + (r['sales'] as num).toDouble() * (r['profit_rate'] as num).toDouble());
  double get cashDelta => rows.fold<double>(0, (v, r) => v + FinancialAmounts(
    sales: (r['sales'] as num).toDouble(),
    profitRate: (r['profit_rate'] as num).toDouble(),
    cashAdded: (r['cash_added'] as num).toDouble(),
    expenses: (r['expenses'] as num).toDouble(),
  ).cashChange);
  double get closingCash {
    final selectedShop = shops.where((s) => s['id'] == selected).toList();
    return cashDelta + (selectedShop.isEmpty ? 0 : (selectedShop.first['opening_balance'] as num).toDouble());
  }

  Future<void> _entry() async {
    if (selected == null) return;
    await Navigator.push(context, MaterialPageRoute(builder: (_) => EntryPage(shopId: selected!, rate: rate)));
    await _loadRows();
  }
  Future<void> _shops() async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => const ShopsPage()));
    await _load();
  }
  Future<void> _settings() async {
    final value = TextEditingController(text: (rate * 100).toStringAsFixed(0));
    final changed = await showDialog<double>(context: context, builder: (context) => AlertDialog(
      title: const Text('Profit allocation'),
      content: TextField(controller: value, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Profit percentage (0–100)')),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')), FilledButton(onPressed: () { final n = double.tryParse(value.text); if (n != null && n >= 0 && n <= 100) Navigator.pop(context, n / 100); }, child: const Text('Save'))],
    ));
    value.dispose();
    if (changed != null) { await FinanceDb.instance.setProfitRate(changed); setState(() => rate = changed); }
  }
  Future<void> _history() async {
    if (selected != null) await Navigator.push(context, MaterialPageRoute(builder: (_) => HistoryPage(shopId: selected!)));
  }
  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Dubois Shop Finance'), actions: [
      IconButton(tooltip: 'History and CSV', onPressed: _history, icon: const Icon(Icons.history)),
      PopupMenuButton<String>(onSelected: (v) { if (v == 'shops') _shops(); if (v == 'settings') _settings(); if (v == 'logout') widget.logout(); }, itemBuilder: (_) => const [PopupMenuItem(value: 'shops', child: Text('Manage shops')), PopupMenuItem(value: 'settings', child: Text('Settings')), PopupMenuItem(value: 'logout', child: Text('Lock'))]),
    ]),
    floatingActionButton: FloatingActionButton.extended(onPressed: selected == null ? null : _entry, icon: const Icon(Icons.add), label: const Text('Daily entry')),
    body: loading ? const Center(child: CircularProgressIndicator()) : RefreshIndicator(onRefresh: _loadRows, child: ListView(padding: const EdgeInsets.all(16), children: [
      DropdownButtonFormField<int>(value: selected, decoration: const InputDecoration(labelText: 'Shop', border: OutlineInputBorder()), items: shops.map((s) => DropdownMenuItem(value: s['id'] as int, child: Text(s['name'] as String))).toList(), onChanged: (v) async { setState(() { selected = v; loading = true; }); await _loadRows(); }),
      const SizedBox(height: 12),
      if (shops.isEmpty) Card(child: ListTile(title: const Text('No shops yet'), trailing: TextButton(onPressed: _shops, child: const Text('Add shop')))),
      GridView.count(shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), crossAxisCount: 2, childAspectRatio: 1.55, crossAxisSpacing: 10, mainAxisSpacing: 10, children: [
        _metric('Total sales', sum('sales')), _metric('Profit', profit), _metric('Expenses', sum('expenses')), _metric('Closing cash', closingCash),
      ]),
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text('Financial history', style: Theme.of(context).textTheme.titleLarge), Text('${rows.length} days')]),
      if (rows.isEmpty) const Card(child: ListTile(title: Text('No records yet. Add a daily entry.')))
      else ...rows.take(30).map((r) { final change = FinancialAmounts(sales: (r['sales'] as num).toDouble(), profitRate: (r['profit_rate'] as num).toDouble(), cashAdded: (r['cash_added'] as num).toDouble(), expenses: (r['expenses'] as num).toDouble()).cashChange; return Card(child: ListTile(title: Text(r['date'] as String), subtitle: Text('Sales ${_money.format(r['sales'])} · Expenses ${_money.format(r['expenses'])}'), trailing: Text(_money.format(change)))); }),
      const SizedBox(height: 80),
    ])),
  );
  Widget _metric(String label, double n) => Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text(label, style: const TextStyle(color: Colors.blueGrey)), FittedBox(child: Text(_money.format(n), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17)))])));
}

class EntryPage extends StatefulWidget {
  final int shopId;
  final double rate;
  const EntryPage({super.key, required this.shopId, required this.rate});
  @override State<EntryPage> createState() => _EntryPageState();
}

class _EntryPageState extends State<EntryPage> {
  final sales = TextEditingController(), added = TextEditingController(text: '0'), expenses = TextEditingController(text: '0'), note = TextEditingController();
  DateTime day = DateTime.now();
  bool saving = false;
  double value(TextEditingController c) => double.tryParse(c.text.trim()) ?? 0;
  @override void dispose() { sales.dispose(); added.dispose(); expenses.dispose(); note.dispose(); super.dispose(); }
  @override Widget build(BuildContext context) {
    final amounts = FinancialAmounts(sales: value(sales), profitRate: widget.rate, cashAdded: value(added), expenses: value(expenses));
    return Scaffold(appBar: AppBar(title: const Text('Daily entry')), body: ListView(padding: const EdgeInsets.all(16), children: [
      ListTile(title: const Text('Business date'), subtitle: Text(DateFormat('dd MMM yyyy').format(day)), trailing: const Icon(Icons.calendar_month), onTap: () async { final d = await showDatePicker(context: context, initialDate: day, firstDate: DateTime(2000), lastDate: DateTime(2100)); if (d != null) setState(() => day = d); }),
      _field('Total sales (KSh)', sales), _field('Cash added (KSh)', added), _field('Expenses (KSh)', expenses), _field('Note', note, numeric: false),
      Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(children: [_line('Profit (${(widget.rate * 100).toStringAsFixed(1)}%)', amounts.profit), _line('Sales cash (${((1-widget.rate)*100).toStringAsFixed(1)}%)', amounts.salesCash), _line('Cash change', amounts.cashChange)]))),
      const SizedBox(height: 16),
      FilledButton.icon(onPressed: saving ? null : () async {
        final inputs = [sales.text.trim(), added.text.trim(), expenses.text.trim()];
        final parsed = inputs.map(double.tryParse).toList();
        if (inputs.first.isEmpty || parsed.any((n) => n == null || !n.isFinite || n < 0)) { ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Enter valid non-negative amounts.'))); return; }
        setState(() => saving = true);
        try { await FinanceDb.instance.saveRecord({'shop_id': widget.shopId, 'date': _date.format(day), 'sales': value(sales), 'cash_added': value(added), 'expenses': value(expenses), 'profit_rate': widget.rate, 'note': note.text.trim()}); if (mounted) Navigator.pop(context); }
        catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not save record: $e'))); }
        finally { if (mounted) setState(() => saving = false); }
      }, icon: const Icon(Icons.save), label: const Text('Save record')),
    ]));
  }
  Widget _field(String label, TextEditingController c, {bool numeric = true}) => Padding(padding: const EdgeInsets.only(bottom: 12), child: TextField(controller: c, onChanged: (_) => setState(() {}), keyboardType: numeric ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.text, decoration: InputDecoration(labelText: label, border: const OutlineInputBorder())));
  Widget _line(String name, double amount) => Padding(padding: const EdgeInsets.symmetric(vertical: 5), child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text(name), Text(_money.format(amount), style: const TextStyle(fontWeight: FontWeight.bold))]));
}

class ShopsPage extends StatefulWidget {
  const ShopsPage({super.key});
  @override State<ShopsPage> createState() => _ShopsPageState();
}
class _ShopsPageState extends State<ShopsPage> {
  List<Map<String, Object?>> shops = [];
  @override void initState() { super.initState(); _load(); }
  Future<void> _load() async { final s = await FinanceDb.instance.shops(includeInactive: true); if (mounted) setState(() => shops = s); }
  Future<void> _edit([Map<String, Object?>? shop]) async {
    final name = TextEditingController(text: shop?['name'] as String? ?? '');
    final opening = TextEditingController(text: ((shop?['opening_balance'] as num?)?.toDouble() ?? 0).toString());
    final result = await showDialog<bool>(context: context, builder: (context) => AlertDialog(title: Text(shop == null ? 'Add shop' : 'Edit shop'), content: Column(mainAxisSize: MainAxisSize.min, children: [TextField(controller: name, decoration: const InputDecoration(labelText: 'Shop name')), TextField(controller: opening, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Opening cash balance'))]), actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Save'))]));
    if (result == true) {
    final openingValue = double.tryParse(opening.text);
    if (name.text.trim().isEmpty) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Shop name is required.')));
    } else if (openingValue == null || !openingValue.isFinite || openingValue < 0) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Enter a valid non-negative opening balance.')));
    } else {
      try {
        await FinanceDb.instance.saveShop(id: shop?['id'] as int?, name: name.text, opening: openingValue);
        await _load();
      } catch (e) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not save shop: $e')));
      }
    }
    name.dispose(); opening.dispose();
  }
  @override Widget build(BuildContext context) => Scaffold(appBar: AppBar(title: const Text('Manage shops')), floatingActionButton: FloatingActionButton(onPressed: _edit, child: const Icon(Icons.add)), body: ListView(children: shops.map((s) => ListTile(title: Text(s['name'] as String), subtitle: Text('Opening cash ${_money.format((s['opening_balance'] as num).toDouble())}'), trailing: s['active'] == 1 ? IconButton(icon: const Icon(Icons.edit), onPressed: () => _edit(s)) : const Text('Inactive'), onLongPress: s['active'] == 1 ? () async { await FinanceDb.instance.deactivateShop(s['id'] as int); await _load(); } : null)).toList()));
}

class HistoryPage extends StatefulWidget {
  final int shopId;
  const HistoryPage({super.key, required this.shopId});
  @override State<HistoryPage> createState() => _HistoryPageState();
}
class _HistoryPageState extends State<HistoryPage> {
  DateTime? from, to;
  List<Map<String, Object?>> rows = [];
  @override void initState() { super.initState(); _load(); }
  Future<void> _load() async { final r = await FinanceDb.instance.records(widget.shopId, from: from == null ? null : _date.format(from!), to: to == null ? null : _date.format(to!)); if (mounted) setState(() => rows = r); }
  Future<void> _pick(bool start) async {
    final picked = await showDatePicker(context: context, initialDate: (start ? from : to) ?? DateTime.now(), firstDate: DateTime(2000), lastDate: DateTime(2100));
    if (picked != null) { setState(() { if (start) { from = picked; } else { to = picked; } }); await _load(); }
  }
  Future<void> _export() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final file = File(p.join(dir.path, 'dubois-finance-${widget.shopId}-${DateTime.now().millisecondsSinceEpoch}.csv'));
      String cell(Object? value) { final s = '$value'; return '"${s.replaceAll('"', '""')}"'; }
      final lines = <String>['Date,Sales,Cash Added,Expenses,Profit Rate,Profit,Sales Cash,Cash Change,Note'];
      for (final r in rows) {
        final sales = (r['sales'] as num).toDouble(), rate = (r['profit_rate'] as num).toDouble(), added = (r['cash_added'] as num).toDouble(), exp = (r['expenses'] as num).toDouble();
        final amounts = FinancialAmounts(sales: sales, profitRate: rate, cashAdded: added, expenses: exp);
        lines.add([r['date'], sales, added, exp, rate, amounts.profit, amounts.salesCash, amounts.cashChange, r['note'] ?? ''].map(cell).join(','));
      }
      await file.writeAsString('${lines.join('\n')}\n');
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('CSV saved to ${file.path}')));
    } catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('CSV export failed: $e'))); }
  }
  @override Widget build(BuildContext context) => Scaffold(appBar: AppBar(title: const Text('Financial history'), actions: [IconButton(tooltip: 'Export CSV', onPressed: _export, icon: const Icon(Icons.download))]), body: Column(children: [
    Wrap(spacing: 8, children: [TextButton.icon(onPressed: () => _pick(true), icon: const Icon(Icons.date_range), label: Text(from == null ? 'From date' : _date.format(from!))), TextButton.icon(onPressed: () => _pick(false), icon: const Icon(Icons.event), label: Text(to == null ? 'To date' : _date.format(to!))), TextButton(onPressed: () async { setState(() { from = null; to = null; }); await _load(); }, child: const Text('Clear'))]),
    Expanded(child: ListView(children: rows.map((r) { final amounts = FinancialAmounts(sales: (r['sales'] as num).toDouble(), profitRate: (r['profit_rate'] as num).toDouble(), cashAdded: (r['cash_added'] as num).toDouble(), expenses: (r['expenses'] as num).toDouble()); return ListTile(title: Text(r['date'] as String), subtitle: Text('Sales ${_money.format(r['sales'])} · Profit ${_money.format(amounts.profit)}'), trailing: Text('Cash ${_money.format(amounts.cashChange)}')); }).toList())),
  ]));
}

