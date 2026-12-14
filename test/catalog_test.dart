import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glamora_movil/main.dart';
import 'package:glamora_movil/screens/services_screen.dart';
import 'package:glamora_movil/session.dart';
import 'package:glamora_movil/util/contact.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'fake_api.dart';

/// PNG de 1×1 para simular la foto elegida.
final _png = Uint8List.fromList(base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=='));

void main() {
  setUpAll(() => initializeDateFormatting('es'));

  final opened = <Uri>[];
  setUp(() {
    opened.clear();
    urlOpener = (uri) async {
      opened.add(uri);
      return true;
    };
    imagePicker = (source) async => XFile.fromData(_png, name: 'foto.png', mimeType: 'image/png');
  });

  Map<String, dynamic> service({String? image, bool inCatalog = true}) => {
        'id': 5, 'name': 'CORTE', 'price': 70, 'duration': 45, 'description': null, 'active': true,
        'show_in_catalog': inCatalog, 'image_url': image, 'category': null,
      };

  Future<FakeApi> start(WidgetTester tester, {String? image, Map<String, dynamic>? catalog}) async {
    final fake = FakeApi()
      ..on('GET /me', meJson(abilities: {'dashboard': true, 'services_view': true, 'services_create': true, 'services_edit': true, 'settings_edit': true}))
      ..on('GET /auth/companies', [companyJson])
      ..on('GET /dashboard', {'date': '2026-12-01', 'currency': 'Bs', 'sections': <String, bool>{}})
      ..on('GET /services', {'services': [service(image: image)], 'categories': [], 'can': {'create': true, 'edit': true, 'create_category': false}})
      ..on('PUT /services/5', {'message': 'Servicio actualizado.', 'service': service()})
      ..on('POST /services', {'message': 'Servicio creado.', 'service': {...service(), 'id': 8}}, status: 201)
      ..on('POST /services/5/image', {'message': 'Imagen actualizada.', 'service': service(image: 'https://x/a.jpg')})
      ..on('POST /services/8/image', {'message': 'Imagen actualizada.', 'service': service(image: 'https://x/b.jpg')})
      ..on('DELETE /services/5/image', {'message': 'Imagen quitada.', 'service': service()});
    if (catalog != null) fake.on('GET /catalog-settings', catalog);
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

  /// Desplaza la lista de la pantalla de arriba hasta que se ve el widget.
  Future<void> reveal(WidgetTester tester, Finder target) async {
    final list = find.descendant(of: find.byType(ListView).last, matching: find.byType(Scrollable)).first;
    await tester.scrollUntilVisible(target, 120, scrollable: list);
    await tester.pumpAndSettle();
  }

  Future<void> tapVisible(WidgetTester tester, Finder target) async {
    await reveal(tester, target);
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  testWidgets('servicio: elegir imagen, ocultarlo del catálogo y guardar sube la imagen', (tester) async {
    final fake = await start(tester);
    await openMenu(tester, 'Servicios');
    expect(find.byType(ServiceThumb), findsOneWidget);
    await tester.tap(find.text('CORTE'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Agregar imagen'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('source-gallery')));
    await tester.pumpAndSettle();
    expect(find.text('Cambiar'), findsOneWidget);

    await tapVisible(tester, find.text('Mostrar en el catálogo en línea'));
    await tapVisible(tester, find.text('Guardar cambios'));

    expect(fake.body('PUT /services/5')['show_in_catalog'], false);
    final upload = fake.last('POST /services/5/image');
    expect(upload.headers['content-type'], startsWith('multipart/form-data'));
    expect(find.text('Servicio actualizado.'), findsOneWidget);
  });

  testWidgets('servicio: quitar la imagen la borra al guardar', (tester) async {
    final fake = await start(tester, image: 'https://x/actual.jpg');
    await openMenu(tester, 'Servicios');
    await tester.tap(find.text('CORTE'));
    await tester.pumpAndSettle();
    await tapVisible(tester, find.text('Quitar'));
    expect(find.text('Quitar'), findsNothing);
    expect(find.text('Cambiar'), findsNothing);
    await tapVisible(tester, find.text('Guardar cambios'));
    expect(fake.requests.any((r) => r.method == 'DELETE' && r.url.path.endsWith('/services/5/image')), isTrue);
    expect(fake.requests.any((r) => r.method == 'POST' && r.url.path.endsWith('/image')), isFalse);
  });

  testWidgets('servicio nuevo con imagen: la sube al servicio recién creado', (tester) async {
    final fake = await start(tester);
    await openMenu(tester, 'Servicios');
    await tester.tap(find.text('Nuevo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Agregar imagen'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('source-camera')));
    await tester.pumpAndSettle();
    await reveal(tester, find.widgetWithText(TextField, 'Nombre'));
    await tester.enterText(find.widgetWithText(TextField, 'Nombre'), 'MANICURE');
    await reveal(tester, find.widgetWithText(TextField, 'Precio'));
    await tester.enterText(find.widgetWithText(TextField, 'Precio'), '90');
    await tapVisible(tester, find.text('Crear servicio'));
    expect(fake.body('POST /services')['show_in_catalog'], true);
    expect(fake.requests.any((r) => r.method == 'POST' && r.url.path.endsWith('/services/8/image')), isTrue);
  });

  testWidgets('catálogo en línea: publicar con enlace limpio y compartir por WhatsApp', (tester) async {
    final off = {
      'enabled': false, 'published': false, 'slug': null, 'suggested_slug': 'contraste', 'base_url': 'https://g.test/catalogo/',
      'whatsapp': null, 'company_phone': '70012345', 'message': null, 'url': null, 'pdf_url': null, 'qr_url': null,
      'summary': {'servicios': {'total': 4, 'without_image': 1}, 'productos': null, 'promociones': {'total': 0, 'without_image': 0}},
      'can_edit': true,
    };
    final fake = await start(tester, catalog: off);
    fake.on('PUT /catalog-settings', {
      ...off, 'message': 'Catálogo publicado.', 'enabled': true, 'published': true, 'slug': 'mi-salon',
      'url': 'https://g.test/catalogo/mi-salon', 'pdf_url': 'https://g.test/catalogo/mi-salon/pdf', 'qr_url': 'https://g.test/catalogo/mi-salon/qr.png?size=600',
    });
    await openMenu(tester, 'Configuración');
    await tester.tap(find.text('Catálogo en línea'));
    await tester.pumpAndSettle();

    expect(find.text('Aún no está publicado'), findsOneWidget);
    await reveal(tester, find.text('4 servicios'));
    expect(find.text('4 servicios'), findsOneWidget);
    expect(find.text('1 sin imagen'), findsOneWidget);
    expect(find.text('contraste'), findsOneWidget);

    await reveal(tester, find.text('Publicar catálogo'));
    await tester.tap(find.text('Publicar catálogo'));
    await reveal(tester, find.widgetWithText(TextField, 'Enlace'));
    await tester.enterText(find.widgetWithText(TextField, 'Enlace'), 'Mi Salón');
    await tester.pumpAndSettle();
    expect(find.text('mi-salon'), findsOneWidget);
    await tapVisible(tester, find.text('Guardar'));

    final body = fake.body('PUT /catalog-settings');
    expect(body['enabled'], true);
    expect(body['slug'], 'mi-salon');
    await reveal(tester, find.text('Publicado'));
    expect(find.text('Publicado'), findsOneWidget);
    expect(find.text('https://g.test/catalogo/mi-salon'), findsWidgets);

    await tapVisible(tester, find.text('Compartir por WhatsApp'));
    expect(opened.last.host, 'wa.me');
    expect(opened.last.queryParameters['text'], contains('https://g.test/catalogo/mi-salon'));
    await tapVisible(tester, find.text('PDF'));
    expect(opened.last.toString(), 'https://g.test/catalogo/mi-salon/pdf');
  });

  testWidgets('catálogo en línea: enlace repetido muestra el error del servidor', (tester) async {
    final fake = await start(tester, catalog: {
      'enabled': false, 'published': false, 'slug': null, 'suggested_slug': 'contraste', 'base_url': 'https://g.test/catalogo/',
      'whatsapp': null, 'company_phone': null, 'message': null, 'url': null, 'pdf_url': null, 'qr_url': null, 'summary': {}, 'can_edit': true,
    });
    fake.on('PUT /catalog-settings', {'message': 'Datos inválidos.', 'errors': {'slug': ['Ese enlace ya lo usa otro salón. Elige otro.']}}, status: 422);
    await openMenu(tester, 'Configuración');
    await tester.tap(find.text('Catálogo en línea'));
    await tester.pumpAndSettle();
    await tapVisible(tester, find.text('Publicar catálogo'));
    await tapVisible(tester, find.text('Guardar'));
    await reveal(tester, find.text('Ese enlace ya lo usa otro salón. Elige otro.'));
    expect(find.text('Ese enlace ya lo usa otro salón. Elige otro.'), findsOneWidget);
  });
}
