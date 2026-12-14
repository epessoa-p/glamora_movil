import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glamora_movil/main.dart';
import 'package:glamora_movil/session.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'fake_api.dart';

/// Cobrar en varias monedas: salón en dólares que acepta bolívares y USDT.
void main() {
  setUpAll(() => initializeDateFormatting('es'));

  const abilities = {'sales_create': true, 'sales_view': true, 'cash_view': true, 'agenda_own': true, 'clients_view': true};
  const ves = 36.5; // 1 USD = 36,50 Bs.

  final saleJson = {
    'id': 91, 'number': 'V-000091', 'client': 'Cliente ocasional', 'total': 20, 'tip': 0, 'method': 'Mixto', 'status': 'completada',
    'at': '2026-12-04T10:30:00-04:00', 'subtotal': 20, 'discounts': 0, 'tax': 0, 'credit_applied': 0, 'coupon': null,
    'points_redeemed': 0, 'cash': 'CAJA PRINCIPAL', 'notes': null, 'currency': r'$',
    'payments': [
      {'kind': 'pago', 'method': 'Efectivo Bs', 'currency': 'VES', 'symbol': 'Bs.', 'amount': 500, 'base': 13.70, 'rate_label': '1 USD = 36,5 Bs.'},
      {'kind': 'pago', 'method': 'Efectivo', 'currency': null, 'symbol': r'$', 'amount': 6.30, 'base': 6.30, 'rate_label': null},
    ],
    'items': [{'description': 'CORTE', 'quantity': 1, 'unit_price': 20, 'total': 20, 'specialist': null, 'session': false}],
  };

  FakeApi server() {
    var usdtRate = false;
    final fake = FakeApi()
      ..on('GET /me', meJson(abilities: abilities))
      ..on('GET /auth/companies', [companyJson])
      ..on('GET /agenda', {'appointments': []})
      ..on('GET /agenda/options', {'services': [], 'specialists': [], 'statuses': []})
      ..on('GET /clients', [])
      ..on('GET /cash', {'currency': r'$', 'registers': [], 'can': {'open': false, 'move': false, 'close': false}})
      ..on('GET /pos/options', {
        'currency': r'$',
        'catalog': [{'kind': 'service', 'id': 21, 'name': 'CORTE', 'price': 20, 'duration': 45, 'category_id': null}],
        'categories': [],
        'specialists': [],
        'default_principal': null,
        'payment_methods': [
          {'code': 'efectivo', 'name': 'Efectivo', 'icon': 'bi-cash', 'cash': true, 'default': true, 'currency': null, 'symbol': r'$'},
          {'code': 'efectivo_ves', 'name': 'Efectivo Bs', 'icon': 'bi-cash', 'cash': true, 'default': false, 'currency': 'VES', 'symbol': 'Bs.'},
          {'code': 'usdt', 'name': 'USDT', 'icon': 'bi-wallet2', 'cash': false, 'default': false, 'currency': 'USDT', 'symbol': 'USDT'},
        ],
        'cash_sessions': [{'id': 5, 'name': 'CAJA PRINCIPAL'}],
        'require_cash': false,
        'multi_currency': true,
        'can_edit_rates': true,
        'features': {'coupons': false, 'loyalty': false, 'clients_create': false},
      })
      ..on('POST /sales', {'message': 'Venta registrada: V-000091', 'sale': saleJson}, status: 201)
      ..on('GET /sales/91', saleJson);

    fake.routes['POST /exchange-rates'] = (req) {
      usdtRate = true;
      return FakeApi.json({'message': 'Tipo de cambio de hoy guardado.'});
    };

    // La cotización arma el plan de pago como el servidor (PaymentPlan).
    fake.routes['POST /pos/quote'] = (req) {
      final body = jsonDecode(req.body) as Map<String, dynamic>;
      final items = (body['items'] as List).cast<Map<String, dynamic>>();
      final total = items.fold<num>(0, (s, i) => s + (i['quantity'] as num) * (i['unit_price'] as num)).toDouble();
      final raw = ((body['payments'] as List?) ?? [{'method': body['payment_method'], 'amount': null}]).cast<Map<String, dynamic>>();
      double r2(double v) => (v * 100).roundToDouble() / 100;
      const cur = {'efectivo': null, 'efectivo_ves': 'VES', 'usdt': 'USDT'};
      const sym = {'efectivo': r'$', 'efectivo_ves': 'Bs.', 'usdt': 'USDT'};
      final lines = <Map<String, dynamic>>[];
      final missingRates = <String>[];
      for (final (i, p) in raw.indexed) {
        if (total <= 0) break;
        final c = cur[p['method']];
        if (c == 'USDT' && !usdtRate) {
          missingRates.add('USDT');
          continue;
        }
        final rate = c == 'VES' ? ves : 1.0;
        final left = r2(total - lines.fold<double>(0, (s, l) => s + (l['base'] as double)));
        final amount = (p['amount'] as num?)?.toDouble() ?? r2(c == null ? left : left * rate);
        if (amount <= 0) continue;
        lines.add({'index': i, 'method': p['method'], 'currency': c, 'symbol': sym[p['method']], 'amount': amount, 'base': c == 'VES' ? r2(amount / ves) : amount, 'rate_label': c == 'VES' ? '1 USD = 36,5 Bs.' : (c == null ? null : '1 USDT = 1 USD'), 'cash': p['method'] != 'usdt'});
      }
      final paid = r2(lines.fold<double>(0, (s, l) => s + (l['base'] as double)));
      final change = paid > total ? r2(paid - total) : 0.0;
      final changeMethod = change > 0 ? (body['change_method'] ?? lines.lastWhere((l) => l['cash'] == true)['method']) : null;
      return FakeApi.json({
        'lines': [for (final _ in items) {'gross': total, 'total': total, 'badge': null, 'uses_session': false, 'package_discount': 0}],
        'subtotal': total, 'line_discounts': 0, 'global_discount': 0, 'membership_discount': 0, 'package_discount': 0,
        'promotion_discount': 0, 'coupon_discount': 0, 'coupon': null, 'redeem_points': 0, 'loyalty_discount': 0, 'gravado': total,
        'tax': 0, 'total': total, 'tip': 0, 'credit_applied': 0, 'charge': total, 'charge_now': total, 'on_credit': false, 'points_to_earn': 0,
        'client': null, 'warnings': [],
        'errors': [if (missingRates.isNotEmpty) 'Falta el tipo de cambio de hoy de USDT. Confírmalo para cobrar en esa moneda.'],
        'payments': {
          'lines': lines, 'charge': total, 'paid': paid, 'missing': paid < total && missingRates.isEmpty ? r2(total - paid) : (missingRates.isEmpty ? 0 : total),
          'change': change, 'change_method': changeMethod,
          'change_symbol': changeMethod == 'efectivo_ves' ? 'Bs.' : r'$',
          'change_amount': changeMethod == 'efectivo_ves' ? r2(change * ves) : change,
          'main_method': lines.length > 1 ? 'mixto' : (lines.isEmpty ? body['payment_method'] : lines.first['method']),
          'missing_rates': missingRates,
          'rate_cards': [if (missingRates.isNotEmpty) {'currency': 'USDT', 'quoted_as': 'foreign', 'from': 'USDT', 'to': 'USD', 'suggestion': 1}],
          'equivalents': [{'currency': 'VES', 'symbol': 'Bs.', 'amount': r2(total * ves), 'rate_label': '1 USD = 36,5 Bs.'}],
          'errors': [],
        },
      });
    };
    return fake;
  }

  Future<FakeApi> openPos(WidgetTester tester) async {
    tester.view.physicalSize = const Size(420, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final fake = server();
    final session = Session(fake.client(), MemorySessionStore()..values.addAll({'token': 't', 'company_id': '2'}));
    await tester.pumpWidget(GlamoraApp(session: session));
    await session.restore();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Menú'));
    await tester.pumpAndSettle();
    final drawer = find.byType(Drawer);
    await tester.scrollUntilVisible(find.descendant(of: drawer, matching: find.text('Cobrar')), 80, scrollable: find.descendant(of: drawer, matching: find.byType(Scrollable)));
    await tester.tap(find.descendant(of: drawer, matching: find.text('Cobrar')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Agregar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('CORTE'));
    await tester.pumpAndSettle();
    return fake;
  }

  Future<void> settle(WidgetTester tester) => tester.pumpAndSettle(const Duration(milliseconds: 400));

  testWidgets('equivalente y un pago en bolívares que se completa solo', (tester) async {
    final fake = await openPos(tester);
    expect(find.byKey(const Key('pos-equivalents')), findsOneWidget);
    expect(find.text('≈ Bs. 730.00'), findsOneWidget);
    expect(find.byKey(const Key('pay-line-0')), findsOneWidget);

    await tester.tap(find.widgetWithText(ChoiceChip, 'Efectivo Bs'));
    await settle(tester);
    expect(fake.body('POST /pos/quote')['payments'], [{'method': 'efectivo_ves', 'amount': null}]);
    expect(find.text(r'= $ 20.00 · 1 USD = 36,5 Bs.'), findsOneWidget);
    expect(find.text('Pagado completo'), findsOneWidget);
  });

  testWidgets('pago mixto: Bs 500 y el resto en dólares; se envían los dos pagos', (tester) async {
    final fake = await openPos(tester);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Efectivo Bs'));
    await settle(tester);
    await tester.tap(find.byKey(const Key('add-payment')));
    await settle(tester);
    expect(find.byKey(const Key('pay-line-1')), findsOneWidget);
    expect(tester.widget<TextField>(find.byKey(const Key('pay-amount-0'))).controller!.text, '730.00', reason: 'lo ya asignado queda fijo');

    await tester.enterText(find.byKey(const Key('pay-amount-0')), '500');
    await settle(tester);
    expect(find.text(r'= $ 13.70 · 1 USD = 36,5 Bs.'), findsOneWidget);
    expect(tester.widget<TextField>(find.byKey(const Key('pay-amount-1'))).decoration!.hintText, '6.30');
    expect(find.text('Pagado completo'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, r'Cobrar $ 20.00'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Cobrar').last);
    await tester.pumpAndSettle();
    final sent = fake.body('POST /sales');
    expect(sent['payments'], [{'method': 'efectivo_ves', 'amount': 500}, {'method': 'efectivo', 'amount': null}]);
    expect(sent['payment_method'], 'efectivo_ves');

    // El comprobante muestra cada pago en su moneda.
    expect(find.text('Efectivo Bs: Bs. 500.00'), findsOneWidget);
    expect(find.text(r'= $ 13.70 · 1 USD = 36,5 Bs.'), findsOneWidget);
    expect(find.text(r'Efectivo: $ 6.30'), findsOneWidget);
  });

  testWidgets('vuelto: pagó de más en efectivo y se entrega en bolívares', (tester) async {
    final fake = await openPos(tester);
    await tester.enterText(find.byKey(const Key('pay-amount-0')), '25');
    await settle(tester);
    expect(find.text(r'Vuelto: $ 5.00'), findsOneWidget);

    await tester.tap(find.byKey(const Key('change-method')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Efectivo Bs').last);
    await settle(tester);
    expect(fake.body('POST /pos/quote')['change_method'], 'efectivo_ves');
    expect(find.text('Vuelto: Bs. 182.50'), findsOneWidget);
  });

  testWidgets('sin el tipo de cambio de hoy: se confirma en el mismo cobro', (tester) async {
    final fake = await openPos(tester);
    await tester.tap(find.widgetWithText(ChoiceChip, 'USDT'));
    await settle(tester);
    expect(find.text('Confirma el tipo de cambio de hoy'), findsOneWidget);
    expect(tester.widget<TextField>(find.byKey(const Key('rate-value-USDT'))).controller!.text, '1', reason: 'sugerido: el de ayer');
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, r'Cobrar $ 20.00')).onPressed, isNull);

    await tester.tap(find.byKey(const Key('rate-save-USDT')));
    await settle(tester);
    expect(fake.body('POST /exchange-rates'), {'currency': 'USDT', 'value': 1.0, 'quoted_as': 'foreign'});
    expect(find.text('Confirma el tipo de cambio de hoy'), findsNothing);
    expect(find.text('Pagado completo'), findsOneWidget);
  });
}
