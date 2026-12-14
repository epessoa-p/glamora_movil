import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glamora_movil/main.dart';
import 'package:glamora_movil/session.dart';
import 'package:glamora_movil/util/format.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'fake_api.dart';

/// Filtro de sucursal en el Panel y la Agenda (y que se comparte entre ellos).
void main() {
  setUpAll(() => initializeDateFormatting('es'));

  final today = ymd(DateTime.now());
  const branches = [
    {'id': 3, 'name': 'CENTRO', 'active': true},
    {'id': 4, 'name': 'NORTE', 'active': true},
  ];

  FakeApi server({bool many = true}) {
    final fake = FakeApi()
      ..on('GET /me', meJson(abilities: {
        'agenda_own': true, 'agenda_all': true, 'dashboard': true, 'clients_view': true, 'attendance': true,
        'sales_view': true, 'sales_create': true, 'expenses_view': true, 'commissions_view': true,
      }))
      ..on('GET /auth/companies', [companyJson])
      ..on('GET /agenda/options', {'services': [], 'specialists': [], 'statuses': []})
      ..on('GET /attendance', {'open': null, 'today': null, 'totals': {'worked_days': 0, 'minutes': 0, 'late_days': 0, 'late_min': 0, 'absences': 0, 'hours_label': '0 min'}, 'days': []})
      ..on('GET /clients', []);
    // Ventas de hoy según la sucursal pedida.
    fake.routes['GET /dashboard'] = (req) {
      final b = int.tryParse(req.url.queryParameters['branch_id'] ?? '');
      final total = switch (b) { 3 => 150, 4 => 280, _ => 430 };
      return FakeApi.json({
        'date': today, 'currency': 'Bs', 'branches': many ? branches : [], 'branch_id': b,
        'sections': {'sales': true},
        'sales': {'today': total, 'today_count': 1, 'tips_today': 0, 'month': total, 'by_method': [], 'last': []},
      });
    };
    fake.routes['GET /agenda'] = (req) => FakeApi.json({
          'appointments': [],
          'branches': many ? branches : [],
          'branch_id': int.tryParse(req.url.queryParameters['branch_id'] ?? ''),
        });
    fake.routes['GET /commissions/pending'] = (req) => FakeApi.json({'people': [], 'total': 0, 'count': 0, 'can': {'pay': false}, 'branch_id': int.tryParse(req.url.queryParameters['branch_id'] ?? '')});
    fake.routes['GET /sales'] = (req) {
      final b = int.tryParse(req.url.queryParameters['branch_id'] ?? '');
      Map<String, dynamic> sale(int id, String branch) => {'id': id, 'number': 'V-00000$id', 'client': 'MARÍA', 'total': 100, 'tip': 0, 'method': 'Efectivo', 'status': 'completada', 'at': '${today}T10:00:00-04:00', 'branch': branch};
      final sales = [if (b != 4) sale(1, 'CENTRO'), if (b != 3) sale(2, 'NORTE')];
      return FakeApi.json({
        'date': today, 'currency': 'Bs', 'scope': req.url.queryParameters['mine'] == '1' ? 'mine' : 'all', 'can_all': true,
        'branches': many ? branches : [], 'branch_id': b,
        'totals': {'count': sales.length, 'total': sales.length * 100, 'tips': 0, 'by_method': []},
        'sales': sales,
      });
    };
    fake.routes['GET /expenses'] = (req) {
      final b = int.tryParse(req.url.queryParameters['branch_id'] ?? '');
      Map<String, dynamic> row(int id, String concept, String branch) => {
            'id': id, 'number': 'G-00000$id', 'date': today, 'concept': concept, 'category': 'Varios', 'amount': 50, 'reference': null, 'notes': null,
            'source': {'type': 'caja', 'name': 'CAJA $branch'}, 'paid_to': null, 'cancelled': false, 'cancel_reason': null, 'can_cancel': false, 'branch': branch,
          };
      final rows = [if (b != 4) row(1, 'LIMPIEZA', 'CENTRO'), if (b != 3) row(2, 'LUZ', 'NORTE')];
      return FakeApi.json({
        'currency': 'Bs', 'from': today, 'to': today, 'total': rows.length * 50, 'expenses': rows, 'can': {'create': false},
        'branches': many ? branches : [], 'branch_id': b,
      });
    };
    return fake;
  }

  Future<FakeApi> start(WidgetTester tester, {bool many = true}) async {
    tester.view.physicalSize = const Size(420, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final fake = server(many: many);
    final session = Session(fake.client(), MemorySessionStore()..values.addAll({'token': 't', 'company_id': '2'}));
    await tester.pumpWidget(GlamoraApp(session: session));
    await session.restore();
    await tester.pumpAndSettle();
    return fake;
  }

  Future<void> openMenu(WidgetTester tester, String item) async {
    await tester.tap(find.byTooltip('Menú').first);
    await tester.pumpAndSettle();
    final drawer = find.byType(Drawer);
    final target = find.descendant(of: drawer, matching: find.text(item));
    await tester.scrollUntilVisible(target, 80, scrollable: find.descendant(of: drawer, matching: find.byType(Scrollable)));
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  testWidgets('panel: elegir sucursal recarga sus números y la nombra', (tester) async {
    final fake = await start(tester);
    expect(find.byKey(const Key('branch-chips')), findsOneWidget);
    expect(fake.last('GET /dashboard').url.queryParameters.containsKey('branch_id'), isFalse);
    expect(find.textContaining('430'), findsWidgets);

    await tester.tap(find.widgetWithText(ChoiceChip, 'NORTE'));
    await tester.pumpAndSettle();
    expect(fake.last('GET /dashboard').url.queryParameters['branch_id'], '4');
    expect(find.textContaining('280'), findsWidgets);
    expect(find.textContaining('· NORTE'), findsOneWidget);

    await tester.tap(find.widgetWithText(ChoiceChip, 'Todas'));
    await tester.pumpAndSettle();
    expect(fake.last('GET /dashboard').url.queryParameters.containsKey('branch_id'), isFalse);
  });

  testWidgets('panel: con una sola sucursal no hay filtro', (tester) async {
    await start(tester, many: false);
    expect(find.byKey(const Key('branch-chips')), findsNothing);
  });

  testWidgets('agenda: el filtro solo aparece al ver al equipo y recuerda la sucursal del panel', (tester) async {
    final fake = await start(tester);
    await tester.tap(find.widgetWithText(ChoiceChip, 'CENTRO'));
    await tester.pumpAndSettle();

    await openMenu(tester, 'Agenda');
    // «Mis citas»: se ven todas las propias, sin filtro de sucursal.
    expect(find.byKey(const Key('branch-chips')), findsNothing);
    expect(fake.last('GET /agenda').url.queryParameters.containsKey('branch_id'), isFalse);

    await tester.tap(find.text('Todo el equipo'));
    await tester.pumpAndSettle();
    expect(fake.last('GET /agenda').url.queryParameters['branch_id'], '3', reason: 'la sucursal elegida en el panel');
    expect(find.byKey(const Key('branch-chips')), findsOneWidget);

    await tester.tap(find.widgetWithText(ChoiceChip, 'NORTE'));
    await tester.pumpAndSettle();
    expect(fake.last('GET /agenda').url.queryParameters['branch_id'], '4');
    expect(tester.takeException(), isNull);
  });

  testWidgets('ventas: «Del salón» filtra por sucursal y «Mías» no', (tester) async {
    final fake = await start(tester);
    await openMenu(tester, 'Ventas');
    expect(find.byKey(const Key('branch-chips')), findsOneWidget);
    expect(find.textContaining('· CENTRO'), findsOneWidget, reason: 'con «Todas» cada venta dice su sucursal');

    await tester.tap(find.widgetWithText(ChoiceChip, 'NORTE'));
    await tester.pumpAndSettle();
    expect(fake.last('GET /sales').url.queryParameters['branch_id'], '4');
    expect(find.text('V-000001 · 10:00 · Efectivo'), findsNothing);
    expect(find.text('V-000002 · 10:00 · Efectivo'), findsOneWidget, reason: 'con una sucursal elegida no se repite su nombre');

    await tester.tap(find.text('Mías'));
    await tester.pumpAndSettle();
    expect(fake.last('GET /sales').url.queryParameters.containsKey('branch_id'), isFalse);
    expect(find.byKey(const Key('branch-chips')), findsNothing);
  });

  testWidgets('gastos: filtro de sucursal compartido con el panel', (tester) async {
    final fake = await start(tester);
    await tester.tap(find.widgetWithText(ChoiceChip, 'CENTRO'));
    await tester.pumpAndSettle();
    await openMenu(tester, 'Gastos');
    expect(fake.last('GET /expenses').url.queryParameters['branch_id'], '3', reason: 'la sucursal elegida en el panel');
    expect(find.textContaining('LIMPIEZA'), findsOneWidget);
    expect(find.textContaining('LUZ'), findsNothing);
    expect(find.textContaining('solo salen en «Todas»'), findsOneWidget);

    await tester.tap(find.widgetWithText(ChoiceChip, 'Todas'));
    await tester.pumpAndSettle();
    expect(fake.last('GET /expenses').url.queryParameters.containsKey('branch_id'), isFalse);
    expect(find.textContaining('LUZ'), findsOneWidget);
    expect(find.textContaining('· NORTE'), findsOneWidget);
  });

  testWidgets('gastos › personal: lo que se debe se pide con la sucursal elegida', (tester) async {
    final fake = await start(tester);
    await tester.tap(find.widgetWithText(ChoiceChip, 'NORTE'));
    await tester.pumpAndSettle();
    await openMenu(tester, 'Gastos');
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Personal')));
    await tester.pumpAndSettle();
    expect(fake.last('GET /commissions/pending').url.queryParameters['branch_id'], '4');
  });

  testWidgets('sucursal fija: se ve la suya con candado, sin poder elegir otra', (tester) async {
    final api = server();
    api.routes['GET /dashboard'] = (req) => FakeApi.json({
          'date': today, 'currency': 'Bs', 'branch_id': 4,
          'branches': [{'id': 4, 'name': 'NORTE', 'active': true, 'locked': true}],
          'sections': {'sales': true},
          'sales': {'today': 280, 'today_count': 1, 'tips_today': 0, 'month': 280, 'by_method': [], 'last': []},
        });
    tester.view.physicalSize = const Size(420, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final session = Session(api.client(), MemorySessionStore()..values.addAll({'token': 't', 'company_id': '2'}));
    await tester.pumpWidget(GlamoraApp(session: session));
    await session.restore();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('branch-locked')), findsOneWidget);
    expect(find.byKey(const Key('branch-chips')), findsNothing);
    expect(find.text('Tu usuario solo ve esta sucursal.'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'Todas'), findsNothing);
  });
}
