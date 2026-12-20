import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const supabaseUrl = 'https://krlkqybkyyeclzmeyvah.supabase.co';
const supabaseKey = 'sb_publishable_s5UVfiK-nN0dhLNDbXxGig_jiJIH9s3';

const kBg = Color(0xFF0A0F1F);
const kCard = Color(0xFF141A2E);
const kAccent = Color(0xFF00D9C5);
const kGreen = Color(0xFF2ECC71);
const kRed = Color(0xFFFF5470);
const kAmber = Color(0xFFFFB020);
const kMuted = Color(0xFF8A93A8);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Supabase.initialize(url: supabaseUrl, anonKey: supabaseKey);
  await JournalStore.instance.load();
  runApp(const TradifyApp());
}

// ---------------------------------------------------------------- helpers

double? _d(dynamic v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}');

List<String> _strings(dynamic v) =>
    v is List ? v.map((e) => '$e').toList() : <String>[];

String fmt(double? v) {
  if (v == null) return '-';
  final a = v.abs();
  return v.toStringAsFixed(a >= 1000 ? 2 : (a >= 10 ? 3 : 5));
}

Color signalColor(String s) =>
    s == 'BUY' ? kGreen : (s == 'SELL' ? kRed : kAmber);

String dateText(DateTime d) {
  final l = d.toLocal();
  final hh = l.hour.toString().padLeft(2, '0');
  final mm = l.minute.toString().padLeft(2, '0');
  return '${l.day}/${l.month} $hh:$mm';
}

class PosSize {
  final double value;
  final String unit;
  PosSize(this.value, this.unit);
}

PosSize? calcSize(String inst, double entry, double sl, double riskAmount) {
  final dist = (entry - sl).abs();
  if (dist == 0 || riskAmount <= 0) return null;
  switch (inst) {
    case 'forex':
      return PosSize(riskAmount / (dist * 100000), 'lots');
    case 'forex_jpy':
      return PosSize(riskAmount / (dist * 100000 / entry), 'lots');
    case 'gold':
      return PosSize(riskAmount / (dist * 100), 'lots');
    default:
      return PosSize(riskAmount / dist, 'units');
  }
}

// ------------------------------------------------------------------ model

class Trade {
  final String id;
  final DateTime createdAt;
  final String pair, signal, mode, instrument, trend, summary, sizeUnit;
  final double? entry, sl, tp1, tp2, size;
  final int confidence;
  final List<String> reasons, risks;
  final double riskAmount;
  String status; // open, win, loss, be

  Trade({
    required this.id,
    required this.createdAt,
    required this.pair,
    required this.signal,
    required this.mode,
    required this.instrument,
    required this.trend,
    required this.summary,
    required this.sizeUnit,
    required this.entry,
    required this.sl,
    required this.tp1,
    required this.tp2,
    required this.size,
    required this.confidence,
    required this.reasons,
    required this.risks,
    required this.riskAmount,
    this.status = 'open',
  });

  double? _rr(double? target) {
    if (entry == null || sl == null || target == null) return null;
    final risk = (entry! - sl!).abs();
    if (risk == 0) return null;
    return (target - entry!).abs() / risk;
  }

  double? get rr1 => _rr(tp1);
  double? get rr2 => _rr(tp2);

  double? get resultR {
    if (status == 'win') return rr1 ?? 1;
    if (status == 'loss') return -1;
    if (status == 'be') return 0;
    return null;
  }

  String get sizeText {
    if (size == null) return '-';
    if (sizeUnit == 'lots') {
      return size! < 0.01 ? '<0.01 lots' : '${size!.toStringAsFixed(2)} lots';
    }
    return '${size!.toStringAsFixed(size! < 1 ? 4 : 2)} units';
  }

  factory Trade.fromAnalysis(Map<String, dynamic> j,
      {required String mode,
      required double balance,
      required double riskPercent}) {
    final s = '${j['signal'] ?? 'WAIT'}'.toUpperCase();
    final signal = s.contains('BUY') ? 'BUY' : (s.contains('SELL') ? 'SELL' : 'WAIT');
    final inst = '${j['instrument_type'] ?? 'forex'}';
    final entry = _d(j['entry']);
    final sl = _d(j['stop_loss']);
    final riskAmount = balance * riskPercent / 100;
    PosSize? sz;
    if (signal != 'WAIT' && entry != null && sl != null) {
      sz = calcSize(inst, entry, sl, riskAmount);
    }
    return Trade(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      createdAt: DateTime.now(),
      pair: '${j['pair'] ?? 'Unknown'}',
      signal: signal,
      mode: mode,
      instrument: inst,
      trend: '${j['trend'] ?? ''}',
      summary: '${j['summary'] ?? ''}',
      sizeUnit: sz?.unit ?? 'lots',
      entry: entry,
      sl: sl,
      tp1: _d(j['take_profit_1']),
      tp2: _d(j['take_profit_2']),
      size: sz?.value,
      confidence: (_d(j['confidence']) ?? 0).round().clamp(0, 100).toInt(),
      reasons: _strings(j['reasons']),
      risks: _strings(j['risks']),
      riskAmount: riskAmount,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'createdAt': createdAt.toIso8601String(),
        'pair': pair,
        'signal': signal,
        'mode': mode,
        'instrument': instrument,
        'trend': trend,
        'summary': summary,
        'sizeUnit': sizeUnit,
        'entry': entry,
        'sl': sl,
        'tp1': tp1,
        'tp2': tp2,
        'size': size,
        'confidence': confidence,
        'reasons': reasons,
        'risks': risks,
        'riskAmount': riskAmount,
        'status': status,
      };

  factory Trade.fromJson(Map<String, dynamic> m) => Trade(
        id: '${m['id']}',
        createdAt: DateTime.parse('${m['createdAt']}'),
        pair: '${m['pair'] ?? 'Unknown'}',
        signal: '${m['signal'] ?? 'WAIT'}',
        mode: '${m['mode'] ?? 'swing'}',
        instrument: '${m['instrument'] ?? 'forex'}',
        trend: '${m['trend'] ?? ''}',
        summary: '${m['summary'] ?? ''}',
        sizeUnit: '${m['sizeUnit'] ?? 'lots'}',
        entry: _d(m['entry']),
        sl: _d(m['sl']),
        tp1: _d(m['tp1']),
        tp2: _d(m['tp2']),
        size: _d(m['size']),
        confidence: (_d(m['confidence']) ?? 0).toInt(),
        reasons: _strings(m['reasons']),
        risks: _strings(m['risks']),
        riskAmount: _d(m['riskAmount']) ?? 0,
        status: '${m['status'] ?? 'open'}',
      );
}

// ---------------------------------------------------------------- journal

class JournalStore extends ChangeNotifier {
  JournalStore._();
  static final instance = JournalStore._();
  final List<Trade> trades = [];

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString('trades');
    if (raw != null) {
      try {
        final list = jsonDecode(raw) as List;
        trades
          ..clear()
          ..addAll(list.map((e) => Trade.fromJson(Map<String, dynamic>.from(e))));
      } catch (_) {}
    }
    notifyListeners();
  }

  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('trades', jsonEncode(trades.map((t) => t.toJson()).toList()));
  }

  Future<void> add(Trade t) async {
    trades.insert(0, t);
    notifyListeners();
    await _save();
  }

  Future<void> setStatus(Trade t, String s) async {
    t.status = s;
    notifyListeners();
    await _save();
  }

  Future<void> remove(Trade t) async {
    trades.remove(t);
    notifyListeners();
    await _save();
  }
}

// ---------------------------------------------------------------- service

String _mime(List<int> b) {
  if (b.length > 3 && b[0] == 0x89 && b[1] == 0x50) return 'image/png';
  if (b.length > 3 && b[0] == 0x52 && b[1] == 0x49) return 'image/webp';
  return 'image/jpeg';
}

Future<Map<String, dynamic>> runAnalysis(
    List<XFile> files, String mode, String lang) async {
  final images = <Map<String, String>>[];
  for (final f in files) {
    final bytes = await f.readAsBytes();
    images.add({'data': base64Encode(bytes), 'mime': _mime(bytes)});
  }
  final res = await Supabase.instance.client.functions.invoke(
    'analyze-chart',
    body: {'images': images, 'mode': mode, 'language': lang},
  );
  dynamic data = res.data;
  if (data is String) data = jsonDecode(data);
  if (data is! Map) throw Exception('Unexpected response from server');
  if (data['error'] != null) throw Exception('${data['error']}');
  return Map<String, dynamic>.from(data);
}

// -------------------------------------------------------------------- app

class TradifyApp extends StatelessWidget {
  const TradifyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Tradify',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: kBg,
        colorScheme: const ColorScheme.dark(
            primary: kAccent, onPrimary: Colors.black, surface: kCard),
        appBarTheme: const AppBarTheme(backgroundColor: kBg, elevation: 0),
        navigationBarTheme: const NavigationBarThemeData(
            backgroundColor: Color(0xFF0E1426), indicatorColor: kAccent),
        inputDecorationTheme: InputDecorationTheme(
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
      ),
      home: const Shell(),
    );
  }
}

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int index = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: IndexedStack(index: index, children: const [
          AnalyzeScreen(),
          JournalScreen(),
          StatsScreen(),
        ]),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: index,
        onDestinationSelected: (i) => setState(() => index = i),
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.insights),
              selectedIcon: Icon(Icons.insights, color: Colors.black),
              label: 'Analyze'),
          NavigationDestination(
              icon: Icon(Icons.menu_book),
              selectedIcon: Icon(Icons.menu_book, color: Colors.black),
              label: 'Journal'),
          NavigationDestination(
              icon: Icon(Icons.bar_chart),
              selectedIcon: Icon(Icons.bar_chart, color: Colors.black),
              label: 'Stats'),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- analyze

class AnalyzeScreen extends StatefulWidget {
  const AnalyzeScreen({super.key});
  @override
  State<AnalyzeScreen> createState() => _AnalyzeScreenState();
}

class _AnalyzeScreenState extends State<AnalyzeScreen> {
  final picker = ImagePicker();
  List<XFile> files = [];
  String mode = 'swing';
  String lang = 'en';
  final balanceCtl = TextEditingController(text: '1000');
  final riskCtl = TextEditingController(text: '1');
  bool loading = false;
  String? error;

  @override
  void dispose() {
    balanceCtl.dispose();
    riskCtl.dispose();
    super.dispose();
  }

  Future<void> pick() async {
    final picked =
        await picker.pickMultiImage(maxWidth: 1600, imageQuality: 85, limit: 3);
    if (picked.isEmpty) return;
    setState(() {
      files = picked.take(3).toList();
      error = null;
    });
  }

  Future<void> analyze() async {
    final balance = double.tryParse(balanceCtl.text.trim());
    final risk = double.tryParse(riskCtl.text.trim());
    if (balance == null || balance <= 0 || risk == null || risk <= 0 || risk > 100) {
      setState(() => error = 'Enter a valid balance and risk %');
      return;
    }
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final j = await runAnalysis(files, mode, lang);
      final t = Trade.fromAnalysis(j,
          mode: mode, balance: balance, riskPercent: risk);
      final save = t.signal != 'WAIT';
      if (save) await JournalStore.instance.add(t);
      if (!mounted) return;
      await Navigator.push(context,
          MaterialPageRoute(builder: (_) => ResultScreen(trade: t, saved: save)));
    } catch (e) {
      setState(() => error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Widget seg(List<ButtonSegment<String>> segs, String value,
      void Function(String) onChange) {
    return SizedBox(
      width: double.infinity,
      child: SegmentedButton<String>(
        segments: segs,
        selected: {value},
        showSelectedIcon: true,
        onSelectionChanged: (s) => onChange(s.first),
        style: SegmentedButton.styleFrom(
            selectedBackgroundColor: kAccent,
            selectedForegroundColor: Colors.black),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const Text('Tradify',
            style: TextStyle(fontSize: 38, fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        const Text('Upload 1–3 chart screenshots (e.g. 4H + 15M)',
            style: TextStyle(color: kMuted, fontSize: 16)),
        const SizedBox(height: 18),
        InkWell(
          onTap: loading ? null : pick,
          borderRadius: BorderRadius.circular(20),
          child: Container(
            height: 170,
            decoration: BoxDecoration(
              color: kCard,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: const Color(0xFF2A3350)),
            ),
            child: files.isEmpty
                ? const Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.upload, size: 44),
                      SizedBox(height: 8),
                      Text('Tap to upload chart'),
                    ],
                  )
                : Row(
                    children: files
                        .map((f) => Expanded(
                              child: Padding(
                                padding: const EdgeInsets.all(6),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(12),
                                  child: SizedBox.expand(
                                    child: Image.file(File(f.path),
                                        fit: BoxFit.cover),
                                  ),
                                ),
                              ),
                            ))
                        .toList(),
                  ),
          ),
        ),
        if (files.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text('${files.length} chart(s) selected. Tap the box to change.',
                style: const TextStyle(color: kMuted, fontSize: 12)),
          ),
        const SizedBox(height: 16),
        seg(const [
          ButtonSegment(value: 'scalp', label: Text('Scalp')),
          ButtonSegment(value: 'swing', label: Text('Swing')),
        ], mode, (v) => setState(() => mode = v)),
        const SizedBox(height: 12),
        seg(const [
          ButtonSegment(value: 'en', label: Text('English')),
          ButtonSegment(value: 'bn', label: Text('বাংলা')),
        ], lang, (v) => setState(() => lang = v)),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: balanceCtl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Balance \$'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextField(
                controller: riskCtl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Risk %'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (error != null)
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
                color: const Color(0x33FF5470),
                borderRadius: BorderRadius.circular(12)),
            child: Text(error!),
          ),
        SizedBox(
          height: 56,
          child: FilledButton.icon(
            onPressed: (files.isEmpty || loading) ? null : analyze,
            icon: loading
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.auto_awesome),
            label: Text(loading ? 'Analyzing...' : 'Analyze chart',
                style: const TextStyle(fontSize: 17)),
          ),
        ),
        const SizedBox(height: 16),
        const Text(
          'Tradify gives AI analysis, not financial advice. No result is guaranteed. Trade at your own risk.',
          style: TextStyle(color: kMuted, fontSize: 13),
        ),
      ],
    );
  }
}

// ----------------------------------------------------------------- result

class ResultScreen extends StatelessWidget {
  final Trade trade;
  final bool saved;
  const ResultScreen({super.key, required this.trade, this.saved = false});

  Widget row(String label, String value, {Color? color, String? extra}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          Expanded(child: Text(label, style: const TextStyle(color: kMuted))),
          Text(value,
              style: TextStyle(
                  fontWeight: FontWeight.w700, fontSize: 16, color: color)),
          if (extra != null)
            Padding(
              padding: const EdgeInsets.only(left: 8),
              child: Text(extra,
                  style: const TextStyle(color: kMuted, fontSize: 12)),
            ),
        ],
      ),
    );
  }

  Widget box(List<Widget> children) => Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
            color: kCard, borderRadius: BorderRadius.circular(16)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
      );

  Widget bullets(String title, List<String> items, IconData icon, Color c) {
    if (items.isEmpty) return const SizedBox.shrink();
    return box([
      Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
      const SizedBox(height: 8),
      ...items.map((s) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, size: 18, color: c),
                const SizedBox(width: 8),
                Expanded(child: Text(s)),
              ],
            ),
          )),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final t = trade;
    final c = signalColor(t.signal);
    return Scaffold(
      appBar: AppBar(title: const Text('Analysis')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          box([
            Row(
              children: [
                Expanded(
                  child: Text(t.pair,
                      style: const TextStyle(
                          fontSize: 22, fontWeight: FontWeight.w800)),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                  decoration: BoxDecoration(
                      color: c, borderRadius: BorderRadius.circular(20)),
                  child: Text(t.signal,
                      style: const TextStyle(
                          color: Colors.black,
                          fontWeight: FontWeight.w800,
                          fontSize: 18)),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text('${t.mode == 'scalp' ? 'Scalp' : 'Swing'} • ${dateText(t.createdAt)}',
                style: const TextStyle(color: kMuted)),
            const SizedBox(height: 14),
            Text('Confidence ${t.confidence}%'),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                  value: t.confidence / 100, minHeight: 8, color: c),
            ),
          ]),
          if (t.signal == 'WAIT')
            box([
              const Text('No clear setup right now',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
              const SizedBox(height: 6),
              const Text('The AI suggests waiting. Patience is also a position.',
                  style: TextStyle(color: kMuted)),
            ])
          else
            box([
              row('Entry', fmt(t.entry)),
              row('Stop loss', fmt(t.sl), color: kRed),
              row('Take profit 1', fmt(t.tp1),
                  color: kGreen,
                  extra: t.rr1 == null ? null : 'R:R 1:${t.rr1!.toStringAsFixed(1)}'),
              row('Take profit 2', fmt(t.tp2),
                  color: kGreen,
                  extra: t.rr2 == null ? null : 'R:R 1:${t.rr2!.toStringAsFixed(1)}'),
              const Divider(height: 24),
              row('Risk amount', '\$${t.riskAmount.toStringAsFixed(2)}'),
              row('Position size', t.sizeText, color: kAccent),
              const SizedBox(height: 4),
              const Text(
                  'Size is approximate. Check pip value and contract size with your broker.',
                  style: TextStyle(color: kMuted, fontSize: 12)),
            ]),
          if (t.trend.isNotEmpty)
            box([
              const Text('Trend',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
              const SizedBox(height: 6),
              Text(t.trend),
            ]),
          if (t.summary.isNotEmpty)
            box([
              const Text('Summary',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
              const SizedBox(height: 6),
              Text(t.summary),
            ]),
          bullets('Why', t.reasons, Icons.check_circle, kGreen),
          bullets('Risks', t.risks, Icons.warning_amber, kAmber),
          if (saved)
            const Padding(
              padding: EdgeInsets.only(bottom: 10),
              child: Text('✓ Saved to Journal',
                  style: TextStyle(color: kAccent), textAlign: TextAlign.center),
            ),
          OutlinedButton.icon(
            onPressed: () {
              final text =
                  '${t.pair} ${t.signal}\nEntry ${fmt(t.entry)}\nSL ${fmt(t.sl)}\nTP1 ${fmt(t.tp1)}\nTP2 ${fmt(t.tp2)}\nConfidence ${t.confidence}%';
              Clipboard.setData(ClipboardData(text: text));
              ScaffoldMessenger.of(context)
                  .showSnackBar(const SnackBar(content: Text('Copied')));
            },
            icon: const Icon(Icons.copy),
            label: const Text('Copy signal'),
          ),
          const SizedBox(height: 12),
          const Text('AI analysis, not financial advice. Trade at your own risk.',
              textAlign: TextAlign.center,
              style: TextStyle(color: kMuted, fontSize: 12)),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- journal

class JournalScreen extends StatelessWidget {
  const JournalScreen({super.key});

  static const statuses = [
    ['open', 'Open'],
    ['win', 'Win'],
    ['loss', 'Loss'],
    ['be', 'Breakeven'],
  ];

  Color statusColor(String s) =>
      s == 'win' ? kGreen : (s == 'loss' ? kRed : (s == 'be' ? kAmber : kAccent));

  @override
  Widget build(BuildContext context) {
    final store = JournalStore.instance;
    return AnimatedBuilder(
      animation: store,
      builder: (context, _) {
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text('Journal',
                style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            const Text('Every BUY/SELL analysis is saved here. Mark the result when the trade ends.',
                style: TextStyle(color: kMuted)),
            const SizedBox(height: 14),
            if (store.trades.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 60),
                child: Center(
                    child: Text('No trades yet.\nAnalyze a chart to get started.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: kMuted))),
              ),
            ...store.trades.map((t) => Dismissible(
                  key: ValueKey(t.id),
                  direction: DismissDirection.endToStart,
                  background: Container(
                    alignment: Alignment.centerRight,
                    padding: const EdgeInsets.only(right: 20),
                    margin: const EdgeInsets.only(bottom: 12),
                    decoration: BoxDecoration(
                        color: kRed, borderRadius: BorderRadius.circular(16)),
                    child: const Icon(Icons.delete, color: Colors.black),
                  ),
                  confirmDismiss: (_) async =>
                      await showDialog<bool>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: const Text('Delete this entry?'),
                          actions: [
                            TextButton(
                                onPressed: () => Navigator.pop(ctx, false),
                                child: const Text('Cancel')),
                            TextButton(
                                onPressed: () => Navigator.pop(ctx, true),
                                child: const Text('Delete')),
                          ],
                        ),
                      ) ??
                      false,
                  onDismissed: (_) => store.remove(t),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => ResultScreen(trade: t))),
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                          color: kCard, borderRadius: BorderRadius.circular(16)),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(t.pair,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 17)),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 12, vertical: 4),
                                decoration: BoxDecoration(
                                    color: signalColor(t.signal),
                                    borderRadius: BorderRadius.circular(12)),
                                child: Text(t.signal,
                                    style: const TextStyle(
                                        color: Colors.black,
                                        fontWeight: FontWeight.w800)),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                              '${t.mode == 'scalp' ? 'Scalp' : 'Swing'} • ${dateText(t.createdAt)} • ${t.sizeText}',
                              style: const TextStyle(color: kMuted, fontSize: 12)),
                          const SizedBox(height: 8),
                          Text(
                              'Entry ${fmt(t.entry)}   SL ${fmt(t.sl)}   TP ${fmt(t.tp1)}',
                              style: const TextStyle(fontSize: 13)),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            children: statuses
                                .map((s) => ChoiceChip(
                                      label: Text(s[1]),
                                      selected: t.status == s[0],
                                      selectedColor: statusColor(s[0]),
                                      labelStyle: TextStyle(
                                          color: t.status == s[0]
                                              ? Colors.black
                                              : null),
                                      onSelected: (_) =>
                                          store.setStatus(t, s[0]),
                                    ))
                                .toList(),
                          ),
                        ],
                      ),
                    ),
                  ),
                )),
          ],
        );
      },
    );
  }
}

// ------------------------------------------------------------------ stats

class StatsScreen extends StatelessWidget {
  const StatsScreen({super.key});

  Widget statBox(BuildContext context, String label, String value, {Color? color}) {
    final w = (MediaQuery.of(context).size.width - 44) / 2;
    return Container(
      width: w,
      padding: const EdgeInsets.all(16),
      decoration:
          BoxDecoration(color: kCard, borderRadius: BorderRadius.circular(16)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(color: kMuted)),
          const SizedBox(height: 6),
          Text(value,
              style: TextStyle(
                  fontSize: 24, fontWeight: FontWeight.w800, color: color)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: JournalStore.instance,
      builder: (context, _) {
        final all = JournalStore.instance.trades;
        final closed = all.where((t) => t.status != 'open').toList();
        final wins = closed.where((t) => t.status == 'win').length;
        final losses = closed.where((t) => t.status == 'loss').length;
        final decided = wins + losses;
        final totalR = closed.fold<double>(0, (s, t) => s + (t.resultR ?? 0));
        final winRate = decided == 0 ? null : wins / decided * 100;
        final avgR = closed.isEmpty ? null : totalR / closed.length;

        final byPair = <String, List<Trade>>{};
        for (final t in closed) {
          byPair.putIfAbsent(t.pair, () => []).add(t);
        }
        final pairRows = byPair.entries.map((e) {
          final sumR = e.value.fold<double>(0, (s, t) => s + (t.resultR ?? 0));
          return MapEntry(e.key, [e.value.length.toDouble(), sumR]);
        }).toList()
          ..sort((a, b) => b.value[1].compareTo(a.value[1]));

        String rText(double? v) =>
            v == null ? '-' : '${v >= 0 ? '+' : ''}${v.toStringAsFixed(2)}R';

        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text('Stats',
                style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800)),
            const SizedBox(height: 14),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                statBox(context, 'Trades', '${all.length}'),
                statBox(context, 'Still open', '${all.length - closed.length}'),
                statBox(context, 'Win rate',
                    winRate == null ? '-' : '${winRate.toStringAsFixed(0)}%',
                    color: kAccent),
                statBox(context, 'Total R', rText(closed.isEmpty ? null : totalR),
                    color: totalR >= 0 ? kGreen : kRed),
                statBox(context, 'Average R', rText(avgR)),
                statBox(context, 'Wins / Losses', '$wins / $losses'),
              ],
            ),
            const SizedBox(height: 20),
            const Text('By pair',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
            const SizedBox(height: 8),
            if (pairRows.isEmpty)
              const Text('Mark trades as Win/Loss in the Journal to see stats.',
                  style: TextStyle(color: kMuted)),
            ...pairRows.map((e) => Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                      color: kCard, borderRadius: BorderRadius.circular(12)),
                  child: Row(
                    children: [
                      Expanded(child: Text(e.key)),
                      Text('${e.value[0].toInt()} trades   ',
                          style: const TextStyle(color: kMuted)),
                      Text(rText(e.value[1]),
                          style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: e.value[1] >= 0 ? kGreen : kRed)),
                    ],
                  ),
                )),
            const SizedBox(height: 12),
            const Text(
                'R = multiples of the amount you risk. A win counts as the reward-to-risk of TP1, a loss as -1R.',
                style: TextStyle(color: kMuted, fontSize: 12)),
          ],
        );
      },
    );
  }
}
