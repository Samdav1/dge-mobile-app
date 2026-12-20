import 'dart:math' as math;
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/widgets/button_loading_label.dart';
import '../../../core/widgets/dge_app_bar.dart';

final listingImagePickerProvider =
    Provider<Future<XFile?> Function(List<XTypeGroup>)>(
      (_) =>
          (groups) => openFile(acceptedTypeGroups: groups),
    );

typedef ListingImageSelection = ({String filename, Uint8List bytes});

class ListingImageField extends StatelessWidget {
  const ListingImageField({
    required this.chooseLabel,
    required this.previewLabel,
    required this.selection,
    required this.picking,
    required this.onPick,
    required this.onRemove,
    this.hint,
    super.key,
  });

  final String chooseLabel;
  final String previewLabel;
  final ListingImageSelection? selection;
  final bool picking;
  final VoidCallback? onPick;
  final VoidCallback? onRemove;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final image = selection;
    if (image == null) {
      return CustomPaint(
        foregroundPainter: const _ImageUploadBorder(),
        child: TextButton(
          onPressed: onPick,
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 12),
            minimumSize: const Size(0, 126),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 6,
            children: [
              CircleAvatar(
                backgroundColor: dgeGold.withValues(alpha: .12),
                foregroundColor: dgeGold,
                child: const Icon(Icons.file_upload_outlined),
              ),
              ButtonLoadingLabel(
                label: chooseLabel,
                loading: picking,
                filled: false,
              ),
              if (hint case final text?)
                Text(
                  text,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall,
                ),
            ],
          ),
        ),
      );
    }

    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        border: Border.all(color: theme.colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
            child: ColoredBox(
              color: theme.colorScheme.surfaceContainerLow,
              child: Image(
                image: ResizeImage(
                  MemoryImage(image.bytes),
                  width: 720,
                  height: 480,
                  policy: ResizeImagePolicy.fit,
                ),
                height: 156,
                width: double.infinity,
                fit: BoxFit.contain,
                semanticLabel: previewLabel,
                errorBuilder: (_, _, _) => const SizedBox(
                  height: 156,
                  child: Center(child: Text('Image preview unavailable')),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Text(
              image.filename,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall,
            ),
          ),
          Wrap(
            alignment: WrapAlignment.center,
            children: [
              TextButton(
                onPressed: onPick,
                child: ButtonLoadingLabel(
                  label: 'Replace image',
                  loading: picking,
                  filled: false,
                ),
              ),
              TextButton(
                onPressed: onRemove,
                child: const Text('Remove image'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ImageUploadBorder extends CustomPainter {
  const _ImageUploadBorder();

  @override
  void paint(Canvas canvas, Size size) {
    final outline = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          (Offset.zero & size).deflate(1),
          const Radius.circular(12),
        ),
      );
    final paint = Paint()
      ..color = dgeGold
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    for (final metric in outline.computeMetrics()) {
      for (var distance = 0.0; distance < metric.length; distance += 9) {
        canvas.drawPath(
          metric.extractPath(distance, math.min(distance + 5, metric.length)),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_ImageUploadBorder oldDelegate) => false;
}
