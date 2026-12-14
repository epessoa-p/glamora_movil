import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../api/api_client.dart';
import '../session.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// Manual de uso: los mismos temas que la web (GET /manual), solo los de lo
/// que el usuario puede usar. Se filtra por texto, por módulo y por dónde se
/// hace (app o web).
class ManualScreen extends StatefulWidget {
  const ManualScreen({super.key});

  @override
  State<ManualScreen> createState() => _ManualScreenState();
}

/// Ícono de cada módulo (la web usa Bootstrap Icons; aquí, Material).
const _moduleIcons = <String, IconData>{
  'inicio': Icons.rocket_launch_outlined,
  'agenda': Icons.calendar_today_outlined,
  'clientes': Icons.people_outline,
  'servicios': Icons.content_cut,
  'ventas': Icons.shopping_cart_outlined,
  'caja': Icons.point_of_sale_outlined,
  'finanzas': Icons.account_balance_wallet_outlined,
  'comisiones': Icons.percent,
  'inventario': Icons.inventory_2_outlined,
  'compras': Icons.local_shipping_outlined,
  'marketing': Icons.campaign_outlined,
  'reportes': Icons.insights_outlined,
  'personal': Icons.badge_outlined,
  'configuracion': Icons.settings_outlined,
  'plataforma': Icons.dns_outlined,
};

Color _hex(String? s) {
  final v = int.tryParse((s ?? '').replaceFirst('#', ''), radix: 16);
  return v == null ? Brand.primary : Color(0xFF000000 | v);
}

/// Minúsculas y sin tildes, para buscar «cobrar» o «comision» igual que «Comisión».
String _norm(String s) {
  const from = 'áàäâéèëêíìïîóòöôúùüûñ';
  const to = 'aaaaeeeeiiiioooouuuun';
  final lower = s.toLowerCase();
  final b = StringBuffer();
  for (final ch in lower.split('')) {
    final i = from.indexOf(ch);
    b.write(i >= 0 ? to[i] : ch);
  }
  return b.toString();
}

class _ManualScreenState extends State<ManualScreen> {
  List<Map<String, dynamic>> _modules = [];
  List<Map<String, dynamic>> _articles = [];
  bool _loading = true;
  String? _error;
  String _query = '';
  String? _module;
  String _platform = 'app';
  final _search = TextEditingController();

  ApiClient get _api => context.read<Session>().api;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await _api.get('/manual') as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        _modules = (data['modules'] as List).whereType<Map<String, dynamic>>().toList();
        _articles = (data['articles'] as List).whereType<Map<String, dynamic>>().toList();
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = errorText(e);
          _loading = false;
        });
      }
    }
  }

  String _text(Map<String, dynamic> a) {
    List<String> steps(String p) => ((a[p] as Map?)?['steps'] as List? ?? const []).map((s) => '$s').toList();
    return _norm([a['title'], a['summary'], a['keywords'] ?? '', ...steps('app'), ...steps('web'), ...((a['tips'] as List?) ?? const [])].join(' '));
  }

  List<Map<String, dynamic>> get _visible {
    final words = _norm(_query).split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    return _articles.where((a) {
      if (_module != null && a['module'] != _module) return false;
      final text = _text(a);
      return words.every(text.contains);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Manual de uso')),
      body: _error != null
          ? ErrorView(message: _error!, onRetry: _load)
          : _loading
              ? const Center(child: CircularProgressIndicator())
              : _body(context),
    );
  }

  Widget _body(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final visible = _visible;
    final moduleMeta = {for (final m in _modules) '${m['key']}': m};
    final filtering = _query.trim().isNotEmpty || _module != null;

    final children = <Widget>[];
    String? current;
    for (final a in visible) {
      final key = '${a['module']}';
      if (key != current) {
        current = key;
        final m = moduleMeta[key];
        final color = _hex(m?['color'] as String?);
        children.add(Padding(
          padding: const EdgeInsets.fromLTRB(4, 14, 4, 6),
          child: Row(children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(color: color.withValues(alpha: .14), borderRadius: BorderRadius.circular(8)),
              child: Icon(_moduleIcons[key] ?? Icons.menu_book_outlined, color: color, size: 18),
            ),
            const SizedBox(width: 8),
            Text('${m?['label'] ?? key}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          ]),
        ));
      }
      children.add(_ArticleCard(
        key: Key('manual-${a['id']}'),
        article: a,
        color: _hex(moduleMeta[key]?['color'] as String?),
        platform: _platform,
        // Con una búsqueda que deja pocos temas, se abren solos.
        initiallyExpanded: _query.trim().isNotEmpty && visible.length <= 3,
      ));
    }

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          Text('Paso a paso de lo que puedes hacer con tu cargo: ${_articles.length} temas.', style: TextStyle(color: muted)),
          const SizedBox(height: 10),
          TextField(
            key: const Key('manual-search'),
            controller: _search,
            decoration: InputDecoration(
              hintText: '¿Qué quieres hacer? Ej.: cobrar, cita…',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _query.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.clear),
                      tooltip: 'Borrar',
                      onPressed: () {
                        _search.clear();
                        setState(() => _query = '');
                      },
                    ),
            ),
            onChanged: (v) => setState(() => _query = v),
          ),
          const SizedBox(height: 10),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'app', label: Text('En la app'), icon: Icon(Icons.phone_android)),
              ButtonSegment(value: 'web', label: Text('En la web'), icon: Icon(Icons.laptop)),
            ],
            selected: {_platform},
            onSelectionChanged: (s) => setState(() => _platform = s.first),
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _chip('Todos', null, _articles.length, Brand.primary, Icons.apps),
                for (final m in _modules)
                  _chip('${m['label']}', '${m['key']}', (m['count'] as num?)?.toInt() ?? 0, _hex(m['color'] as String?), _moduleIcons['${m['key']}'] ?? Icons.menu_book_outlined),
              ],
            ),
          ),
          if (filtering)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('${visible.length} ${visible.length == 1 ? 'tema encontrado' : 'temas encontrados'}', key: const Key('manual-count'), style: TextStyle(color: muted, fontSize: 13)),
            ),
          if (visible.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 40),
              child: EmptyView(text: 'No encontramos temas con esa búsqueda.\nPrueba con otra palabra o elige «Todos».', icon: Icons.search_off),
            ),
          ...children,
        ],
      ),
    );
  }

  Widget _chip(String label, String? key, int count, Color color, IconData icon) {
    final selected = _module == key;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ChoiceChip(
        avatar: Icon(icon, size: 16, color: selected ? Colors.white : color),
        label: Text('$label $count'),
        selected: selected,
        showCheckmark: false,
        selectedColor: color,
        labelStyle: TextStyle(color: selected ? Colors.white : null, fontWeight: FontWeight.w600),
        onSelected: (_) => setState(() => _module = key),
      ),
    );
  }
}

class _ArticleCard extends StatelessWidget {
  const _ArticleCard({super.key, required this.article, required this.color, required this.platform, this.initiallyExpanded = false});

  final Map<String, dynamic> article;
  final Color color;
  final String platform;
  final bool initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final platforms = ((article['platforms'] as List?) ?? const []).map((p) => '$p').toList();
    final block = article[platform] is Map ? article[platform] as Map : null;
    final steps = ((block?['steps'] as List?) ?? const []).map((s) => '$s').toList();
    final tips = ((article['tips'] as List?) ?? const []).map((s) => '$s').toList();

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: color.withValues(alpha: .25))),
      child: Container(
        decoration: BoxDecoration(border: Border(left: BorderSide(color: color, width: 4))),
        child: ExpansionTile(
          // La clave cambia con la plataforma para que el contenido se rearme.
          key: PageStorageKey('${article['id']}-$platform-$initiallyExpanded'),
          initiallyExpanded: initiallyExpanded,
          shape: const Border(),
          collapsedShape: const Border(),
          title: Text('${article['title']}', style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text('${article['summary']}', style: TextStyle(color: muted, fontSize: 13)),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            for (final p in platforms) Padding(padding: const EdgeInsets.only(left: 2), child: Icon(p == 'web' ? Icons.laptop : Icons.phone_android, size: 16, color: muted)),
            const SizedBox(width: 4),
            const Icon(Icons.expand_more),
          ]),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (block == null)
              Text('Esto se hace en la ${platform == 'app' ? 'web' : 'app'}.', key: const Key('manual-other-platform'), style: TextStyle(color: muted))
            else ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(color: color.withValues(alpha: .08), borderRadius: BorderRadius.circular(8)),
                child: Text.rich(TextSpan(children: [
                  const TextSpan(text: 'Dónde: ', style: TextStyle(fontWeight: FontWeight.w700)),
                  TextSpan(text: '${block['where']}'),
                ])),
              ),
              const SizedBox(height: 10),
              for (var i = 0; i < steps.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    CircleAvatar(radius: 11, backgroundColor: color, child: Text('${i + 1}', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700))),
                    const SizedBox(width: 10),
                    Expanded(child: Text(steps[i])),
                  ]),
                ),
            ],
            if (tips.isNotEmpty)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(top: 4),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: const Color(0xFFFFFBEB), border: Border.all(color: const Color(0xFFFDE68A)), borderRadius: BorderRadius.circular(8)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  for (final t in tips)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        const Icon(Icons.lightbulb_outline, size: 16, color: Color(0xFF92400E)),
                        const SizedBox(width: 6),
                        Expanded(child: Text(t, style: const TextStyle(color: Color(0xFF92400E), fontSize: 13))),
                      ]),
                    ),
                ]),
              ),
          ],
        ),
      ),
    );
  }
}
