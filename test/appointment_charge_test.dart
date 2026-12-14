import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glamora_movil/main.dart';
import 'package:glamora_movil/session.dart';
import 'package:glamora_movil/util/format.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'fake_api.dart';

/// De la cita al cobro: Atender → Cobrar (el servidor arma el cobro) → Cobrada.
void main() {
  setUpAll(() => initializeDateFormatting('es'));

  const abilities = {
    'agenda_own': true, 'agenda_all': true, 'appointments_create': true, 'appointments_edit': true, 'clients_view': true,
    'sales_create': true, 'sales_view': true,
  };
  final today = DateTime.now();
  final start = '${ymd(today)}T10:00:00-04:00';

  const statuses = [
    {'key': 'pendiente', 'label': 'Pendiente', 'color': '#f59e0b'},
    {'key': 'confirmada', 'label': 'Confirmada', 'color': '#3b82f6'},
    {'key': 'en_atencion', 'label': 'En atención', 'color': '#8b5cf6'},
    {'key': 'completada', 'label': 'Completada', 'color': '#10b981'},
  ];

  Map<String, dynamic> appt({String status = 'confirmada', String label = 'Confirmada', Map<String, dynamic>? sale, bool unpaid = false}) =>
      {...appointmentJson(start: start, status: 'confirmada'), 'status': status, 'status_label': label, 'sale': sale, 'unpaid': unpaid};

  FakeApi server(Map<String, dynamic> appointment) {
    final fake = FakeApi()
      ..on('GET /me', meJson(abilities: abilities))
      ..on('GET /auth/companies', [companyJson])
      ..on('GET /agenda', {'appointments': [appointment]})
      ..on('GET /agenda/options', {'services': [], 'specialists': [], 'statuses': statuses})
      ..on('GET /clients', [])
      ..on('GET /pos/options', {
        'currency': 'Bs',
        'catalog': [{'kind': 'service', 'id': 21, 'name': 'CORTE', 'price': 100, 'duration': 45, 'category_id': null}],
        'categories': [],
        'specialists': [{'id': 14, 'name': 'ANA PÉREZ'}],
        'default_principal': null,
        'payment_methods': [{'code': 'efectivo', 'name': 'Efectivo', 'icon': 'bi-cash', 'cash': true, 'default': true}],
        'cash_sessions': [{'id': 5, 'name': 'CAJA PRINCIPAL'}],
        'require_cash': false,
        'features': {'coupons': false, 'loyalty': false, 'clients_create': true},
      })
      ..on('POST /appointments/12/status', appt(status: 'en_atencion', label: 'En atención', unpaid: true))
      ..on('GET /appointments/12/checkout', {
        'ids': [12, 13],
        'message': 'Cobro de 2 citas de MARÍA LÓPEZ: 10:00 CORTE (ANA PÉREZ) · 11:00 CORTE (ANA PÉREZ).',
        'client': {'id': 7, 'name': 'MARÍA LÓPEZ'},
        'personal_id': 14,
        'branch_id': null,
        'lines': [
          {'service_id': 21, 'name': 'CORTE', 'price': 90, 'personal_id': 14},
          {'service_id': 21, 'name': 'CORTE', 'price': 100, 'personal_id': 14},
        ],
      })
      ..on('POST /sales', {
        'message': 'Venta registrada: V-000090',
        'sale': {
          'id': 90, 'number': 'V-000090', 'client': 'MARÍA LÓPEZ', 'total': 190, 'tip': 0, 'method': 'Efectivo', 'status': 'completada',
          'at': '2026-10-29T10:30:00-04:00', 'subtotal': 190, 'discounts': 0, 'tax': 0, 'credit_applied': 0, 'coupon': null,
          'points_redeemed': 0, 'cash': 'CAJA PRINCIPAL', 'notes': null, 'currency': 'Bs', 'items': [],
        },
      }, status: 201);
    fake.routes['POST /pos/quote'] = (req) {
      final body = jsonDecode(req.body) as Map<String, dynamic>;
      final items = (body['items'] as List).cast<Map<String, dynamic>>();
      final total = items.fold<num>(0, (s, i) => s + (i['quantity'] as num) * (i['unit_price'] as num));
      return FakeApi.json({
        'lines': [for (final i in items) {'gross': i['unit_price'], 'total': i['unit_price'], 'badge': null, 'uses_session': false, 'package_discount': 0}],
        'subtotal': total, 'line_discounts': 0, 'global_discount': 0, 'membership_discount': 0, 'package_discount': 0,
        'promotion_discount': 0, 'coupon_discount': 0, 'coupon': null, 'redeem_points': 0, 'loyalty_discount': 0, 'gravado': total,
        'tax': 0, 'total': total, 'tip': 0, 'credit_applied': 0, 'charge': total, 'charge_now': total, 'on_credit': false, 'points_to_earn': 0,
        'client': {'id': 7, 'name': 'MARÍA LÓPEZ', 'membership': null, 'packages': [], 'points': {'enabled': false}, 'credit': 0},
        'errors': [], 'warnings': [],
      });
    };
    return fake;
  }

  Future<void> open(WidgetTester tester, FakeApi fake) async {
    final store = MemorySessionStore()..values.addAll({'token': 't', 'company_id': '2'});
    final session = Session(fake.client(), store);
    await tester.pumpWidget(GlamoraApp(session: session));
    await session.restore();
    await tester.pumpAndSettle();
    await tester.tap(find.text('MARÍA LÓPEZ'));
    await tester.pumpAndSettle();
  }

  testWidgets('cita confirmada: «Atender» la pasa a En atención (sin Cobrar todavía)', (tester) async {
    final fake = server(appt());
    await open(tester, fake);

    expect(find.byKey(const ValueKey('appt-attend')), findsOneWidget);
    expect(find.byKey(const ValueKey('appt-charge')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('appt-attend')));
    await tester.pumpAndSettle();

    expect(fake.body('POST /appointments/12/status'), {'status': 'en_atencion'});
    expect(find.text('Estado actualizado: En atención.'), findsOneWidget);
    expect(find.text('Sin cobrar'), findsOneWidget, reason: 'la tarjeta marca que falta cobrar');
  });

  testWidgets('cita en atención: «Cobrar» abre el POS armado por el servidor y liga las citas', (tester) async {
    final fake = server(appt(status: 'en_atencion', label: 'En atención', unpaid: true));
    await open(tester, fake);

    expect(find.text('Atendida y sin cobrar'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('appt-charge')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('pos-notice')), findsOneWidget);
    expect(find.textContaining('Cobro de 2 citas de MARÍA LÓPEZ'), findsOneWidget);
    final quote = fake.body('POST /pos/quote');
    expect(quote['client_id'], 7);
    expect(quote['personal_id'], 14);
    expect(quote['items'], [
      {'service_id': 21, 'quantity': 1, 'unit_price': 90, 'personal_id': 14},
      {'service_id': 21, 'quantity': 1, 'unit_price': 100, 'personal_id': 14},
    ]);
    expect(quote['appointment_ids'], [12, 13]);

    await tester.tap(find.descendant(of: find.byType(FilledButton), matching: find.textContaining('Cobrar')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Cobrar').last);
    await tester.pumpAndSettle();
    expect(fake.body('POST /sales')['appointment_ids'], [12, 13]);
    expect(find.text('¡Venta cobrada!'), findsOneWidget);
  });

  testWidgets('cita cobrada: muestra la venta y no ofrece Atender ni Cobrar', (tester) async {
    await open(tester, server(appt(status: 'completada', label: 'Completada', sale: {'id': 90, 'number': 'V-000090'})));

    expect(find.text('Atendida y cobrada · venta V-000090'), findsOneWidget);
    expect(find.byKey(const ValueKey('appt-attend')), findsNothing);
    expect(find.byKey(const ValueKey('appt-charge')), findsNothing);
  });

  testWidgets('si el servidor dice que ya se cobró, se muestra el aviso en la hoja', (tester) async {
    final fake = server(appt(status: 'en_atencion', label: 'En atención', unpaid: true));
    fake.routes['GET /appointments/12/checkout'] = (_) => FakeApi.json({'code': 'not_chargeable', 'message': 'Esta cita ya se cobró en la venta V-000090.'}, status: 422);
    await open(tester, fake);

    await tester.tap(find.byKey(const ValueKey('appt-charge')));
    await tester.pumpAndSettle();
    expect(find.text('Esta cita ya se cobró en la venta V-000090.'), findsOneWidget);
  });
}
