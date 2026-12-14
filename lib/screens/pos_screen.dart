import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../api/api_client.dart';
import '../models.dart';
import '../session.dart';
import '../theme.dart';
import '../util/format.dart';
import '../widgets/common.dart';
import 'sales_screen.dart';
import 'services_screen.dart' show ServiceThumb;

double _n(dynamic v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0;

/// Campo del carrito según el tipo de ítem del catálogo.
String _field(String kind) => switch (kind) {
      'product' => 'product_id',
      'combo' => 'combo_id',
      'package' => 'service_package_id',
      'membership' => 'membership_plan_id',
      _ => 'service_id',
    };

const _kindLabels = {
  'service': 'Servicios',
  'product': 'Productos',
  'combo': 'Combos',
  'package': 'Paquetes',
  'membership': 'Membresías',
};

// Insignia en el catálogo (los servicios no la llevan).
const _kindSingular = {'product': 'Producto', 'combo': 'Combo', 'package': 'Paquete', 'membership': 'Membresía'};

/// Un pago (multimoneda): la forma y el monto EN SU MONEDA (vacío = lo que falta).
class PayLine {
  PayLine(this.method, [String amount = '']) : amount = TextEditingController(text: amount);

  String method;
  final TextEditingController amount;

  double? get value => amount.text.trim().isEmpty ? null : double.tryParse(amount.text.replaceAll(',', '.'));
}

/// Línea del carrito.
/// Icono y color de cada tipo del catálogo (se ven grandes si no hay foto).
const kindIcons = <String, IconData>{
  'service': Icons.content_cut,
  'product': Icons.inventory_2_outlined,
  'membership': Icons.workspace_premium_outlined,
  'combo': Icons.collections_bookmark_outlined,
  'package': Icons.confirmation_number_outlined,
};
const kindColors = <String, Color>{
  'service': Color(0xFFA855F7),
  'product': Color(0xFFF59E0B),
  'membership': Color(0xFFEC4899),
  'combo': Color(0xFF0EA5E9),
  'package': Color(0xFF10B981),
};

class CartLine {
  CartLine({required this.kind, required this.id, required this.name, required this.price, this.quantity = 1, this.image, this.personalId});

  final String kind;
  final int id;
  final String name;
  /// Foto del servicio o producto (para verla en la venta).
  final String? image;
  double price;
  double quantity;

  /// Profesional de la línea (al cobrar citas de distintos profesionales).
  final int? personalId;

  Map<String, Object?> toJson() => {_field(kind): id, 'quantity': quantity, 'unit_price': price, 'personal_id': ?personalId};
}

/// Cobro desde el celular. Los totales, beneficios (membresía, paquete,
/// promoción, cupón, puntos) y errores los calcula el servidor en vivo con
/// las mismas reglas del punto de venta web.
class PosScreen extends StatefulWidget {
  const PosScreen({super.key, this.client, this.lines = const [], this.specialistId, this.appointmentIds = const [], this.notice});

  final ClientInfo? client;
  final List<CartLine> lines;
  final int? specialistId;

  /// Citas que se cobran con esta venta: al cobrar quedan completadas y ligadas.
  final List<int> appointmentIds;

  /// Aviso arriba (p. ej. «Cobro de la cita de …»).
  final String? notice;

  @override
  State<PosScreen> createState() => _PosScreenState();
}

class _PosScreenState extends State<PosScreen> {
  Map<String, dynamic>? _options;
  String? _error;

  ClientInfo? _client;
  late final List<CartLine> _lines = [...widget.lines];
  int? _principal;
  String? _method;
  int? _sessionId;

  /// Sucursal de las existencias que muestra el catálogo (la de la caja elegida).
  int? _stockBranch;
  bool _redeem = false;
  final _tip = TextEditingController();
  final _coupon = TextEditingController();
  final _received = TextEditingController();

  /// Multimoneda: los pagos de la venta y en qué forma se entrega el vuelto.
  final List<PayLine> _pays = [];
  String? _changeMethod;
  final _rateInputs = <String, TextEditingController>{};
  bool get _multi => _options?['multi_currency'] == true;

  Map<String, dynamic>? _quote;
  bool _quoting = false;
  int _seq = 0;
  Timer? _debounce;
  bool _saving = false;
  String? _formError;

  ApiClient get _api => context.read<Session>().api;
  String get _cur => '${_options?['currency'] ?? context.read<Session>().me?.company.currencySymbol ?? ''}';

  /// Regla de redondeo de la empresa: de cuánto en cuánto se escriben los montos.
  String? _stepError(String text) {
    final company = context.read<Session>().me?.company;
    return stepError(text, company?.amountStep ?? 0.01, company?.amountStepHint ?? '');
  }

  @override
  void initState() {
    super.initState();
    _client = widget.client;
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _tip.dispose();
    _coupon.dispose();
    _received.dispose();
    for (final p in _pays) {
      p.amount.dispose();
    }
    for (final c in _rateInputs.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final o = await _api.get('/pos/options') as Map<String, dynamic>;
      if (!mounted) return;
      final methods = (o['payment_methods'] as List).cast<Map<String, dynamic>>();
      final sessions = (o['cash_sessions'] as List).cast<Map<String, dynamic>>();
      setState(() {
        _options = o;
        _principal = widget.specialistId ?? (o['default_principal'] as int?);
        _method = '${(methods.firstWhere((m) => m['default'] == true, orElse: () => methods.first))['code']}';
        // Propone la caja que abrió el mismo usuario o una de su sucursal (vienen en ese orden).
        _stockBranch = o['default_branch'] as int?;
        if (sessions.isNotEmpty) {
          final first = sessions.first;
          if (sessions.length == 1 || first['mine'] == true || (first['branch_id'] != null && first['branch_id'] == o['default_branch'])) {
            _sessionId = first['id'] as int;
          }
        }
        if (_multi) _pays.add(PayLine(_method!));
      });
      _requote(now: true);
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  Map<String, dynamic>? get _session =>
      ((_options?['cash_sessions'] as List?) ?? const []).cast<Map<String, dynamic>>().where((s) => s['id'] == _sessionId).firstOrNull;

  /// La venta queda en la sucursal de la caja: si cambia, trae las existencias de su almacén.
  Future<void> _syncStock() async {
    final branch = (_session?['branch_id'] as int?) ?? (_options?['default_branch'] as int?);
    if (branch == null || branch == _stockBranch) return;
    _stockBranch = branch;
    try {
      final d = await _api.get('/pos/stock', {'branch': '$branch'}) as Map<String, dynamic>;
      if (!mounted || _stockBranch != branch) return;
      final catalog = (_options!['catalog'] as List).cast<Map<String, dynamic>>();
      setState(() {
        for (final row in (d['items'] as List).cast<Map<String, dynamic>>()) {
          for (final it in catalog.where((it) => it['kind'] == row['kind'] && it['id'] == row['id'])) {
            it['stock'] = row['stock'];
          }
        }
      });
    } catch (_) {
      // Sin conexión: el servidor igual valida el stock al cobrar.
    }
  }

  /// ¿El profesional es de otra sucursal que la de la venta (la de la caja)?
  bool _otherBranch(Map<String, dynamic>? s) {
    if (s == null || s['branch_id'] == null || _options?['multi_branch'] != true) return false;
    final branch = (_session?['branch_id'] as int?) ?? (_options?['default_branch'] as int?);
    return branch != null && s['branch_id'] != branch;
  }

  Map<String, Object?> _payload() => {
        'client_id': _client?.id,
        'personal_id': _principal,
        'payment_method': _multi && _pays.isNotEmpty ? _pays.first.method : _method,
        if (_multi) 'payments': [for (final p in _pays) {'method': p.method, 'amount': p.value}],
        if (_multi && _changeMethod != null) 'change_method': _changeMethod,
        'cash_session_id': _sessionId,
        'tip': double.tryParse(_tip.text.replaceAll(',', '.')) ?? 0,
        if (_coupon.text.trim().isNotEmpty) 'coupon_code': _coupon.text.trim().toUpperCase(),
        if (_redeem) 'redeem_points': _redeemablePoints,
        'items': [for (final l in _lines) l.toJson()],
        if (widget.appointmentIds.isNotEmpty) 'appointment_ids': widget.appointmentIds,
      };

  int get _redeemablePoints => (_n(((_quote?['client'] as Map?)?['points'] as Map?)?['max_redeemable'])).toInt();

  /// Recalcula en el servidor (con una pausa corta mientras se escribe).
  void _requote({bool now = false}) {
    _debounce?.cancel();
    _debounce = Timer(Duration(milliseconds: now ? 0 : 350), () async {
      final seq = ++_seq;
      setState(() => _quoting = true);
      try {
        final q = await _api.post('/pos/quote', _payload()) as Map<String, dynamic>;
        if (!mounted || seq != _seq) return;
        setState(() {
          _quote = q;
          _formError = null;
          // Si el canje ya no cabe (cambió el total o el cliente), se apaga.
          if (_redeem && _redeemablePoints == 0) _redeem = false;
        });
      } catch (e) {
        if (mounted && seq == _seq) setState(() => _formError = errorText(e));
      } finally {
        if (mounted && seq == _seq) setState(() => _quoting = false);
      }
    });
  }

  void _changed(VoidCallback change) {
    setState(change);
    _requote();
  }

  Future<void> _addItem() async {
    final item = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _CatalogSheet(options: _options!, currency: _cur),
    );
    if (item == null) return;
    _changed(() {
      final kind = '${item['kind']}';
      final id = item['id'] as int;
      final existing = _lines.where((l) => l.kind == kind && l.id == id).firstOrNull;
      if (existing != null) {
        existing.quantity += 1;
      } else {
        _lines.add(CartLine(kind: kind, id: id, name: '${item['name']}', price: _n(item['price']), image: item['image'] as String?));
      }
    });
  }

  Future<void> _pickClient() async {
    final features = (_options!['features'] as Map).cast<String, dynamic>();
    final picked = await showModalBottomSheet<({ClientInfo? client})>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _ClientSheet(canCreate: features['clients_create'] == true),
    );
    if (picked == null) return;
    _changed(() {
      _client = picked.client;
      _redeem = false;
    });
  }

  Future<void> _editPrice(CartLine line) async {
    final ctrl = TextEditingController(text: line.price.toStringAsFixed(2));
    final original = line.price;
    // El precio que ya tiene (el del catálogo) se acepta aunque no siga la regla de redondeo.
    String? error(String text) => double.tryParse(text.trim().replaceAll(',', '.')) == original ? null : _stepError(text);
    final value = await showDialog<double>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialog) => AlertDialog(
          title: Text(line.name),
          content: TextField(
            key: const Key('price-input'),
            controller: ctrl,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: 'Precio unitario', prefixText: '$_cur ', errorText: error(ctrl.text), errorMaxLines: 2),
            onChanged: (_) => setDialog(() {}),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
            FilledButton(
              key: const Key('price-apply'),
              onPressed: error(ctrl.text) != null ? null : () => Navigator.pop(context, double.tryParse(ctrl.text.replaceAll(',', '.'))),
              child: const Text('Aplicar'),
            ),
          ],
        ),
      ),
    );
    // Sin dispose: el diálogo sigue dibujándose durante su animación de salida.
    if (value != null && value >= 0) _changed(() => line.price = value);
  }

  Future<void> _charge() async {
    final q = _quote!;
    final ok = await confirm(context, title: 'Cobrar', message: '¿Cobrar ${money(_n(q['charge_now']), _cur)}${_client != null ? ' a ${_client!.name}' : ''}?', ok: 'Cobrar');
    if (!ok || !mounted) return;

    setState(() {
      _saving = true;
      _formError = null;
    });
    try {
      final res = await _api.post('/sales', _payload()) as Map<String, dynamic>;
      if (!mounted) return;
      showMessage(context, '${res['message']}');
      Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => SaleDetailScreen(sale: res['sale'] as Map<String, dynamic>, justCreated: true)));
    } on ApiException catch (e) {
      if (mounted) setState(() => _formError = e.message);
      _requote(now: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final o = _options;
    final q = _quote;
    final errors = ((q?['errors'] as List?) ?? const []).map((e) => '$e').toList();
    if (_stepError(_tip.text) case final e?) errors.add('Propina: $e');
    final canCharge = o != null && q != null && _lines.isNotEmpty && errors.isEmpty && !_quoting && !_saving;

    return Scaffold(
      appBar: AppBar(title: const Text('Cobrar')),
      body: _error != null
          ? ErrorView(message: _error!, onRetry: _load)
          : o == null
              ? const Center(child: CircularProgressIndicator())
              : ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: _content(o, q)),
      bottomNavigationBar: o == null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final e in {...errors, ?_formError})
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Text(e, style: TextStyle(color: Theme.of(context).colorScheme.error, fontWeight: FontWeight.w600)),
                      ),
                    FilledButton.icon(
                      onPressed: canCharge ? _charge : null,
                      icon: _saving || _quoting
                          ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                          : const Icon(Icons.point_of_sale),
                      label: Text(q == null || _lines.isEmpty ? 'Cobrar' : 'Cobrar ${money(_n(q['charge_now']), _cur)}'),
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  List<Widget> _content(Map<String, dynamic> o, Map<String, dynamic>? q) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final specialists = (o['specialists'] as List).cast<Map<String, dynamic>>();
    final methods = (o['payment_methods'] as List).cast<Map<String, dynamic>>();
    final sessions = (o['cash_sessions'] as List).cast<Map<String, dynamic>>();
    final features = (o['features'] as Map).cast<String, dynamic>();
    final qLines = ((q?['lines'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final qClient = q?['client'] as Map<String, dynamic>?;
    final method = methods.where((m) => '${m['code']}' == _method).firstOrNull;
    final isCash = method?['cash'] == true;

    return [
      if (widget.notice != null)
        Container(
          key: const ValueKey('pos-notice'),
          margin: const EdgeInsets.only(top: 8, bottom: 4),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: const Color(0xFFF5F3FF), border: Border.all(color: const Color(0xFFDDD6FE)), borderRadius: BorderRadius.circular(12)),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.event_available, color: Color(0xFF6D28D9), size: 20),
              const SizedBox(width: 10),
              Expanded(child: Text(widget.notice!, style: const TextStyle(color: Color(0xFF5B21B6), fontSize: 13))),
            ],
          ),
        ),
      // Cliente
      Card(
        child: ListTile(
          leading: _client == null ? const CircleAvatar(child: Icon(Icons.person_outline)) : Avatar(name: _client!.name),
          title: Text(_client?.name ?? 'Cliente ocasional', style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text(_client == null ? 'Toca para elegir una clienta' : (_client!.phone ?? 'Sin teléfono')),
          trailing: const Icon(Icons.chevron_right),
          onTap: _saving ? null : _pickClient,
        ),
      ),
      if (qClient != null) ..._benefits(qClient, muted),
      const SizedBox(height: 10),
      DropdownButtonFormField<int?>(
        initialValue: _principal,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Atendió', isDense: true, prefixIcon: Icon(Icons.content_cut, size: 20)),
        items: [
          const DropdownMenuItem(value: null, child: Text('Sin profesional')),
          for (final s in specialists)
            DropdownMenuItem(
              value: s['id'] as int,
              child: Text('${s['name']}${_otherBranch(s) ? ' · de ${s['branch']}' : ''}', overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: _saving ? null : (v) => _changed(() => _principal = v),
      ),
      if (_otherBranch(specialists.where((s) => s['id'] == _principal).firstOrNull))
        Padding(
          key: const Key('pos-principal-branch'),
          padding: const EdgeInsets.only(top: 6, left: 4),
          child: Text(
            'Es de ${specialists.firstWhere((s) => s['id'] == _principal)['branch']}: la venta queda en la sucursal de la caja',
            style: const TextStyle(fontSize: 12.5, color: Color(0xFF8A5A00), fontWeight: FontWeight.w600),
          ),
        ),
      const SizedBox(height: 16),

      // Líneas
      Row(children: [
        const Expanded(child: Text('Detalle', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
        TextButton.icon(onPressed: _saving ? null : _addItem, icon: const Icon(Icons.add), label: const Text('Agregar')),
      ]),
      if (_lines.isEmpty)
        Card(
          child: InkWell(
            onTap: _addItem,
            borderRadius: BorderRadius.circular(16),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(children: [
                Icon(Icons.add_shopping_cart, color: muted, size: 32),
                const SizedBox(height: 8),
                Text('Agrega servicios o productos', style: TextStyle(color: muted)),
              ]),
            ),
          ),
        )
      else
        Card(
          child: Column(children: [
            for (final (i, l) in _lines.indexed) ...[
              if (i > 0) const Divider(height: 1, indent: 16, endIndent: 16),
              _lineTile(l, i < qLines.length ? qLines[i] : null),
            ],
          ]),
        ),
      const SizedBox(height: 16),

      // Extras
      Row(children: [
        Expanded(
          child: TextField(
            controller: _tip,
            enabled: !_saving,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: 'Propina', prefixText: '$_cur ', isDense: true, errorText: _stepError(_tip.text), errorMaxLines: 2),
            onChanged: (_) => _changed(() {}),
          ),
        ),
        if (features['coupons'] == true) ...[
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              controller: _coupon,
              enabled: !_saving,
              textCapitalization: TextCapitalization.characters,
              decoration: InputDecoration(
                labelText: 'Cupón',
                isDense: true,
                suffixIcon: q?['coupon'] != null ? const Icon(Icons.check_circle, color: Brand.success) : null,
              ),
              onChanged: (_) => _requote(),
            ),
          ),
        ],
      ]),
      const SizedBox(height: 16),

      // Forma de pago
      const Text('Forma de pago', style: TextStyle(fontWeight: FontWeight.w700)),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final m in methods)
          ChoiceChip(
            label: Text('${m['name']}'),
            selected: '${m['code']}' == _method,
            onSelected: _saving
                ? null
                : (_) => _changed(() {
                      _method = '${m['code']}';
                      if (_multi) _resetPays(_method!);
                    }),
          ),
      ]),
      if (_multi && q != null && _lines.isNotEmpty) ...[
        const SizedBox(height: 12),
        _multiPayments(methods, q),
      ],
      if (sessions.isNotEmpty || o['require_cash'] == true) ...[
        const SizedBox(height: 12),
        DropdownButtonFormField<int?>(
          initialValue: _sessionId,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Caja', isDense: true, prefixIcon: Icon(Icons.point_of_sale, size: 20)),
          items: [
            if (o['require_cash'] != true) const DropdownMenuItem(value: null, child: Text('No registrar en caja')),
            for (final c in sessions)
              DropdownMenuItem(
                value: c['id'] as int,
                child: Text(
                  [
                    '${c['name']}',
                    if (o['multi_branch'] == true && c['branch'] != null) '${c['branch']}',
                    if (c['mine'] == true) 'la tuya',
                  ].join(' · '),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: _saving
              ? null
              : (v) {
                  _changed(() => _sessionId = v);
                  _syncStock();
                },
        ),
        if (o['multi_branch'] == true && _session?['branch'] != null && o['default_branch'] != null && _session?['branch_id'] != o['default_branch'])
          Container(
            key: const Key('pos-cash-warning'),
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: const Color(0xFFFFF3CD), borderRadius: BorderRadius.circular(10)),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Icon(Icons.warning_amber_rounded, size: 18, color: Color(0xFF8A5A00)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Tu sucursal es ${o['default_branch_name'] ?? 'otra'} y estás cobrando en la caja de ${_session!['branch']}: la venta quedará en ${_session!['branch']}.',
                  style: const TextStyle(fontSize: 12.5, color: Color(0xFF7A4F00)),
                ),
              ),
            ]),
          )
        else if (o['multi_branch'] == true && _session?['branch'] != null)
          Padding(
            key: const Key('pos-cash-branch'),
            padding: const EdgeInsets.only(top: 6, left: 4),
            child: Row(children: [
              Icon(Icons.storefront_outlined, size: 16, color: Theme.of(context).colorScheme.onSurfaceVariant),
              const SizedBox(width: 6),
              Expanded(
                child: Text('Sucursal ${_session!['branch']}: la de la caja', style: TextStyle(fontSize: 12.5, color: Theme.of(context).colorScheme.onSurfaceVariant)),
              ),
            ]),
          ),
        if (o['require_cash'] == true && sessions.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text('No hay cajas abiertas: abre una en Caja para poder cobrar.', style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ),
      ],
      if (!_multi && isCash && q != null && _lines.isNotEmpty) ...[
        const SizedBox(height: 12),
        _change(_n(q['charge_now'])),
      ],
      if (q != null && _lines.isNotEmpty) ...[
        const SizedBox(height: 16),
        _totals(q),
      ],
    ];
  }

  /// Membresía, paquetes y puntos de la clienta elegida.
  List<Widget> _benefits(Map<String, dynamic> c, Color muted) {
    final membership = c['membership'] as Map<String, dynamic>?;
    final packages = ((c['packages'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final points = (c['points'] as Map?)?.cast<String, dynamic>() ?? const {};
    final credit = _n(c['credit']);
    final chips = <Widget>[
      if (membership != null) _chip(Icons.workspace_premium_outlined, '${membership['plan']} · hasta ${membership['ends_on']}'),
      for (final p in packages) _chip(Icons.inventory_2_outlined, '${p['name']} · ${p['remaining']} sesión(es)'),
      if (points['enabled'] == true) _chip(Icons.stars_outlined, '${points['balance']} puntos'),
      if (credit > 0) _chip(Icons.account_balance_wallet_outlined, 'Saldo a favor ${money(credit, _cur)}'),
    ];
    final redeemable = _n(points['max_redeemable']).toInt();

    return [
      if (chips.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Wrap(spacing: 6, runSpacing: 6, children: chips)),
      if (redeemable > 0 || _redeem)
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _redeem,
          title: Text('Canjear $redeemable puntos'),
          subtitle: Text('Descuenta ${money(redeemable * _n(points['point_value']), _cur)}'),
          onChanged: _saving ? null : (v) => _changed(() => _redeem = v),
        ),
    ];
  }

  Widget _chip(IconData icon, String text) => Chip(
        avatar: Icon(icon, size: 16, color: Brand.primary),
        label: Text(text, style: const TextStyle(fontSize: 12)),
        visualDensity: VisualDensity.compact,
        backgroundColor: Brand.soft.withValues(alpha: .35),
        side: BorderSide.none,
      );

  Widget _lineTile(CartLine l, Map<String, dynamic>? q) {
    final gross = q == null ? l.price * l.quantity : _n(q['gross']);
    final total = q == null ? gross : _n(q['total']);
    final badge = q == null
        ? null
        : q['uses_session'] == true || (_n(q['package_discount']) > 0 && total == 0)
            ? 'Sesión incluida'
            : (q['badge'] as String?);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
      child: Row(
        children: [
          ServiceThumb(url: l.image, size: 40, icon: kindIcons[l.kind] ?? Icons.sell_outlined, color: kindColors[l.kind]),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(l.name, style: const TextStyle(fontWeight: FontWeight.w600)),
              InkWell(
                onTap: _saving ? null : () => _editPrice(l),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Text('${money(l.price, _cur)} c/u ✎', style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 13)),
                ),
              ),
              if (badge != null && badge.isNotEmpty) Text(badge, style: const TextStyle(color: Brand.primary, fontSize: 12, fontWeight: FontWeight.w600)),
            ]),
          ),
          IconButton(
            tooltip: l.quantity <= 1 ? 'Quitar' : 'Menos',
            visualDensity: VisualDensity.compact,
            onPressed: _saving ? null : () => _changed(() => l.quantity <= 1 ? _lines.remove(l) : l.quantity -= 1),
            icon: Icon(l.quantity <= 1 ? Icons.delete_outline : Icons.remove_circle_outline),
          ),
          Text(l.quantity == l.quantity.roundToDouble() ? '${l.quantity.toInt()}' : '${l.quantity}', style: const TextStyle(fontWeight: FontWeight.w700)),
          IconButton(
            tooltip: 'Más',
            visualDensity: VisualDensity.compact,
            onPressed: _saving ? null : () => _changed(() => l.quantity += 1),
            icon: const Icon(Icons.add_circle_outline),
          ),
          SizedBox(
            width: 84,
            child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(money(total, _cur), style: const TextStyle(fontWeight: FontWeight.w800)),
              if (total < gross - 0.005)
                Text(money(gross, _cur), style: TextStyle(fontSize: 11, color: Theme.of(context).colorScheme.onSurfaceVariant, decoration: TextDecoration.lineThrough)),
            ]),
          ),
        ],
      ),
    );
  }

  // ---- Multimoneda ----

  Map<String, dynamic> _plan(Map<String, dynamic> q) => (q['payments'] as Map?)?.cast<String, dynamic>() ?? const {};

  /// «Bs. 730.00 · USDT 20.00»: lo que se cobra en cada moneda adicional.
  String _equivalents(Map<String, dynamic> q) => [
        for (final e in ((_plan(q)['equivalents'] as List?) ?? const []).cast<Map<String, dynamic>>())
          if (e['amount'] != null) '${e['symbol']} ${_n(e['amount']).toStringAsFixed(2)}',
      ].join(' · ');

  void _resetPays(String method) {
    for (final p in _pays) {
      p.amount.dispose();
    }
    _pays
      ..clear()
      ..add(PayLine(method));
    _changeMethod = null;
  }

  /// Pagos en su moneda, lo que falta, el vuelto y el tipo de cambio de hoy.
  Widget _multiPayments(List<Map<String, dynamic>> methods, Map<String, dynamic> q) {
    final plan = _plan(q);
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final byIndex = {for (final l in ((plan['lines'] as List?) ?? const []).cast<Map<String, dynamic>>()) l['index'] as int: l};
    Map<String, dynamic>? methodOf(String code) => methods.where((m) => '${m['code']}' == code).firstOrNull;
    final rateCards = ((plan['rate_cards'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final missing = _n(plan['missing']);
    final change = _n(plan['change']);

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final (i, p) in _pays.indexed) ...[
        Row(key: Key('pay-line-$i'), children: [
          Expanded(
            flex: 5,
            child: DropdownButtonFormField<String>(
              key: Key('pay-method-$i'),
              initialValue: p.method,
              isExpanded: true,
              isDense: true,
              decoration: const InputDecoration(isDense: true),
              items: [
                for (final m in methods)
                  DropdownMenuItem(value: '${m['code']}', child: Text('${m['name']}${m['currency'] != null ? ' (${m['currency']})' : ''}', overflow: TextOverflow.ellipsis)),
              ],
              onChanged: _saving ? null : (v) => _changed(() => p.method = v ?? p.method),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 4,
            child: TextField(
              key: Key('pay-amount-$i'),
              controller: p.amount,
              enabled: !_saving,
              textAlign: TextAlign.end,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                isDense: true,
                prefixText: '${methodOf(p.method)?['symbol'] ?? _cur} ',
                hintText: byIndex[i] != null && p.value == null ? _n(byIndex[i]!['amount']).toStringAsFixed(2) : 'Lo que falta',
              ),
              onChanged: (_) => _requote(),
            ),
          ),
          if (_pays.length > 1)
            IconButton(
              tooltip: 'Quitar este pago',
              onPressed: _saving ? null : () => _changed(() => _pays.removeAt(i).amount.dispose()),
              icon: const Icon(Icons.close, size: 18),
            ),
        ]),
        if (byIndex[i]?['currency'] != null)
          Padding(
            padding: const EdgeInsets.only(top: 2, bottom: 6, left: 4),
            child: Text(
              '= ${money(_n(byIndex[i]!['base']), _cur)} · ${byIndex[i]!['rate_label']}',
              key: Key('pay-eq-$i'),
              style: TextStyle(color: muted, fontSize: 12),
            ),
          )
        else
          const SizedBox(height: 6),
      ],
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          key: const Key('add-payment'),
          onPressed: _saving
              ? null
              : () => _changed(() {
                    // Lo ya asignado a las líneas sin monto queda fijo; la nueva toma lo que falta.
                    for (final (i, p) in _pays.indexed) {
                      if (p.value == null && byIndex[i] != null) p.amount.text = _n(byIndex[i]!['amount']).toStringAsFixed(2);
                    }
                    final other = methods.where((m) => !_pays.any((p) => p.method == '${m['code']}')).firstOrNull ?? methods.first;
                    _pays.add(PayLine('${other['code']}'));
                  }),
          icon: const Icon(Icons.add, size: 18),
          label: const Text('Agregar otro pago'),
        ),
      ),
      for (final c in rateCards) _rateCard(c),
      if (rateCards.isEmpty && missing > 0)
        _payStatus('Falta: ${money(missing, _cur)}', Brand.danger)
      else if (rateCards.isEmpty && change > 0)
        Container(
          padding: const EdgeInsets.fromLTRB(12, 4, 8, 4),
          decoration: BoxDecoration(color: Colors.blue.withValues(alpha: .08), borderRadius: BorderRadius.circular(10)),
          child: Row(children: [
            Expanded(
              child: Text(
                'Vuelto: ${plan['change_symbol']} ${plan['change_amount'] == null ? '—' : _n(plan['change_amount']).toStringAsFixed(2)}',
                key: const Key('pay-change'),
                style: const TextStyle(fontWeight: FontWeight.w800, color: Colors.blue),
              ),
            ),
            DropdownButton<String>(
              key: const Key('change-method'),
              value: '${plan['change_method']}',
              underline: const SizedBox.shrink(),
              items: [
                for (final m in methods.where((m) => m['cash'] == true))
                  DropdownMenuItem(value: '${m['code']}', child: Text('${m['name']}')),
              ],
              onChanged: _saving ? null : (v) => _changed(() => _changeMethod = v),
            ),
          ]),
        )
      else if (rateCards.isEmpty && ((plan['lines'] as List?) ?? const []).isNotEmpty)
        _payStatus('Pagado completo', Brand.success),
    ]);
  }

  Widget _payStatus(String text, Color color) => Container(
        key: const Key('pay-status'),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(color: color.withValues(alpha: .1), borderRadius: BorderRadius.circular(10)),
        child: Text(text, style: TextStyle(fontWeight: FontWeight.w800, color: color)),
      );

  /// Falta el tipo de cambio de hoy: se confirma aquí mismo (con el de ayer sugerido).
  Widget _rateCard(Map<String, dynamic> c) {
    final code = '${c['currency']}';
    final input = _rateInputs.putIfAbsent(code, () => TextEditingController(text: c['suggestion'] == null ? '' : '${c['suggestion']}'));
    final canEdit = _options?['can_edit_rates'] == true;
    return Card(
      color: Brand.warning.withValues(alpha: .12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Confirma el tipo de cambio de hoy', style: TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          if (!canEdit)
            Text('Falta el de $code: pide a quien administra el salón que lo cargue.')
          else
            Row(children: [
              Text('1 ${c['from']} = '),
              Expanded(
                child: TextField(
                  key: Key('rate-value-$code'),
                  controller: input,
                  textAlign: TextAlign.end,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(isDense: true),
                ),
              ),
              Text(' ${c['to']}'),
            ]),
          if (canEdit)
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(
                key: Key('rate-save-$code'),
                onPressed: _saving ? null : () => _saveRate(code, '${c['quoted_as']}', input.text),
                child: const Text('Confirmar'),
              ),
            ),
          if (canEdit && c['suggestion'] != null) Text('Sugerido: el de ayer.', style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 12)),
        ]),
      ),
    );
  }

  Future<void> _saveRate(String currency, String quotedAs, String text) async {
    final value = double.tryParse(text.replaceAll(',', '.'));
    if (value == null || value <= 0) {
      setState(() => _formError = 'Escribe el tipo de cambio.');
      return;
    }
    try {
      await _api.post('/exchange-rates', {'currency': currency, 'value': value, 'quoted_as': quotedAs});
      _requote(now: true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _formError = e.message);
    }
  }

  /// Efectivo: cuánto entrega la clienta y el vuelto.
  Widget _change(double charge) {
    final received = double.tryParse(_received.text.replaceAll(',', '.'));
    final change = received == null ? null : received - charge;
    return Row(children: [
      Expanded(
        child: TextField(
          controller: _received,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: 'Recibido', prefixText: '$_cur ', isDense: true, errorText: _stepError(_received.text), errorMaxLines: 2),
          onChanged: (_) => setState(() {}),
        ),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Text(
          change == null ? 'Vuelto —' : (change < 0 ? 'Faltan ${money(-change, _cur)}' : 'Vuelto ${money(change, _cur)}'),
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: change != null && change < 0 ? Brand.danger : Brand.success),
        ),
      ),
    ]);
  }

  Widget _totals(Map<String, dynamic> q) {
    final discounts = ['line_discounts', 'global_discount', 'membership_discount', 'package_discount', 'promotion_discount', 'coupon_discount', 'loyalty_discount']
        .fold<double>(0, (sum, k) => sum + _n(q[k]));
    Widget row(String label, double value, {bool bold = false, Color? color}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(children: [
            Expanded(child: Text(label, style: TextStyle(fontWeight: bold ? FontWeight.w800 : FontWeight.w500, fontSize: bold ? 18 : 14))),
            Text(money(value, _cur), style: TextStyle(fontWeight: bold ? FontWeight.w800 : FontWeight.w600, fontSize: bold ? 18 : 14, color: color)),
          ]),
        );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(children: [
          row('Subtotal', _n(q['subtotal'])),
          if (discounts > 0) row('Descuentos', -discounts, color: Brand.success),
          if (_n(q['tax']) > 0) row('Impuesto', _n(q['tax'])),
          row('Total', _n(q['total'])),
          if (_n(q['tip']) > 0) row('Propina', _n(q['tip'])),
          if (_n(q['credit_applied']) > 0) row('Saldo a favor', -_n(q['credit_applied']), color: Brand.success),
          const Divider(height: 18),
          row('A cobrar', _n(q['charge_now']), bold: true),
          if (_equivalents(q).isNotEmpty)
            Align(
              alignment: Alignment.centerRight,
              child: Text('≈ ${_equivalents(q)}', key: const Key('pos-equivalents'), style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 12.5)),
            ),
          if (_n(q['points_to_earn']) > 0)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('Gana ${_n(q['points_to_earn']).toInt()} puntos con esta compra', style: const TextStyle(color: Brand.primary, fontSize: 12)),
            ),
        ]),
      ),
    );
  }
}

/// Catálogo con buscador y filtro por tipo.
class _CatalogSheet extends StatefulWidget {
  const _CatalogSheet({required this.options, required this.currency});

  final Map<String, dynamic> options;
  final String currency;

  @override
  State<_CatalogSheet> createState() => _CatalogSheetState();
}

class _CatalogSheetState extends State<_CatalogSheet> {
  String _q = '';
  String? _kind;

  @override
  Widget build(BuildContext context) {
    final all = (widget.options['catalog'] as List).cast<Map<String, dynamic>>();
    final kinds = [for (final k in _kindLabels.keys) if (all.any((i) => i['kind'] == k)) k];
    final q = _q.toLowerCase();
    final items = all.where((i) => (_kind == null || i['kind'] == _kind) && (q.isEmpty || '${i['name']}'.toLowerCase().contains(q))).toList();
    // Con fotos en el catálogo, cada fila lleva la suya (o un recuadro si no tiene).
    final withImages = all.any((i) => i['image'] != null);
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;

    return SizedBox(
      height: MediaQuery.sizeOf(context).height * .8,
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: TextField(
            autofocus: true,
            decoration: const InputDecoration(hintText: 'Buscar servicio o producto', prefixIcon: Icon(Icons.search), isDense: true),
            onChanged: (v) => setState(() => _q = v.trim()),
          ),
        ),
        if (kinds.length > 1)
          SizedBox(
            height: 44,
            child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: [
              Padding(padding: const EdgeInsets.all(4), child: ChoiceChip(label: const Text('Todo'), selected: _kind == null, onSelected: (_) => setState(() => _kind = null))),
              for (final k in kinds)
                Padding(padding: const EdgeInsets.all(4), child: ChoiceChip(label: Text(_kindLabels[k]!), selected: _kind == k, onSelected: (_) => setState(() => _kind = k))),
            ]),
          ),
        Expanded(
          child: items.isEmpty
              ? const EmptyView(text: 'Nada coincide con la búsqueda.', icon: Icons.search_off)
              : ListView.separated(
                  itemCount: items.length,
                  separatorBuilder: (_, _) => const Divider(height: 1, indent: 16, endIndent: 16),
                  itemBuilder: (_, i) {
                    final it = items[i];
                    final stock = it['stock'];
                    final noStock = stock != null && _n(stock) <= 0;
                    final detail = [
                      ?_kindSingular[it['kind']],
                      if (it['duration'] != null) it['kind'] == 'service' ? '${it['duration']} min' : '${it['duration']}',
                      if (stock != null) noStock ? 'Sin stock' : 'Stock ${_n(stock) % 1 == 0 ? _n(stock).toInt() : _n(stock)}',
                      if (it['detail'] != null && '${it['detail']}'.isNotEmpty) '${it['detail']}',
                    ].join(' · ');
                    return ListTile(
                      enabled: !noStock,
                      // Foto, o el icono de su tipo en grande.
                      leading: ServiceThumb(
                        url: it['image'] as String?,
                        dimmed: noStock,
                        size: withImages ? 52 : 46,
                        icon: kindIcons[it['kind']] ?? Icons.sell_outlined,
                        color: kindColors[it['kind']],
                      ),
                      title: Text('${it['name']}', style: const TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: detail.isEmpty ? null : Text(detail, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: noStock ? Brand.danger : muted)),
                      trailing: Text(money(_n(it['price']), widget.currency), style: const TextStyle(fontWeight: FontWeight.w800)),
                      onTap: () => Navigator.pop(context, it),
                    );
                  },
                ),
        ),
      ]),
    );
  }
}

/// Elegir clienta: búsqueda, ocasional o alta rápida.
class _ClientSheet extends StatefulWidget {
  const _ClientSheet({required this.canCreate});

  final bool canCreate;

  @override
  State<_ClientSheet> createState() => _ClientSheetState();
}

class _ClientSheetState extends State<_ClientSheet> {
  final _search = TextEditingController();
  Timer? _debounce;
  List<ClientInfo>? _rows;
  String? _error;

  ApiClient get _api => context.read<Session>().api;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final rows = await _api.get('/pos/clients', {'q': _search.text.trim()}) as List;
      if (mounted) setState(() => _rows = [for (final r in rows) ClientInfo.fromJson(r as Map<String, dynamic>)]);
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  Future<void> _create() async {
    final name = TextEditingController(text: _search.text.trim());
    final phone = TextEditingController();
    final created = await showDialog<ClientInfo>(
      context: context,
      builder: (context) {
        String? error;
        var saving = false;
        return StatefulBuilder(
          builder: (context, setLocal) => AlertDialog(
            title: const Text('Nueva clienta'),
            content: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(controller: name, autofocus: true, textCapitalization: TextCapitalization.words, decoration: InputDecoration(labelText: 'Nombre', errorText: error)),
              const SizedBox(height: 10),
              TextField(controller: phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Teléfono (opcional)')),
            ]),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
              FilledButton(
                onPressed: saving
                    ? null
                    : () async {
                        setLocal(() => saving = true);
                        try {
                          final c = await _api.post('/clients', {'full_name': name.text.trim(), 'phone': phone.text.trim().isEmpty ? null : phone.text.trim()});
                          if (context.mounted) Navigator.pop(context, ClientInfo.fromJson(c as Map<String, dynamic>));
                        } catch (e) {
                          setLocal(() {
                            saving = false;
                            error = e is ApiException ? (e.fieldErrors['full_name']?.first ?? e.message) : errorText(e);
                          });
                        }
                      },
                child: const Text('Guardar'),
              ),
            ],
          ),
        );
      },
    );
    // Sin dispose: el diálogo sigue dibujándose durante su animación de salida.
    if (created != null && mounted) Navigator.pop(context, (client: created));
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * .8,
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: TextField(
            controller: _search,
            autofocus: true,
            decoration: const InputDecoration(hintText: 'Nombre, teléfono o documento', prefixIcon: Icon(Icons.search), isDense: true),
            onChanged: (_) {
              _debounce?.cancel();
              _debounce = Timer(const Duration(milliseconds: 350), _load);
            },
          ),
        ),
        ListTile(
          leading: const CircleAvatar(child: Icon(Icons.person_outline)),
          title: const Text('Cliente ocasional'),
          subtitle: const Text('Sin ficha: no suma puntos ni usa membresías'),
          onTap: () => Navigator.pop(context, (client: null)),
        ),
        if (widget.canCreate)
          ListTile(
            leading: const CircleAvatar(child: Icon(Icons.person_add_alt)),
            title: const Text('Nueva clienta'),
            onTap: _create,
          ),
        const Divider(height: 1),
        Expanded(
          child: _error != null
              ? ErrorView(message: _error!, onRetry: _load)
              : rows == null
                  ? const Center(child: CircularProgressIndicator())
                  : rows.isEmpty
                      ? const EmptyView(text: 'Sin resultados.', icon: Icons.search_off)
                      : ListView.builder(
                          itemCount: rows.length,
                          itemBuilder: (_, i) => ListTile(
                            leading: Avatar(name: rows[i].name),
                            title: Text(rows[i].name),
                            subtitle: rows[i].phone == null ? null : Text(rows[i].phone!),
                            onTap: () => Navigator.pop(context, (client: rows[i])),
                          ),
                        ),
        ),
      ]),
    );
  }
}
