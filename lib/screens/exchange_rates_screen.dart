import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../api/api_client.dart';
import '../session.dart';
import '../theme.dart';
import '../widgets/common.dart';

double _n(dynamic v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0;

/// «36,5» · «0,0274» · «1.250»: hasta 4 decimales, sin ceros de sobra.
String rateText(double v) {
  var s = v.toStringAsFixed(4).replaceAll('.', ',');
  s = s.replaceFirst(RegExp(r',?0+$'), '');
  return s;
}

/// «36,5», «36.5» o «1.250,75» → número. El punto es de miles solo si también hay coma.
double parseRate(String text) {
  var s = text.trim();
  if (s.contains(',')) s = s.replaceAll('.', '').replaceAll(',', '.');
  return double.tryParse(s) ?? 0;
}

/// Tipos de cambio del día (salones que cobran en varias monedas). Se cargan
/// cada día con el del día anterior como sugerencia.
class ExchangeRatesScreen extends StatefulWidget {
  const ExchangeRatesScreen({super.key});

  @override
  State<ExchangeRatesScreen> createState() => _ExchangeRatesScreenState();
}

class _ExchangeRatesScreenState extends State<ExchangeRatesScreen> {
  Map<String, dynamic>? _data;
  String? _error;

  ApiClient get _api => context.read<Session>().api;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final d = await _api.get('/exchange-rates') as Map<String, dynamic>;
      if (mounted) setState(() => _data = d);
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = _data;
    final cards = ((d?['cards'] as List?) ?? const []).cast<Map<String, dynamic>>();
    return Scaffold(
      appBar: AppBar(title: const Text('Tipos de cambio')),
      body: _error != null
          ? ErrorView(message: _error!, onRetry: _load)
          : d == null
              ? const Center(child: CircularProgressIndicator())
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
                    Text(
                      'Moneda base: ${d['base']} — ${d['base_name']}. Cada cobro queda con el cambio de ese momento: si mañana cambia, lo ya cobrado y las comisiones no se mueven.',
                      style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 13),
                    ),
                    const SizedBox(height: 12),
                    if (cards.isEmpty)
                      const EmptyView(text: 'El salón cobra solo en su moneda base.', icon: Icons.currency_exchange)
                    else
                      for (final c in cards)
                        _RateCard(card: c, canEdit: d['can_edit'] == true, onSaved: (fresh) => setState(() => _data = fresh)),
                  ]),
                ),
    );
  }
}

class _RateCard extends StatefulWidget {
  const _RateCard({required this.card, required this.canEdit, required this.onSaved});

  final Map<String, dynamic> card;
  final bool canEdit;
  final ValueChanged<Map<String, dynamic>> onSaved;

  @override
  State<_RateCard> createState() => _RateCardState();
}

class _RateCardState extends State<_RateCard> {
  late final _value = TextEditingController(text: _initial());
  late String _dir = '${widget.card['quoted_as']}';
  bool _saving = false;
  String? _error;

  Map<String, dynamic>? get _today => (widget.card['today'] as Map?)?.cast<String, dynamic>();
  Map<String, dynamic>? get _suggestion => (widget.card['suggestion'] as Map?)?.cast<String, dynamic>();

  String _initial() {
    final v = _today?['value'] ?? _suggestion?['value'];
    return v == null ? '' : rateText(_n(v));
  }

  @override
  void dispose() {
    _value.dispose();
    super.dispose();
  }

  /// Los dos lados de «1 [from] = X [to]» en el sentido elegido.
  (String, String) get _sides {
    final from = '${widget.card['from']}', to = '${widget.card['to']}';
    return _dir == widget.card['quoted_as'] ? (from, to) : (to, from);
  }

  void _swap() {
    final v = parseRate(_value.text);
    setState(() {
      _dir = _dir == 'foreign' ? 'base' : 'foreign';
      if (v > 0) _value.text = rateText(1 / v);
    });
  }

  Future<void> _save([double? value]) async {
    final v = value ?? parseRate(_value.text);
    if (v <= 0) {
      setState(() => _error = 'Escribe el tipo de cambio.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final res = await context.read<Session>().api.post('/exchange-rates', {'currency': widget.card['currency'], 'value': v, 'quoted_as': _dir}) as Map<String, dynamic>;
      if (!mounted) return;
      showMessage(context, '${res['message']}');
      widget.onSaved(res);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.fieldErrors['value']?.first ?? e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Usa el de ayer (convertido si se invirtió el sentido).
  void _useSuggestion() {
    final s = _n(_suggestion!['value']);
    final v = _dir == widget.card['quoted_as'] ? s : 1 / s;
    _value.text = rateText(v);
    _save(v);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.card;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final history = ((c['history'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final (from, to) = _sides;
    final today = _today;

    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${c['currency']}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                Text('${c['name']}', style: TextStyle(color: muted, fontSize: 12.5)),
              ]),
            ),
            StatusPill(label: today != null ? 'Hoy: ${today['label']}' : 'Falta el de hoy', color: today != null ? Brand.success : Brand.warning),
          ]),
          const SizedBox(height: 14),
          if (widget.canEdit) ...[
            Row(children: [
              Text('1 $from =', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _value,
                  enabled: !_saving,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(suffixText: to, isDense: true, errorText: _error),
                ),
              ),
              IconButton(tooltip: 'Invertir', onPressed: _saving ? null : _swap, icon: const Icon(Icons.swap_horiz)),
            ]),
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, children: [
              FilledButton.icon(
                onPressed: _saving ? null : () => _save(),
                icon: _saving ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white)) : const Icon(Icons.check),
                label: Text(today != null ? 'Corregir el de hoy' : 'Guardar el de hoy'),
              ),
              if (today == null && _suggestion != null)
                OutlinedButton(
                  onPressed: _saving ? null : _useSuggestion,
                  child: Text('Usar el de ${'${_suggestion!['date_label']}'.toLowerCase()} (${rateText(_n(_suggestion!['value']))})'),
                ),
            ]),
          ] else if (today == null)
            Text('Pídeselo a quien carga los tipos de cambio.', style: TextStyle(color: muted)),
          if (_suggestion != null) ...[
            const SizedBox(height: 8),
            Text('Último anterior: ${_suggestion!['label']} (${'${_suggestion!['date_label']}'.toLowerCase()}).', style: TextStyle(color: muted, fontSize: 12.5)),
          ],
          if (history.isNotEmpty) ...[
            const Divider(height: 24),
            for (final h in history.take(7))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(children: [
                  SizedBox(width: 84, child: Text('${h['date_label']}', style: TextStyle(color: muted, fontSize: 13))),
                  Expanded(child: Text('${h['label']}', style: const TextStyle(fontWeight: FontWeight.w600))),
                  if (h['change'] != null && _n(h['change']) != 0)
                    Text(
                      '${_n(h['change']) > 0 ? '+' : ''}${_n(h['change']).toStringAsFixed(2).replaceAll('.', ',')} %',
                      style: TextStyle(color: _n(h['change']) > 0 ? Brand.danger : Brand.success, fontSize: 12.5, fontWeight: FontWeight.w700),
                    ),
                ]),
              ),
          ],
        ]),
      ),
    );
  }
}
