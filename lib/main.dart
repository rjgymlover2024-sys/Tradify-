import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const supabaseUrl = 'https://krlkqybkyyeclzmeyvah.supabase.co';
const supabaseAnonKey = 'sb_publishable_s5UVfiK-nN0dhLNDbXxGig_jiJIH9s3';

const kBuy = Color(0xFF22C55E);
const kSell = Color(0xFFEF4444);
const kWait = Color(0xFFF59E0B);
const kBg = Color(0xFF0B1020);
const kCard = Color(0xFF141B2F);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Supabase.initialize(url: supabaseUrl, anonKey: supabaseAnonKey);
  runApp(const TradifyApp());
}

class TradifyApp extends StatelessWidget {
  const TradifyApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Tradify',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          brightness: Brightness.dark,
          scaffoldBackgroundColor: kBg,
          colorScheme: const ColorScheme.dark(primary: Color(0xFF6366F1)),
          cardColor: kCard,
        ),
        home: const Shell(),
      );
}

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int tab = 0;
  final journalKey = GlobalKey<_JournalPageState>();
  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: IndexedStack(index: tab, children: [
            AnalyzePage(onSaved: () => journalKey.currentState?.load()),
            JournalPage(key: journalKey),
          ]),
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: tab,
          onDestinationSelected: (i) => setState(() => tab = i),
          destinations: const [
            NavigationDestination(icon: Icon(Icons.candlestick_chart), label: 'Analyze'),
            NavigationDestination(icon: Icon(Icons.book), label: 'Journal'),
          ],
        ),
      );
}

num? n(dynamic v) => v == null ? null : num.tryParse(v.toString().replaceAll(',', ''));

class AnalyzePage extends StatefulWidget {
  final VoidCallback onSaved;
  const AnalyzePage({super.key, required this.onSaved});
  @override
  State<AnalyzePage> createState() => _AnalyzePageState();
}

class _AnalyzePageState extends State<AnalyzePage> {
  List<XFile> images = [];
  String mode = 'swing';
  String lang = 'en';
  bool loading = false;
  String? error;
  Map<String, dynamic>? result;
  final balance = TextEditingController(text: '1000');
  final riskPct = TextEditingController(text: '1');

  Future<void> pick() async {
    final p = await ImagePicker().pickMultiImage(limit: 3);
    if (p.isNotEmpty) setState(() => images = p.take(3).toList());
  }

  Future<void> analyze() async {
    if (images.isEmpty) return;
    setState(() {
      loading = true;
      error = null;
      result = null;
    });
    try {
      final imgs = <Map<String, String>>[];
      for (final x in images) {
        final b = await x.readAsBytes();
        imgs.add({
          'data': base64Encode(b),
          'type': x.path.toLowerCase().endsWith('.png') ? 'image/png' : 'image/jpeg',
        });
      }
      final res = await Supabase.instance.client.functions
          .invoke('analyze-chart', body: {'images': imgs, 'mode': mode, 'lang': lang});
      final data = res.data is String ? jsonDecode(res.data) : res.data;
      if (data['error'] != null) throw data['error'];
      setState(() => result = Map<String, dynamic>.from(data));
    } catch (e) {
      setState(() => error = 'Analysis failed: $e');
    } finally {
      setState(() => loading = false);
    }
  }

  double? lots(Map r) {
    final e = n(r['entry']), s = n(r['stop_loss']);
    final b = n(balance.text), p = n(riskPct.text);
    if (e == null || s == null || b == null || p == null || e == s) return null;
    final units = (b * p / 100) / (e - s).abs();
    return units / 100000; // approx: standard forex lot, USD-quoted pairs
  }

  Future<void> save() async {
    final sp = await SharedPreferences.getInstance();
    final list = sp.getStringList('journal') ?? [];
    final item = Map<String, dynamic>.from(result!);
    item['date'] = DateTime.now().toIso8601String();
    item['outcome'] = 'open';
    list.insert(0, jsonEncode(item));
    await sp.setStringList('journal', list);
    widget.onSaved();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Saved to journal')));
    }
  }

  Widget seg(String a, String b, String val, void Function(String) f, String la, String lb) =>
      SegmentedButton<String>(
        segments: [ButtonSegment(value: a, label: Text(la)), ButtonSegment(value: b, label: Text(lb))],
        selected: {val},
        onSelectionChanged: (s) => setState(() => f(s.first)),
      );

  @override
  Widget build(BuildContext context) {
    return ListView(padding: const EdgeInsets.all(16), children: [
      const Text('Tradify', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800)),
      const Text('Upload 1–3 chart screenshots (e.g. 4H + 15M)', style: TextStyle(color: Colors.white60)),
      const SizedBox(height: 14),
      InkWell(
        onTap: pick,
        child: Container(
          height: 150,
          decoration: BoxDecoration(color: kCard, borderRadius: BorderRadius.circular(16), border: Border.all(color: Colors.white12)),
          child: images.isEmpty
              ? const Center(child: Column(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.upload, size: 36), SizedBox(height: 6), Text('Tap to upload chart')]))
              : ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.all(8),
                  children: [
                    for (final x in images)
                      FutureBuilder(
                        future: x.readAsBytes(),
                        builder: (c, s) => s.hasData
                            ? Padding(padding: const EdgeInsets.only(right: 8), child: ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.memory(s.data!, fit: BoxFit.cover)))
                            : const SizedBox(width: 120),
                      ),
                  ],
                ),
        ),
      ),
      const SizedBox(height: 12),
      seg('scalp', 'swing', mode, (v) => mode = v, 'Scalp', 'Swing'),
      const SizedBox(height: 8),
      seg('en', 'bn', lang, (v) => lang = v, 'English', 'বাংলা'),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(child: TextField(controller: balance, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Balance \$', border: OutlineInputBorder()))),
        const SizedBox(width: 10),
        Expanded(child: TextField(controller: riskPct, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Risk %', border: OutlineInputBorder()))),
      ]),
      const SizedBox(height: 12),
      FilledButton.icon(
        onPressed: loading || images.isEmpty ? null : analyze,
        icon: loading ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.auto_awesome),
        label: Text(loading ? 'Analyzing…' : 'Analyze chart'),
        style: FilledButton.styleFrom(padding: const EdgeInsets.all(16)),
      ),
      if (error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(error!, style: const TextStyle(color: kSell))),
      if (result != null) ...[const SizedBox(height: 16), resultCard(result!)],
      const SizedBox(height: 16),
      const Text('Tradify gives AI analysis, not financial advice. No result is guaranteed. Trade at your own risk.', style: TextStyle(color: Colors.white38, fontSize: 11)),
    ]);
  }

  Widget row(String k, dynamic v, [Color? c]) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text(k, style: const TextStyle(color: Colors.white60)),
          Text('${v ?? '-'}', style: TextStyle(fontWeight: FontWeight.w700, color: c)),
        ]),
      );

  Widget resultCard(Map r) {
    final sig = (r['signal'] ?? 'WAIT').toString().toUpperCase();
    final col = sig == 'BUY' ? kBuy : sig == 'SELL' ? kSell : kWait;
    final l = lots(r);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: kCard, borderRadius: BorderRadius.circular(16), border: Border.all(color: col, width: 1.5)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text(sig, style: TextStyle(fontSize: 30, fontWeight: FontWeight.w900, color: col)),
          const Spacer(),
          Text('${r['confidence'] ?? '-'}% confidence', style: const TextStyle(fontWeight: FontWeight.w600)),
        ]),
        Text('${r['pair'] ?? '?'} · ${r['timeframe'] ?? '?'} · trend ${r['trend'] ?? '?'}', style: const TextStyle(color: Colors.white60)),
        const Divider(height: 24),
        row('Entry', r['entry']),
        row('Stop loss', r['stop_loss'], kSell),
        row('Take profit 1', r['take_profit_1'], kBuy),
        row('Take profit 2', r['take_profit_2'], kBuy),
        row('Risk : Reward', r['risk_reward']),
        row('Lot size (approx)', l == null ? '-' : l.toStringAsFixed(2)),
        const Divider(height: 24),
        Text('${r['summary'] ?? ''}', style: const TextStyle(fontSize: 15)),
        const SizedBox(height: 10),
        for (final x in (r['reasons'] as List? ?? [])) Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: Text('• $x')),
        const SizedBox(height: 10),
        Text('Support: ${(r['support'] as List? ?? []).join(', ')}', style: const TextStyle(color: Colors.white70)),
        Text('Resistance: ${(r['resistance'] as List? ?? []).join(', ')}', style: const TextStyle(color: Colors.white70)),
        const SizedBox(height: 8),
        Text('Invalid if: ${r['invalidation'] ?? '-'}', style: const TextStyle(color: kWait)),
        if ((r['news_risk'] ?? '').toString().isNotEmpty) Text('Watch: ${r['news_risk']}', style: const TextStyle(color: Colors.white54)),
        const SizedBox(height: 12),
        OutlinedButton.icon(onPressed: save, icon: const Icon(Icons.bookmark_add), label: const Text('Save to journal')),
      ]),
    );
  }
}

class JournalPage extends StatefulWidget {
  const JournalPage({super.key});
  @override
  State<JournalPage> createState() => _JournalPageState();
}

class _JournalPageState extends State<JournalPage> {
  List<Map<String, dynamic>> items = [];
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final sp = await SharedPreferences.getInstance();
    setState(() => items = (sp.getStringList('journal') ?? []).map((e) => Map<String, dynamic>.from(jsonDecode(e))).toList());
  }

  Future<void> setOutcome(int i, String o) async {
    items[i]['outcome'] = o;
    final sp = await SharedPreferences.getInstance();
    await sp.setStringList('journal', items.map(jsonEncode).toList());
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final w = items.where((e) => e['outcome'] == 'win').length;
    final l = items.where((e) => e['outcome'] == 'loss').length;
    final rate = (w + l) == 0 ? '-' : '${(w * 100 / (w + l)).round()}%';
    return ListView(padding: const EdgeInsets.all(16), children: [
      const Text('Journal', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800)),
      Text('Win rate: $rate  ·  Wins $w  ·  Losses $l', style: const TextStyle(color: Colors.white60)),
      const SizedBox(height: 12),
      if (items.isEmpty) const Text('No saved signals yet.'),
      for (var i = 0; i < items.length; i++)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${items[i]['signal']} ${items[i]['pair'] ?? ''} ${items[i]['timeframe'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
              Text('Entry ${items[i]['entry']} · SL ${items[i]['stop_loss']} · TP ${items[i]['take_profit_1']}', style: const TextStyle(color: Colors.white60)),
              const SizedBox(height: 6),
              Wrap(spacing: 8, children: [
                for (final o in ['open', 'win', 'loss', 'skipped'])
                  ChoiceChip(label: Text(o), selected: items[i]['outcome'] == o, onSelected: (_) => setOutcome(i, o)),
              ]),
            ]),
          ),
        ),
    ]);
  }
}
