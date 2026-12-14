import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glamora_movil/main.dart';
import 'package:glamora_movil/session.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'fake_api.dart';

void main() {
  setUpAll(() => initializeDateFormatting('es'));

  Map<String, dynamic> manual() => {
        'modules': [
          {'key': 'inicio', 'label': 'Primeros pasos', 'icon': 'bi-rocket-takeoff', 'color': '#A85585', 'count': 1},
          {'key': 'agenda', 'label': 'Agenda', 'icon': 'bi-calendar3', 'color': '#6366f1', 'count': 1},
          {'key': 'ventas', 'label': 'Ventas', 'icon': 'bi-cart3', 'color': '#14b8a6', 'count': 2},
        ],
        'articles': [
          {
            'id': 'inicio-asistencia', 'module': 'inicio', 'title': 'Marcar mi entrada y salida', 'summary': 'Registra tu llegada.',
            'keywords': 'asistencia', 'platforms': ['web', 'app'],
            'web': {'where': 'Barra superior', 'steps': ['Pulsa «Marcar entrada».']},
            'app': {'where': 'Pestaña Asistencia', 'steps': ['Toca «Marcar entrada» al llegar.', 'Toca «Marcar salida» al irte.']},
            'tips': ['La tardanza se calcula contra tu horario.'],
          },
          {
            'id': 'agenda-nueva-cita', 'module': 'agenda', 'title': 'Agendar una cita', 'summary': 'Crea una cita en segundos.',
            'keywords': 'cita reservar', 'platforms': ['web', 'app'],
            'web': {'where': 'Agenda › Calendario', 'steps': ['Pulsa «Nueva Cita».']},
            'app': {'where': 'Pestaña Agenda › botón +', 'steps': ['Toca + para crear una cita.']},
          },
          {
            'id': 'ventas-cobrar', 'module': 'ventas', 'title': 'Cobrar en el Punto de Venta', 'summary': 'Agregar y cobrar.',
            'keywords': 'pos cobrar', 'platforms': ['web', 'app'],
            'web': {'where': 'Ventas › Punto de Venta', 'steps': ['Busca con la tecla /.']},
            'app': {'where': 'Menú › Cobrar', 'steps': ['Elige la caja y agrega servicios.']},
          },
          {
            'id': 'ventas-credito', 'module': 'ventas', 'title': 'Vender a crédito', 'summary': 'El cliente paga después.',
            'keywords': 'crédito fiado', 'platforms': ['web'],
            'web': {'where': 'Punto de Venta › Venta a crédito', 'steps': ['Activa «Venta a crédito».']},
          },
        ],
      };

  Future<FakeApi> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(420, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final fake = FakeApi()
      ..on('GET /me', meJson(abilities: {'agenda_own': true, 'attendance': true}))
      ..on('GET /auth/companies', [companyJson])
      ..on('GET /manual', manual());
    final session = Session(fake.client(), MemorySessionStore()..values.addAll({'token': 't', 'company_id': '2'}));
    await tester.pumpWidget(GlamoraApp(session: session));
    await session.restore();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.byTooltip('Menú'));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(Drawer), matching: find.text('Manual de uso')));
    await tester.pumpAndSettle();
    return fake;
  }

  testWidgets('manual: temas del usuario agrupados por módulo, con filtros', (tester) async {
    final fake = await open(tester);
    expect(fake.requests.any((r) => r.url.path.endsWith('/manual')), isTrue);
    expect(find.widgetWithText(AppBar, 'Manual de uso'), findsOneWidget);
    expect(find.textContaining('4 temas'), findsOneWidget);
    expect(find.text('Marcar mi entrada y salida'), findsOneWidget);
    expect(find.text('Agendar una cita'), findsOneWidget);

    // Módulo: solo Ventas.
    await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'Ventas 2'));
    await tester.tap(find.widgetWithText(ChoiceChip, 'Ventas 2'));
    await tester.pumpAndSettle();
    expect(find.text('Agendar una cita'), findsNothing);
    expect(find.text('Cobrar en el Punto de Venta'), findsOneWidget);
    expect(find.text('2 temas encontrados'), findsOneWidget);

    // Búsqueda sin tildes dentro de todos los temas.
    await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'Todos 4'));
    await tester.tap(find.widgetWithText(ChoiceChip, 'Todos 4'));
    await tester.enterText(find.byKey(const Key('manual-search')), 'credito');
    await tester.pumpAndSettle();
    expect(find.text('1 tema encontrado'), findsOneWidget);
    expect(find.text('Vender a crédito'), findsOneWidget);
    // Solo existe en la web: en «En la app» lo avisa (se abre solo porque es el único resultado).
    expect(find.byKey(const Key('manual-other-platform')), findsOneWidget);
    expect(find.text('Esto se hace en la web.'), findsOneWidget);

    await tester.tap(find.text('En la web'));
    await tester.pumpAndSettle();
    expect(find.text('Activa «Venta a crédito».'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('manual-search')), 'zzz');
    await tester.pumpAndSettle();
    expect(find.textContaining('No encontramos temas'), findsOneWidget);
  });

  testWidgets('manual: abrir un tema muestra dónde, pasos numerados y consejos', (tester) async {
    await open(tester);
    await tester.tap(find.text('Marcar mi entrada y salida'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Pestaña Asistencia'), findsOneWidget);
    expect(find.text('Toca «Marcar salida» al irte.'), findsOneWidget);
    expect(find.text('2'), findsWidgets);
    expect(find.text('La tardanza se calcula contra tu horario.'), findsOneWidget);
  });
}
