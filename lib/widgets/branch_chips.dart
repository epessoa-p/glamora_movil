import 'package:flutter/material.dart';

/// Filtro «Sucursal»: «Todas» y una ficha por sucursal. No se muestra si el
/// salón tiene una sola (el servidor manda la lista vacía). Quien tiene la
/// sucursal fija (sin «Ver todas las sucursales») ve solo la suya, con candado.
class BranchChips extends StatelessWidget {
  const BranchChips({super.key, required this.branches, required this.selected, required this.onSelected, this.padding = const EdgeInsets.symmetric(horizontal: 12)});

  /// Lo que manda el servidor en `branches`: [{id, name, active}].
  final List<Map<String, dynamic>> branches;
  final int? selected;
  final ValueChanged<int?> onSelected;
  final EdgeInsetsGeometry padding;

  static List<Map<String, dynamic>> parse(dynamic v) => ((v as List?) ?? const []).cast<Map<String, dynamic>>();

  /// La sucursal fija del usuario (el servidor manda solo la suya, con locked).
  static bool isLocked(List<Map<String, dynamic>> branches) => branches.length == 1 && branches.first['locked'] == true;

  /// Si hay algo que mostrar: varias sucursales, o la fija.
  static bool visible(List<Map<String, dynamic>> branches) => branches.length > 1 || isLocked(branches);

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    if (isLocked(branches)) {
      return Padding(
        key: const Key('branch-locked'),
        padding: padding.add(const EdgeInsets.symmetric(vertical: 6)),
        child: Row(children: [
          Icon(Icons.storefront_outlined, size: 20, color: muted),
          const SizedBox(width: 8),
          Chip(avatar: const Icon(Icons.lock, size: 16), label: Text('${branches.first['name']}')),
          const SizedBox(width: 8),
          Expanded(child: Text('Tu usuario solo ve esta sucursal.', style: TextStyle(color: muted, fontSize: 12))),
        ]),
      );
    }
    if (branches.length < 2) return const SizedBox.shrink();

    return SizedBox(
      key: const Key('branch-chips'),
      height: 48,
      child: ListView(scrollDirection: Axis.horizontal, padding: padding, children: [
        Padding(
          padding: const EdgeInsets.only(right: 6),
          child: Center(child: Icon(Icons.storefront_outlined, size: 20, color: muted)),
        ),
        Padding(
          padding: const EdgeInsets.all(4),
          child: ChoiceChip(label: const Text('Todas'), selected: selected == null, onSelected: (_) => onSelected(null)),
        ),
        for (final b in branches)
          Padding(
            padding: const EdgeInsets.all(4),
            child: ChoiceChip(
              label: Text(b['active'] == false ? '${b['name']} (inactiva)' : '${b['name']}'),
              selected: selected == b['id'],
              onSelected: (_) => onSelected(b['id'] as int),
            ),
          ),
      ]),
    );
  }
}

/// Aviso para los reportes que no se separan por sucursal.
class WholeSalonNote extends StatelessWidget {
  const WholeSalonNote({super.key, this.padding = const EdgeInsets.fromLTRB(16, 4, 16, 4)});

  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Padding(
      padding: padding,
      child: Row(children: [
        Icon(Icons.storefront_outlined, size: 16, color: muted),
        const SizedBox(width: 6),
        Expanded(child: Text('Este reporte es de todo el salón: no se separa por sucursal.', style: TextStyle(color: muted, fontSize: 12))),
      ]),
    );
  }
}
