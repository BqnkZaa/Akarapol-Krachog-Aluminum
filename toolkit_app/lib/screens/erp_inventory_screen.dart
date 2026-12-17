import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../data/alupro_image_registry.dart';
import '../data/app_database.dart';
import '../data/seed_repository.dart';
import '../engine/erp_calc.dart';
import '../models/app_models.dart';
import '../models/erp_models.dart';
import '../pdf/pdf_fonts.dart';
import '../services/cloud_sync_service.dart';
import 'alupro_thumbnail_widgets.dart';
import 'erp_hub_and_sales_screens.dart';
import 'erp_tools_screen.dart';
import 'theme_tokens.dart';

final NumberFormat _invMoneyFmt = NumberFormat('#,##0.00', 'en_US');
final NumberFormat _invIntFmt = NumberFormat('#,##0', 'en_US');

String _fmtStockQty(double v) {
  if (!v.isFinite) return '0';
  if (v.abs() <= 9e15 && (v - v.roundToDouble()).abs() < 1e-6) {
    return _invIntFmt.format(v.round());
  }
  final s = v.toStringAsFixed(2);
  if (s.endsWith('00')) return s.substring(0, s.length - 3);
  if (s.endsWith('0')) return s.substring(0, s.length - 1);
  return s;
}

String _fmtInvMoney(double v) =>
    v.isFinite ? _invMoneyFmt.format(ErpCalc.round2(v)) : '0.00';

double? _parseStockNum(String raw) {
  final v = double.tryParse(raw.trim().replaceAll(',', ''));
  return (v != null && v.isFinite) ? v : null;
}

String _todayIsoDate() => DateFormat('yyyy-MM-dd').format(DateTime.now());

final RegExp _csvPlainNumberRe = RegExp(r'^[+-]?\d+(?:\.\d+)?$');
final RegExp _csvFormulaLeadRe = RegExp(r'^[=+\-@\t\r]|^\s+[=+\-@]');

String _fmtCsvStockNum(double v) {
  if (!v.isFinite) return '0';
  final r = ErpCalc.round2(v);
  if (r == 0.0) return '0';
  if ((r - r.truncateToDouble()).abs() < 0.0001) {
    return r.truncate().toString();
  }
  return r.toString();
}

String _csvCell(Object? value) {
  final raw = (value ?? '').toString();
  final safe = (!_csvPlainNumberRe.hasMatch(raw) && _csvFormulaLeadRe.hasMatch(raw))
      ? "'$raw"
      : raw;
  final needsQuote =
      safe.contains(',') || safe.contains('"') || safe.contains('\n') || safe.contains('\r');
  if (!needsQuote) return safe;
  return '"${safe.replaceAll('"', '""')}"';
}

/// Builds a UTF-8 BOM CSV string for Hardware Stock Sheet (100% parity with Web export).
String buildInventoryStockCsv(
  List<ErpInventoryItemModel> items, {
  required bool canSeeCost,
}) {
  final sb = StringBuffer('\uFEFF');
  sb.writeln([
    'รหัสอุปกรณ์',
    'ชื่อรายการ',
    'ยี่ห้อ',
    'หมวดหมู่',
    'สี/หมายเหตุ',
    'หน่วย',
    'คงเหลือ',
    'จุดสั่งซื้อ(Min)',
    'ต้นทุน/หน่วย',
    'มูลค่าสต็อกรวม',
    'ตำแหน่งชั้นเก็บ',
    'สถานะ',
  ].map(_csvCell).join(','));
  for (final it in items) {
    final statusTh = it.qtyOnHand < 0
        ? 'ติดลบ'
        : (it.isLowStock ? 'ใกล้หมด' : (it.qtyOnHand > 0 ? 'ปกติ' : 'หมด (0)'));
    sb.writeln([
      it.skuCode,
      it.name,
      it.brand,
      it.subCategory,
      it.colorNote,
      it.unit,
      _fmtCsvStockNum(it.qtyOnHand),
      _fmtCsvStockNum(it.minStock),
      canSeeCost ? it.unitCost.toStringAsFixed(2) : '0.00',
      canSeeCost ? it.stockValue.toStringAsFixed(2) : '0.00',
      it.location,
      statusTh,
    ].map(_csvCell).join(','));
  }
  return sb.toString();
}

/// Builds a UTF-8 BOM CSV string for Stock Card Ledger (100% parity with Web export).
String buildStockLedgerCsv(
  List<ErpStockTxnModel> txns,
  Map<String, ErpInventoryItemModel> itemById, {
  required bool canSeeCost,
}) {
  final sb = StringBuffer('\uFEFF');
  sb.writeln([
    'วันที่',
    'เลขที่รายการ',
    'ประเภท',
    'รหัสอุปกรณ์',
    'ชื่อรายการ',
    'จำนวนเปลี่ยนแปลง',
    'ยอดก่อนหน้า',
    'ยอดคงเหลือ',
    'ต้นทุน/หน่วย',
    'อ้างอิงประเภท',
    'เลขที่อ้างอิง/โปรเจกต์',
    'ผู้ทำรายการ',
    'หมายเหตุ',
  ].map(_csvCell).join(','));
  for (final t in txns) {
    final it = itemById[t.itemId];
    sb.writeln([
      t.transactedAt,
      t.txnNumber,
      _txnTypeThai(t.txnType),
      it?.skuCode ?? t.itemId,
      it?.name ?? '',
      t.qtyDelta.toStringAsFixed(2),
      t.qtyBefore.toStringAsFixed(2),
      t.qtyAfter.toStringAsFixed(2),
      canSeeCost ? t.unitCost.toStringAsFixed(2) : '0.00',
      _refTypeThai(t.refType),
      t.refNumber,
      t.actorName,
      t.note,
    ].map(_csvCell).join(','));
  }
  return sb.toString();
}

String _txnTypeThai(String txnType) {
  switch (txnType.toUpperCase()) {
    case 'IN':
      return 'รับเข้า';
    case 'OUT':
      return 'เบิกออก';
    case 'ADJUST':
      return 'ปรับยอด';
    case 'RETURN':
      return 'คืนคลัง';
    default:
      return txnType;
  }
}

Color _txnTypeColor(String txnType) {
  switch (txnType.toUpperCase()) {
    case 'IN':
      return const Color(0xFF059669);
    case 'OUT':
      return const Color(0xFFDC2626);
    case 'ADJUST':
      return const Color(0xFFD97706);
    case 'RETURN':
      return ToolkitColors.royalBlue;
    default:
      return ToolkitColors.slateMuted;
  }
}

String _refTypeThai(String refType) {
  switch (refType.toUpperCase()) {
    case 'PO':
      return 'ใบสั่งซื้อ (PO)';
    case 'PROJECT':
      return 'โปรเจกต์';
    case 'COUNT':
      return 'นับสต็อก';
    default:
      return 'บันทึกมือ';
  }
}

String _generateNextLocalCustomSku(List<ErpInventoryItemModel> existing) {
  final used = existing.map((e) => normalizeInventorySkuKey(e.skuCode)).toSet();
  for (int i = 1; i <= 9999; i++) {
    final cand = 'HW-CUSTOM-${i.toString().padLeft(3, '0')}';
    if (!used.contains(cand)) return cand;
  }
  return 'HW-${DateTime.now().millisecondsSinceEpoch.toRadixString(36).toUpperCase()}';
}

Future<String> _nextLocalPoNumber() async {
  final ym = DateFormat('yyyyMM').format(DateTime.now());
  final prefix = 'PO$ym';
  final all = await AppDatabase.instance.listErpDocuments(includeDeleted: true);
  int maxSeq = 0;
  for (final d in all) {
    if (d.docNumber.startsWith(prefix)) {
      final parsed = int.tryParse(d.docNumber.substring(prefix.length)) ?? 0;
      if (parsed > maxSeq) maxSeq = parsed;
    }
  }
  return '$prefix${(maxSeq + 1).toString().padLeft(4, '0')}';
}

final Map<String, Uint8List?> _stockPdfAssetBytesCache = <String, Uint8List?>{};

String _formatInventoryBrandLabel(ErpInventoryItemModel item) {
  if (item.isCustom) return 'กำหนดเอง';
  return item.brand.toUpperCase() == 'MARKET' ? 'ชุดท้องตลาด' : item.brand;
}

Widget _buildInventoryItemThumbnail(
  BuildContext context,
  ErpInventoryItemModel item, {
  double size = 44,
  bool enableZoom = true,
}) {
  final assetPath = item.localAssetImagePath.trim();
  final hasImg = assetPath.isNotEmpty;
  final radius = size <= 36 ? 8.0 : 10.0;
  final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 2.0;
  final cacheW = (size * dpr).round().clamp(96, 360);

  Widget thumb = ClipRRect(
    borderRadius: BorderRadius.circular(radius),
    child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: hasImg ? Colors.white : const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: ToolkitColors.cardBorder),
      ),
      child: hasImg
          ? Stack(
              fit: StackFit.expand,
              children: [
                Padding(
                  padding: const EdgeInsets.all(2),
                  child: buildAssetOrFileImage(
                    assetPath,
                    fit: BoxFit.contain,
                    cacheWidth: cacheW,
                    errorBuilder: (_, _, _) => Icon(
                      Icons.hardware_rounded,
                      size: size * 0.48,
                      color: ToolkitColors.slateMuted,
                    ),
                  ),
                ),
                if (enableZoom && size >= 36)
                  Positioned(
                    right: 1.5,
                    bottom: 1.5,
                    child: Container(
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(
                        color: ToolkitColors.deepNavy.withValues(alpha: 0.72),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: const Icon(
                        Icons.zoom_in_rounded,
                        size: 10.5,
                        color: Colors.white,
                      ),
                    ),
                  ),
              ],
            )
          : Icon(
              Icons.hardware_rounded,
              size: size * 0.48,
              color: ToolkitColors.slateMuted,
            ),
    ),
  );

  if (!hasImg || !enableZoom) return thumb;

  final brandLabel = _formatInventoryBrandLabel(item);
  final subtitleParts = <String>[
    brandLabel,
    if (item.subCategory.isNotEmpty) item.subCategory,
    if (item.colorNote.isNotEmpty && item.colorNote != 'ไม่มีสี')
      item.colorNote,
    if (item.location.isNotEmpty) 'ชั้น: ${item.location}',
  ];

  return GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: () => showAluproImageZoomDialog(
      context,
      assetPath: assetPath,
      title: '${item.skuCode} · ${item.name}',
      subtitle: subtitleParts.join(' · '),
    ),
    child: thumb,
  );
}

Future<pw.MemoryImage?> _resolveStockPdfThumbnail(String rawPath) async {
  var clean = rawPath.trim();
  if (clean.isEmpty) return null;
  if (clean.startsWith('data:image/') && clean.contains(';base64,')) {
    try {
      final b64 = clean.substring(clean.indexOf(';base64,') + 8);
      final bytes = base64Decode(b64);
      return PdfFonts.tryDecodeMemoryImage(bytes);
    } catch (_) {
      return null;
    }
  }
  if (clean.startsWith('/assets/')) {
    clean = clean.substring(1);
  }
  if (clean.startsWith('assets/')) {
    if (_stockPdfAssetBytesCache.containsKey(clean)) {
      final cached = _stockPdfAssetBytesCache[clean];
      return cached != null ? pw.MemoryImage(cached) : null;
    }
    try {
      Uint8List? rawBytes;
      final localFile = File(clean);
      if (localFile.existsSync()) {
        rawBytes = localFile.readAsBytesSync();
      } else {
        final bd = await rootBundle.load(clean);
        rawBytes = Uint8List.fromList(
          bd.buffer.asUint8List(bd.offsetInBytes, bd.lengthInBytes),
        );
      }
      final validated = PdfFonts.tryDecodeMemoryImage(rawBytes);
      _stockPdfAssetBytesCache[clean] = validated != null ? rawBytes : null;
      return validated;
    } catch (_) {
      _stockPdfAssetBytesCache[clean] = null;
      return null;
    }
  }
  return PdfFonts.loadSafeImage(clean);
}

Future<Uint8List> buildInventoryStockSheetPdf({
  required List<ErpInventoryItemModel> items,
  required ShopInfo shop,
  required bool canSeeCost,
  String? testFontsDir,
}) async {
  final fonts = await PdfFonts.load(testFontsDir: testFontsDir);
  String cleanText(String raw) => fonts.sanitize(raw);
  final pdf = pw.Document(theme: fonts.theme);
  final nowLabel = cleanText(ErpCalc.formatThaiDate(_todayIsoDate()));
  final lowCount = items.where((i) => i.isLowStock).length;
  final totalVal = items.fold<double>(
    0.0,
    (s, i) => ErpCalc.round2(s + i.stockValue),
  );

  // Preload unique hardware product photos once for this PDF build
  final imageByPath = <String, pw.MemoryImage?>{};
  for (final it in items) {
    final p = it.localAssetImagePath.trim();
    if (p.isEmpty || imageByPath.containsKey(p)) continue;
    imageByPath[p] = await _resolveStockPdfThumbnail(p);
  }

  pw.Widget thCell(String label, {pw.TextAlign align = pw.TextAlign.left}) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      child: pw.Text(
        cleanText(label),
        textAlign: align,
        style: pw.TextStyle(
          fontSize: 8.2,
          fontWeight: pw.FontWeight.bold,
          color: PdfColors.white,
        ),
      ),
    );
  }

  pw.Widget tdCell(
    String text, {
    pw.TextAlign align = pw.TextAlign.left,
    bool bold = false,
    int maxLines = 2,
  }) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3.5),
      child: pw.Text(
        text,
        textAlign: align,
        maxLines: maxLines,
        overflow: pw.TextOverflow.clip,
        style: pw.TextStyle(
          fontSize: 7.8,
          fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
        ),
      ),
    );
  }

  final colWidths = canSeeCost
      ? const <int, pw.TableColumnWidth>{
          0: pw.FixedColumnWidth(32),
          1: pw.FlexColumnWidth(1.45),
          2: pw.FlexColumnWidth(2.85),
          3: pw.FlexColumnWidth(1.15),
          4: pw.FlexColumnWidth(1.15),
          5: pw.FlexColumnWidth(0.75),
          6: pw.FlexColumnWidth(1.2),
          7: pw.FlexColumnWidth(1.1),
        }
      : const <int, pw.TableColumnWidth>{
          0: pw.FixedColumnWidth(34),
          1: pw.FlexColumnWidth(1.55),
          2: pw.FlexColumnWidth(3.3),
          3: pw.FlexColumnWidth(1.3),
          4: pw.FlexColumnWidth(1.25),
          5: pw.FlexColumnWidth(0.85),
          6: pw.FlexColumnWidth(1.35),
        };

  pdf.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      maxPages: 200,
      margin: const pw.EdgeInsets.all(22),
      build: (ctx) => [
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    cleanText(
                      shop.shopName.isNotEmpty
                          ? shop.shopName
                          : 'อัครพลกระจกอลูมิเนียม',
                    ),
                    maxLines: 3,
                    style: pw.TextStyle(
                      fontSize: 15,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  pw.Text(
                    'รายงานสต็อกอุปกรณ์ประกอบ (Hardware Inventory Stock Sheet)',
                    style: const pw.TextStyle(fontSize: 10.5),
                  ),
                ],
              ),
            ),
            pw.SizedBox(width: 8),
            pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: [
                pw.Text('วันที่พิมพ์: $nowLabel',
                    style: const pw.TextStyle(fontSize: 9.5)),
                pw.Text(
                  canSeeCost
                      ? 'ทั้งหมด ${items.length} รายการ · ใกล้หมด $lowCount · มูลค่า ฿${_fmtInvMoney(totalVal)}'
                      : 'ทั้งหมด ${items.length} รายการ · ใกล้หมด $lowCount รายการ',
                  style: const pw.TextStyle(fontSize: 9.5),
                ),
              ],
            ),
          ],
        ),
        pw.SizedBox(height: 10),
        pw.Table(
          border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.5),
          defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
          columnWidths: colWidths,
          children: [
            pw.TableRow(
              repeat: true,
              decoration:
                  const pw.BoxDecoration(color: PdfColor.fromInt(0xFF1D4ED8)),
              children: [
                thCell('รูป', align: pw.TextAlign.center),
                thCell('รหัส SKU'),
                thCell('ชื่ออุปกรณ์'),
                thCell('ยี่ห้อ'),
                thCell('คงเหลือ', align: pw.TextAlign.right),
                thCell('Min', align: pw.TextAlign.right),
                if (canSeeCost)
                  thCell('ต้นทุน/หน่วย', align: pw.TextAlign.right),
                thCell('ชั้นเก็บ'),
              ],
            ),
            ...items.asMap().entries.map((entry) {
              final idx = entry.key;
              final it = entry.value;
              final p = it.localAssetImagePath.trim();
              final memImg = p.isNotEmpty ? imageByPath[p] : null;
              final brandLabel = _formatInventoryBrandLabel(it);
              return pw.TableRow(
                decoration: idx.isOdd
                    ? const pw.BoxDecoration(color: PdfColors.grey100)
                    : null,
                children: [
                  pw.Container(
                    padding: const pw.EdgeInsets.all(2.5),
                    alignment: pw.Alignment.center,
                    child: memImg != null
                        ? pw.Container(
                            width: 24,
                            height: 24,
                            padding: const pw.EdgeInsets.all(1),
                            decoration: pw.BoxDecoration(
                              color: PdfColors.white,
                              borderRadius: pw.BorderRadius.circular(2.5),
                              border: pw.Border.all(
                                color: PdfColors.grey300,
                                width: 0.4,
                              ),
                            ),
                            child: pw.Image(memImg, fit: pw.BoxFit.contain),
                          )
                        : pw.Text(
                            '-',
                            style: const pw.TextStyle(
                              fontSize: 7.5,
                              color: PdfColors.grey500,
                            ),
                          ),
                  ),
                  tdCell(cleanText(it.skuCode), bold: true),
                  tdCell(cleanText(it.name), maxLines: 3),
                  tdCell(cleanText(brandLabel)),
                  tdCell(
                    cleanText('${_fmtStockQty(it.qtyOnHand)} ${it.unit}'),
                    align: pw.TextAlign.right,
                    bold: true,
                  ),
                  tdCell(
                    it.minStock > 0 ? _fmtStockQty(it.minStock) : '-',
                    align: pw.TextAlign.right,
                  ),
                  if (canSeeCost)
                    tdCell(
                      _fmtInvMoney(it.unitCost),
                      align: pw.TextAlign.right,
                    ),
                  tdCell(it.location.isEmpty ? '-' : cleanText(it.location)),
                ],
              );
            }),
          ],
        ),
      ],
    ),
  );
  return pdf.save();
}

// =============================================================================
// REUSABLE EXPORTED HELPERS (Called from ProjectDetailScreen & ErpSalesDocsScreen)
// =============================================================================

bool _openingProjectStockIssueSheet = false;
bool _openingPoStockReceiveSheet = false;

/// Opens the 1-click Project Hardware BOM stock deduction / return sheet for [project].
Future<void> openProjectStockIssueSheet(
  BuildContext context,
  SavedProject project,
) async {
  if (_openingProjectStockIssueSheet) return;
  _openingProjectStockIssueSheet = true;
  try {
    final db = AppDatabase.instance;
    await db.ensureHardwareInventorySeeded(SeedRepository.instance.visibleHardwareRates);
    CloudSession? session;
    bool sessionExpired = false;
    bool sessionFailed = false;
    try {
      final access = await db.getCloudAccessState();
      session = access.session;
      sessionExpired = access.expired;
    } catch (_) {
      sessionFailed = true;
    }
    final results = await Future.wait<Object?>([
      db.listErpInventoryItems(),
      if (project.id != null) db.getProjectCloudId(project.id!) else Future.value(null),
    ]);
    final inventory = results[0] as List<ErpInventoryItemModel>;
    final cloudId = results[1] as String?;
    final projectRefId = project.id != null
        ? (cloudId ?? 'local_${project.id}')
        : 'local_proj';
    final priorTxns = await db.listErpStockTransactions(
      refType: 'PROJECT',
      refId: projectRefId,
      limit: 200,
    );
    if (!context.mounted) return;

    await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      enableDrag: false,
      builder: (_) => _ProjectStockIssueSheet(
        project: project,
        projectRefId: projectRefId,
        inventory: inventory,
        priorTxns: priorTxns,
        session: session,
        sessionExpired: sessionExpired,
        sessionFailed: sessionFailed,
      ),
    );
  } catch (e) {
    if (context.mounted && ScaffoldMessenger.maybeOf(context) != null) {
      showToolkitSnackBar(context, 'เปิดหน้าต่างเบิก/ตัดสต็อกไม่สำเร็จ: $e');
    }
  } finally {
    _openingProjectStockIssueSheet = false;
  }
}

/// Opens the line-by-line PO Stock Receive sheet for Purchase Order [po].
Future<void> openPoStockReceiveSheet(
  BuildContext context,
  ErpDocumentModel po,
) async {
  if (_openingPoStockReceiveSheet) return;
  _openingPoStockReceiveSheet = true;
  try {
    final db = AppDatabase.instance;
    CloudSession? session;
    bool blocked = false;
    try {
      final access = await db.getCloudAccessState();
      session = access.session;
      blocked = access.expired || session == null || !session.canAccessOffice;
    } catch (_) {
      blocked = true;
    }
    if (!context.mounted) return;
    if (blocked) {
      if (ScaffoldMessenger.maybeOf(context) != null) {
        showToolkitSnackBar(
          context,
          'การรับสินค้าเข้าคลังจากใบ PO สงวนสิทธิ์เฉพาะบัญชีสำนักงาน (OFFICE) หรือเจ้าของกิจการ (OWNER) เท่านั้น',
        );
      }
      return;
    }
    final freshPo = await db.getErpDocument(po.id);
    if (!context.mounted) return;
    if (freshPo == null || freshPo.status == 'CANCELLED' || freshPo.deletedAt != null) {
      if (ScaffoldMessenger.maybeOf(context) != null) {
        showToolkitSnackBar(
          context,
          freshPo == null
              ? 'ไม่พบใบสั่งซื้อ (PO) นี้ในระบบแล้ว'
              : 'ไม่สามารถรับสินค้าเข้าคลังจากใบสั่งซื้อที่ถูกยกเลิกแล้วได้',
        );
      }
      return;
    }
    await db.ensureHardwareInventorySeeded(SeedRepository.instance.visibleHardwareRates);
    final results = await Future.wait<Object?>([
      db.listErpInventoryItems(),
      db.listErpStockTransactions(
        refType: 'PO',
        refId: freshPo.id,
        limit: 200,
      ),
    ]);
    final inventory = results[0] as List<ErpInventoryItemModel>;
    final priorTxns = results[1] as List<ErpStockTxnModel>;
    if (!context.mounted) return;

    await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      enableDrag: false,
      builder: (_) => _PoStockReceiveSheet(
        po: freshPo,
        inventory: inventory,
        priorTxns: priorTxns,
        session: session,
      ),
    );
  } catch (e) {
    if (context.mounted && ScaffoldMessenger.maybeOf(context) != null) {
      showToolkitSnackBar(context, 'เปิดหน้าต่างรับสินค้าจาก PO ไม่สำเร็จ: $e');
    }
  } finally {
    _openingPoStockReceiveSheet = false;
  }
}

// =============================================================================
// MAIN SCREEN: ErpInventoryScreen
// =============================================================================

class ErpInventoryScreen extends StatefulWidget {
  const ErpInventoryScreen({super.key});

  @override
  State<ErpInventoryScreen> createState() => _ErpInventoryScreenState();
}

class _ErpInventoryScreenState extends State<ErpInventoryScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;
  final TextEditingController _searchCtrl = TextEditingController();
  final TextEditingController _ledgerSearchCtrl = TextEditingController();

  CloudSession? _session;
  bool _sessionLoaded = false;
  bool _sessionExpired = false;
  bool _sessionFailed = false;
  String? _loadError;
  List<ErpInventoryItemModel> _items = [];
  Map<String, ErpInventoryItemModel> _allItemsById = const {};
  List<ErpStockTxnModel> _txns = [];
  bool _loading = true;
  bool _syncing = false;
  bool _creatingPo = false;
  bool _exportingPdf = false;
  bool _openingSheet = false;
  late CloudSyncState _lastSyncState;

  String _brandFilter = 'ทั้งหมด';
  String _colorFilter = 'ทุกสี';
  String _statusFilter = 'ทั้งหมด'; // ทั้งหมด | มีของ | ใกล้หมด | เป็น 0 | ติดลบ
  String _ledgerTypeFilter = 'ALL'; // ALL | IN | OUT | ADJUST | RETURN

  bool get _canOffice =>
      _sessionLoaded &&
      !_sessionFailed &&
      !_sessionExpired &&
      (_session != null && _session!.canAccessOffice);
  String get _actorName => _session?.displayName ?? 'ผู้ใช้แอป';

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 3, vsync: this);
    _lastSyncState = CloudSyncService.instance.state.value;
    CloudSyncService.instance.state.addListener(_onSyncStateChanged);
    _initAndLoad();
  }

  @override
  void dispose() {
    CloudSyncService.instance.state.removeListener(_onSyncStateChanged);
    _tabCtrl.dispose();
    _searchCtrl.dispose();
    _ledgerSearchCtrl.dispose();
    super.dispose();
  }

  void _onSyncStateChanged() {
    if (!mounted) return;
    final next = CloudSyncService.instance.state.value;
    final prev = _lastSyncState;
    _lastSyncState = next;
    if (CloudSyncService.didAuthOrSyncChange(prev, next)) {
      _reload();
    }
  }

  Future<void> _initAndLoad() async {
    try {
      final db = AppDatabase.instance;
      await db.ensureHardwareInventorySeeded(
        SeedRepository.instance.visibleHardwareRates,
      );
    } catch (_) {
      // Continue to _reload() so RBAC and data/error UI always resolve.
    }
    await _reload();
  }

  Future<void> _reload() async {
    if (mounted && (_loadError != null || !_sessionLoaded)) {
      setState(() {
        _loading = true;
        _loadError = null;
      });
    }
    CloudSession? nextSession = _session;
    bool nextSessionExpired = false;
    bool nextSessionFailed = false;
    List<ErpInventoryItemModel> nextItems = _items;
    Map<String, ErpInventoryItemModel> nextAllItemsById = _allItemsById;
    List<ErpStockTxnModel> nextTxns = _txns;
    String? nextError;
    try {
      final db = AppDatabase.instance;
      // 1. Resolve RBAC session FIRST in its own try/catch — fail CLOSED on error/expiry.
      try {
        final access = await db.getCloudAccessState();
        nextSession = access.session;
        nextSessionExpired = access.expired;
      } catch (e) {
        nextSession = null;
        nextSessionExpired = false;
        nextSessionFailed = true;
        nextItems = const [];
        nextAllItemsById = const {};
        nextTxns = const [];
        nextError = 'ตรวจสอบสิทธิ์การเข้าถึงไม่สำเร็จ: $e';
      }
      // 2. Load inventory & ledger separately so DB errors never reset _session to null.
      if (!nextSessionFailed) {
        try {
          await db.ensureHardwareInventorySeeded(
            SeedRepository.instance.visibleHardwareRates,
          );
        } catch (_) {}
        try {
          final results = await Future.wait<Object?>([
            db.listErpInventoryItems(includeDeleted: true),
            db.listErpStockTransactions(limit: 300),
          ]);
          final allItems = results[0] as List<ErpInventoryItemModel>;
          nextItems = allItems.where((i) => i.deletedAt == null).toList();
          nextAllItemsById = {for (final i in allItems) i.id: i};
          nextTxns = results[1] as List<ErpStockTxnModel>;
        } catch (e) {
          nextError = 'โหลดข้อมูลคลังสต็อกไม่สำเร็จ: $e';
        }
      }
    } finally {
      if (mounted) {
        setState(() {
          _session = nextSession;
          _sessionExpired = nextSessionExpired;
          _sessionFailed = nextSessionFailed;
          _sessionLoaded = true;
          _loadError = nextError;
          _loading = false;
          if (nextError == null || nextSessionFailed) {
            _items = nextItems;
            _allItemsById = nextAllItemsById;
            _txns = nextTxns;
          }
        });
      }
    }
  }

  Future<void> _syncNow() async {
    if (_syncing) return;
    setState(() => _syncing = true);
    final res = await CloudSyncService.instance.syncNow();
    await _reload();
    if (!mounted) return;
    setState(() => _syncing = false);
    showToolkitSnackBar(context, res.message);
  }

  List<ErpInventoryItemModel> get _lowStockItems =>
      _items.where((i) => i.isLowStock).toList();

  List<ErpInventoryItemModel> get _filteredItems {
    final q = _searchCtrl.text.trim().toLowerCase();
    return _items.where((it) {
      if (_brandFilter == 'กำหนดเอง') {
        if (!it.isCustom) return false;
      } else if (_brandFilter != 'ทั้งหมด') {
        if (it.brand.toUpperCase() != _brandFilter.toUpperCase()) return false;
      }

      if (_colorFilter != 'ทุกสี') {
        final cn = it.colorNote.trim().toLowerCase();
        if (_colorFilter == 'สเตนเลส') {
          if (!cn.contains('สเตนเลส') && !cn.contains('สแตนเลส')) return false;
        } else {
          final target = _colorFilter.replaceFirst(RegExp(r'^สี'), '').trim();
          if (!cn.startsWith(target) && !cn.contains(target)) return false;
        }
      }

      switch (_statusFilter) {
        case 'มีของ':
          if (it.qtyOnHand <= 0) return false;
          break;
        case 'ใกล้หมด':
          if (!it.isLowStock) return false;
          break;
        case 'เป็น 0':
          if (it.qtyOnHand != 0) return false;
          break;
        case 'ติดลบ':
          if (it.qtyOnHand >= 0) return false;
          break;
      }

      if (q.isNotEmpty) {
        final mktAlias =
            it.brand.toUpperCase() == 'MARKET' ? 'ชุดท้องตลาด ชุดตลาด' : '';
        final hit = it.skuCode.toLowerCase().contains(q) ||
            it.name.toLowerCase().contains(q) ||
            it.brand.toLowerCase().contains(q) ||
            mktAlias.contains(q) ||
            it.subCategory.toLowerCase().contains(q) ||
            it.location.toLowerCase().contains(q) ||
            it.colorNote.toLowerCase().contains(q);
        if (!hit) return false;
      }
      return true;
    }).toList();
  }

  List<ErpStockTxnModel> get _filteredTxns {
    final q = _ledgerSearchCtrl.text.trim().toLowerCase();
    final itemMap = _allItemsById;
    return _txns.where((t) {
      if (_ledgerTypeFilter != 'ALL' && t.txnType != _ledgerTypeFilter) {
        return false;
      }
      if (q.isNotEmpty) {
        final it = itemMap[t.itemId];
        final hit = t.txnNumber.toLowerCase().contains(q) ||
            t.refNumber.toLowerCase().contains(q) ||
            t.note.toLowerCase().contains(q) ||
            t.actorName.toLowerCase().contains(q) ||
            (it?.skuCode.toLowerCase().contains(q) ?? false) ||
            (it?.name.toLowerCase().contains(q) ?? false);
        if (!hit) return false;
      }
      return true;
    }).toList();
  }

  Future<void> _openQuickMoveDialog(
    ErpInventoryItemModel item,
    String initialType,
  ) async {
    if (_loading || !_sessionLoaded || _sessionFailed || _loadError != null) {
      return;
    }
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _QuickStockMoveDialog(
        item: item,
        initialType: initialType,
        canOffice: _canOffice,
        actorName: _actorName,
      ),
    );
    if (saved == true) {
      await _reload();
    }
  }

  Future<void> _openItemDetailSheet(ErpInventoryItemModel item) async {
    if (_loading || !_sessionLoaded || _sessionFailed || _loadError != null) {
      return;
    }
    await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      enableDrag: false,
      builder: (_) => _InventoryItemDetailSheet(
        item: item,
        canOffice: _canOffice,
        actorName: _actorName,
      ),
    );
    if (!mounted) return;
    await _reload();
  }

  Future<void> _openCreateCustomSkuSheet({ErpInventoryItemModel? templateItem}) async {
    if (_loading || _loadError != null || !_canOffice) return;
    final created = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      enableDrag: false,
      builder: (_) => _CreateCustomSkuSheet(
        existingItems: _items,
        actorName: _actorName,
        templateItem: templateItem,
      ),
    );
    if (created == true) {
      await _reload();
    }
  }

  Future<void> _pickPoAndReceive() async {
    if (_loading || _loadError != null || !_canOffice || _openingSheet) return;
    _openingSheet = true;
    try {
      bool canOfficeNow = false;
      try {
        final access = await AppDatabase.instance.getCloudAccessState();
        canOfficeNow = !access.expired &&
            (access.session != null && access.session!.canAccessOffice);
      } catch (_) {
        canOfficeNow = false;
      }
      if (!mounted) return;
      if (!canOfficeNow) {
        showToolkitSnackBar(
          context,
          'สิทธิ์เฉพาะบัญชีสำนักงาน (OFFICE) หรือเจ้าของกิจการ (OWNER) เท่านั้น',
        );
        return;
      }
      final allPos = await AppDatabase.instance.listErpDocuments(poOnly: true);
      final pos = allPos.where((d) => d.status != 'CANCELLED').toList();
      if (!mounted) return;
      if (pos.isEmpty) {
        showToolkitSnackBar(context, 'ยังไม่มีใบสั่งซื้อ (PO) ที่ใช้งานได้ — กดสร้าง PO ก่อนรับเข้าสต็อก');
        return;
      }
      final picked = await showModalBottomSheet<ErpDocumentModel>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (ctx) => _SimplePickerSheet<ErpDocumentModel>(
          title: 'เลือกใบสั่งซื้อ (PO) เพื่อรับเข้าสต็อก',
          items: pos,
          titleBuilder: (po) => '${po.docNumber} · ${po.customerName}',
          subtitleBuilder: (po) =>
              '${ErpCalc.formatThaiDate(po.issueDate)} · ${po.items.length} รายการ · ฿${_invMoneyFmt.format(po.grandTotal)}',
          icon: Icons.shopping_cart_outlined,
        ),
      );
      if (picked == null || !mounted) return;
      await openPoStockReceiveSheet(context, picked);
      await _reload();
    } finally {
      _openingSheet = false;
    }
  }

  Future<void> _pickProjectAndIssue() async {
    if (_loading || !_sessionLoaded || _sessionFailed || _loadError != null || _openingSheet) {
      return;
    }
    _openingSheet = true;
    try {
      final projects = await AppDatabase.instance.listProjects();
      if (!mounted) return;
      if (projects.isEmpty) {
        showToolkitSnackBar(context, 'ยังไม่มีโปรเจกต์ที่บันทึกไว้');
        return;
      }
      final picked = await showModalBottomSheet<SavedProject>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (ctx) => _SimplePickerSheet<SavedProject>(
          title: 'เลือกโปรเจกต์เพื่อเบิก / คืนอุปกรณ์',
          items: projects,
          titleBuilder: (p) => p.name,
          subtitleBuilder: (p) =>
              '${p.items.length} บาน · อัปเดต ${DateFormat('dd/MM/yyyy').format(p.updatedAt.toLocal())}',
          icon: Icons.folder_outlined,
        ),
      );
      if (picked == null || !mounted) return;
      await openProjectStockIssueSheet(context, picked);
      await _reload();
    } finally {
      _openingSheet = false;
    }
  }

  Future<void> _createLowStockPo() async {
    final lowItems = _lowStockItems;
    if (_loading || !_canOffice || _creatingPo || lowItems.isEmpty) return;

    setState(() => _creatingPo = true);
    try {
      final db = AppDatabase.instance;
      bool canOfficeNow = false;
      try {
        final access = await db.getCloudAccessState();
        canOfficeNow = !access.expired &&
            (access.session != null && access.session!.canAccessOffice);
      } catch (_) {
        canOfficeNow = false;
      }
      if (!mounted) return;
      if (!canOfficeNow) {
        showToolkitSnackBar(
          context,
          'สิทธิ์เฉพาะบัญชีสำนักงาน (OFFICE) หรือเจ้าของกิจการ (OWNER) เท่านั้น',
        );
        return;
      }
      final poNumber = await _nextLocalPoNumber();
      final now = DateTime.now();
      final isoDate = DateFormat('yyyy-MM-dd').format(now);

      final lines = lowItems.map((it) {
        final qty = it.suggestedReorderQty;
        final lineTotal = ErpCalc.round2(qty * it.unitCost);
        final metaParts = <String>[
          if (it.brand.isNotEmpty) it.brand,
          if (it.colorNote.isNotEmpty) it.colorNote,
          'คงเหลือ ${_fmtStockQty(it.qtyOnHand)} / Min ${_fmtStockQty(it.minStock)}',
        ];
        return ErpDocLineModel(
          itemCode: it.skuCode,
          description: it.name,
          subText: metaParts.join(' · '),
          imageUrl: it.imageUrl,
          quantity: qty,
          unit: it.unit,
          unitPrice: it.unitCost,
          discount: 0,
          lineTotal: lineTotal,
        );
      }).toList();

      final totals = ErpCalc.calculateDocumentTotals(
        items: lines
            .map((l) => (quantity: l.quantity, unitPrice: l.unitPrice, discount: 0.0))
            .toList(),
        vatMode: 'EXCLUDE_VAT',
        vatRate: 7.0,
      );

      final po = ErpDocumentModel(
        id: db.generateLocalId('doc'),
        docType: 'PO',
        docNumber: poNumber,
        status: 'PENDING',
        issueDate: isoDate,
        customerName: 'ผู้จำหน่ายอุปกรณ์ (รอระบุ)',
        projectName: 'สั่งซื้อเติมสต็อกของใกล้หมด',
        vatMode: 'EXCLUDE_VAT',
        vatRate: 7.0,
        subtotal: totals.subtotal,
        priceBeforeVat: totals.priceBeforeVat,
        vatAmount: totals.vatAmount,
        grandTotal: totals.grandTotal,
        netPayable: totals.netPayable,
        bahtText: totals.bahtText,
        notes: 'สร้างอัตโนมัติจากรายการของใกล้หมด (${lowItems.length} รายการ)',
        items: lines,
        updatedAt: now.toUtc().toIso8601String(),
        syncStatus: 'pending',
      );

      await db.upsertErpDocument(po);
      CloudSyncService.instance.syncNow();
      if (!mounted) return;
      showToolkitSnackBar(
        context,
        'สร้างใบสั่งซื้อ $poNumber (${lowItems.length} รายการ) เรียบร้อย',
      );
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const ErpSalesDocsScreen(poOnly: true)),
      );
      await _reload();
    } catch (e) {
      if (mounted) {
        showToolkitSnackBar(context, 'สร้างใบสั่งซื้อไม่สำเร็จ: $e');
      }
    } finally {
      if (mounted) setState(() => _creatingPo = false);
    }
  }

  Future<void> _handleExportAction(String action) async {
    if (_loading || !_sessionLoaded || _sessionFailed || _loadError != null) {
      return;
    }
    bool canOfficeNow = false;
    try {
      final access = await AppDatabase.instance.getCloudAccessState();
      canOfficeNow = !access.expired &&
          (access.session != null && access.session!.canAccessOffice);
    } catch (_) {
      canOfficeNow = false;
    }
    if (!mounted) return;
    if (action == 'csv_stock') {
      final csv = buildInventoryStockCsv(_items, canSeeCost: canOfficeNow);
      await Clipboard.setData(ClipboardData(text: csv));
      String savedNote = '';
      try {
        final dir = await getTemporaryDirectory();
        final file = File(
          '${dir.path}/stock_inventory_${_todayIsoDate()}.csv',
        );
        await file.writeAsString(csv, flush: true);
        savedNote = ' และบันทึกไฟล์ชั่วคราวแล้ว';
      } catch (_) {}
      if (!mounted) return;
      showToolkitSnackBar(
        context,
        'คัดลอก CSV สต็อก (${_items.length} รายการ) ลงคลิปบอร์ดแล้ว$savedNote',
      );
      return;
    }

    if (action == 'csv_ledger') {
      final csv =
          buildStockLedgerCsv(_txns, _allItemsById, canSeeCost: canOfficeNow);
      await Clipboard.setData(ClipboardData(text: csv));
      if (!mounted) return;
      showToolkitSnackBar(
        context,
        'คัดลอก CSV Stock Card (${_txns.length} รายการ) ลงคลิปบอร์ดแล้ว',
      );
      return;
    }

    if (action == 'pdf_stock') {
      if (_exportingPdf) return;
      setState(() => _exportingPdf = true);
      try {
        final shop = await AppDatabase.instance.getShopInfo();
        final bytes = await buildInventoryStockSheetPdf(
          items: _filteredItems.isEmpty ? _items : _filteredItems,
          shop: shop,
          canSeeCost: canOfficeNow,
        );
        await Printing.sharePdf(
          bytes: bytes,
          filename: 'stock_sheet_${_todayIsoDate()}.pdf',
        );
      } catch (e) {
        if (!mounted) return;
        showToolkitSnackBar(context, 'สร้าง PDF ไม่สำเร็จ: $e');
      } finally {
        if (mounted) setState(() => _exportingPdf = false);
      }
    }
  }

  Widget _buildThumbnail(
    ErpInventoryItemModel item, {
    double size = 44,
    bool enableZoom = true,
  }) =>
      _buildInventoryItemThumbnail(
        context,
        item,
        size: size,
        enableZoom: enableZoom,
      );

  Widget _buildKpiBar() {
    final lowCount = _lowStockItems.length;
    final inStockCount = _items.where((i) => i.qtyOnHand > 0).length;
    final totalValuation = _items.fold<double>(0.0, (s, i) => s + i.stockValue);

    Widget kpiCard({
      required String label,
      required String value,
      required Color valueColor,
      Color bg = Colors.white,
      Color border = ToolkitColors.cardBorder,
    }) {
      return Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11,
                  color: ToolkitColors.slateMuted,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  value,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: valueColor,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
      child: Row(
        children: [
          kpiCard(
            label: 'ทั้งหมด',
            value: '${_invIntFmt.format(_items.length)} รายการ',
            valueColor: ToolkitColors.slateDark,
          ),
          const SizedBox(width: 8),
          kpiCard(
            label: 'ใกล้หมด',
            value: '${_invIntFmt.format(lowCount)} รายการ',
            valueColor:
                lowCount > 0 ? const Color(0xFFDC2626) : ToolkitColors.successGreen,
            bg: lowCount > 0 ? const Color(0xFFFEF2F2) : Colors.white,
            border: lowCount > 0 ? const Color(0xFFFECACA) : ToolkitColors.cardBorder,
          ),
          const SizedBox(width: 8),
          if (_canOffice)
            kpiCard(
              label: 'มูลค่าสต็อก',
              value: '฿${_invIntFmt.format(totalValuation.round())}',
              valueColor: ToolkitColors.royalBlue,
              bg: ToolkitColors.softBlueBg,
              border: const Color(0xFFBFDBFE),
            )
          else
            kpiCard(
              label: 'มีของในคลัง',
              value: '${_invIntFmt.format(inStockCount)} รายการ',
              valueColor: ToolkitColors.successGreen,
            ),
        ],
      ),
    );
  }

  Widget _buildQuickActionBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 2, 12, 6),
      child: Row(
        children: [
          if (_canOffice) ...[
            Expanded(
              child: OutlinedButton.icon(
                key: const ValueKey('inv_btn_receive_po'),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                  backgroundColor: Colors.white,
                  foregroundColor: const Color(0xFF047857),
                  side: const BorderSide(color: Color(0xFFA7F3D0)),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                onPressed: _pickPoAndReceive,
                icon: const Icon(Icons.move_to_inbox_rounded, size: 17),
                label: const Text(
                  'รับเข้าจากใบ PO',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
              ),
            ),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: OutlinedButton.icon(
              key: const ValueKey('inv_btn_issue_project'),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                backgroundColor: Colors.white,
                foregroundColor: ToolkitColors.royalBlue,
                side: const BorderSide(color: Color(0xFFBFDBFE)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onPressed: _pickProjectAndIssue,
              icon: const Icon(Icons.engineering_outlined, size: 17),
              label: Text(
                _canOffice ? 'เบิกตามโปรเจกต์' : 'เบิก/คืนอุปกรณ์ตามโปรเจกต์',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildItemCard(ErpInventoryItemModel item, {bool showReorderHint = false}) {
    final isNeg = item.qtyOnHand < 0;
    final isLow = item.isLowStock;
    final qtyColor = isNeg
        ? const Color(0xFFDC2626)
        : (isLow
            ? const Color(0xFFD97706)
            : (item.qtyOnHand > 0
                ? const Color(0xFF059669)
                : ToolkitColors.slateMuted));

    final metaParts = <String>[
      if (item.subCategory.isNotEmpty) item.subCategory,
      if (item.colorNote.isNotEmpty && item.colorNote != 'ไม่มีสี') item.colorNote,
      if (item.location.isNotEmpty) 'ชั้น: ${item.location}',
    ];

    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => _openItemDetailSheet(item),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isNeg
                ? const Color(0xFFFCA5A5)
                : (isLow ? const Color(0xFFFCD34D) : ToolkitColors.cardBorder),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildThumbnail(item, size: 44),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 5,
                        runSpacing: 3,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: ToolkitColors.softBlueBg,
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: Text(
                              item.skuCode,
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: ToolkitColors.royalBlue,
                              ),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF1F5F9),
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: Text(
                              item.isCustom
                                  ? 'กำหนดเอง'
                                  : (item.brand.toUpperCase() == 'MARKET'
                                      ? 'ชุดท้องตลาด'
                                      : item.brand),
                              style: const TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: ToolkitColors.slateBody,
                              ),
                            ),
                          ),
                          if (item.colorNote.trim().isNotEmpty &&
                              item.colorNote.trim() != 'ไม่มีสี')
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 1.5,
                              ),
                              decoration: BoxDecoration(
                                color: item.colorNote.trim().startsWith('ดำ')
                                    ? const Color(0xFF1E293B)
                                    : (item.colorNote.trim().startsWith('ขาว')
                                        ? Colors.white
                                        : (item.colorNote.trim().startsWith('ชา') ||
                                                item.colorNote.trim().startsWith('บรอนซ์')
                                            ? const Color(0xFFFEF3C7)
                                            : const Color(0xFFE0F2FE))),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: item.colorNote.trim().startsWith('ดำ')
                                      ? const Color(0xFF1E293B)
                                      : (item.colorNote.trim().startsWith('ขาว')
                                          ? const Color(0xFFCBD5E1)
                                          : (item.colorNote.trim().startsWith('ชา') ||
                                                  item.colorNote.trim().startsWith('บรอนซ์')
                                              ? const Color(0xFFF59E0B)
                                              : const Color(0xFF7DD3FC))),
                                ),
                              ),
                              child: Text(
                                formatHardwareColorBadgeLabel(item.colorNote),
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: item.colorNote.trim().startsWith('ดำ')
                                      ? Colors.white
                                      : (item.colorNote.trim().startsWith('ชา') ||
                                              item.colorNote.trim().startsWith('บรอนซ์')
                                          ? const Color(0xFF92400E)
                                          : ToolkitColors.slateDark),
                                ),
                              ),
                            ),
                          if (isLow)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 1.5,
                              ),
                              decoration: BoxDecoration(
                                color: isNeg
                                    ? const Color(0xFFFEE2E2)
                                    : const Color(0xFFFEF3C7),
                                borderRadius: BorderRadius.circular(5),
                              ),
                              child: Text(
                                isNeg ? 'ติดลบ' : 'ใกล้หมด',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: isNeg
                                      ? const Color(0xFFB91C1C)
                                      : const Color(0xFFB45309),
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        item.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: ToolkitColors.slateDark,
                        ),
                      ),
                      if (metaParts.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          metaParts.join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: ToolkitColors.slateMuted,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      _fmtStockQty(item.qtyOnHand),
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: qtyColor,
                        height: 1.1,
                      ),
                    ),
                    Text(
                      item.unit,
                      style: const TextStyle(
                        fontSize: 11,
                        color: ToolkitColors.slateMuted,
                      ),
                    ),
                    if (item.minStock > 0)
                      Text(
                        'Min: ${_fmtStockQty(item.minStock)}',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: isLow
                              ? const Color(0xFFB45309)
                              : ToolkitColors.slateMuted,
                        ),
                      ),
                    if (_canOffice && item.unitCost > 0)
                      Text(
                        '฿${_invMoneyFmt.format(item.unitCost)}',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: ToolkitColors.slateBody,
                        ),
                      ),
                  ],
                ),
              ],
            ),
            if (showReorderHint) ...[
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFFBEB),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFFDE68A)),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.shopping_bag_outlined,
                      size: 14,
                      color: Color(0xFFB45309),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'แนะนำสั่งเพิ่ม: ${_fmtStockQty(item.suggestedReorderQty)} ${item.unit}',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF92400E),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                if (_canOffice)
                  _compactActionBtn(
                    label: '+ รับเข้า',
                    color: const Color(0xFF047857),
                    bg: const Color(0xFFECFDF5),
                    border: const Color(0xFFA7F3D0),
                    onPressed: () => _openQuickMoveDialog(item, 'IN'),
                  ),
                _compactActionBtn(
                  label: '- เบิกออก',
                  color: const Color(0xFFDC2626),
                  bg: const Color(0xFFFEF2F2),
                  border: const Color(0xFFFECACA),
                  onPressed: () => _openQuickMoveDialog(item, 'OUT'),
                ),
                if (_canOffice)
                  _compactActionBtn(
                    label: 'ปรับยอด',
                    color: const Color(0xFFB45309),
                    bg: const Color(0xFFFFFBEB),
                    border: const Color(0xFFFDE68A),
                    onPressed: () => _openQuickMoveDialog(item, 'ADJUST'),
                  )
                else
                  _compactActionBtn(
                    label: '+ คืนคลัง',
                    color: ToolkitColors.royalBlue,
                    bg: ToolkitColors.softBlueBg,
                    border: const Color(0xFFBFDBFE),
                    onPressed: () => _openQuickMoveDialog(item, 'RETURN'),
                  ),
                if (_canOffice)
                  _compactActionBtn(
                    label: '+ เพิ่มสีอื่น',
                    color: const Color(0xFF4338CA),
                    bg: const Color(0xFFEEF2FF),
                    border: const Color(0xFFC7D2FE),
                    onPressed: () => _openCreateCustomSkuSheet(templateItem: item),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _compactActionBtn({
    required String label,
    required Color color,
    required Color bg,
    required Color border,
    required VoidCallback onPressed,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onPressed,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: border),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
      ),
    );
  }

  Widget _buildStockListTab() {
    final brands = <String>[
      'ทั้งหมด',
      'MARKET',
      'ALUMET',
      'VVP',
      'RP',
      'กำหนดเอง',
    ];
    for (final it in _items) {
      if (!it.isCustom &&
          it.brand.isNotEmpty &&
          !brands.contains(it.brand.toUpperCase()) &&
          !brands.contains(it.brand)) {
        brands.add(it.brand);
      }
    }
    const statuses = ['ทั้งหมด', 'มีของ', 'ใกล้หมด', 'เป็น 0', 'ติดลบ'];
    final filtered = _filteredItems;

    return CustomScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverToBoxAdapter(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                child: TextField(
                  key: const ValueKey('inv_search_field'),
                  controller: _searchCtrl,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    hintText: 'ค้นหารหัส SKU, ชื่ออุปกรณ์, ตำแหน่งเก็บ...',
                    hintStyle: const TextStyle(fontSize: 12.5),
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
                    suffixIcon: _searchCtrl.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear_rounded, size: 18),
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() {});
                            },
                          )
                        : null,
                    isDense: true,
                    filled: true,
                    fillColor: Colors.white,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide:
                          const BorderSide(color: ToolkitColors.cardBorder),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide:
                          const BorderSide(color: ToolkitColors.cardBorder),
                    ),
                  ),
                ),
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
                child: Row(
                  children: brands.map((b) {
                    final sel = _brandFilter == b;
                    final chipLabel =
                        b.toUpperCase() == 'MARKET' ? 'ชุดท้องตลาด' : b;
                    return Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text(chipLabel,
                            style: const TextStyle(fontSize: 11.5)),
                        selected: sel,
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        onSelected: (_) => setState(() => _brandFilter = b),
                      ),
                    );
                  }).toList(),
                ),
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                child: Row(
                  children: const [
                    'ทุกสี',
                    'สีขาว',
                    'สีดำ',
                    'สีเงิน',
                    'สีชา',
                    'สีบรอนซ์',
                    'สีเทา',
                    'สเตนเลส',
                  ].map((cf) {
                    final sel = _colorFilter == cf;
                    return Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text(cf, style: const TextStyle(fontSize: 11.5)),
                        selected: sel,
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        onSelected: (_) => setState(() => _colorFilter = cf),
                      ),
                    );
                  }).toList(),
                ),
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(12, 2, 12, 6),
                child: Row(
                  children: statuses.map((s) {
                    final sel = _statusFilter == s;
                    return Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: FilterChip(
                        label: Text(s, style: const TextStyle(fontSize: 11.5)),
                        selected: sel,
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        onSelected: (_) => setState(() => _statusFilter = s),
                      ),
                    );
                  }).toList(),
                ),
              ),
            ],
          ),
        ),
        if (filtered.isEmpty)
          const SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'ไม่พบรายการอุปกรณ์ตามเงื่อนไขที่เลือก',
                  style: TextStyle(color: ToolkitColors.slateMuted),
                ),
              ),
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
            sliver: SliverList.separated(
              itemCount: filtered.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (_, idx) => _buildItemCard(filtered[idx]),
            ),
          ),
      ],
    );
  }

  Widget _buildLowStockTab() {
    final lowItems = _lowStockItems;
    if (lowItems.isEmpty) {
      return const Center(
        child: SingleChildScrollView(
          padding: EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.check_circle_outline_rounded,
                size: 48,
                color: ToolkitColors.successGreen,
              ),
              SizedBox(height: 10),
              Text(
                'ไม่มีรายการอุปกรณ์ใกล้หมดในขณะนี้',
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                  color: ToolkitColors.slateDark,
                ),
              ),
              SizedBox(height: 4),
              Text(
                'แตะรายการอุปกรณ์เพื่อตั้งค่าจุดสั่งซื้อขั้นต่ำ (Min Stock) ให้ระบบแจ้งเตือนอัตโนมัติ',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.5, color: ToolkitColors.slateMuted),
              ),
            ],
          ),
        ),
      );
    }

    return CustomScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        if (_canOffice)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  key: const ValueKey('inv_btn_low_stock_po'),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFD97706),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: _creatingPo ? null : _createLowStockPo,
                  icon: const Icon(Icons.shopping_cart_checkout_rounded,
                      size: 20),
                  label: Text(
                    _creatingPo
                        ? 'กำลังสร้างใบสั่งซื้อ (PO)...'
                        : 'ออกใบสั่งซื้อ (PO) ของใกล้หมด (${lowItems.length} รายการ)',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontWeight: FontWeight.w700, fontSize: 13),
                  ),
                ),
              ),
            ),
          ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
          sliver: SliverList.separated(
            itemCount: lowItems.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (_, idx) =>
                _buildItemCard(lowItems[idx], showReorderHint: true),
          ),
        ),
      ],
    );
  }

  Widget _buildStockCardTab() {
    final itemMap = _allItemsById;
    final txns = _filteredTxns;
    const typeFilters = [
      ('ALL', 'ทั้งหมด'),
      ('IN', 'รับเข้า'),
      ('OUT', 'เบิกออก'),
      ('ADJUST', 'ปรับยอด'),
      ('RETURN', 'คืนคลัง'),
    ];

    return CustomScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverToBoxAdapter(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                child: TextField(
                  controller: _ledgerSearchCtrl,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    hintText: 'ค้นหาเลขที่ STK, รหัส SKU, โปรเจกต์, หมายเหตุ...',
                    hintStyle: const TextStyle(fontSize: 12.5),
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
                    isDense: true,
                    filled: true,
                    fillColor: Colors.white,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide:
                          const BorderSide(color: ToolkitColors.cardBorder),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide:
                          const BorderSide(color: ToolkitColors.cardBorder),
                    ),
                  ),
                ),
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(12, 2, 12, 6),
                child: Row(
                  children: typeFilters.map((entry) {
                    final sel = _ledgerTypeFilter == entry.$1;
                    return Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text(entry.$2,
                            style: const TextStyle(fontSize: 11.5)),
                        selected: sel,
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        onSelected: (_) =>
                            setState(() => _ledgerTypeFilter = entry.$1),
                      ),
                    );
                  }).toList(),
                ),
              ),
            ],
          ),
        ),
        if (txns.isEmpty)
          const SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  'ยังไม่มีประวัติความเคลื่อนไหวสต็อก',
                  style: TextStyle(color: ToolkitColors.slateMuted),
                ),
              ),
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
            sliver: SliverList.separated(
              itemCount: txns.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (_, idx) {
                    final t = txns[idx];
                    final it = itemMap[t.itemId];
                    final c = _txnTypeColor(t.txnType);
                    final deltaStr =
                        '${t.qtyDelta >= 0 ? '+' : ''}${_fmtStockQty(t.qtyDelta)}';
                    return Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: ToolkitColors.cardBorder),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: c.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  _txnTypeThai(t.txnType),
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: c,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  '${t.txnNumber} · ${ErpCalc.formatThaiDate(t.transactedAt)}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    color: ToolkitColors.slateMuted,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              Text(
                                deltaStr,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                  color: c,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              if (it != null &&
                                  it.localAssetImagePath.isNotEmpty) ...[
                                _buildThumbnail(it, size: 36),
                                const SizedBox(width: 8),
                              ],
                              Expanded(
                                child: Text(
                                  it != null
                                      ? '${it.skuCode} · ${it.name}'
                                      : t.itemId,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: ToolkitColors.slateDark,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Wrap(
                            spacing: 8,
                            runSpacing: 3,
                            children: [
                              Text(
                                'คงเหลือ: ${_fmtStockQty(t.qtyBefore)} → ${_fmtStockQty(t.qtyAfter)} ${it?.unit ?? ''}',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  color: ToolkitColors.slateBody,
                                ),
                              ),
                              if (t.refNumber.isNotEmpty)
                                Text(
                                  '${_refTypeThai(t.refType)}: ${t.refNumber}',
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    color: ToolkitColors.royalBlue,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              if (t.syncStatus != 'synced')
                                const Text(
                                  '• รอซิงค์',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: Color(0xFFD97706),
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                            ],
                          ),
                          if (t.note.isNotEmpty || t.actorName.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              [
                                if (t.actorName.isNotEmpty) 'โดย ${t.actorName}',
                                if (t.note.isNotEmpty) t.note,
                              ].join(' · '),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 11.5,
                                color: ToolkitColors.slateMuted,
                              ),
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final lowCount = _lowStockItems.length;

    return Scaffold(
      backgroundColor: ToolkitColors.bgScaffold,
      appBar: AppBar(
        title: const Text('คลังสต็อกอุปกรณ์'),
        actions: [
          IconButton(
            key: const ValueKey('inv_btn_open_tools'),
            tooltip: 'สต๊อกเครื่องมือช่าง & เบิกใช้',
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const ErpToolsScreen()),
              );
            },
            icon: const Icon(Icons.handyman_outlined),
          ),
          IconButton(
            tooltip: 'ซิงค์คลาวด์',
            onPressed: _syncing ? null : _syncNow,
            icon: _syncing
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.sync_rounded),
          ),
          if (!_loading && _loadError == null && _canOffice)
            IconButton(
              key: const ValueKey('inv_btn_add_sku'),
              tooltip: 'เพิ่มอุปกรณ์ใหม่',
              onPressed: () => _openCreateCustomSkuSheet(),
              icon: const Icon(Icons.add_box_outlined),
            ),
          PopupMenuButton<String>(
            enabled: !_loading && _loadError == null && !_exportingPdf,
            tooltip: 'ส่งออกข้อมูล',
            icon: _exportingPdf
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.download_outlined),
            onSelected: _handleExportAction,
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: 'csv_stock',
                child: Text('ส่งออก CSV สต็อก (UTF-8)'),
              ),
              PopupMenuItem(
                value: 'csv_ledger',
                child: Text('ส่งออก CSV Stock Card'),
              ),
              PopupMenuItem(
                value: 'pdf_stock',
                child: Text('พิมพ์ใบเช็คสต็อก PDF (A4)'),
              ),
            ],
          ),
        ],
        bottom: TabBar(
          controller: _tabCtrl,
          labelColor: ToolkitColors.royalBlue,
          unselectedLabelColor: ToolkitColors.slateMuted,
          indicatorColor: ToolkitColors.royalBlue,
          labelPadding: const EdgeInsets.symmetric(horizontal: 4),
          labelStyle: const TextStyle(
            fontFamily: 'Sarabun',
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
          tabs: [
            const Tab(text: 'คงเหลือ'),
            Tab(text: 'ใกล้หมด ($lowCount)'),
            const Tab(text: 'Stock Card'),
          ],
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _loadError != null
              ? Center(
                  child: SingleChildScrollView(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Container(
                        constraints: const BoxConstraints(maxWidth: 420),
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: ToolkitColors.cardBorder),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFEF2F2),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: const Icon(
                                Icons.error_outline_rounded,
                                color: Color(0xFFDC2626),
                                size: 28,
                              ),
                            ),
                            const SizedBox(height: 12),
                            const Text(
                              'ไม่สามารถโหลดข้อมูลคลังสต็อกได้',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 15.5,
                                color: ToolkitColors.slateDark,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              _loadError!,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 13,
                                height: 1.45,
                                color: ToolkitColors.slateMuted,
                              ),
                            ),
                            const SizedBox(height: 14),
                            FilledButton.icon(
                              onPressed: _reload,
                              style: FilledButton.styleFrom(
                                backgroundColor: ToolkitColors.royalBlue,
                                foregroundColor: Colors.white,
                              ),
                              icon: const Icon(Icons.refresh_rounded, size: 18),
                              label: const Text('ลองใหม่'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                )
              : Column(
                  children: [
                    MediaQuery.viewInsetsOf(context).bottom <= 0
                        ? Column(
                            key: const ValueKey('inv_top_bars'),
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _buildKpiBar(),
                              _buildQuickActionBar(),
                            ],
                          )
                        : const SizedBox.shrink(
                            key: ValueKey('inv_top_bars_hidden'),
                          ),
                    Expanded(
                      key: const ValueKey('inv_tab_bar_view_expanded'),
                      child: TabBarView(
                        controller: _tabCtrl,
                        children: [
                          _buildStockListTab(),
                          _buildLowStockTab(),
                          _buildStockCardTab(),
                        ],
                      ),
                    ),
                  ],
                ),
    );
  }
}

// =============================================================================
// QUICK STOCK MOVEMENT DIALOG (+ รับเข้า / - เบิกออก / ปรับยอด / คืนคลัง)
// =============================================================================

class _QuickStockMoveDialog extends StatefulWidget {
  final ErpInventoryItemModel item;
  final String initialType;
  final bool canOffice;
  final String actorName;

  const _QuickStockMoveDialog({
    required this.item,
    required this.initialType,
    required this.canOffice,
    required this.actorName,
  });

  @override
  State<_QuickStockMoveDialog> createState() => _QuickStockMoveDialogState();
}

class _QuickStockMoveDialogState extends State<_QuickStockMoveDialog> {
  late String _txnType;
  late final TextEditingController _qtyCtrl;
  late final TextEditingController _costCtrl;
  late final TextEditingController _refCtrl;
  late final TextEditingController _noteCtrl;
  bool _adjustByTargetQty = true;
  bool _updateUnitCost = false;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _txnType = widget.initialType;
    _qtyCtrl = TextEditingController(
      text: _txnType == 'ADJUST' ? _fmtStockQty(widget.item.qtyOnHand) : '1',
    );
    _costCtrl = TextEditingController(
      text: widget.item.unitCost > 0 ? widget.item.unitCost.toStringAsFixed(2) : '',
    );
    _refCtrl = TextEditingController();
    _noteCtrl = TextEditingController();
  }

  @override
  void dispose() {
    _qtyCtrl.dispose();
    _costCtrl.dispose();
    _refCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving) return;
    final parsed = _parseStockNum(_qtyCtrl.text);
    if (parsed == null || !parsed.isFinite || parsed.abs() > ErpCalc.maxSafeBaht) {
      setState(() => _error = 'กรุณากรอกจำนวนเป็นตัวเลขที่ถูกต้อง');
      return;
    }
    if (_txnType != 'ADJUST' && parsed <= 0) {
      setState(() => _error = 'จำนวนต้องมากกว่า 0');
      return;
    }
    final rawCostText = _costCtrl.text.trim();
    double? validatedCost;
    if (widget.canOffice && _txnType == 'IN' && rawCostText.isNotEmpty) {
      final parsedCost = _parseStockNum(rawCostText);
      if (parsedCost == null ||
          !parsedCost.isFinite ||
          parsedCost < 0 ||
          parsedCost > ErpCalc.maxSafeBaht) {
        setState(() => _error = 'กรุณากรอกต้นทุน/หน่วยเป็นตัวเลขที่ถูกต้อง (>= 0)');
        return;
      }
      validatedCost = ErpCalc.round2(parsedCost);
    }

    final txnType = _txnType;
    final adjustByTargetQty = _adjustByTargetQty;
    final updateUnitCost = _updateUnitCost;
    final refNum = _refCtrl.text.trim();
    final note = _noteCtrl.text.trim();

    setState(() {
      _error = null;
      _saving = true;
    });

    try {
      final db = AppDatabase.instance;
      bool canOfficeNow = false;
      try {
        final access = await db.getCloudAccessState();
        canOfficeNow = !access.expired &&
            (access.session != null && access.session!.canAccessOffice);
      } catch (_) {
        canOfficeNow = false;
      }
      if (!mounted) return;
      if ((txnType == 'IN' || txnType == 'ADJUST') && !canOfficeNow) {
        setState(() {
          _saving = false;
          _error = 'สิทธิ์เฉพาะบัญชีสำนักงาน (OFFICE) หรือเจ้าของกิจการ (OWNER) เท่านั้น';
        });
        return;
      }

      double delta;
      if (txnType == 'ADJUST') {
        if (adjustByTargetQty) {
          final fresh = await db.getErpInventoryItem(widget.item.id);
          delta = ErpCalc.round2(parsed - (fresh?.qtyOnHand ?? widget.item.qtyOnHand));
        } else {
          delta = ErpCalc.round2(parsed);
        }
      } else {
        delta = ErpCalc.round2(txnType == 'OUT' ? -parsed.abs() : parsed.abs());
      }

      if (!delta.isFinite || delta == 0) {
        if (mounted) {
          setState(() {
            _saving = false;
            _error = 'จำนวนเปลี่ยนแปลงเป็น 0 กรุณาตรวจสอบยอดใหม่';
          });
        }
        return;
      }

      await db.recordLocalStockMovement(
        itemId: widget.item.id,
        txnType: txnType,
        qtyDelta: delta,
        unitCost: (canOfficeNow && txnType == 'IN') ? validatedCost : null,
        updateUnitCost: canOfficeNow && txnType == 'IN' && updateUnitCost,
        refType: txnType == 'ADJUST' ? 'COUNT' : 'MANUAL',
        refNumber: refNum,
        note: note,
        actorName: widget.actorName,
        transactedAt: _todayIsoDate(),
      );
      CloudSyncService.instance.syncNow();
      if (!mounted) return;
      if (ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'บันทึกสต็อกไม่สำเร็จ: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final allowedTypes = widget.canOffice
        ? const [
            ('IN', 'รับเข้า (+)'),
            ('OUT', 'เบิกออก (-)'),
            ('ADJUST', 'ปรับยอด'),
            ('RETURN', 'คืนคลัง (+)'),
          ]
        : const [
            ('OUT', 'เบิกออก (-)'),
            ('RETURN', 'คืนคลัง (+)'),
          ];

    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        title: Text(
          '${_txnTypeThai(_txnType)} · ${widget.item.skuCode}',
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (widget.item.localAssetImagePath.isNotEmpty) ...[
                  _buildInventoryItemThumbnail(
                    context,
                    widget.item,
                    size: 42,
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.item.name,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: ToolkitColors.slateDark,
                        ),
                      ),
                      Text(
                        'คงเหลือปัจจุบัน: ${_fmtStockQty(widget.item.qtyOnHand)} ${widget.item.unit}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: ToolkitColors.slateMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: allowedTypes.map((e) {
                return ChoiceChip(
                  label: Text(e.$2, style: const TextStyle(fontSize: 11.5)),
                  selected: _txnType == e.$1,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) {
                    setState(() {
                      _txnType = e.$1;
                      if (_txnType == 'ADJUST' && _adjustByTargetQty) {
                        _qtyCtrl.text = _fmtStockQty(widget.item.qtyOnHand);
                      } else if (_qtyCtrl.text.trim().isEmpty) {
                        _qtyCtrl.text = '1';
                      }
                    });
                  },
                );
              }).toList(),
            ),
            if (_txnType == 'ADJUST') ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                children: [
                  ChoiceChip(
                    label: const Text('ระบุยอดนับจริง', style: TextStyle(fontSize: 11.5)),
                    selected: _adjustByTargetQty,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => setState(() => _adjustByTargetQty = true),
                  ),
                  ChoiceChip(
                    label: const Text('ระบุส่วนต่าง (+/-)', style: TextStyle(fontSize: 11.5)),
                    selected: !_adjustByTargetQty,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => setState(() => _adjustByTargetQty = false),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 10),
            TextField(
              controller: _qtyCtrl,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
                signed: true,
              ),
              decoration: InputDecoration(
                labelText: _txnType == 'ADJUST'
                    ? (_adjustByTargetQty
                        ? 'ยอดคงเหลือนับได้จริง (${widget.item.unit}) *'
                        : 'จำนวนส่วนต่าง (+/- ${widget.item.unit}) *')
                    : 'จำนวน (${widget.item.unit}) *',
                border: const OutlineInputBorder(),
                isDense: true,
              ),
            ),
            if (widget.canOffice && _txnType == 'IN') ...[
              const SizedBox(height: 10),
              TextField(
                controller: _costCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'ต้นทุน/หน่วย (฿)',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                value: _updateUnitCost,
                title: const Text(
                  'อัปเดตราคาต้นทุนหลักของรายการนี้',
                  style: TextStyle(fontSize: 12),
                ),
                onChanged: (v) => setState(() => _updateUnitCost = v ?? false),
              ),
            ],
            const SizedBox(height: 8),
            TextField(
              controller: _refCtrl,
              decoration: const InputDecoration(
                labelText: 'อ้างอิงเอกสาร / ชื่อหน้างาน',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _noteCtrl,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'หมายเหตุ',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!,
                style: const TextStyle(fontSize: 12, color: Color(0xFFDC2626)),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context, false),
          child: const Text('ยกเลิก'),
        ),
        FilledButton(
          onPressed: _saving ? null : _submit,
          style: FilledButton.styleFrom(backgroundColor: ToolkitColors.royalBlue),
          child: const Text('บันทึกสต็อก'),
        ),
      ],
      ),
    );
  }
}

// =============================================================================
// ITEM DETAIL, EDIT METADATA & PER-ITEM STOCK CARD SHEET
// =============================================================================

class _InventoryItemDetailSheet extends StatefulWidget {
  final ErpInventoryItemModel item;
  final bool canOffice;
  final String actorName;

  const _InventoryItemDetailSheet({
    required this.item,
    required this.canOffice,
    required this.actorName,
  });

  @override
  State<_InventoryItemDetailSheet> createState() =>
      _InventoryItemDetailSheetState();
}

class _InventoryItemDetailSheetState extends State<_InventoryItemDetailSheet> {
  late ErpInventoryItemModel _item;
  List<ErpStockTxnModel> _txns = [];
  bool _dirty = false;
  bool _saving = false;
  String? _statusError;
  String? _statusSuccess;

  late final TextEditingController _nameCtrl;
  late final TextEditingController _minCtrl;
  late final TextEditingController _locCtrl;
  late final TextEditingController _costCtrl;
  late final TextEditingController _noteCtrl;
  String? _draftCustomPhotoUri;
  bool _photoTouched = false;

  @override
  void initState() {
    super.initState();
    _item = widget.item;
    final rawImg = _item.imageUrl.trim();
    _draftCustomPhotoUri = rawImg.startsWith('data:image/')
        ? rawImg
        : AluproImageRegistry.instance.resolveUserHardwareOverride(
            code: _item.skuCode,
            name: _item.name,
          );
    _nameCtrl = TextEditingController(text: _item.name);
    _minCtrl = TextEditingController(
      text: _item.minStock > 0 ? _fmtStockQty(_item.minStock) : '',
    );
    _locCtrl = TextEditingController(text: _item.location);
    _costCtrl = TextEditingController(
      text: _item.unitCost > 0 ? _item.unitCost.toStringAsFixed(2) : '',
    );
    _noteCtrl = TextEditingController(text: _item.note);
    _loadLedger();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _minCtrl.dispose();
    _locCtrl.dispose();
    _costCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadLedger() async {
    try {
      final db = AppDatabase.instance;
      final fresh = await db.getErpInventoryItem(_item.id);
      final txns =
          await db.listErpStockTransactions(itemId: _item.id, limit: 100);
      if (!mounted) return;
      setState(() {
        if (fresh != null) {
          final prev = _item;
          final prevNameText = prev.name;
          final prevMinText =
              prev.minStock > 0 ? _fmtStockQty(prev.minStock) : '';
          final prevLocText = prev.location;
          final prevCostText =
              prev.unitCost > 0 ? prev.unitCost.toStringAsFixed(2) : '';
          final prevNoteText = prev.note;

          _item = fresh;

          if (_nameCtrl.text == prevNameText) {
            _nameCtrl.text = fresh.name;
          }
          if (_minCtrl.text == prevMinText) {
            _minCtrl.text =
                fresh.minStock > 0 ? _fmtStockQty(fresh.minStock) : '';
          }
          if (_locCtrl.text == prevLocText) {
            _locCtrl.text = fresh.location;
          }
          // Always refresh _costCtrl when DB unitCost changed (e.g. right after
          // "+ รับเข้า" updated unitCost) or when not manually edited, so a
          // subsequent metadata save never reverts unitCost to a stale value.
          final costChanged = (fresh.unitCost - prev.unitCost).abs() > 1e-6;
          if (costChanged || _costCtrl.text == prevCostText) {
            _costCtrl.text =
                fresh.unitCost > 0 ? fresh.unitCost.toStringAsFixed(2) : '';
          }
          if (_noteCtrl.text == prevNoteText) {
            _noteCtrl.text = fresh.note;
          }
          if (!_photoTouched) {
            final freshImg = fresh.imageUrl.trim();
            _draftCustomPhotoUri = freshImg.startsWith('data:image/')
                ? freshImg
                : AluproImageRegistry.instance.resolveUserHardwareOverride(
                    code: fresh.skuCode,
                    name: fresh.name,
                  );
          }
        }
        _txns = txns;
      });
    } catch (_) {}
  }

  Future<void> _saveMetadata() async {
    if (_saving || !widget.canOffice) return;
    final cleanName = _nameCtrl.text.trim();
    if (cleanName.isEmpty) {
      setState(() {
        _statusError = 'กรุณากรอกชื่ออุปกรณ์';
        _statusSuccess = null;
      });
      return;
    }
    final rawMinText = _minCtrl.text.trim();
    final rawCostText = _costCtrl.text.trim();
    if (rawMinText.isNotEmpty) {
      final chkMin = _parseStockNum(rawMinText);
      if (chkMin == null || !chkMin.isFinite || chkMin < 0 || chkMin > ErpCalc.maxSafeBaht) {
        setState(() {
          _statusError = 'จุดสั่งซื้อ (Min) ต้องเป็นตัวเลขที่ไม่ติดลบและไม่เกินขอบเขต';
          _statusSuccess = null;
        });
        return;
      }
    }
    if (rawCostText.isNotEmpty) {
      final chkCost = _parseStockNum(rawCostText);
      if (chkCost == null || !chkCost.isFinite || chkCost < 0 || chkCost > ErpCalc.maxSafeBaht) {
        setState(() {
          _statusError = 'ต้นทุน/หน่วย ต้องเป็นตัวเลขที่ไม่ติดลบและไม่เกินขอบเขต';
          _statusSuccess = null;
        });
        return;
      }
    }
    final cleanLoc = _locCtrl.text.trim();
    final cleanNote = _noteCtrl.text.trim();
    setState(() {
      _saving = true;
      _statusError = null;
      _statusSuccess = null;
    });
    try {
      // Re-fetch live RBAC access and fresh item from SQLite before committing
      final db = AppDatabase.instance;
      final access = await db.getCloudAccessState();
      final canOfficeNow =
          !access.expired && (access.session != null && access.session!.canAccessOffice);
      if (!canOfficeNow) {
        if (mounted) {
          setState(() {
            _saving = false;
            _statusError = 'สิทธิ์เฉพาะฝ่ายสำนักงาน (OFFICE) หรือเจ้าของกิจการ (OWNER) เท่านั้น';
          });
        }
        return;
      }
      final fresh = await db.getErpInventoryItem(_item.id);
      if (!mounted) return;
      if (fresh == null || fresh.deletedAt != null) {
        setState(() {
          _saving = false;
          _statusError = 'รายการอุปกรณ์นี้ถูกลบออกจากระบบแล้ว ไม่สามารถบันทึกการแก้ไขได้';
        });
        return;
      }
      final parsedMin = rawMinText.isEmpty ? 0.0 : _parseStockNum(rawMinText);
      final nextMin = (parsedMin != null && parsedMin.isFinite && parsedMin <= ErpCalc.maxSafeBaht)
          ? ErpCalc.round2(math.max(0.0, parsedMin))
          : 0.0;
      final parsedCost = rawCostText.isEmpty ? null : _parseStockNum(rawCostText);
      final nextCost = (parsedCost != null && parsedCost.isFinite && parsedCost <= ErpCalc.maxSafeBaht)
          ? ErpCalc.round2(math.max(0.0, parsedCost))
          : fresh.unitCost;

      final nowIso = DateTime.now().toUtc().toIso8601String();
      String nextImageUrl = fresh.imageUrl;
      if (_photoTouched) {
        if (_draftCustomPhotoUri != null && _draftCustomPhotoUri!.isNotEmpty) {
          nextImageUrl = _draftCustomPhotoUri!;
        } else {
          final defAsset = AluproImageRegistry.instance
                  .resolveDefaultHardwareAsset(
                    code: fresh.skuCode,
                    name: cleanName,
                  ) ??
              '';
          nextImageUrl = defAsset.startsWith('assets/') ? '/$defAsset' : defAsset;
        }
      }

      final updated = fresh.copyWith(
        name: cleanName,
        minStock: nextMin,
        location: cleanLoc,
        unitCost: canOfficeNow ? nextCost : fresh.unitCost,
        imageUrl: nextImageUrl,
        note: cleanNote,
        updatedAt: nowIso,
        syncStatus: 'pending',
      );
      await db.upsertErpInventoryItem(updated);
      if (_photoTouched) {
        await db.saveCustomHardwarePhoto(
          code: fresh.skuCode,
          name: cleanName,
          imageDataUri: _draftCustomPhotoUri,
          updatedAt: nowIso,
          markDirty: true,
          updateInventoryRow: false,
        );
      }
      CloudSyncService.instance.syncNow();
      _dirty = true;
      if (!mounted) return;
      setState(() {
        _item = updated;
        _photoTouched = false;
        _minCtrl.text =
            updated.minStock > 0 ? _fmtStockQty(updated.minStock) : '';
        _costCtrl.text =
            updated.unitCost > 0 ? updated.unitCost.toStringAsFixed(2) : '';
        _saving = false;
        _statusSuccess = 'บันทึกข้อมูลอุปกรณ์เรียบร้อย';
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _statusError = 'บันทึกไม่สำเร็จ: $e';
        });
      }
    }
  }

  Future<void> _deleteCustomItem() async {
    if (_saving || !widget.canOffice || !_item.isCustom) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ยืนยันลบอุปกรณ์กำหนดเอง'),
        content: Text(
          'ต้องการลบ "${_item.skuCode} · ${_item.name}" ออกจากคลังใช่หรือไม่?\n(ประวัติ Stock Card เดิมยังคงเก็บไว้)',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('ยกเลิก'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('ยืนยันลบ'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _saving = true;
      _statusError = null;
      _statusSuccess = null;
    });
    try {
      final db = AppDatabase.instance;
      final access = await db.getCloudAccessState();
      final canOfficeNow =
          !access.expired && (access.session != null && access.session!.canAccessOffice);
      if (!canOfficeNow) {
        if (mounted) {
          setState(() {
            _saving = false;
            _statusError = 'สิทธิ์เฉพาะฝ่ายสำนักงาน (OFFICE) หรือเจ้าของกิจการ (OWNER) เท่านั้น';
          });
        }
        return;
      }
      final fresh = await db.getErpInventoryItem(_item.id) ?? _item;
      final nowIso = DateTime.now().toUtc().toIso8601String();
      final freedSku = fresh.skuCode.contains('__DEL_')
          ? fresh.skuCode
          : '${fresh.skuCode}__DEL_${DateTime.now().millisecondsSinceEpoch.toRadixString(36).toUpperCase()}';
      await db.upsertErpInventoryItem(
        fresh.copyWith(
          skuCode: freedSku,
          isActive: false,
          deletedAt: nowIso,
          updatedAt: nowIso,
          syncStatus: 'pending',
        ),
      );
      CloudSyncService.instance.syncNow();
      if (!mounted) return;
      if (ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _statusError = 'ลบอุปกรณ์ไม่สำเร็จ: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return PopScope(
      canPop: !_saving,
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 12, 16, 16 + bottomInset),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.88,
          ),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_item.localAssetImagePath.isNotEmpty) ...[
                      _buildInventoryItemThumbnail(context, _item, size: 48),
                      const SizedBox(width: 10),
                    ],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${_item.skuCode} · ${_formatInventoryBrandLabel(_item)}',
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: ToolkitColors.royalBlue,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _item.name,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: ToolkitColors.slateDark,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded),
                      onPressed:
                          _saving ? null : () => Navigator.pop(context, _dirty),
                    ),
                  ],
                ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: ToolkitColors.bgScaffold,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: ToolkitColors.cardBorder),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'คงเหลือปัจจุบัน',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: ToolkitColors.slateMuted,
                            ),
                          ),
                          Text(
                            '${_fmtStockQty(_item.qtyOnHand)} ${_item.unit}',
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              color: ToolkitColors.slateDark,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        if (widget.canOffice)
                          FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFF059669),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              minimumSize: Size.zero,
                            ),
                            onPressed: _saving
                                ? null
                                : () async {
                                    final ok = await showDialog<bool>(
                                      context: context,
                                      builder: (_) => _QuickStockMoveDialog(
                                        item: _item,
                                        initialType: 'IN',
                                        canOffice: widget.canOffice,
                                        actorName: widget.actorName,
                                      ),
                                    );
                                    if (ok == true && mounted) {
                                      _dirty = true;
                                      await _loadLedger();
                                    }
                                  },
                            child: const Text('+ รับเข้า', style: TextStyle(fontSize: 12)),
                          ),
                        OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFFDC2626),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            minimumSize: Size.zero,
                          ),
                          onPressed: _saving
                              ? null
                              : () async {
                                  final ok = await showDialog<bool>(
                                    context: context,
                                    builder: (_) => _QuickStockMoveDialog(
                                      item: _item,
                                      initialType: 'OUT',
                                      canOffice: widget.canOffice,
                                      actorName: widget.actorName,
                                    ),
                                  );
                                  if (ok == true && mounted) {
                                    _dirty = true;
                                    await _loadLedger();
                                  }
                                },
                          child: const Text('- เบิกออก', style: TextStyle(fontSize: 12)),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (widget.canOffice) ...[
                const SizedBox(height: 12),
                const Text(
                  'แก้ไขข้อมูลอุปกรณ์ รูปภาพ & จุดสั่งซื้อขั้นต่ำ',
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                HardwarePhotoEditorSection(
                  currentImagePath: _draftCustomPhotoUri ??
                      (_item.localAssetImagePath.isNotEmpty
                          ? _item.localAssetImagePath
                          : AluproImageRegistry.instance
                              .resolveDefaultHardwareAsset(
                              code: _item.skuCode,
                              name: _item.name,
                            )),
                  defaultImagePath: AluproImageRegistry.instance
                      .resolveDefaultHardwareAsset(
                    code: _item.skuCode,
                    name: _item.name,
                  ),
                  hasCustomPhoto: _draftCustomPhotoUri != null &&
                      _draftCustomPhotoUri!.isNotEmpty,
                  zoomTitle: '${_item.skuCode} · ${_item.name}',
                  enabled: !_saving,
                  onPhotoChanged: (nextUri) {
                    setState(() {
                      _draftCustomPhotoUri = nextUri;
                      _photoTouched = true;
                    });
                  },
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'ชื่ออุปกรณ์ *',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _minCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(
                          labelText: 'จุดสั่งซื้อ (Min Stock)',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _costCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(
                          labelText: 'ต้นทุน/หน่วย (฿)',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _locCtrl,
                  decoration: const InputDecoration(
                    labelText: 'ตำแหน่งชั้นเก็บ (เช่น ชั้น A2)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _noteCtrl,
                  decoration: const InputDecoration(
                    labelText: 'หมายเหตุ',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                if (_statusError != null) ...[
                  Text(
                    _statusError!,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFFDC2626),
                    ),
                  ),
                  const SizedBox(height: 6),
                ] else if (_statusSuccess != null) ...[
                  Text(
                    _statusSuccess!,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF047857),
                    ),
                  ),
                  const SizedBox(height: 6),
                ],
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _saving ? null : _saveMetadata,
                        style: FilledButton.styleFrom(
                          backgroundColor: ToolkitColors.royalBlue,
                        ),
                        icon: const Icon(Icons.save_outlined, size: 18),
                        label: Text(_saving ? 'กำลังบันทึก...' : 'บันทึกการแก้ไข'),
                      ),
                    ),
                    if (_item.isCustom) ...[
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        onPressed: _saving ? null : _deleteCustomItem,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFFDC2626),
                        ),
                        icon: const Icon(Icons.delete_outline, size: 18),
                        label: const Text('ลบ SKU'),
                      ),
                    ],
                  ],
                ),
              ],
              const Divider(height: 22),
              Text(
                'Stock Card รายการนี้ (${_txns.length} รายการ)',
                style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              if (_txns.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    'ยังไม่มีประวัติรับเข้า / เบิกออกของรายการนี้',
                    style: TextStyle(fontSize: 12.5, color: ToolkitColors.slateMuted),
                  ),
                )
              else
                ..._txns.map((t) {
                  final c = _txnTypeColor(t.txnType);
                  return Container(
                    margin: const EdgeInsets.only(bottom: 6),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: ToolkitColors.cardBorder),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${_txnTypeThai(t.txnType)} · ${ErpCalc.formatThaiDate(t.transactedAt)} (${t.txnNumber})',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: c,
                                ),
                              ),
                              Text(
                                '${_fmtStockQty(t.qtyBefore)} → ${_fmtStockQty(t.qtyAfter)} ${_item.unit}${t.refNumber.isNotEmpty ? ' · ${t.refNumber}' : ''}',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: ToolkitColors.slateBody,
                                ),
                              ),
                              if (t.note.isNotEmpty)
                                Text(
                                  t.note,
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    color: ToolkitColors.slateMuted,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        Text(
                          '${t.qtyDelta >= 0 ? '+' : ''}${_fmtStockQty(t.qtyDelta)}',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: c,
                          ),
                        ),
                      ],
                    ),
                  );
                }),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// =============================================================================
// CREATE CUSTOM HARDWARE SKU SHEET
// =============================================================================

class _CreateCustomSkuSheet extends StatefulWidget {
  final List<ErpInventoryItemModel> existingItems;
  final String actorName;
  final ErpInventoryItemModel? templateItem;

  const _CreateCustomSkuSheet({
    required this.existingItems,
    required this.actorName,
    this.templateItem,
  });

  @override
  State<_CreateCustomSkuSheet> createState() => _CreateCustomSkuSheetState();
}

class _CreateCustomSkuSheetState extends State<_CreateCustomSkuSheet> {
  final _skuCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  final _brandCtrl = TextEditingController(text: 'OTHER');
  final _subCatCtrl = TextEditingController(text: 'ทั่วไป');
  final _colorCtrl = TextEditingController();
  final _unitCtrl = TextEditingController(text: 'ชิ้น');
  final _costCtrl = TextEditingController();
  final _minCtrl = TextEditingController();
  final _locCtrl = TextEditingController();
  final _initQtyCtrl = TextEditingController();
  String? _draftCustomPhotoUri;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final tpl = widget.templateItem;
    if (tpl != null) {
      final baseSku = stripInventoryColorSuffix(tpl.skuCode);
      _skuCtrl.text = '$baseSku-';
      _nameCtrl.text = tpl.name;
      _brandCtrl.text = tpl.brand;
      _subCatCtrl.text = tpl.subCategory;
      _unitCtrl.text = tpl.unit;
      _costCtrl.text = tpl.unitCost > 0 ? _fmtStockQty(tpl.unitCost) : '';
      _minCtrl.text = tpl.minStock > 0 ? _fmtStockQty(tpl.minStock) : '';
      _locCtrl.text = tpl.location;
      _draftCustomPhotoUri = tpl.imageUrl.isNotEmpty ? tpl.imageUrl : null;
    }
  }

  @override
  void dispose() {
    _skuCtrl.dispose();
    _nameCtrl.dispose();
    _brandCtrl.dispose();
    _subCatCtrl.dispose();
    _colorCtrl.dispose();
    _unitCtrl.dispose();
    _costCtrl.dispose();
    _minCtrl.dispose();
    _locCtrl.dispose();
    _initQtyCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final cleanName = _nameCtrl.text.trim();
    if (cleanName.isEmpty) {
      setState(() => _error = 'กรุณากรอกชื่ออุปกรณ์');
      return;
    }

    final rawSku = _skuCtrl.text.trim().toUpperCase();
    final skuCode = rawSku.isNotEmpty
        ? rawSku
        : _generateNextLocalCustomSku(widget.existingItems);

    final dup = widget.existingItems.any(
      (i) => normalizeInventorySkuKey(i.skuCode) == normalizeInventorySkuKey(skuCode),
    );
    if (dup) {
      setState(() => _error = 'รหัสอุปกรณ์ "$skuCode" มีอยู่ในคลังแล้ว');
      return;
    }

    final rawCostText = _costCtrl.text.trim();
    final rawMinText = _minCtrl.text.trim();
    final rawInitText = _initQtyCtrl.text.trim();
    final parsedCost = rawCostText.isEmpty ? 0.0 : _parseStockNum(rawCostText);
    final parsedMin = rawMinText.isEmpty ? 0.0 : _parseStockNum(rawMinText);
    final parsedInit = rawInitText.isEmpty ? 0.0 : _parseStockNum(rawInitText);
    if (parsedCost == null ||
        !parsedCost.isFinite ||
        parsedCost < 0 ||
        parsedCost > ErpCalc.maxSafeBaht) {
      setState(() => _error = 'ต้นทุน/หน่วย ต้องเป็นตัวเลขที่ไม่ติดลบและไม่เกินขอบเขต');
      return;
    }
    if (parsedMin == null ||
        !parsedMin.isFinite ||
        parsedMin < 0 ||
        parsedMin > ErpCalc.maxSafeBaht) {
      setState(() => _error = 'จุดสั่งซื้อ (Min) ต้องเป็นตัวเลขที่ไม่ติดลบและไม่เกินขอบเขต');
      return;
    }
    if (parsedInit == null ||
        !parsedInit.isFinite ||
        parsedInit.abs() > ErpCalc.maxSafeBaht) {
      setState(() => _error = 'ยอดคงเหลือยกมาต้องเป็นตัวเลขที่ถูกต้อง');
      return;
    }

    setState(() {
      _error = null;
      _saving = true;
    });

    try {
      final db = AppDatabase.instance;
      final access = await db.getCloudAccessState();
      final canOfficeNow =
          !access.expired && (access.session != null && access.session!.canAccessOffice);
      if (!canOfficeNow) {
        if (mounted) {
          setState(() {
            _saving = false;
            _error = 'เฉพาะฝ่ายออฟฟิศ (OFFICE) หรือเจ้าของกิจการ (OWNER) เท่านั้น';
          });
        }
        return;
      }
      final id = db.generateLocalId('hwc');
      final nowIso = DateTime.now().toUtc().toIso8601String();
      final unitCost = ErpCalc.round2(math.max(0.0, parsedCost));
      final minStock = ErpCalc.round2(math.max(0.0, parsedMin));
      final initQty = ErpCalc.round2(parsedInit);

      final item = ErpInventoryItemModel(
        id: id,
        skuCode: skuCode,
        name: cleanName,
        brand: _brandCtrl.text.trim().isNotEmpty ? _brandCtrl.text.trim() : 'OTHER',
        subCategory:
            _subCatCtrl.text.trim().isNotEmpty ? _subCatCtrl.text.trim() : 'ทั่วไป',
        colorNote: _colorCtrl.text.trim(),
        unit: _unitCtrl.text.trim().isNotEmpty ? _unitCtrl.text.trim() : 'ชิ้น',
        unitCost: unitCost,
        qtyOnHand: 0.0,
        minStock: minStock,
        location: _locCtrl.text.trim(),
        imageUrl: _draftCustomPhotoUri ?? '',
        isCustom: true,
        isActive: true,
        updatedAt: nowIso,
        syncStatus: 'pending',
      );

      await db.upsertErpInventoryItem(item);
      if (_draftCustomPhotoUri != null && _draftCustomPhotoUri!.isNotEmpty) {
        await db.saveCustomHardwarePhoto(
          code: skuCode,
          name: cleanName,
          imageDataUri: _draftCustomPhotoUri,
          updatedAt: nowIso,
          markDirty: true,
          updateInventoryRow: false,
        );
      }
      if (initQty != 0) {
        await db.recordLocalStockMovement(
          itemId: id,
          txnType: initQty > 0 ? 'IN' : 'ADJUST',
          qtyDelta: initQty,
          unitCost: unitCost,
          refType: 'COUNT',
          note: 'ยอดยกมาเริ่มต้น',
          actorName: widget.actorName,
          transactedAt: _todayIsoDate(),
        );
      }
      CloudSyncService.instance.syncNow();
      if (!mounted) return;
      if (ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'บันทึกอุปกรณ์ไม่สำเร็จ: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return PopScope(
      canPop: !_saving,
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 12, 16, 16 + bottomInset),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.88,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'เพิ่มอุปกรณ์กำหนดเองเข้าคลัง',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded),
                      onPressed: _saving ? null : () => Navigator.pop(context, false),
                    ),
                  ],
                ),
              const SizedBox(height: 8),
              HardwarePhotoEditorSection(
                currentImagePath: _draftCustomPhotoUri,
                defaultImagePath: null,
                hasCustomPhoto: _draftCustomPhotoUri != null &&
                    _draftCustomPhotoUri!.isNotEmpty,
                zoomTitle: _nameCtrl.text.trim().isNotEmpty
                    ? _nameCtrl.text.trim()
                    : 'รูปอุปกรณ์กำหนดเอง',
                enabled: !_saving,
                onPhotoChanged: (nextUri) {
                  setState(() => _draftCustomPhotoUri = nextUri);
                },
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _skuCtrl,
                decoration: const InputDecoration(
                  labelText: 'รหัส SKU (เว้นว่างให้สร้างอัตโนมัติ)',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'ชื่ออุปกรณ์ *',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _brandCtrl,
                      decoration: const InputDecoration(
                        labelText: 'ยี่ห้อ',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _unitCtrl,
                      decoration: const InputDecoration(
                        labelText: 'หน่วย (ชิ้น/ชุด/หลอด)',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _subCatCtrl,
                      decoration: const InputDecoration(
                        labelText: 'หมวดหมู่',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _colorCtrl,
                      decoration: const InputDecoration(
                        labelText: 'สี / รุ่น',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _costCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'ต้นทุน/หน่วย (฿)',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _minCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'Min Stock',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _initQtyCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                        signed: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'ยอดยกมาเริ่มต้น',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _locCtrl,
                      decoration: const InputDecoration(
                        labelText: 'ตำแหน่งชั้นเก็บ',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                ],
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(
                  _error!,
                  style: const TextStyle(fontSize: 12, color: Color(0xFFDC2626)),
                ),
              ],
              const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _saving ? null : _save,
                    style: FilledButton.styleFrom(
                      backgroundColor: ToolkitColors.royalBlue,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('บันทึกอุปกรณ์เข้าคลัง'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// =============================================================================
// PROJECT HARDWARE BOM STOCK ISSUE / RETURN SHEET
// =============================================================================

class _EditableBomIssueLine {
  bool selected;
  final String code;
  final String name;
  final String unit;
  final double bomQty;
  final double priorNetIssued;
  ErpInventoryItemModel? matchedItem;
  bool createNewIfUnmatched;
  final TextEditingController qtyCtrl;

  _EditableBomIssueLine({
    required this.selected,
    required this.code,
    required this.name,
    required this.unit,
    required this.bomQty,
    required this.priorNetIssued,
    required this.matchedItem,
    required this.createNewIfUnmatched,
    required double initialQty,
  }) : qtyCtrl = TextEditingController(
          text: initialQty > 0 ? _fmtStockQty(initialQty) : '',
        );

  void dispose() => qtyCtrl.dispose();
}

class _ProjectStockIssueSheet extends StatefulWidget {
  final SavedProject project;
  final String projectRefId;
  final List<ErpInventoryItemModel> inventory;
  final List<ErpStockTxnModel> priorTxns;
  final CloudSession? session;
  final bool sessionExpired;
  final bool sessionFailed;

  const _ProjectStockIssueSheet({
    required this.project,
    required this.projectRefId,
    required this.inventory,
    required this.priorTxns,
    required this.session,
    this.sessionExpired = false,
    this.sessionFailed = false,
  });

  @override
  State<_ProjectStockIssueSheet> createState() => _ProjectStockIssueSheetState();
}

class _ProjectStockIssueSheetState extends State<_ProjectStockIssueSheet> {
  String _mode = 'OUT'; // OUT | RETURN
  final _noteCtrl = TextEditingController();
  late final List<ErpInventoryItemModel> _knownInventory;
  late List<_EditableBomIssueLine> _lines;
  bool _saving = false;
  bool _committedAny = false;
  String? _errorText;

  bool get _canOffice =>
      !widget.sessionFailed &&
      !widget.sessionExpired &&
      (widget.session != null && widget.session!.canAccessOffice);

  @override
  void initState() {
    super.initState();
    _knownInventory = List<ErpInventoryItemModel>.from(widget.inventory);
    final priorByItem = <String, double>{};
    for (final t in widget.priorTxns) {
      // OUT has negative qtyDelta, RETURN has positive qtyDelta -> net issued = -sum(qtyDelta)
      priorByItem[t.itemId] =
          ErpCalc.round2((priorByItem[t.itemId] ?? 0.0) - t.qtyDelta);
    }

    // Aggregate BOM across all items in project (preserving per-opening color hint when present)
    final agg = <String, ({String code, String name, String colorHint, String unit, double qty})>{};
    for (final it in widget.project.items) {
      String itemColorHint = '';
      for (final optEntry in it.selectedOptions.entries) {
        final k = optEntry.key.toLowerCase();
        if (k.contains('color') || k.contains('finish')) {
          final v = optEntry.value.trim();
          if (inferInventoryColorSuffix(v).isNotEmpty) {
            itemColorHint = v;
            break;
          }
        }
      }
      final colorSuffixKey = inferInventoryColorSuffix(itemColorHint);
      for (final h in it.hardware) {
        final code = h.code.trim();
        final name = h.name.trim();
        if (code.isEmpty && name.isEmpty) continue;
        final baseKey = code.isNotEmpty
            ? 'CODE:${normalizeInventorySkuKey(code)}'
            : 'NAME:${normalizeInventoryHardwareName(name)}';
        final key = colorSuffixKey.isNotEmpty ? '$baseKey::$colorSuffixKey' : baseKey;
        final qtyVal = h.effectiveQty ?? 0.0;
        final unit = h.unitOrNote.trim().isNotEmpty ? h.unitOrNote.trim() : 'ชิ้น';
        final ex = agg[key];
        if (ex == null) {
          agg[key] = (
            code: code,
            name: name.isNotEmpty ? name : code,
            colorHint: itemColorHint,
            unit: unit,
            qty: ErpCalc.round2(qtyVal),
          );
        } else {
          agg[key] = (
            code: ex.code,
            name: ex.name,
            colorHint: ex.colorHint,
            unit: ex.unit,
            qty: ErpCalc.round2(ex.qty + qtyVal),
          );
        }
      }
    }

    _lines = agg.values.map((entry) {
      final matched = matchHardwareToInventory(
        code: entry.code,
        name: entry.name,
        colorHint: entry.colorHint,
        inventory: widget.inventory,
      ).item;
      final priorIssued =
          matched != null ? math.max(0.0, priorByItem[matched.id] ?? 0.0) : 0.0;
      final remaining = math.max(0.0, ErpCalc.round2(entry.qty - priorIssued));
      return _EditableBomIssueLine(
        selected: matched != null && remaining > 0,
        code: entry.code,
        name: entry.name,
        unit: matched?.unit ?? entry.unit,
        bomQty: entry.qty,
        priorNetIssued: priorIssued,
        matchedItem: matched,
        createNewIfUnmatched: _canOffice && matched == null,
        initialQty: remaining,
      );
    }).toList();
  }

  @override
  void dispose() {
    _noteCtrl.dispose();
    for (final l in _lines) {
      l.dispose();
    }
    super.dispose();
  }

  Future<void> _addExtraInventoryItem() async {
    if (_saving) return;
    final picked = await showModalBottomSheet<ErpInventoryItemModel>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _InventorySearchPickerSheet(items: _knownInventory),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _lines.add(
        _EditableBomIssueLine(
          selected: true,
          code: picked.skuCode,
          name: picked.name,
          unit: picked.unit,
          bomQty: 1,
          priorNetIssued: 0,
          matchedItem: picked,
          createNewIfUnmatched: false,
          initialQty: 1,
        ),
      );
    });
  }

  Future<void> _submit() async {
    if (_saving) return;
    final db = AppDatabase.instance;
    final actorName = widget.session?.displayName ?? 'ผู้ใช้แอป';
    final customNote = _noteCtrl.text.trim();
    final mode = _mode;
    int recordedCount = 0;

    setState(() {
      _saving = true;
      _errorText = null;
    });
    try {
      bool canCreateUnmatchedSku = _canOffice;
      try {
        final access = await db.getCloudAccessState();
        canCreateUnmatchedSku = canCreateUnmatchedSku &&
            !access.expired &&
            (access.session != null && access.session!.canAccessOffice);
      } catch (_) {
        canCreateUnmatchedSku = false;
      }
      for (final line in _lines) {
        if (!line.selected) continue;
        final rawQty = _parseStockNum(line.qtyCtrl.text);
        if (rawQty == null || !rawQty.isFinite || rawQty <= 0 || rawQty > ErpCalc.maxSafeBaht) {
          continue;
        }
        final qty = ErpCalc.round2(rawQty);
        if (qty <= 0) continue;

        ErpInventoryItemModel? target = line.matchedItem;
        if (target == null) {
          if (!line.createNewIfUnmatched || !canCreateUnmatchedSku) continue;
          final sku = line.code.isNotEmpty
              ? line.code.toUpperCase()
              : _generateNextLocalCustomSku(_knownInventory);
          final newItem = ErpInventoryItemModel(
            id: db.generateLocalId('hwc'),
            skuCode: sku,
            name: line.name,
            brand: 'OTHER',
            unit: line.unit.isNotEmpty ? line.unit : 'ชิ้น',
            isCustom: true,
            isActive: true,
            updatedAt: DateTime.now().toUtc().toIso8601String(),
            syncStatus: 'pending',
          );
          await db.upsertErpInventoryItem(newItem);
          _knownInventory.add(newItem);
          // Mark SKU created immediately so retries never create duplicate SKUs.
          line.matchedItem = newItem;
          line.createNewIfUnmatched = false;
          _committedAny = true;
          target = newItem;
        }

        await db.recordLocalStockMovement(
          itemId: target.id,
          txnType: mode,
          qtyDelta: mode == 'RETURN' ? qty.abs() : -qty.abs(),
          refType: 'PROJECT',
          refId: widget.projectRefId,
          refNumber: widget.project.name,
          note: customNote.isNotEmpty
              ? customNote
              : (mode == 'RETURN' ? 'คืนอุปกรณ์จากหน้างาน' : 'เบิกอุปกรณ์ตาม BOM โครงการ'),
          actorName: actorName,
          transactedAt: _todayIsoDate(),
        );
        // Mark line completed immediately so retries never double-move committed lines.
        line.selected = false;
        _committedAny = true;
        recordedCount++;
      }

      if (recordedCount == 0) {
        if (mounted) {
          setState(() {
            _saving = false;
            _errorText = 'กรุณาเลือกรายการและระบุจำนวนมากกว่า 0';
          });
        }
        return;
      }

      CloudSyncService.instance.syncNow();
      if (!mounted) return;
      if (ScaffoldMessenger.maybeOf(context) != null) {
        showToolkitSnackBar(
          context,
          '${mode == 'RETURN' ? 'คืนอุปกรณ์เข้าคลัง' : 'เบิกตัดสต็อกตามโปรเจกต์'} $recordedCount รายการเรียบร้อย',
        );
      }
      if (ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (_committedAny) {
        CloudSyncService.instance.syncNow();
      }
      if (mounted) {
        setState(() {
          _saving = false;
          _errorText = recordedCount > 0
              ? 'บันทึกแล้ว $recordedCount รายการ แต่รายการถัดไปไม่สำเร็จ: $e (กดยืนยันอีกครั้งเพื่อทำเฉพาะรายการที่เหลือ)'
              : 'เกิดข้อผิดพลาด: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final availableHeight = math.max(
      180.0,
      MediaQuery.of(context).size.height - bottomInset - 32.0,
    );
    final useFullScroll = bottomInset > 0 || availableHeight < 480;

    final listBody = _lines.isEmpty
        ? const Padding(
            padding: EdgeInsets.symmetric(vertical: 20),
            child: Center(
              child: Text(
                'โปรเจกต์นี้ยังไม่มีรายการอุปกรณ์ประกอบใน BOM\nกด "เพิ่มอุปกรณ์อื่น" เพื่อเบิกได้ทันที',
                textAlign: TextAlign.center,
                style: TextStyle(color: ToolkitColors.slateMuted),
              ),
            ),
          )
        : ListView.separated(
            shrinkWrap: true,
            physics: useFullScroll ? const NeverScrollableScrollPhysics() : null,
            itemCount: _lines.length,
            separatorBuilder: (_, _) => const SizedBox(height: 6),
            itemBuilder: (_, idx) {
              final l = _lines[idx];
              return Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: ToolkitColors.cardBorder),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Checkbox(
                      value: l.selected,
                      visualDensity: VisualDensity.compact,
                      onChanged:
                          (_saving || (!_canOffice && l.matchedItem == null))
                              ? null
                              : (v) =>
                                  setState(() => l.selected = v ?? false),
                    ),
                    if (l.matchedItem != null &&
                        l.matchedItem!.localAssetImagePath.isNotEmpty) ...[
                      _buildInventoryItemThumbnail(
                        context,
                        l.matchedItem!,
                        size: 32,
                      ),
                      const SizedBox(width: 6),
                    ],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            l.code.isNotEmpty
                                ? '${l.code} · ${l.name}'
                                : l.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          if (l.matchedItem != null)
                            Text(
                              'ในคลัง: ${_fmtStockQty(l.matchedItem!.qtyOnHand)} ${l.matchedItem!.unit}'
                              '${l.priorNetIssued > 0 ? ' · เบิกแล้ว ${_fmtStockQty(l.priorNetIssued)}' : ''}',
                              style: const TextStyle(
                                fontSize: 11.5,
                                color: ToolkitColors.slateMuted,
                              ),
                            )
                          else
                            Wrap(
                              spacing: 6,
                              runSpacing: 2,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  _canOffice
                                      ? 'ยังไม่พบในคลัง (ติ๊กเพื่อสร้าง SKU อัตโนมัติ)'
                                      : 'ยังไม่พบในคลัง — กดเลือกจากคลังก่อนเบิก',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: Color(0xFFB45309),
                                  ),
                                ),
                                InkWell(
                                  onTap: _saving
                                      ? null
                                      : () async {
                                          final picked =
                                              await showModalBottomSheet<
                                                  ErpInventoryItemModel>(
                                            context: context,
                                            isScrollControlled: true,
                                            useSafeArea: true,
                                            builder: (_) =>
                                                _InventorySearchPickerSheet(
                                              items: _knownInventory,
                                            ),
                                          );
                                          if (picked != null && mounted) {
                                            setState(() {
                                              l.matchedItem = picked;
                                              l.createNewIfUnmatched = false;
                                              l.selected = true;
                                            });
                                          }
                                        },
                                  child: const Text(
                                    'เลือกจากคลัง',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: ToolkitColors.royalBlue,
                                      fontWeight: FontWeight.w700,
                                      decoration: TextDecoration.underline,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 72,
                      child: TextField(
                        controller: l.qtyCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        textAlign: TextAlign.right,
                        decoration: InputDecoration(
                          labelText: l.unit,
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 8,
                          ),
                          border: const OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          );

    final contentColumn = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'เบิก / คืนอุปกรณ์ตามโปรเจกต์',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                  Text(
                    widget.project.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: ToolkitColors.royalBlue,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              icon: const Icon(Icons.close_rounded),
              onPressed:
                  _saving ? null : () => Navigator.pop(context, _committedAny),
            ),
          ],
        ),
        if (widget.priorTxns.isNotEmpty)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: const Color(0xFFEFF6FF),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFBFDBFE)),
            ),
            child: Text(
              'โปรเจกต์นี้เคยมีประวัติเบิก/คืนแล้ว ${widget.priorTxns.length} รายการ',
              style: const TextStyle(
                fontSize: 11.5,
                color: ToolkitColors.royalBlue,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            ChoiceChip(
              label: const Text('เบิกออก (-)', style: TextStyle(fontSize: 12)),
              selected: _mode == 'OUT',
              onSelected: _saving ? null : (_) => setState(() => _mode = 'OUT'),
            ),
            ChoiceChip(
              label: const Text('คืนคลัง (+)', style: TextStyle(fontSize: 12)),
              selected: _mode == 'RETURN',
              onSelected: _saving ? null : (_) => setState(() => _mode = 'RETURN'),
            ),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: _saving ? null : _addExtraInventoryItem,
              icon: const Icon(Icons.add_rounded, size: 16),
              label: const Text('เพิ่มอุปกรณ์อื่น', style: TextStyle(fontSize: 12)),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (useFullScroll) listBody else Flexible(child: listBody),
        const SizedBox(height: 8),
        TextField(
          controller: _noteCtrl,
          decoration: const InputDecoration(
            labelText: 'หมายเหตุการเบิก / ช่างผู้เบิก',
            border: OutlineInputBorder(),
            isDense: true,
          ),
        ),
        if (_errorText != null) ...[
          const SizedBox(height: 8),
          Text(
            _errorText!,
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: Color(0xFFDC2626),
            ),
          ),
        ],
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: _saving ? null : _submit,
            style: FilledButton.styleFrom(
              backgroundColor: _mode == 'RETURN'
                  ? ToolkitColors.royalBlue
                  : const Color(0xFFDC2626),
              padding: const EdgeInsets.symmetric(vertical: 12),
            ),
            icon: Icon(
              _mode == 'RETURN'
                  ? Icons.keyboard_return_rounded
                  : Icons.outbox_rounded,
            ),
            label: Text(
              _mode == 'RETURN'
                  ? 'ยืนยันคืนอุปกรณ์เข้าคลัง'
                  : 'ยืนยันเบิกตัดสต็อกอุปกรณ์',
            ),
          ),
        ),
      ],
    );

    return PopScope(
      canPop: !_saving,
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 12, 16, 16 + bottomInset),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: math.min(
              MediaQuery.of(context).size.height * 0.88,
              availableHeight,
            ),
          ),
          child: useFullScroll
              ? SingleChildScrollView(child: contentColumn)
              : contentColumn,
        ),
      ),
    );
  }
}

// =============================================================================
// PO STOCK RECEIVE SHEET
// =============================================================================

class _EditablePoReceiveLine {
  bool selected;
  final ErpDocLineModel poLine;
  final double priorReceived;
  ErpInventoryItemModel? matchedItem;
  bool createNewIfUnmatched;
  final TextEditingController qtyCtrl;
  final TextEditingController costCtrl;

  _EditablePoReceiveLine({
    required this.selected,
    required this.poLine,
    required this.priorReceived,
    required this.matchedItem,
    required this.createNewIfUnmatched,
    required double initialQty,
  })  : qtyCtrl = TextEditingController(
          text: initialQty > 0 ? _fmtStockQty(initialQty) : '',
        ),
        costCtrl = TextEditingController(
          text: poLine.unitPrice > 0 ? poLine.unitPrice.toStringAsFixed(2) : '',
        );

  void dispose() {
    qtyCtrl.dispose();
    costCtrl.dispose();
  }
}

class _PoStockReceiveSheet extends StatefulWidget {
  final ErpDocumentModel po;
  final List<ErpInventoryItemModel> inventory;
  final List<ErpStockTxnModel> priorTxns;
  final CloudSession? session;

  const _PoStockReceiveSheet({
    required this.po,
    required this.inventory,
    required this.priorTxns,
    required this.session,
  });

  @override
  State<_PoStockReceiveSheet> createState() => _PoStockReceiveSheetState();
}

class _PoStockReceiveSheetState extends State<_PoStockReceiveSheet> {
  final _noteCtrl = TextEditingController();
  bool _updateUnitCost = true;
  late final List<ErpInventoryItemModel> _knownInventory;
  late List<_EditablePoReceiveLine> _lines;
  bool _saving = false;
  bool _committedAny = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _knownInventory = List<ErpInventoryItemModel>.from(widget.inventory);
    final priorByItem = <String, double>{};
    for (final t in widget.priorTxns) {
      if (t.qtyDelta > 0) {
        priorByItem[t.itemId] =
            ErpCalc.round2((priorByItem[t.itemId] ?? 0.0) + t.qtyDelta);
      }
    }

    _lines = widget.po.items.map((line) {
      final matched = matchHardwareToInventory(
        code: line.itemCode,
        name: line.description,
        inventory: widget.inventory,
      ).item;
      final prior = matched != null ? (priorByItem[matched.id] ?? 0.0) : 0.0;
      final rem = math.max(0.0, ErpCalc.round2(line.quantity - prior));
      return _EditablePoReceiveLine(
        selected: matched != null && rem > 0,
        poLine: line,
        priorReceived: prior,
        matchedItem: matched,
        createNewIfUnmatched: matched == null,
        initialQty: rem,
      );
    }).toList();
  }

  @override
  void dispose() {
    _noteCtrl.dispose();
    for (final l in _lines) {
      l.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving) return;
    final db = AppDatabase.instance;
    final actorName = widget.session?.displayName ?? 'ผู้ใช้แอป';
    final customNote = _noteCtrl.text.trim();
    final updateUnitCost = _updateUnitCost;
    int count = 0;

    setState(() {
      _saving = true;
      _errorText = null;
    });
    try {
      bool canOfficeNow =
          widget.session != null && widget.session!.canAccessOffice;
      try {
        final access = await db.getCloudAccessState();
        canOfficeNow = canOfficeNow &&
            !access.expired &&
            (access.session != null && access.session!.canAccessOffice);
      } catch (_) {
        canOfficeNow = false;
      }
      if (!mounted) return;
      if (!canOfficeNow) {
        setState(() {
          _saving = false;
          _errorText = 'สิทธิ์เฉพาะบัญชีสำนักงาน (OFFICE) หรือเจ้าของกิจการ (OWNER) เท่านั้น';
        });
        return;
      }
      final freshPo = await db.getErpDocument(widget.po.id);
      if (!mounted) return;
      if (freshPo == null || freshPo.status == 'CANCELLED' || freshPo.deletedAt != null) {
        setState(() {
          _saving = false;
          _errorText = freshPo == null
              ? 'ไม่พบใบสั่งซื้อ (PO) นี้ในระบบแล้ว'
              : 'ไม่สามารถรับสินค้าเข้าคลังจากใบสั่งซื้อที่ถูกยกเลิกแล้วได้';
        });
        return;
      }
      for (final line in _lines) {
        if (!line.selected) continue;
        final rawQty = _parseStockNum(line.qtyCtrl.text);
        if (rawQty == null || !rawQty.isFinite || rawQty <= 0 || rawQty > ErpCalc.maxSafeBaht) {
          continue;
        }
        final qty = ErpCalc.round2(rawQty);
        if (qty <= 0) continue;
        final parsedCost = _parseStockNum(line.costCtrl.text);
        final unitCost = (parsedCost != null &&
                parsedCost.isFinite &&
                parsedCost >= 0 &&
                parsedCost <= ErpCalc.maxSafeBaht)
            ? ErpCalc.round2(parsedCost)
            : ErpCalc.round2(
                math.max(0.0, line.poLine.unitPrice.isFinite ? line.poLine.unitPrice : 0.0),
              );

        ErpInventoryItemModel? target = line.matchedItem;
        if (target == null) {
          if (!line.createNewIfUnmatched) continue;
          final rawCode = line.poLine.itemCode.trim().toUpperCase();
          final hasGoodCode = rawCode.length >= 3 && !RegExp(r'^\d{1,2}$').hasMatch(rawCode);
          final sku = hasGoodCode &&
                  !_knownInventory.any(
                    (i) => normalizeInventorySkuKey(i.skuCode) == rawCode,
                  )
              ? rawCode
              : _generateNextLocalCustomSku(_knownInventory);
          final newItem = ErpInventoryItemModel(
            id: db.generateLocalId('hwc'),
            skuCode: sku,
            name: line.poLine.description,
            brand: 'OTHER',
            unit: line.poLine.unit.isNotEmpty ? line.poLine.unit : 'ชิ้น',
            unitCost: math.max(0.0, unitCost),
            isCustom: true,
            isActive: true,
            updatedAt: DateTime.now().toUtc().toIso8601String(),
            syncStatus: 'pending',
          );
          await db.upsertErpInventoryItem(newItem);
          _knownInventory.add(newItem);
          // Mark SKU created immediately so retries never create duplicate SKUs.
          line.matchedItem = newItem;
          line.createNewIfUnmatched = false;
          _committedAny = true;
          target = newItem;
        }

        await db.recordLocalStockMovement(
          itemId: target.id,
          txnType: 'IN',
          qtyDelta: qty.abs(),
          unitCost: unitCost,
          updateUnitCost: updateUnitCost && unitCost > 0,
          refType: 'PO',
          refId: freshPo.id,
          refNumber: freshPo.docNumber,
          note: customNote.isNotEmpty
              ? customNote
              : 'รับสินค้าเข้าคลังจาก ${freshPo.docNumber}',
          actorName: actorName,
          transactedAt: _todayIsoDate(),
        );
        // Mark line completed immediately so retries never double-receive committed lines.
        line.selected = false;
        _committedAny = true;
        count++;
      }

      if (count == 0) {
        if (mounted) {
          setState(() {
            _saving = false;
            _errorText = 'กรุณาเลือกรายการที่ต้องการรับเข้าอย่างน้อย 1 รายการ';
          });
        }
        return;
      }

      CloudSyncService.instance.syncNow();
      if (!mounted) return;
      if (ScaffoldMessenger.maybeOf(context) != null) {
        showToolkitSnackBar(
          context,
          'รับเข้าสต็อกจาก ${freshPo.docNumber} เรียบร้อย ($count รายการ)',
        );
      }
      if (ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (_committedAny) {
        CloudSyncService.instance.syncNow();
      }
      if (mounted) {
        setState(() {
          _saving = false;
          _errorText = count > 0
              ? 'รับเข้าสต็อกแล้ว $count รายการ แต่รายการถัดไปไม่สำเร็จ: $e (กดยืนยันอีกครั้งเพื่อทำเฉพาะรายการที่เหลือ)'
              : 'รับเข้าสต็อกไม่สำเร็จ: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final availableHeight = math.max(
      180.0,
      MediaQuery.of(context).size.height - bottomInset - 32.0,
    );
    final useFullScroll = bottomInset > 0 || availableHeight < 480;

    final linesList = ListView.separated(
      shrinkWrap: true,
      physics: useFullScroll ? const NeverScrollableScrollPhysics() : null,
      itemCount: _lines.length,
      separatorBuilder: (_, _) => const SizedBox(height: 6),
      itemBuilder: (_, idx) {
        final l = _lines[idx];
        return Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: ToolkitColors.cardBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Checkbox(
                    value: l.selected,
                    visualDensity: VisualDensity.compact,
                    onChanged: _saving
                        ? null
                        : (v) => setState(() => l.selected = v ?? false),
                  ),
                  if (l.matchedItem != null &&
                      l.matchedItem!.localAssetImagePath.isNotEmpty) ...[
                    _buildInventoryItemThumbnail(
                      context,
                      l.matchedItem!,
                      size: 34,
                    ),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l.poLine.description,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          'สั่งซื้อ: ${_fmtStockQty(l.poLine.quantity)} ${l.poLine.unit}'
                          '${l.priorReceived > 0 ? ' · รับแล้ว ${_fmtStockQty(l.priorReceived)}' : ''}',
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: ToolkitColors.slateMuted,
                          ),
                        ),
                        Wrap(
                          spacing: 6,
                          children: [
                            Text(
                              l.matchedItem != null
                                  ? 'ผูกคลัง: ${l.matchedItem!.skuCode}'
                                  : 'สร้าง SKU ใหม่ในคลังอัตโนมัติ',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: l.matchedItem != null
                                    ? const Color(0xFF047857)
                                    : const Color(0xFFB45309),
                              ),
                            ),
                            InkWell(
                              onTap: _saving
                                  ? null
                                  : () async {
                                      final picked =
                                          await showModalBottomSheet<
                                              ErpInventoryItemModel>(
                                        context: context,
                                        isScrollControlled: true,
                                        useSafeArea: true,
                                        builder: (_) =>
                                            _InventorySearchPickerSheet(
                                          items: _knownInventory,
                                        ),
                                      );
                                      if (picked != null && mounted) {
                                        setState(() {
                                          l.matchedItem = picked;
                                          l.createNewIfUnmatched = false;
                                          l.selected = true;
                                        });
                                      }
                                    },
                              child: const Text(
                                'เปลี่ยนรายการ',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: ToolkitColors.royalBlue,
                                  decoration: TextDecoration.underline,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: l.qtyCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: 'รับเข้า (${l.poLine.unit})',
                        isDense: true,
                        border: const OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: l.costCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'ต้นทุน/หน่วย (฿)',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );

    final contentColumn = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'รับเข้าสต็อกจาก ${widget.po.docNumber}',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    widget.po.customerName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: ToolkitColors.slateMuted,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              icon: const Icon(Icons.close_rounded),
              onPressed:
                  _saving ? null : () => Navigator.pop(context, _committedAny),
            ),
          ],
        ),
        if (widget.priorTxns.isNotEmpty)
          Container(
            margin: const EdgeInsets.only(top: 6, bottom: 4),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: const Color(0xFFFFFBEB),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFFDE68A)),
            ),
            child: Text(
              'ใบ PO นี้เคยรับของเข้าสต็อกแล้ว ${widget.priorTxns.length} รายการ (หักยอดที่รับแล้วให้อัตโนมัติ)',
              style: const TextStyle(
                fontSize: 11.5,
                color: Color(0xFF92400E),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          value: _updateUnitCost,
          title: const Text(
            'อัปเดตต้นทุน/หน่วยของคลังตามราคาในใบ PO',
            style: TextStyle(fontSize: 12.5),
          ),
          onChanged:
              _saving ? null : (v) => setState(() => _updateUnitCost = v ?? true),
        ),
        if (useFullScroll) linesList else Flexible(child: linesList),
        const SizedBox(height: 8),
        TextField(
          controller: _noteCtrl,
          decoration: const InputDecoration(
            labelText: 'หมายเหตุการรับสินค้า',
            border: OutlineInputBorder(),
            isDense: true,
          ),
        ),
        if (_errorText != null) ...[
          const SizedBox(height: 8),
          Text(
            _errorText!,
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: Color(0xFFDC2626),
            ),
          ),
        ],
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: _saving ? null : _submit,
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF059669),
              padding: const EdgeInsets.symmetric(vertical: 12),
            ),
            icon: const Icon(Icons.move_to_inbox_rounded),
            label: const Text('ยืนยันรับสินค้าเข้าคลัง'),
          ),
        ),
      ],
    );

    return PopScope(
      canPop: !_saving,
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 12, 16, 16 + bottomInset),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: math.min(
              MediaQuery.of(context).size.height * 0.88,
              availableHeight,
            ),
          ),
          child: useFullScroll
              ? SingleChildScrollView(child: contentColumn)
              : contentColumn,
        ),
      ),
    );
  }
}

// =============================================================================
// REUSABLE PICKER SHEETS
// =============================================================================

class _SimplePickerSheet<T> extends StatelessWidget {
  final String title;
  final List<T> items;
  final String Function(T) titleBuilder;
  final String Function(T) subtitleBuilder;
  final IconData icon;

  const _SimplePickerSheet({
    required this.title,
    required this.items,
    required this.titleBuilder,
    required this.subtitleBuilder,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.72,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: items.length,
                separatorBuilder: (_, _) => const SizedBox(height: 6),
                itemBuilder: (_, idx) {
                  final it = items[idx];
                  return ListTile(
                    dense: true,
                    tileColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                      side: const BorderSide(color: ToolkitColors.cardBorder),
                    ),
                    leading: Icon(icon, color: ToolkitColors.royalBlue),
                    title: Text(
                      titleBuilder(it),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                    ),
                    subtitle: Text(
                      subtitleBuilder(it),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11.5),
                    ),
                    onTap: () => Navigator.pop(context, it),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InventorySearchPickerSheet extends StatefulWidget {
  final List<ErpInventoryItemModel> items;
  const _InventorySearchPickerSheet({required this.items});

  @override
  State<_InventorySearchPickerSheet> createState() =>
      _InventorySearchPickerSheetState();
}

class _InventorySearchPickerSheetState
    extends State<_InventorySearchPickerSheet> {
  final _qCtrl = TextEditingController();

  @override
  void dispose() {
    _qCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = _qCtrl.text.trim().toLowerCase();
    final filtered = widget.items.where((it) {
      if (q.isEmpty) return true;
      final brandLabel = _formatInventoryBrandLabel(it).toLowerCase();
      return it.skuCode.toLowerCase().contains(q) ||
          it.name.toLowerCase().contains(q) ||
          it.brand.toLowerCase().contains(q) ||
          brandLabel.contains(q);
    }).toList();

    final media = MediaQuery.of(context);
    final kbInset = media.viewInsets.bottom;
    final availH = math.max(0.0, media.size.height - media.padding.top - kbInset);
    final sheetH = kbInset > 0
        ? availH * 0.94
        : math.min(availH, media.size.height * 0.78);

    return Padding(
      padding: EdgeInsets.only(bottom: kbInset),
      child: SizedBox(
        height: sheetH,
        child: CustomScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'เลือกอุปกรณ์จากคลัง',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () => Navigator.pop(context),
                        ),
                      ],
                    ),
                    TextField(
                      controller: _qCtrl,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        hintText: 'ค้นหารหัส SKU หรือชื่ออุปกรณ์...',
                        prefixIcon: Icon(Icons.search_rounded, size: 20),
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              sliver: SliverList.separated(
                itemCount: filtered.length,
                separatorBuilder: (_, _) => const SizedBox(height: 6),
                itemBuilder: (_, idx) {
                  final it = filtered[idx];
                  return ListTile(
                    dense: true,
                    tileColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                      side: const BorderSide(color: ToolkitColors.cardBorder),
                    ),
                    leading: _buildInventoryItemThumbnail(
                      context,
                      it,
                      size: 36,
                    ),
                    title: Text(
                      '${it.skuCode} · ${it.name}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    subtitle: Text(
                      '${_formatInventoryBrandLabel(it)} · คงเหลือ ${_fmtStockQty(it.qtyOnHand)} ${it.unit}',
                      style: const TextStyle(fontSize: 11.5),
                    ),
                    onTap: () => Navigator.pop(context, it),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
