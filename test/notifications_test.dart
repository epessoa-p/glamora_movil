import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glamora_movil/main.dart';
import 'package:glamora_movil/screens/cash_screen.dart';
import 'package:glamora_movil/screens/notifications_screen.dart';
import 'package:glamora_movil/session.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'fake_api.dart';

/// La campanita: globo con el total, avisos que llevan a su pantalla y
/// novedades que se marcan como vistas al abrir su pestaña.
void main() {
  setUpAll(() => initializeDateFormatting('es'));

  final alerts = [
    {'key': 'cash_stale', 'group': 'dinero', 'level': 'danger', 'title': 'Una caja quedó abierta', 'detail': 'Caja 1 está abierta desde el 13/12.', 'target': 'cash', 'count': 1},
    {'key': 'payables_overdue', 'group': 'dinero', 'level': 'danger', 'title': '1 cuenta por pagar vencida', 'detail': 'Saldo: Bs 850.00.', 'target': 'payables', 'count': 1},
    {'key': 'stock_low', 'group': 'stock', 'level': 'warning', 'title': '4 productos con stock bajo', 'detail': '1 agotado · Tinte', 'target': 'stock', 'count': 4},
  ];
  final updates = [
    {
      'id': 2, 'title': 'Nueva campanita de notificaciones', 'kind': 'nuevo', 'kind_label': 'Nuevo', 'link': null, 'published_at': '2026-12-14', 'unread': true,
      'body': 'Te avisa de lo que hay que atender:\n- Productos con stock bajo.\n- Citas sin cobrar.\n\nLos avisos desaparecen solos.',
    },
    {'id': 1, 'title': 'Corrección en «Activo»', 'kind': 'correccion', 'kind_label': 'Corrección', 'link': null, 'published_at': '2026-12-10', 'unread': true, 'body': 'Ahora se guarda bien.'},
  ];

  FakeApi server({List<Map<String, Object?>>? alertList, int unread = 2}) {
    final list = alertList ?? alerts;
    final me = meJson(abilities: {'dashboard': true, 'cash_view': true})..['notifications_count'] = list.length + unread;
    return FakeApi()
      ..on('GET /me', me)
      ..on('GET /auth/companies', [companyJson])
      ..on('GET /dashboard', {'date': '2026-12-14', 'currency': 'Bs', 'sections': <String, bool>{}})
      ..on('GET /cash', {'currency': 'Bs', 'registers': [], 'can': {'open': false, 'move': false, 'close': false}})
      ..on('GET /notifications', {'alerts': list, 'updates': updates, 'unread_updates': unread, 'count': list.length + unread})
      ..on('POST /notifications/seen', {'ok': true});
  }

  Future<(FakeApi, Session)> open(WidgetTester tester, {FakeApi? api}) async {
    tester.view.physicalSize = const Size(420, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final fake = api ?? server();
    final session = Session(fake.client(), MemorySessionStore()..values.addAll({'token': 't', 'company_id': '2'}));
    await tester.pumpWidget(GlamoraApp(session: session));
    await session.restore();
    await tester.pumpAndSettle();
    return (fake, session);
  }

  Finder bell() => find.byWidgetPredicate((w) => w is IconButton && (w.tooltip ?? '').startsWith('Notificaciones'));

  testWidgets('el globo muestra avisos + novedades sin leer (de /me)', (tester) async {
    await open(tester);
    expect(bell(), findsOneWidget);
    expect(find.byTooltip('Notificaciones (5)'), findsOneWidget);
    expect(find.descendant(of: bell(), matching: find.text('5')), findsOneWidget);
  });

  testWidgets('avisos: lista con detalle; los que tienen pantalla en la app llevan flecha', (tester) async {
    await open(tester);
    await tester.tap(bell());
    await tester.pumpAndSettle();
    expect(find.byType(NotificationsScreen), findsOneWidget);
    expect(find.text('Una caja quedó abierta'), findsOneWidget);
    expect(find.text('Saldo: Bs 850.00.'), findsOneWidget);
    // Caja: tiene pantalla. Cuentas por pagar: solo en la web. Stock: sin permiso de reportes.
    ListTile tile(String t) => tester.widget<ListTile>(find.widgetWithText(ListTile, t));
    expect(tile('Una caja quedó abierta').onTap, isNotNull);
    expect(tile('1 cuenta por pagar vencida').onTap, isNull);
    expect(tile('4 productos con stock bajo').onTap, isNull);
  });

  testWidgets('tocar un aviso abre la pantalla que lo resuelve', (tester) async {
    await open(tester);
    await tester.tap(bell());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Una caja quedó abierta'));
    await tester.pumpAndSettle();
    expect(find.byType(CashScreen), findsOneWidget);
  });

  testWidgets('novedades: al abrir la pestaña se marcan vistas y el globo baja', (tester) async {
    final (fake, session) = await open(tester);
    await tester.tap(bell());
    await tester.pumpAndSettle();
    expect(fake.requests.where((r) => r.url.path.endsWith('/notifications/seen')), isEmpty, reason: 'solo al mirar Novedades');
    await tester.tap(find.text('Novedades'));
    await tester.pumpAndSettle();
    expect(find.text('Nueva campanita de notificaciones'), findsOneWidget);
    expect(find.text('Productos con stock bajo.'), findsOneWidget, reason: 'las líneas «- » se muestran como viñetas');
    expect(find.text('Nuevo'), findsWidgets, reason: 'siguen resaltadas mientras se miran');
    expect(fake.requests.where((r) => r.method == 'POST' && r.url.path.endsWith('/notifications/seen')), hasLength(1));
    expect(session.notificationsCount, 3);
    Navigator.of(tester.element(find.byType(NotificationsScreen))).pop();
    await tester.pumpAndSettle();
    expect(find.byTooltip('Notificaciones (3)'), findsOneWidget);
  });

  testWidgets('sin avisos y con novedades nuevas: abre directo en Novedades', (tester) async {
    final (fake, session) = await open(tester, api: server(alertList: const []));
    await tester.tap(bell());
    await tester.pumpAndSettle();
    expect(find.text('Nueva campanita de notificaciones'), findsOneWidget);
    expect(fake.requests.where((r) => r.method == 'POST' && r.url.path.endsWith('/notifications/seen')), hasLength(1));
    expect(session.notificationsCount, 0);
    await tester.tap(find.text('Avisos'));
    await tester.pumpAndSettle();
    expect(find.text('Todo en orden: no hay nada pendiente por ahora.'), findsOneWidget);
  });

  testWidgets('sin nada pendiente: campanita sin globo', (tester) async {
    await open(tester, api: server(alertList: const [], unread: 0));
    expect(find.byTooltip('Notificaciones'), findsOneWidget);
    expect(find.descendant(of: bell(), matching: find.text('0')), findsNothing);
  });
}
