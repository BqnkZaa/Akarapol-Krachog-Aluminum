import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import '../data/alupro_image_registry.dart';
import '../data/app_database.dart';
import '../engine/quotation_spec_formatter.dart';
import 'theme_tokens.dart';

Widget buildAssetOrFileImage(
  String path, {
  BoxFit fit = BoxFit.contain,
  FilterQuality filterQuality = FilterQuality.medium,
  int? cacheWidth,
  Widget Function(BuildContext, Object, StackTrace?)? errorBuilder,
}) {
  final clean = path.trim();
  final int? safeCacheW =
      (cacheWidth != null && cacheWidth > 0) ? cacheWidth : null;
  if (clean.startsWith('assets/')) {
    return Image.asset(
      clean,
      fit: fit,
      filterQuality: filterQuality,
      cacheWidth: safeCacheW,
      errorBuilder: errorBuilder,
    );
  }
  if (clean.startsWith('/assets/')) {
    return Image.asset(
      clean.substring(1),
      fit: fit,
      filterQuality: filterQuality,
      cacheWidth: safeCacheW,
      errorBuilder: errorBuilder,
    );
  }
  if (clean.startsWith('data:image/') && clean.contains(';base64,')) {
    try {
      final b64 = clean.substring(clean.indexOf(';base64,') + 8);
      final bytes = base64Decode(b64);
      return Image.memory(
        bytes,
        fit: fit,
        filterQuality: filterQuality,
        cacheWidth: safeCacheW,
        errorBuilder: errorBuilder,
      );
    } catch (e, st) {
      if (errorBuilder != null) {
        return Builder(builder: (ctx) => errorBuilder(ctx, e, st));
      }
      return const SizedBox.shrink();
    }
  }
  if (clean.startsWith('https://') || clean.startsWith('http://')) {
    return Image.network(
      clean,
      fit: fit,
      filterQuality: filterQuality,
      cacheWidth: safeCacheW,
      errorBuilder: errorBuilder,
    );
  }
  return Image.file(
    File(clean),
    fit: fit,
    filterQuality: filterQuality,
    cacheWidth: safeCacheW,
    errorBuilder: errorBuilder,
  );
}

void showAluproImageZoomDialog(
  BuildContext context, {
  required String assetPath,
  required String title,
  String? subtitle,
}) {
  showDialog<void>(
    context: context,
    builder: (ctx) => _AluproImageZoomDialog(
      assetPath: assetPath,
      title: title,
      subtitle: subtitle,
    ),
  );
}

class _AluproImageZoomDialog extends StatefulWidget {
  final String assetPath;
  final String title;
  final String? subtitle;

  const _AluproImageZoomDialog({
    required this.assetPath,
    required this.title,
    this.subtitle,
  });

  @override
  State<_AluproImageZoomDialog> createState() => _AluproImageZoomDialogState();
}

class _AluproImageZoomDialogState extends State<_AluproImageZoomDialog> {
  final TransformationController _txCtrl = TransformationController();
  double _scale = 1.0;

  @override
  void initState() {
    super.initState();
    _txCtrl.addListener(_onTransformChanged);
  }

  void _onTransformChanged() {
    final next = _txCtrl.value.getMaxScaleOnAxis().clamp(1.0, 5.0);
    if ((next - _scale).abs() > 0.01 && mounted) {
      setState(() => _scale = next);
    }
  }

  void _applyZoom(double targetScale) {
    final clamped = targetScale.clamp(1.0, 5.0);
    if (clamped <= 1.01) {
      _txCtrl.value = Matrix4.identity();
    } else {
      _txCtrl.value = Matrix4.diagonal3Values(clamped, clamped, 1.0);
    }
  }

  @override
  void dispose() {
    _txCtrl.removeListener(_onTransformChanged);
    _txCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final screenSize = MediaQuery.sizeOf(context);
    final maxCanvasH = math.max(220.0, math.min(540.0, screenSize.height * 0.62));

    return Dialog(
      key: const ValueKey('alupro_image_zoom_dialog'),
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 620,
          maxHeight: screenSize.height * 0.88,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: ToolkitColors.slateDark,
                          ),
                        ),
                        if (widget.subtitle != null &&
                            widget.subtitle!.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            widget.subtitle!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              color: ToolkitColors.slateMuted,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('zoom_dialog_btn_close'),
                    visualDensity: VisualDensity.compact,
                    tooltip: 'ปิด',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(
                      Icons.close_rounded,
                      color: ToolkitColors.slateMuted,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Flexible(
                child: Container(
                  constraints: BoxConstraints(
                    minHeight: 180,
                    maxHeight: maxCanvasH,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: ToolkitColors.cardBorder),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(11),
                    child: GestureDetector(
                      onDoubleTap: () =>
                          _applyZoom(_scale > 1.15 ? 1.0 : 2.5),
                      child: InteractiveViewer(
                        transformationController: _txCtrl,
                        minScale: 1.0,
                        maxScale: 5.0,
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Center(
                            child: buildAssetOrFileImage(
                              widget.assetPath,
                              fit: BoxFit.contain,
                              filterQuality: FilterQuality.high,
                              errorBuilder: (_, _, _) => const Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.image_not_supported_outlined,
                                    size: 40,
                                    color: ToolkitColors.slateMuted,
                                  ),
                                  SizedBox(height: 8),
                                  Text(
                                    'ไม่พบไฟล์รูปภาพ',
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: ToolkitColors.slateMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 6,
                children: [
                  const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.pinch_outlined,
                        size: 15,
                        color: ToolkitColors.slateMuted,
                      ),
                      SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          'ถ่างสองนิ้ว หรือแตะ 2 ครั้งเพื่อขยายรูป',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: ToolkitColors.slateMuted,
                          ),
                        ),
                      ),
                    ],
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        key: const ValueKey('zoom_dialog_btn_out'),
                        visualDensity: VisualDensity.compact,
                        constraints: const BoxConstraints(
                          minWidth: 32,
                          minHeight: 32,
                        ),
                        padding: EdgeInsets.zero,
                        tooltip: 'ซูมออก',
                        onPressed:
                            _scale <= 1.01 ? null : () => _applyZoom(_scale - 0.5),
                        icon: const Icon(Icons.remove_circle_outline_rounded,
                            size: 20),
                      ),
                      InkWell(
                        key: const ValueKey('zoom_dialog_btn_reset'),
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => _applyZoom(1.0),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: ToolkitColors.bgScaffold,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: ToolkitColors.cardBorder),
                          ),
                          child: Text(
                            '${(_scale * 100).round()}%',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: ToolkitColors.slateDark,
                            ),
                          ),
                        ),
                      ),
                      IconButton(
                        key: const ValueKey('zoom_dialog_btn_in'),
                        visualDensity: VisualDensity.compact,
                        constraints: const BoxConstraints(
                          minWidth: 32,
                          minHeight: 32,
                        ),
                        padding: EdgeInsets.zero,
                        tooltip: 'ซูมเข้า',
                        onPressed:
                            _scale >= 4.99 ? null : () => _applyZoom(_scale + 0.5),
                        icon:
                            const Icon(Icons.add_circle_outline_rounded, size: 20),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class AluproThumbnail extends StatelessWidget {
  final String? assetPath;
  final double width;
  final double height;
  final double borderRadius;
  final EdgeInsetsGeometry padding;
  final String? zoomTitle;
  final String? zoomSubtitle;
  final bool enableTapToZoom;
  final bool showZoomBadge;
  final double opacity;

  const AluproThumbnail({
    super.key,
    required this.assetPath,
    required this.width,
    required this.height,
    this.borderRadius = 9,
    this.padding = const EdgeInsets.all(3),
    this.zoomTitle,
    this.zoomSubtitle,
    this.enableTapToZoom = true,
    this.showZoomBadge = false,
    this.opacity = 1.0,
  });

  @override
  Widget build(BuildContext context) {
    final path = assetPath;
    if (path == null || path.isEmpty) {
      return const SizedBox.shrink();
    }

    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 2.0;
    final int? thumbCacheWidth = (width.isFinite && width > 0 && width <= 200)
        ? (width * dpr).round().clamp(96, 480)
        : null;

    Widget box = Container(
      width: width,
      height: height,
      padding: padding,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(color: ToolkitColors.cardBorder),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Opacity(
            opacity: opacity,
            child: buildAssetOrFileImage(
              path,
              fit: BoxFit.contain,
              filterQuality: FilterQuality.medium,
              cacheWidth: thumbCacheWidth,
              errorBuilder: (_, _, _) => const Icon(
                Icons.image_not_supported_outlined,
                size: 18,
                color: ToolkitColors.slateMuted,
              ),
            ),
          ),
          if (showZoomBadge)
            Positioned(
              right: 2,
              bottom: 2,
              child: Container(
                padding: const EdgeInsets.all(2.5),
                decoration: BoxDecoration(
                  color: ToolkitColors.deepNavy.withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(5),
                ),
                child: const Icon(
                  Icons.zoom_in_rounded,
                  size: 12,
                  color: Colors.white,
                ),
              ),
            ),
        ],
      ),
    );

    if (!enableTapToZoom) {
      return box;
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => showAluproImageZoomDialog(
        context,
        assetPath: path,
        title: zoomTitle ?? 'รายละเอียดรูปภาพ',
        subtitle: zoomSubtitle,
      ),
      child: box,
    );
  }
}

class BrandLogoPlate extends StatelessWidget {
  final String? assetPath;
  final double width;
  final double height;
  final bool enabled;

  const BrandLogoPlate({
    super.key,
    required this.assetPath,
    this.width = 104,
    this.height = 54,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    final path = assetPath;
    if (path == null || path.isEmpty) {
      return Container(
        width: width,
        height: height,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: ToolkitColors.softBlueBg,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: ToolkitColors.cardBorder),
        ),
        child: const Icon(
          Icons.precision_manufacturing_outlined,
          size: 26,
          color: ToolkitColors.royalBlue,
        ),
      );
    }

    return SizedBox(
      width: width,
      height: height,
      child: Opacity(
        opacity: enabled ? 1.0 : 0.48,
        child: buildAssetOrFileImage(
          path,
          fit: BoxFit.contain,
          filterQuality: FilterQuality.high,
          errorBuilder: (_, _, _) => const Icon(
            Icons.business_rounded,
            size: 26,
            color: ToolkitColors.slateMuted,
          ),
        ),
      ),
    );
  }
}

/// Photographed metallic/sahara/woodgrain color swatch thumbnail — rendered
/// strictly for official ALUMET 2026 color codes (returns empty for all other brands).
class AlumetColorSwatchBox extends StatelessWidget {
  final String colorName;
  final double width;
  final double height;
  final double borderRadius;

  const AlumetColorSwatchBox({
    super.key,
    required this.colorName,
    this.width = 22,
    this.height = 15,
    this.borderRadius = 4,
  });

  @override
  Widget build(BuildContext context) {
    final asset = AluproImageRegistry.resolveAlumetColorSwatch(colorName);
    if (asset == null) return const SizedBox.shrink();
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(
          color: const Color(0xFF94A3B8).withValues(alpha: 0.7),
          width: 0.8,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Image.asset(
        asset,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
      ),
    );
  }
}

/// Inline Row pairing an ALUMET swatch thumbnail (when [showSwatch] is true
/// and [colorName] matches one of the 27 ALUMET color codes) with its text label.
class AlumetColorLabelRow extends StatelessWidget {
  final String colorName;
  final bool showSwatch;
  final TextStyle? style;

  const AlumetColorLabelRow({
    super.key,
    required this.colorName,
    required this.showSwatch,
    this.style,
  });

  @override
  Widget build(BuildContext context) {
    final asset = showSwatch
        ? AluproImageRegistry.resolveAlumetColorSwatch(colorName)
        : null;
    if (asset == null) {
      return Text(
        colorName,
        overflow: TextOverflow.ellipsis,
        style: style,
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        AlumetColorSwatchBox(colorName: colorName),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            colorName,
            overflow: TextOverflow.ellipsis,
            style: style,
          ),
        ),
      ],
    );
  }
}

/// Full visual 27-color ALUMET 2026 swatch chart dialog with 1-tap selection.
Future<void> showAlumetColorChartDialog(
  BuildContext context, {
  required String selectedColor,
  required ValueChanged<String> onPick,
}) async {
  await showDialog<void>(
    context: context,
    builder: (ctx) => Dialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 520,
          maxHeight: MediaQuery.sizeOf(ctx).height * 0.82,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'ตารางสี ALUMET 2026 (27 รหัสสี)',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: ToolkitColors.slateDark,
                          ),
                        ),
                        Text(
                          'แตะสีที่ต้องการเพื่อเลือกใช้งานทันที',
                          style: TextStyle(
                            fontSize: 12,
                            color: ToolkitColors.slateMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(ctx),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const Divider(height: 12),
              Expanded(
                child: GridView.builder(
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    crossAxisSpacing: 8,
                    mainAxisSpacing: 8,
                    childAspectRatio: 2.35,
                  ),
                  itemCount: QuotationSpecFormatter.alumetColorChoices.length,
                  itemBuilder: (_, idx) {
                    final col = QuotationSpecFormatter.alumetColorChoices[idx];
                    final isSel = col == selectedColor;
                    return InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () {
                        onPick(col);
                        Navigator.pop(ctx);
                      },
                      child: Container(
                        padding: const EdgeInsets.all(7),
                        decoration: BoxDecoration(
                          color: isSel ? ToolkitColors.softBlueBg : Colors.white,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: isSel
                                ? ToolkitColors.royalBlue
                                : ToolkitColors.cardBorder,
                            width: isSel ? 1.5 : 1,
                          ),
                        ),
                        child: Row(
                          children: [
                            AlumetColorSwatchBox(
                              colorName: col,
                              width: 44,
                              height: 36,
                              borderRadius: 6,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                col,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight:
                                      isSel ? FontWeight.w800 : FontWeight.w600,
                                  color: isSel
                                      ? ToolkitColors.royalBlue
                                      : ToolkitColors.slateDark,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Optional test hook so widget tests can simulate camera/gallery selection
/// without platform channels.
Future<String?> Function(ImageSource source)?
    debugHardwarePhotoPickerOverride;

/// Encodes raw raster bytes into a bounded 480x480 white-backed JPEG data URI
/// (`data:image/jpeg;base64,...`) suitable for SQLite, crisp zoom preview, and fast 2-way Cloud Sync.
String encodeHardwarePhotoBytesToDataUri(Uint8List rawBytes) {
  final decoded = img.decodeImage(rawBytes);
  if (decoded == null) {
    throw const FormatException('ไม่สามารถอ่านไฟล์รูปภาพนี้ได้');
  }
  const int maxSide = 480;
  img.Image working = decoded;
  if (working.width > maxSide || working.height > maxSide) {
    if (working.width >= working.height) {
      working = img.copyResize(
        working,
        width: maxSide,
        interpolation: img.Interpolation.average,
      );
    } else {
      working = img.copyResize(
        working,
        height: maxSide,
        interpolation: img.Interpolation.average,
      );
    }
  }
  final whiteCanvas = img.Image(width: working.width, height: working.height);
  img.fill(whiteCanvas, color: img.ColorRgb8(255, 255, 255));
  img.compositeImage(whiteCanvas, working);
  final jpgBytes = img.encodeJpg(whiteCanvas, quality: 76);
  final dataUri = 'data:image/jpeg;base64,${base64Encode(jpgBytes)}';
  if (dataUri.length > 140000) {
    final smallerJpg = img.encodeJpg(whiteCanvas, quality: 60);
    return 'data:image/jpeg;base64,${base64Encode(smallerJpg)}';
  }
  return dataUri;
}

Future<String?> pickAndEncodeHardwarePhoto(ImageSource source) async {
  if (debugHardwarePhotoPickerOverride != null) {
    return debugHardwarePhotoPickerOverride!(source);
  }
  final picker = ImagePicker();
  final picked = await picker.pickImage(
    source: source,
    maxWidth: 720,
    maxHeight: 720,
    imageQuality: 85,
  );
  if (picked == null) return null;
  final rawBytes = await picked.readAsBytes();
  return encodeHardwarePhotoBytesToDataUri(rawBytes);
}

class HardwarePhotoEditorSection extends StatefulWidget {
  final String? currentImagePath;
  final String? defaultImagePath;
  final bool hasCustomPhoto;
  final String zoomTitle;
  final bool enabled;
  final ValueChanged<String?> onPhotoChanged;

  const HardwarePhotoEditorSection({
    super.key,
    required this.currentImagePath,
    required this.defaultImagePath,
    required this.hasCustomPhoto,
    required this.zoomTitle,
    this.enabled = true,
    required this.onPhotoChanged,
  });

  @override
  State<HardwarePhotoEditorSection> createState() =>
      _HardwarePhotoEditorSectionState();
}

class _HardwarePhotoEditorSectionState
    extends State<HardwarePhotoEditorSection> {
  bool _picking = false;
  String? _pickError;

  Future<void> _handlePick(ImageSource source) async {
    if (_picking || !widget.enabled) return;
    setState(() {
      _picking = true;
      _pickError = null;
    });
    try {
      final uri = await pickAndEncodeHardwarePhoto(source);
      if (!mounted) return;
      if (uri != null && uri.isNotEmpty) {
        widget.onPhotoChanged(uri);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _pickError = 'เลือกรูปไม่สำเร็จ: $e');
      }
    } finally {
      if (mounted) {
        setState(() => _picking = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final previewPath = (widget.currentImagePath?.trim().isNotEmpty ?? false)
        ? widget.currentImagePath!.trim()
        : (widget.defaultImagePath?.trim() ?? '');
    final hasPreview = previewPath.isNotEmpty;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: ToolkitColors.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              GestureDetector(
                onTap: hasPreview
                    ? () => showAluproImageZoomDialog(
                          context,
                          assetPath: previewPath,
                          title: widget.zoomTitle,
                        )
                    : null,
                child: Container(
                  width: 60,
                  height: 60,
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: ToolkitColors.cardBorder),
                  ),
                  child: hasPreview
                      ? buildAssetOrFileImage(
                          previewPath,
                          fit: BoxFit.contain,
                          cacheWidth: 180,
                          errorBuilder: (_, _, _) => const Icon(
                            Icons.handyman_outlined,
                            color: ToolkitColors.slateMuted,
                          ),
                        )
                      : const Icon(
                          Icons.add_a_photo_outlined,
                          color: ToolkitColors.slateMuted,
                          size: 24,
                        ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        const Text(
                          'รูปอุปกรณ์',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: ToolkitColors.slateDark,
                          ),
                        ),
                        if (widget.hasCustomPhoto)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: ToolkitColors.softBlueBg,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: const Text(
                              'รูปที่เปลี่ยนเอง',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: ToolkitColors.royalBlue,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        OutlinedButton.icon(
                          key: const ValueKey('hw_photo_camera_btn'),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 5,
                            ),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            visualDensity: VisualDensity.compact,
                          ),
                          onPressed: (!widget.enabled || _picking)
                              ? null
                              : () => _handlePick(ImageSource.camera),
                          icon: const Icon(Icons.photo_camera_outlined, size: 15),
                          label: const Text(
                            'ถ่ายรูป',
                            style: TextStyle(fontSize: 11.5),
                          ),
                        ),
                        FilledButton.tonalIcon(
                          key: const ValueKey('hw_photo_gallery_btn'),
                          style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 5,
                            ),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            visualDensity: VisualDensity.compact,
                          ),
                          onPressed: (!widget.enabled || _picking)
                              ? null
                              : () => _handlePick(ImageSource.gallery),
                          icon: const Icon(Icons.photo_library_outlined, size: 15),
                          label: Text(
                            _picking ? 'กำลังย่อรูป...' : 'เลือกรูป',
                            style: const TextStyle(fontSize: 11.5),
                          ),
                        ),
                        if (widget.hasCustomPhoto)
                          TextButton.icon(
                            key: const ValueKey('hw_photo_reset_btn'),
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 5,
                              ),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              visualDensity: VisualDensity.compact,
                              foregroundColor: const Color(0xFFB45309),
                            ),
                            onPressed: (!widget.enabled || _picking)
                                ? null
                                : () => widget.onPhotoChanged(null),
                            icon: const Icon(Icons.restart_alt_rounded, size: 15),
                            label: const Text(
                              'คืนรูปเดิม',
                              style: TextStyle(fontSize: 11.5),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (_pickError != null) ...[
            const SizedBox(height: 6),
            Text(
              _pickError!,
              style: const TextStyle(
                fontSize: 11.5,
                color: Color(0xFFDC2626),
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Optional test hook so widget tests can simulate pattern photo camera/gallery
/// selection without platform channels.
Future<String?> Function(ImageSource source)?
    debugPatternPhotoPickerOverride;

/// Encodes raw raster bytes into a bounded max-480px white-backed JPEG data URI
/// (`data:image/jpeg;base64,...`) suitable for SQLite + 2-way Cloud Sync + PDF.
String encodePatternPhotoBytesToDataUri(Uint8List rawBytes) {
  final decoded = img.decodeImage(rawBytes);
  if (decoded == null) {
    throw const FormatException('ไม่สามารถอ่านไฟล์รูปภาพนี้ได้');
  }
  const int maxSide = 480;
  img.Image working = decoded;
  if (working.width > maxSide || working.height > maxSide) {
    if (working.width >= working.height) {
      working = img.copyResize(
        working,
        width: maxSide,
        interpolation: img.Interpolation.average,
      );
    } else {
      working = img.copyResize(
        working,
        height: maxSide,
        interpolation: img.Interpolation.average,
      );
    }
  }
  final whiteCanvas = img.Image(width: working.width, height: working.height);
  img.fill(whiteCanvas, color: img.ColorRgb8(255, 255, 255));
  img.compositeImage(whiteCanvas, working);
  final jpgBytes = img.encodeJpg(whiteCanvas, quality: 84);
  final dataUri = 'data:image/jpeg;base64,${base64Encode(jpgBytes)}';
  if (dataUri.length > 440000) {
    final smallerJpg = img.encodeJpg(whiteCanvas, quality: 66);
    return 'data:image/jpeg;base64,${base64Encode(smallerJpg)}';
  }
  return dataUri;
}

Future<String?> pickAndEncodePatternPhoto(ImageSource source) async {
  if (debugPatternPhotoPickerOverride != null) {
    return debugPatternPhotoPickerOverride!(source);
  }
  if (debugHardwarePhotoPickerOverride != null) {
    return debugHardwarePhotoPickerOverride!(source);
  }
  final picker = ImagePicker();
  final picked = await picker.pickImage(
    source: source,
    maxWidth: 960,
    maxHeight: 960,
    imageQuality: 86,
  );
  if (picked == null) return null;
  final rawBytes = await picked.readAsBytes();
  return encodePatternPhotoBytesToDataUri(rawBytes);
}

/// Opens a self-service bottom sheet for OWNER/OFFICE to upload, shoot, or
/// reset the elevation photo/diagram of any pattern (`patternId`), persisting
/// to SQLite + AluproImageRegistry + 2-way Cloud Sync queue.
Future<bool> showPatternPhotoEditorSheet(
  BuildContext context, {
  required String patternId,
  required String patternTitle,
  String? patternSubtitle,
  VoidCallback? onPhotoMutated,
}) async {
  var didMutate = false;
  await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
    ),
    builder: (_) => _PatternPhotoEditorSheet(
      patternId: patternId,
      patternTitle: patternTitle,
      patternSubtitle: patternSubtitle,
      onMutated: () {
        didMutate = true;
        onPhotoMutated?.call();
      },
    ),
  );
  return didMutate;
}

class _PatternPhotoEditorSheet extends StatefulWidget {
  final String patternId;
  final String patternTitle;
  final String? patternSubtitle;
  final VoidCallback? onMutated;

  const _PatternPhotoEditorSheet({
    required this.patternId,
    required this.patternTitle,
    this.patternSubtitle,
    this.onMutated,
  });

  @override
  State<_PatternPhotoEditorSheet> createState() =>
      _PatternPhotoEditorSheetState();
}

class _PatternPhotoEditorSheetState extends State<_PatternPhotoEditorSheet> {
  bool _busy = false;
  bool _didMutate = false;
  String? _errorText;

  Future<void> _pickAndSave(ImageSource source) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _errorText = null;
    });
    try {
      final uri = await pickAndEncodePatternPhoto(source);
      if (!mounted) return;
      if (uri != null && uri.isNotEmpty) {
        await AppDatabase.instance.saveCustomPatternPhoto(
          patternId: widget.patternId,
          imageDataUri: uri,
          markDirty: true,
        );
        if (!mounted) return;
        setState(() => _didMutate = true);
        widget.onMutated?.call();
      }
    } catch (e) {
      if (mounted) {
        setState(() => _errorText = 'อัปเดตรูปไม่สำเร็จ: $e');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resetToDefault() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _errorText = null;
    });
    try {
      await AppDatabase.instance.saveCustomPatternPhoto(
        patternId: widget.patternId,
        imageDataUri: null,
        markDirty: true,
      );
      if (!mounted) return;
      setState(() => _didMutate = true);
      widget.onMutated?.call();
    } catch (e) {
      if (mounted) {
        setState(() => _errorText = 'คืนค่ารูปเดิมไม่สำเร็จ: $e');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final customPath =
        AluproImageRegistry.instance.resolveUserPatternOverride(widget.patternId);
    final defaultPath =
        AluproImageRegistry.instance.resolveDefaultPatternAsset(widget.patternId);
    final activePath = (customPath != null && customPath.isNotEmpty)
        ? customPath
        : (defaultPath ?? '');
    final hasCustom = customPath != null && customPath.isNotEmpty;

    return PopScope(
      canPop: !_busy,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          14,
          16,
          18 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.add_photo_alternate_outlined,
                    color: ToolkitColors.royalBlue,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.patternTitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: ToolkitColors.slateDark,
                          ),
                        ),
                        if (widget.patternSubtitle != null &&
                            widget.patternSubtitle!.trim().isNotEmpty)
                          Text(
                            widget.patternSubtitle!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              color: ToolkitColors.slateMuted,
                            ),
                          ),
                      ],
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('pat_photo_sheet_close'),
                    onPressed:
                        _busy ? null : () => Navigator.pop(context, _didMutate),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Container(
                height: 170,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: ToolkitColors.cardBorder),
                ),
                child: activePath.isNotEmpty
                    ? Center(
                        child: buildAssetOrFileImage(
                          activePath,
                          fit: BoxFit.contain,
                          filterQuality: FilterQuality.high,
                          errorBuilder: (_, _, _) => const Icon(
                            Icons.image_not_supported_outlined,
                            size: 42,
                            color: ToolkitColors.slateMuted,
                          ),
                        ),
                      )
                    : const Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.add_photo_alternate_outlined,
                              size: 40,
                              color: ToolkitColors.slateMuted,
                            ),
                            SizedBox(height: 6),
                            Text(
                              'ยังไม่มีรูปผังบาน — กดถ่ายรูปหรือเลือกรูปด้านล่างได้เลย',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: ToolkitColors.slateMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  OutlinedButton.icon(
                    key: const ValueKey('pat_photo_camera_btn'),
                    onPressed:
                        _busy ? null : () => _pickAndSave(ImageSource.camera),
                    icon: const Icon(Icons.photo_camera_outlined, size: 18),
                    label: const Text('ถ่ายรูปใหม่'),
                  ),
                  FilledButton.icon(
                    key: const ValueKey('pat_photo_gallery_btn'),
                    style: FilledButton.styleFrom(
                      backgroundColor: ToolkitColors.royalBlue,
                    ),
                    onPressed:
                        _busy ? null : () => _pickAndSave(ImageSource.gallery),
                    icon: const Icon(Icons.photo_library_outlined, size: 18),
                    label: Text(_busy ? 'กำลังบันทึกรูป...' : 'เลือกรูปจากเครื่อง'),
                  ),
                  if (hasCustom)
                    TextButton.icon(
                      key: const ValueKey('pat_photo_reset_btn'),
                      style: TextButton.styleFrom(
                        foregroundColor: const Color(0xFFB45309),
                      ),
                      onPressed: _busy ? null : _resetToDefault,
                      icon: const Icon(Icons.restart_alt_rounded, size: 18),
                      label: const Text('คืนค่ารูปมาตรฐานเดิม'),
                    ),
                ],
              ),
              if (hasCustom)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                    'กำลังใช้รูปที่ร้านอัปโหลดเอง — แสดงอัตโนมัติในใบเสนอราคา PDF และซิงค์ไปทุกเครื่อง',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: ToolkitColors.royalBlue,
                    ),
                  ),
                ),
              if (_errorText != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    _errorText!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFFDC2626),
                    ),
                  ),
                ),
              const SizedBox(height: 10),
              FilledButton.tonal(
                key: const ValueKey('pat_photo_done_btn'),
                onPressed:
                    _busy ? null : () => Navigator.pop(context, _didMutate),
                child: const Text('เสร็จสิ้น'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
