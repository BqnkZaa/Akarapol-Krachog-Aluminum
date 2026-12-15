import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../screens/theme_tokens.dart';

/// Controller for [SignaturePadWidget] that tracks finger/stylus strokes and
/// exports them as a compact transparent PNG data URL (`data:image/png;base64,...`).
class SignaturePadController extends ChangeNotifier {
  final List<List<Offset>> _strokes = [];
  String _initialDataUrl;
  bool _clearedInitial = false;
  Size _lastCanvasSize = const Size(360, 130);

  SignaturePadController({String initialDataUrl = ''})
      : _initialDataUrl = initialDataUrl.trim();

  String get initialDataUrl => _clearedInitial ? '' : _initialDataUrl;

  bool get hasDrawing => _strokes.isNotEmpty;

  bool get hasAnySignature => hasDrawing || initialDataUrl.isNotEmpty;

  void setCanvasSize(Size size) {
    if (size.width > 10 && size.height > 10) {
      _lastCanvasSize = size;
    }
  }

  void startStroke(Offset p) {
    _clearedInitial = true;
    _strokes.add([p]);
    notifyListeners();
  }

  void appendPoint(Offset p) {
    if (_strokes.isEmpty) {
      _strokes.add([p]);
    } else {
      _strokes.last.add(p);
    }
    notifyListeners();
  }

  void clear() {
    _strokes.clear();
    _clearedInitial = true;
    _initialDataUrl = '';
    notifyListeners();
  }

  /// Exports the current signature as a compact `360x130` PNG data URL.
  /// Returns the preserved `initialDataUrl` if user did not draw or clear.
  Future<String> exportDataUrl() async {
    if (_strokes.isEmpty) {
      return initialDataUrl;
    }
    const int outW = 360;
    const int outH = 130;
    final double srcW = _lastCanvasSize.width > 1 ? _lastCanvasSize.width : outW.toDouble();
    final double srcH = _lastCanvasSize.height > 1 ? _lastCanvasSize.height : outH.toDouble();
    final double scaleX = outW / srcW;
    final double scaleY = outH / srcH;

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
      recorder,
      Rect.fromLTWH(0, 0, outW.toDouble(), outH.toDouble()),
    );
    final paint = Paint()
      ..color = const Color(0xFF0F172A)
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    for (final stroke in _strokes) {
      if (stroke.isEmpty) continue;
      if (stroke.length == 1) {
        final p = Offset(stroke.first.dx * scaleX, stroke.first.dy * scaleY);
        canvas.drawCircle(p, 1.4, paint..style = PaintingStyle.fill);
        paint.style = PaintingStyle.stroke;
      } else {
        final path = Path()
          ..moveTo(stroke.first.dx * scaleX, stroke.first.dy * scaleY);
        for (int i = 1; i < stroke.length; i++) {
          path.lineTo(stroke[i].dx * scaleX, stroke[i].dy * scaleY);
        }
        canvas.drawPath(path, paint);
      }
    }

    final picture = recorder.endRecording();
    final image = await picture.toImage(outW, outH);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (byteData == null) return '';
    final bytes = byteData.buffer.asUint8List();
    return 'data:image/png;base64,${base64Encode(bytes)}';
  }
}

Uint8List? decodeSignatureDataUrl(String? raw) {
  if (raw == null) return null;
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  final comma = trimmed.indexOf(',');
  if (comma < 0 || !trimmed.startsWith('data:image/')) return null;
  try {
    return base64Decode(trimmed.substring(comma + 1));
  } catch (_) {
    return null;
  }
}

class SignaturePadWidget extends StatelessWidget {
  final String label;
  final String? sublabel;
  final SignaturePadController controller;
  final double height;

  const SignaturePadWidget({
    super.key,
    required this.label,
    this.sublabel,
    required this.controller,
    this.height = 115,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final existingBytes = !controller.hasDrawing
            ? decodeSignatureDataUrl(controller.initialDataUrl)
            : null;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.draw_outlined, size: 15, color: Color(0xFFB45309)),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    sublabel != null && sublabel!.trim().isNotEmpty
                        ? '$label ($sublabel)'
                        : label,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: ToolkitColors.slateDark,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (controller.hasAnySignature)
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      foregroundColor: const Color(0xFFDC2626),
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    ),
                    onPressed: controller.clear,
                    icon: const Icon(Icons.cleaning_services_outlined, size: 14),
                    label: const Text('ล้าง', style: TextStyle(fontSize: 11.5)),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Container(
              height: height,
              width: double.infinity,
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(11),
                border: Border.all(
                  color: controller.hasAnySignature
                      ? const Color(0xFFD97706)
                      : const Color(0xFFCBD5E1),
                  width: 1.2,
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: LayoutBuilder(
                  builder: (ctx, constraints) {
                    controller.setCanvasSize(
                      Size(constraints.maxWidth, constraints.maxHeight),
                    );
                    return GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onPanDown: (details) =>
                          controller.startStroke(details.localPosition),
                      onPanUpdate: (details) =>
                          controller.appendPoint(details.localPosition),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (existingBytes != null)
                            Padding(
                              padding: const EdgeInsets.all(6),
                              child: Image.memory(
                                existingBytes,
                                fit: BoxFit.contain,
                              ),
                            )
                          else if (!controller.hasDrawing)
                            const Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    'เซ็นลายเซ็นที่นี่ด้วยนิ้วหรือปากกา',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: Color(0xFF94A3B8),
                                    ),
                                  ),
                                  SizedBox(height: 2),
                                  Text(
                                    '(ไม่บังคับ — เว้นว่างเพื่อเซ็นปากกาบนกระดาษได้)',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      color: Color(0xFF94A3B8),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          CustomPaint(
                            painter: _SignaturePainter(controller._strokes),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _SignaturePainter extends CustomPainter {
  final List<List<Offset>> strokes;
  _SignaturePainter(this.strokes);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFF0F172A)
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    for (final stroke in strokes) {
      if (stroke.isEmpty) continue;
      if (stroke.length == 1) {
        canvas.drawCircle(
          stroke.first,
          1.3,
          paint..style = PaintingStyle.fill,
        );
        paint.style = PaintingStyle.stroke;
      } else {
        final path = Path()..moveTo(stroke.first.dx, stroke.first.dy);
        for (int i = 1; i < stroke.length; i++) {
          path.lineTo(stroke[i].dx, stroke[i].dy);
        }
        canvas.drawPath(path, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _SignaturePainter oldDelegate) => true;
}
