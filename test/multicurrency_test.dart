import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glamora_movil/main.dart';
import 'package:glamora_movil/screens/exchange_rates_screen.dart';
import 'package:glamora_movil/session.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'fake_api.dart';

/// Multimoneda, etapa 1: tipo de cambio del día y formas de pago con moneda.
void main() {
  setUpAll(() => initializeDateFormatting('es'));

  Map<String, dynamic> me() {
    final m = meJson(abilities: {
      'dashboard': true, 'exchange_rates': true,
      'payment_methods_view': true, 'payment_methods_create': true, 'payment_methods_edit': true,
    });
    (m['company'] as Map)['currency'] = 'BOB';
    (m['company'] as Map)['extra_currencies'] = ['USD', 'USDT'];
    return m;
  }

  Map<String, dynamic> board({bool today = false}) => {
        'base': 'BOB', 'base_name': 'Boliviano', 'date': '2026-12-04', 'missing': today ? ['USDT'] : ['USD', 'USDT'], 'can_edit': true,
        'cards': [
          {
            'currency': 'USD', 'name': 'Dólar estadounidense', 'symbol': r'$', 'quoted_as': 'foreign', 'from': 'USD', 'to': 'BOB',
            'today': today ? {'date': '2026-12-04', 'date_label': 'Hoy', 'value': 6.97, 'quoted_as': 'foreign', 'label': '1 USD = 6,97 Bs'} : null,
            'suggestion': {'date': '2026-12-03', 'date_label': 'Ayer', 'value': 6.9, 'quoted_as': 'foreign', 'label': '1 USD = 6,9 Bs'},
            'history': [
              {'date': '2026-12-03', 'date_label': 'Ayer', 'value': 6.9, 'label': '1 USD = 6,9 Bs', 'change': 0.73},
            ],
          },
        ],
      };

  Future<FakeApi> start(WidgetTester tester, {List<String> missing = const ['USD', 'USDT']}) async {
    final fake = FakeApi()
      ..on('GET /me', me())
      ..on('GET /auth/companies', [companyJson])
      ..on('GET /dashboard', {'date': '2026-12-04', 'currency': 'Bs', 'sections': <String, bool>{}, 'fx_missing': missing})
      ..on('GET /exchange-rates', board())
      ..on('POST /exchange-rates', {'message': 'Tipo de cambio de hoy guardado: 1 USD = 6,9 Bs.', ...board(today: true)})
      ..on('GET /payment-methods', {
        'methods': [
          {'id': 6, 'name': 'Efectivo', 'code': 'efectivo', 'is_system': true, 'affects_cash': true, 'is_default': true, 'active': true, 'sort_order': 10, 'currency': null},
          {'id': 9, 'name': 'Efectivo USD', 'code': 'efectivo_usd', 'affects_cash': true, 'is_default': false, 'active': true, 'sort_order': 20, 'currency': 'USD', 'currency_locked': true},
        ],
        'accounts': [
          {'id': 3, 'name': 'BANCO', 'currency': 'BOB'},
          {'id': 4, 'name': 'BINANCE', 'currency': 'USDT'},
        ],
        'currencies': [
          {'code': 'BOB', 'name': 'Boliviano'},
          {'code': 'USD', 'name': 'Dólar estadounidense'},
          {'code': 'USDT', 'name': 'Tether (USDT)'},
        ],
        'base_currency': 'BOB',
        'can': {'create': true, 'edit': true, 'close_settings': false},
        'close': {'mode': 'monto', 'modes': [], 'bills': [200], 'coins': [1]},
      })
      ..on('POST /payment-methods', {'message': 'Forma de pago creada.', 'method': {}}, status: 201);
    final store = MemorySessionStore()..values.addAll({'token': 't', 'company_id': '2'});
    final session = Session(fake.client(), store);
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

  Future<void> reveal(WidgetTester tester, Finder target) async {
    final list = find.descendant(of: find.byType(ListView).last, matching: find.byType(Scrollable)).first;
    await tester.scrollUntilVisible(target, 120, scrollable: list);
    await tester.pumpAndSettle();
  }

  test('parseRate: coma decimal, punto decimal y miles', () {
    expect(parseRate('36,5'), 36.5);
    expect(parseRate('36.5'), 36.5);
    expect(parseRate('1.250,75'), 1250.75);
    expect(rateText(36.5), '36,5');
    expect(rateText(0.02739726), '0,0274');
  });

  testWidgets('panel: aviso del día y abre Tipos de cambio', (tester) async {
    await start(tester);
    expect(find.text('Confirma el tipo de cambio de hoy'), findsOneWidget);
    await tester.tap(find.text('Confirma el tipo de cambio de hoy'));
    await tester.pumpAndSettle();
    expect(find.text('Falta el de hoy'), findsOneWidget);
  });

  testWidgets('sin monedas faltantes no hay aviso', (tester) async {
    await start(tester, missing: const []);
    expect(find.text('Confirma el tipo de cambio de hoy'), findsNothing);
  });

  testWidgets('tipos de cambio: usar el de ayer, e invertir el sentido', (tester) async {
    final fake = await start(tester);
    await openMenu(tester, 'Tipos de cambio');
    expect(find.text('1 USD ='), findsOneWidget);
    expect(find.text('Usar el de ayer (6,9)'), findsOneWidget);
    expect(find.text('+0,73 %'), findsOneWidget);

    // Invertir: 1 BOB = 0,1449 USD; usar el de ayer manda el valor convertido.
    await tester.tap(find.byTooltip('Invertir'));
    await tester.pumpAndSettle();
    expect(find.text('1 BOB ='), findsOneWidget);
    await tester.tap(find.text('Usar el de ayer (6,9)'));
    await tester.pumpAndSettle();
    final body = fake.body('POST /exchange-rates');
    expect(body['currency'], 'USD');
    expect(body['quoted_as'], 'base');
    expect((body['value'] as num).toDouble(), closeTo(1 / 6.9, 1e-9));
    expect(find.text('Hoy: 1 USD = 6,97 Bs'), findsOneWidget);
  });

  testWidgets('tipos de cambio: escribir el de hoy', (tester) async {
    final fake = await start(tester);
    await openMenu(tester, 'Tipos de cambio');
    await tester.enterText(find.byType(TextField).first, '6,98');
    await tester.tap(find.text('Guardar el de hoy'));
    await tester.pumpAndSettle();
    final body = fake.body('POST /exchange-rates');
    expect(body['value'], 6.98);
    expect(body['quoted_as'], 'foreign');
  });

  testWidgets('forma de pago en USD: moneda, etiqueta y cuentas de la misma moneda', (tester) async {
    final fake = await start(tester);
    await openMenu(tester, 'Configuración');
    await tester.tap(find.text('Formas de pago'));
    await tester.pumpAndSettle();
    expect(find.text('USD'), findsOneWidget, reason: 'etiqueta de moneda en la lista');

    await tester.tap(find.text('Nuevo'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Nombre'), 'USDT Binance');
    await reveal(tester, find.text('Moneda'));
    await tester.tap(find.text('BOB — Boliviano (base)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('USDT — Tether (USDT)').last);
    await tester.pumpAndSettle();
    // Solo la cuenta en USDT.
    await reveal(tester, find.text('Cuenta destino'));
    await tester.tap(find.text('Ninguna: queda solo en la caja'));
    await tester.pumpAndSettle();
    expect(find.text('BANCO'), findsNothing);
    await tester.tap(find.text('BINANCE').last);
    await tester.pumpAndSettle();
    await reveal(tester, find.text('Crear forma de pago'));
    await tester.tap(find.text('Crear forma de pago'));
    await tester.pumpAndSettle();
    final body = fake.body('POST /payment-methods');
    expect(body['currency'], 'USDT');
    expect(body['financial_account_id'], 4);
  });
}
