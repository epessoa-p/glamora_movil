import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../theme.dart';

/// Hoja para elegir de dónde sale una imagen: tomar una foto o elegirla de la
/// galería. Dos botones grandes, fáciles de tocar. Devuelve null si se cierra.
Future<ImageSource?> chooseImageSource(BuildContext context, {String title = 'Agregar imagen'}) {
  return showModalBottomSheet<ImageSource>(
    context: context,
    showDragHandle: true,
    builder: (context) {
      Widget option(IconData icon, String label, String hint, ImageSource source, Key key) => Expanded(
            child: InkWell(
              key: key,
              borderRadius: BorderRadius.circular(16),
              onTap: () => Navigator.pop(context, source),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 12),
                decoration: BoxDecoration(
                  color: Brand.primary.withValues(alpha: .07),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Brand.primary.withValues(alpha: .25)),
                ),
                child: Column(children: [
                  CircleAvatar(radius: 26, backgroundColor: Brand.primary, child: Icon(icon, color: Colors.white, size: 26)),
                  const SizedBox(height: 10),
                  Text(label, style: const TextStyle(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 2),
                  Text(hint, textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                ]),
              ),
            ),
          );

      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            const SizedBox(height: 14),
            Row(children: [
              option(Icons.photo_camera, 'Tomar foto', 'Con la cámara', ImageSource.camera, const Key('source-camera')),
              const SizedBox(width: 12),
              option(Icons.photo_library, 'Galería', 'Una foto guardada', ImageSource.gallery, const Key('source-gallery')),
            ]),
          ]),
        ),
      );
    },
  );
}
