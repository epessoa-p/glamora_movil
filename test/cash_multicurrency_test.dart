import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glamora_movil/main.dart';
import 'package:glamora_movil/session.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'fake_api.dart';

/// Caja por moneda: salón en dólares que también cobra bolívares en efectivo.
void main() {
  setUpAll(() => initializeDateFormatting('es'));

  const abilities = {'cash_view': true, 'cash_open': true, 'cash_move': true, 'cash_close': true, 'agenda_own': true};

  Map<String, dynamic> session({String status = 'open', Map<String, dynamic>? ves, double? counted, double? difference}) => {
        'id': 5, 'status': status, 'opened_at': '2026-12-04T08:00:00-04:00', 'opening': 50, 'expected': 80,
        'register': 'CAJA PRINCIPAL', 'closed_at': status == 'open' ? null : '2026-12-04T20:00:00-04:00',
        'counted': counted, 'difference': difference, 'income': 30, 'expense': 0, 'sales_count': 2, 'legacy': false,
        'by_method': [], 'other_methods': [], 'movements': [], 'close_mode': 'monto', 'denominations': [],
        'currencies': [
          ves ?? {'currency': 'VES', 'symbol': 'Bs.', 'opening': 1000, 'in': 730, 'out': 182.5, 'expected': 1547.5, 'counted': null, 'difference': null, 'count': null, 'denominations': []},
        ],
      };

  FakeApi server() => FakeApi()
    ..on('GET /me', meJson(abilities: abilities))
    ..on('GET /auth/companies', [companyJson])
    ..on('GET /agenda', {'appointments': []})
    ..on('GET /agenda/options', {'services': [], 'specialists': [], 'statuses': []})
    ..on('GET /cash', {
      'currency': r'$',
      'drawer_currencies': [{'currency': 'VES', 'symbol': 'Bs.'}],
      'registers': [{'id': 1, 'name': 'CAJA PRINCIPAL', 'session': null}],
      'can': {'open': true, 'move': true, 'close': true},
    })
    ..on('POST /cash/open', {'message': 'Caja abierta.', 'session': session()}, status: 201)
    ..on('GET /cash/5', session())
    ..on('POST /cash/5/close', {
      'message': 'Caja cerrada: cuadra exacto.',
      'session': session(status: 'closed', counted: 80, difference: 0,
          ves: {'currency': 'VES', 'symbol': 'Bs.', 'opening': 1000, 'in': 730, 'out': 182.5, 'expected': 1547.5, 'counted': 1540, 'difference': -7.5, 'count': null, 'denominations': []}),
    });

  Future<FakeApi> openCash(WidgetTester tester) async {
    tester.view.physicalSize = const Size(420, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final fake = server();
    final s = Session(fake.client(), MemorySessionStore()..values.addAll({'token': 't', 'company_id': '2'}));
    await tester.pumpWidget(GlamoraApp(session: s));
    await s.restore();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Menú'));
    await tester.pumpAndSettle();
    final drawer = find.byType(Drawer);
    await tester.scrollUntilVisible(find.descendant(of: drawer, matching: find.text('Caja')), 80, scrollable: find.descendant(of: drawer, matching: find.byType(Scrollable)));
    await tester.tap(find.descendant(of: drawer, matching: find.text('Caja')));
    await tester.pumpAndSettle();
    return fake;
  }

  testWidgets('abrir con fondo en dólares y en bolívares; el turno muestra el cajón de Bs', (tester) async {
    final fake = await openCash(tester);
    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'Fondo en VES'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '50');
    await tester.enterText(find.byKey(const Key('extra-VES')), '1000');
    await tester.tap(find.text('Abrir caja'));
    await tester.pumpAndSettle();
    expect(fake.body('POST /cash/open'), {'cash_register_id': 1, 'opening_amount': 50, 'opening_amounts': {'VES': 1000}});
    expect(find.text('Efectivo en otras monedas'), findsOneWidget);
    expect(find.text('VES: esperado Bs. 1547.50'), findsOneWidget);
  });

  testWidgets('cerrar contando dólares y bolívares por separado', (tester) async {
    final fake = await openCash(tester);
    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '50');
    await tester.tap(find.text('Abrir caja'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Cerrar'));
    await tester.pumpAndSettle();
    expect(find.text('Esperado Bs. 1547.50'), findsOneWidget);
    expect(tester.widget<TextField>(find.byKey(const Key('extra-VES'))).controller!.text, '1547.50', reason: 'viene con lo esperado');
    await tester.enterText(find.byType(TextField).first, '80');
    await tester.enterText(find.byKey(const Key('extra-VES')), '1540');
    await tester.tap(find.widgetWithText(FilledButton, 'Cerrar caja'));
    await tester.pumpAndSettle();
    expect(fake.body('POST /cash/5/close'), {'closing_amount': 80, 'foreign': [{'currency': 'VES', 'counted': 1540}]});
    expect(find.textContaining('Contado Bs. 1540.00 · faltan 7.50'), findsOneWidget);
  });
}
