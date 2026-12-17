import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glamora_movil/main.dart';
import 'package:glamora_movil/screens/client_detail_screen.dart';
import 'package:glamora_movil/session.dart';
import 'package:glamora_movil/util/contact.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'fake_api.dart';

/// Reportes en la app: clientes en riesgo con llamar / WhatsApp / ficha, y el
/// botón «Excel» que abre el enlace de descarga.
void main() {
  setUpAll(() => initializeDateFormatting('es'));

  final opened = <Uri>[];
  setUp(() {
    opened.clear();
    urlOpener = (uri) async {
      opened.add(uri);
      return true;
    };
  });

  const message = 'Hola Ana, hace tiempo no te vemos en CONTRASTE y te extrañamos. ¿Te reservamos un turno esta semana?';

  Map<String, dynamic> report(String type) => {
        'branches': [], 'by_branch': false, 'branch_id': null,
        'available': [{'key': 'clientes', 'label': 'Clientes'}, {'key': 'compras', 'label': 'Compras'}, {'key': 'inventario', 'label': 'Inventario'}],
        'type': type, 'from': '2026-11-01', 'to': '2026-11-30', 'currency': 'Bs',
        'exportable': type != 'inventario',
        'report': type == 'clientes'
            ? {
                'kpis': [{'label': 'En riesgo', 'value': 2, 'icon': 'bi-x', 'color': '#f59e0b'}],
                'tables': [
                  {
                    'title': 'Clientes en riesgo: frecuentes que no vienen hace más de 60 días (al día de hoy)',
                    'wide': true,
                    'head': ['Cliente', 'Teléfono', 'Visitas (último año)', 'Última visita', 'Días sin venir', 'Gastado'],
                    'rows': [
                      ['ANA PÉREZ', '70011122', 3, '25/09/2026', 80, '450.00'],
                      ['LUZ SIN FONO', '—', 2, '01/09/2026', 104, '120.00'],
                    ],
                    'contacts': [
                      {'client_id': 31, 'name': 'ANA PÉREZ', 'phone': '70011122', 'message': message, 'whatsapp': 'https://wa.me/59170011122'},
                      {'client_id': 32, 'name': 'LUZ SIN FONO', 'phone': null, 'message': 'Hola Luz', 'whatsapp': null},
                    ],
                  },
                  {'title': 'Clientes que más gastaron', 'head': ['Cliente', 'Visitas', 'Última visita', 'Total neto'], 'rows': [['ANA PÉREZ', 3, '25/09/2026', '450.00']]},
                ],
              }
            : {'kpis': [], 'tables': []},
      };

  FakeApi server({bool clientsView = true}) {
    final fake = FakeApi()
      ..on('GET /me', meJson(abilities: {'dashboard': true, 'reports': true, 'clients_view': clientsView}))
      ..on('GET /auth/companies', [companyJson])
      ..on('GET /dashboard', {'date': '2026-11-06', 'currency': 'Bs', 'sections': <String, bool>{}})
      ..on('GET /reports/export-link', {'url': 'https://test.local/reportes/excel/4?type=clientes&signature=abc', 'name': 'reporte-clientes-2026-11-01_2026-11-30.xlsx'})
      ..on('GET /clients/31', {'message': 'no importa'}, status: 500);
    fake.routes['GET /reports'] = (req) => req.url.queryParameters['meta'] == '1'
        ? FakeApi.json({'available': report('clientes')['available']})
        : FakeApi.json(report(req.url.queryParameters['type'] ?? 'clientes'));
    return fake;
  }

  Future<FakeApi> open(WidgetTester tester, {FakeApi? api}) async {
    tester.view.physicalSize = const Size(420, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final fake = api ?? server();
    final session = Session(fake.client(), MemorySessionStore()..values.addAll({'token': 't', 'company_id': '2'}));
    await tester.pumpWidget(GlamoraApp(session: session));
    await session.restore();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Menú'));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(Drawer), matching: find.text('Reportes')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Resumen por área'));
    await tester.pumpAndSettle();
    return fake;
  }

  testWidgets('clientes en riesgo: tarjetas con el detalle, sin repetir el teléfono', (tester) async {
    await open(tester);
    expect(find.widgetWithText(ListTile, 'ANA PÉREZ'), findsOneWidget);
    expect(find.text('Visitas (último año): 3 · Última visita: 25/09/2026 · Días sin venir: 80 · Gastado: 450.00'), findsOneWidget);
    // La tabla normal sigue como tabla.
    expect(find.text('Clientes que más gastaron'), findsOneWidget);
    expect(find.byIcon(Icons.chat_outlined), findsOneWidget, reason: 'solo quien tiene teléfono muestra WhatsApp');
  });

  testWidgets('tocar un cliente: mensaje listo, WhatsApp y llamar', (tester) async {
    await open(tester);
    await tester.tap(find.widgetWithText(ListTile, 'ANA PÉREZ'));
    await tester.pumpAndSettle();
    expect(find.text(message), findsOneWidget);
    await tester.tap(find.text('WhatsApp'));
    await tester.pumpAndSettle();
    expect(opened.single.host, 'wa.me');
    expect(opened.single.path, '/59170011122');
    expect(opened.single.queryParameters['text'], message);
    await tester.tap(find.text('Llamar'));
    await tester.pumpAndSettle();
    expect(opened.last.toString(), 'tel:70011122');
  });

  testWidgets('cliente sin teléfono: lo dice y no ofrece WhatsApp', (tester) async {
    await open(tester);
    await tester.tap(find.widgetWithText(ListTile, 'LUZ SIN FONO'));
    await tester.pumpAndSettle();
    expect(find.text('Sin teléfono registrado'), findsOneWidget);
    expect(find.text('WhatsApp'), findsNothing);
    expect(find.text('Ver ficha del cliente'), findsOneWidget);
  });

  testWidgets('ver ficha del cliente abre su pantalla', (tester) async {
    await open(tester);
    await tester.tap(find.widgetWithText(ListTile, 'ANA PÉREZ'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ver ficha del cliente'));
    await tester.pumpAndSettle();
    expect(find.byType(ClientDetailScreen), findsOneWidget);
  });

  testWidgets('sin permiso de clientes: no ofrece la ficha', (tester) async {
    await open(tester, api: server(clientsView: false));
    await tester.tap(find.widgetWithText(ListTile, 'ANA PÉREZ'));
    await tester.pumpAndSettle();
    expect(find.text('WhatsApp'), findsOneWidget);
    expect(find.text('Ver ficha del cliente'), findsNothing);
  });

  testWidgets('Excel: pide el enlace con el período y lo abre en el navegador', (tester) async {
    final fake = await open(tester);
    await tester.tap(find.byTooltip('Bajar a Excel'));
    await tester.pumpAndSettle();
    final q = fake.last('GET /reports/export-link').url.queryParameters;
    expect(q['type'], 'clientes');
    expect(q['from'], isNotNull);
    expect(q['to'], isNotNull);
    expect(opened.single.toString(), contains('/reportes/excel/4'));
    expect(find.textContaining('reporte-clientes-2026-11-01_2026-11-30.xlsx'), findsOneWidget);
  });

  testWidgets('Excel: no se ofrece en reportes que no se exportan', (tester) async {
    await open(tester);
    expect(find.byTooltip('Bajar a Excel'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Compras'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Bajar a Excel'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Inventario'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Bajar a Excel'), findsNothing);
  });

  testWidgets('Excel: si el servidor lo rechaza, muestra el motivo', (tester) async {
    final fake = server()..on('GET /reports/export-link', {'message': 'Este reporte no se puede bajar a Excel.'}, status: 403);
    await open(tester, api: fake);
    await tester.tap(find.byTooltip('Bajar a Excel'));
    await tester.pumpAndSettle();
    expect(opened, isEmpty);
    expect(find.text('Este reporte no se puede bajar a Excel.'), findsOneWidget);
  });
}
