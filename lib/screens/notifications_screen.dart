import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../api/api_client.dart';
import '../session.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'agenda_screen.dart';
import 'birthdays_screen.dart';
import 'cash_screen.dart';
import 'clients_screen.dart';
import 'exchange_rates_screen.dart';
import 'inventory_report_screen.dart';
import 'receivables_screen.dart';

/// La campanita: avisos del salón (lo que hay que atender hoy, según los
/// permisos) y novedades de Glamora. Las novedades se marcan como vistas al
/// abrir su pestaña.
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 2, vsync: this);
  Map<String, dynamic>? _data;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _tabs.addListener(() {
      if (!_tabs.indexIsChanging && _tabs.index == 1) _markSeen();
    });
    _load(first: true);
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> get _alerts => ((_data?['alerts'] as List?) ?? const []).cast<Map<String, dynamic>>();
  List<Map<String, dynamic>> get _updates => ((_data?['updates'] as List?) ?? const []).cast<Map<String, dynamic>>();
  int get _unread => (_data?['unread_updates'] as num?)?.toInt() ?? 0;

  Future<void> _load({bool first = false}) async {
    final session = context.read<Session>();
    setState(() => _loading = _data == null);
    try {
      final d = await session.api.get('/notifications') as Map<String, dynamic>;
      if (!mounted) return;
      session.setNotificationsCount((d['count'] as num?)?.toInt() ?? 0);
      setState(() {
        _data = d;
        _error = null;
        _loading = false;
      });
      // Sin avisos pero con novedades nuevas: se abre directo en Novedades.
      if (first && _alerts.isEmpty && _unread > 0) {
        _tabs.index = 1;
      } else if (_tabs.index == 1) {
        _markSeen();
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    }
  }

  Future<void> _markSeen() async {
    final unread = _unread;
    if (unread == 0) return;
    final session = context.read<Session>();
    // Las tarjetas siguen marcadas como «Nuevo» mientras se miran; el globo baja ya.
    setState(() => _data = {..._data!, 'unread_updates': 0});
    await session.markUpdatesSeen(unread);
  }

  /// Pantalla de la app que resuelve el aviso (null = solo en la web).
  Widget? _destination(String? target) {
    final me = context.read<Session>().me!;
    switch (target) {
      case 'stock':
        return me.can('reports') ? const InventoryReportScreen() : null;
      case 'agenda':
        return me.seesAgenda ? const AgendaScreen() : null;
      case 'cash':
        return me.can('cash_view') ? const CashScreen() : null;
      case 'receivables':
        return me.can('receivables') ? const ReceivablesScreen() : null;
      case 'birthdays':
        return me.can('birthdays') ? const BirthdaysScreen() : null;
      case 'clients':
        return me.can('clients_view') ? const ClientsScreen() : null;
      case 'exchange_rates':
        return me.can('exchange_rates') ? const ExchangeRatesScreen() : null;
    }
    return null;
  }

  static const _icons = <String, IconData>{
    'stock_low': Icons.inventory_2_outlined,
    'appointments_unpaid': Icons.point_of_sale_outlined,
    'appointments_pending': Icons.event_available_outlined,
    'cash_stale': Icons.lock_open_outlined,
    'receivables_overdue': Icons.receipt_long_outlined,
    'payables_overdue': Icons.credit_card_outlined,
    'payables_soon': Icons.credit_card_outlined,
    'exchange_rate': Icons.currency_exchange,
    'birthdays': Icons.cake_outlined,
    'subscription': Icons.event_busy_outlined,
  };

  static Color _levelColor(String? level) => switch (level) {
        'danger' => Brand.danger,
        'warning' => const Color(0xFFD97706),
        _ => const Color(0xFF2563EB),
      };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notificaciones'),
        bottom: TabBar(
          controller: _tabs,
          indicatorColor: Brand.primary,
          labelColor: Brand.primary,
          tabs: [
            Tab(child: _tabLabel('Avisos', _alerts.length, Colors.black26)),
            Tab(child: _tabLabel('Novedades', _unread, Brand.danger)),
          ],
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null && _data == null
              ? ErrorView(message: _error!, onRetry: _load)
              : TabBarView(controller: _tabs, children: [_alertsTab(), _updatesTab()]),
    );
  }

  Widget _tabLabel(String text, int n, Color color) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(text),
          if (n > 0) ...[
            const SizedBox(width: 6),
            Badge(label: Text('$n'), backgroundColor: color),
          ],
        ],
      );

  Widget _alertsTab() {
    final alerts = _alerts;
    return RefreshIndicator(
      onRefresh: _load,
      child: alerts.isEmpty
          ? ListView(children: const [
              SizedBox(height: 80),
              EmptyView(text: 'Todo en orden: no hay nada pendiente por ahora.', icon: Icons.check_circle_outline),
            ])
          : ListView.separated(
              padding: const EdgeInsets.symmetric(vertical: 8),
              itemCount: alerts.length,
              separatorBuilder: (_, _) => const Divider(height: 1, indent: 72),
              itemBuilder: (context, i) {
                final a = alerts[i];
                final color = _levelColor(a['level'] as String?);
                final dest = _destination(a['target'] as String?);
                return ListTile(
                  leading: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(color: color.withValues(alpha: .12), borderRadius: BorderRadius.circular(12)),
                    child: Icon(_icons[a['key']] ?? Icons.notifications_outlined, color: color, size: 22),
                  ),
                  title: Text('${a['title']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: a['detail'] == null ? null : Text('${a['detail']}'),
                  trailing: dest == null ? null : const Icon(Icons.chevron_right),
                  onTap: dest == null
                      ? null
                      : () async {
                          await Navigator.push(context, MaterialPageRoute(builder: (_) => dest));
                          if (mounted) _load(); // al volver, el aviso puede haberse resuelto
                        },
                );
              },
            ),
    );
  }

  Widget _updatesTab() {
    final updates = _updates;
    return RefreshIndicator(
      onRefresh: _load,
      child: updates.isEmpty
          ? ListView(children: const [
              SizedBox(height: 80),
              EmptyView(text: 'Todavía no hay novedades.', icon: Icons.auto_awesome_outlined),
            ])
          : ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: updates.length,
              itemBuilder: (context, i) => _UpdateCard(update: updates[i]),
            ),
    );
  }
}

class _UpdateCard extends StatelessWidget {
  const _UpdateCard({required this.update});

  final Map<String, dynamic> update;

  static const _kindColor = {'nuevo': Color(0xFF2563EB), 'mejora': Brand.success, 'correccion': Color(0xFF6B7280)};

  @override
  Widget build(BuildContext context) {
    final unread = update['unread'] == true;
    final color = _kindColor[update['kind']] ?? Brand.primary;
    final date = '${update['published_at'] ?? ''}'.split('-').reversed.join('/');
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: unread ? Brand.primary : const Color(0xFFEEE2E9), width: unread ? 1.5 : 1),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(20)),
                child: Text('${update['kind_label']}', style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
              ),
              const SizedBox(width: 8),
              Text(date, style: const TextStyle(color: Colors.black54, fontSize: 12)),
              const Spacer(),
              if (unread) const Badge(label: Text('Nuevo'), backgroundColor: Brand.danger),
            ]),
            const SizedBox(height: 8),
            Text('${update['title']}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            const SizedBox(height: 6),
            ..._body('${update['body'] ?? ''}'),
          ],
        ),
      ),
    );
  }

  /// Párrafos y viñetas: las líneas que empiezan con «- » son viñetas.
  static List<Widget> _body(String text) {
    final out = <Widget>[];
    for (final raw in text.split('\n')) {
      final line = raw.trim();
      if (line.isEmpty) {
        if (out.isNotEmpty) out.add(const SizedBox(height: 6));
        continue;
      }
      final bullet = RegExp(r'^[-•*]\s+(.*)$').firstMatch(line);
      out.add(bullet == null
          ? Padding(padding: const EdgeInsets.only(bottom: 2), child: Text(line))
          : Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 2),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('•  ', style: TextStyle(color: Brand.primary, fontWeight: FontWeight.w900)),
                Expanded(child: Text(bullet.group(1)!)),
              ]),
            ));
    }
    return out;
  }
}
