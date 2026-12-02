import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../api/api_client.dart';
import '../session.dart';
import '../theme.dart';
import '../util/contact.dart';
import '../widgets/common.dart';

/// Catálogo en línea: publicarlo, elegir su enlace y compartirlo (QR, enlace y PDF).
class CatalogOnlineScreen extends StatefulWidget {
  const CatalogOnlineScreen({super.key});

  @override
  State<CatalogOnlineScreen> createState() => _CatalogOnlineScreenState();
}

class _CatalogOnlineScreenState extends State<CatalogOnlineScreen> {
  final _slug = TextEditingController();
  final _whatsapp = TextEditingController();
  final _message = TextEditingController();
  Map<String, dynamic>? _data;
  String? _loadError;
  String? _error;
  Map<String, String> _fieldErrors = const {};
  bool _enabled = false;
  bool _saving = false;

  ApiClient get _api => context.read<Session>().api;
  bool get _canEdit => _data?['can_edit'] == true;
  bool get _published => _data?['published'] == true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _slug.dispose();
    _whatsapp.dispose();
    _message.dispose();
    super.dispose();
  }

  void _fill(Map<String, dynamic> d) {
    _data = d;
    _enabled = d['enabled'] == true;
    _slug.text = '${d['slug'] ?? d['suggested_slug'] ?? ''}';
    _whatsapp.text = '${d['whatsapp'] ?? ''}';
    _message.text = '${d['message'] ?? ''}';
  }

  Future<void> _load() async {
    setState(() => _loadError = null);
    try {
      final d = await _api.get('/catalog-settings') as Map<String, dynamic>;
      if (mounted) setState(() => _fill(d));
    } catch (e) {
      if (mounted) setState(() => _loadError = errorText(e));
    }
  }

  Future<void> _save() async {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _saving = true;
      _error = null;
      _fieldErrors = const {};
    });
    try {
      final d = await _api.put('/catalog-settings', {
        'enabled': _enabled,
        'slug': _slug.text.trim().isEmpty ? null : _slug.text.trim(),
        'whatsapp': _whatsapp.text.trim(),
        'message': _message.text.trim(),
      }) as Map<String, dynamic>;
      if (!mounted) return;
      setState(() => _fill(d));
      showMessage(context, '${d['message']}');
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _fieldErrors = {for (final entry in e.fieldErrors.entries) entry.key: entry.value.first};
          _error = e.fieldErrors.isEmpty ? e.message : null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _open(String url, String failMessage) async {
    final ok = await urlOpener(Uri.parse(url));
    if (!ok && mounted) showMessage(context, failMessage, error: true);
  }

  /// Deja el enlace en minúsculas, sin tildes ni espacios, mientras se escribe.
  static String _cleanSlug(String v) {
    const from = 'áéíóúüñ';
    const to = 'aeiouun';
    var s = v.toLowerCase();
    for (var i = 0; i < from.length; i++) {
      s = s.replaceAll(from[i], to[i]);
    }
    return s.replaceAll(RegExp(r'[\s_]+'), '-').replaceAll(RegExp(r'[^a-z0-9-]'), '').replaceAll(RegExp(r'-{2,}'), '-');
  }

  @override
  Widget build(BuildContext context) {
    final d = _data;
    return Scaffold(
      appBar: AppBar(title: const Text('Catálogo en línea')),
      body: _loadError != null
          ? ErrorView(message: _loadError!, onRetry: _load)
          : d == null
              ? const Center(child: CircularProgressIndicator())
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
                    _published ? _shareCard(d) : _offCard(),
                    const SizedBox(height: 16),
                    _settingsCard(d),
                    const SizedBox(height: 16),
                    _summaryCard(d),
                  ]),
                ),
    );
  }

  Widget _shareCard(Map<String, dynamic> d) {
    final url = '${d['url']}';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(color: Brand.success.withValues(alpha: .12), borderRadius: BorderRadius.circular(20)),
            child: const Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.public, size: 16, color: Brand.success),
              SizedBox(width: 6),
              Text('Publicado', style: TextStyle(color: Brand.success, fontWeight: FontWeight.w800)),
            ]),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: Brand.soft)),
            child: Image.network(
              '${d['qr_url']}',
              key: ValueKey(d['qr_url']),
              width: 200,
              height: 200,
              errorBuilder: (_, _, _) => const SizedBox(width: 200, height: 200, child: Icon(Icons.qr_code_2, size: 120, color: Brand.primary)),
            ),
          ),
          const SizedBox(height: 6),
          Text('Tus clientes lo escanean con la cámara del celular', style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 12.5)),
          const SizedBox(height: 12),
          Material(
            color: Brand.soft.withValues(alpha: .35),
            borderRadius: BorderRadius.circular(12),
            child: ListTile(
              dense: true,
              title: Text(url, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
              trailing: IconButton(
                tooltip: 'Copiar enlace',
                icon: const Icon(Icons.copy_outlined),
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: url));
                  if (mounted) showMessage(context, 'Enlace copiado.');
                },
              ),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFF1FAE5B)),
              onPressed: () => _open('https://wa.me/?text=${Uri.encodeComponent('Mira nuestro catálogo: $url')}', 'No se pudo abrir WhatsApp.'),
              icon: const Icon(Icons.chat_outlined),
              label: const Text('Compartir por WhatsApp'),
            ),
          ),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: OutlinedButton.icon(onPressed: () => _open(url, 'No se pudo abrir el catálogo.'), icon: const Icon(Icons.open_in_new), label: const Text('Ver'))),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => _open('${d['pdf_url']}', 'No se pudo abrir el PDF.'),
                icon: const Icon(Icons.picture_as_pdf_outlined),
                label: const Text('PDF'),
              ),
            ),
          ]),
        ]),
      ),
    );
  }

  Widget _offCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        child: Column(children: [
          Icon(Icons.qr_code_scanner, size: 56, color: Brand.primary.withValues(alpha: .6)),
          const SizedBox(height: 8),
          const Text('Aún no está publicado', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          const SizedBox(height: 4),
          Text(
            _canEdit
                ? 'Activa «Publicar catálogo», revisa el enlace y guarda. Aquí aparecerán el QR, el enlace y el PDF para compartir.'
                : 'Pide a quien administra el salón que lo publique.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
        ]),
      ),
    );
  }

  Widget _settingsCard(Map<String, dynamic> d) {
    final enabled = _canEdit && !_saving;
    final phone = d['company_phone'] as String?;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _enabled,
            title: const Text('Publicar catálogo', style: TextStyle(fontWeight: FontWeight.w800)),
            subtitle: const Text('Cualquier persona con el enlace o el QR podrá verlo'),
            onChanged: enabled ? (v) => setState(() => _enabled = v) : null,
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _slug,
            enabled: enabled,
            autocorrect: false,
            keyboardType: TextInputType.url,
            inputFormatters: [TextInputFormatter.withFunction((old, value) {
              final cleaned = _cleanSlug(value.text);
              return TextEditingValue(text: cleaned, selection: TextSelection.collapsed(offset: cleaned.length));
            })],
            decoration: InputDecoration(
              labelText: 'Enlace',
              helperText: '${d['base_url']}${_slug.text.isEmpty ? 'mi-salon' : _slug.text}',
              helperMaxLines: 2,
              errorText: _fieldErrors['slug'],
              errorMaxLines: 3,
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _whatsapp,
            enabled: enabled,
            keyboardType: TextInputType.phone,
            decoration: InputDecoration(
              labelText: 'WhatsApp para consultas',
              hintText: phone ?? 'Ej: 70012345',
              helperText: phone != null ? 'Vacío = se usa el teléfono de la empresa ($phone)' : 'Vacío = sin botones de WhatsApp',
              helperMaxLines: 2,
              errorText: _fieldErrors['whatsapp'],
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _message,
            enabled: enabled,
            maxLength: 255,
            maxLines: 2,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(labelText: 'Mensaje de bienvenida', hintText: 'Ej: Belleza y bienestar a tu medida', errorText: _fieldErrors['message']),
          ),
          if (_error != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(_error!, style: const TextStyle(color: Brand.danger, fontWeight: FontWeight.w600))),
          if (_canEdit)
            FilledButton.icon(
              onPressed: _saving ? null : _save,
              icon: _saving ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white)) : const Icon(Icons.check),
              label: const Text('Guardar'),
            )
          else
            Text('Solo quien puede editar las preferencias del salón puede cambiarlo.', style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 12.5)),
        ]),
      ),
    );
  }

  Widget _summaryCard(Map<String, dynamic> d) {
    final summary = (d['summary'] as Map?)?.cast<String, dynamic>() ?? const {};
    const labels = {
      'servicios': ('Servicios', Icons.content_cut),
      'productos': ('Productos', Icons.shopping_bag_outlined),
      'promociones': ('Combos y paquetes', Icons.auto_awesome_outlined),
    };
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Padding(padding: EdgeInsets.fromLTRB(16, 8, 16, 4), child: Text('Qué se muestra', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15))),
          for (final e in labels.entries)
            if (summary[e.key] is Map)
              ListTile(
                leading: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(color: Brand.soft.withValues(alpha: .5), borderRadius: BorderRadius.circular(12)),
                  child: Icon(e.value.$2, color: Brand.primary, size: 20),
                ),
                title: Text('${(summary[e.key] as Map)['total']} ${e.value.$1.toLowerCase()}'),
                subtitle: ((summary[e.key] as Map)['without_image'] as int? ?? 0) > 0
                    ? Text('${(summary[e.key] as Map)['without_image']} sin imagen', style: const TextStyle(color: Brand.warning))
                    : null,
              ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Text(
              'Aparecen los activos con «Mostrar en el catálogo en línea». La imagen de los servicios se cambia en Servicios; la de productos, combos y paquetes, desde la web.',
              style: TextStyle(color: muted, fontSize: 12.5),
            ),
          ),
        ]),
      ),
    );
  }
}
