import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../data/app_database.dart';
import '../engine/erp_calc.dart';
import '../models/app_models.dart';
import '../models/erp_models.dart';
import '../pdf/erp_tool_slip_pdf.dart';
import '../pdf/pdf_fonts.dart';
import '../services/cloud_sync_service.dart';
import '../widgets/signature_pad_widget.dart';
import 'alupro_thumbnail_widgets.dart';
import 'theme_tokens.dart';

final NumberFormat _toolIntFmt = NumberFormat('#,##0', 'en_US');

String _fmtToolQty(double v) {
  if (!v.isFinite) return '0';
  if ((v - v.roundToDouble()).abs() < 1e-6) {
    return _toolIntFmt.format(v.round());
  }
  final s = v.toStringAsFixed(2);
  if (s.endsWith('00')) return s.substring(0, s.length - 3);
  if (s.endsWith('0')) return s.substring(0, s.length - 1);
  return s;
}

String _todayIso() => DateFormat('yyyy-MM-dd').format(DateTime.now());

final RegExp _toolCsvPlainNum = RegExp(r'^[+-]?\d+(?:\.\d+)?$');
final RegExp _toolCsvFormulaLead = RegExp(r'^[=+\-@\t\r]|^\s+[=+\-@]');

String _toolCsvCell(Object? val) {
  final raw = (val ?? '').toString();
  final safe = (!_toolCsvPlainNum.hasMatch(raw) && _toolCsvFormulaLead.hasMatch(raw))
      ? "'$raw"
      : raw;
  if (safe.contains(',') ||
      safe.contains('"') ||
      safe.contains('\n') ||
      safe.contains('\r')) {
    return '"${safe.replaceAll('"', '""')}"';
  }
  return safe;
}

String buildToolStockCsv(List<ErpToolItemModel> items) {
  final sb = StringBuffer('\uFEFF');
  sb.writeln([
    'รหัสเครื่องมือ',
    'ชื่อเครื่องมือ',
    'หมวดหมู่',
    'ยี่ห้อ/รุ่น/Serial',
    'จำนวนทั้งหมด',
    'พร้อมเบิก',
    'กำลังเบิกใช้',
    'ชำรุด/ส่งซ่อม',
    'หน่วย',
    'จุดเก็บเครื่องมือ',
    'หมายเหตุ',
  ].map(_toolCsvCell).join(','));
  for (final t in items) {
    sb.writeln([
      t.toolCode,
      t.name,
      t.category,
      t.brandModel,
      _fmtToolQty(t.totalQty),
      _fmtToolQty(t.availableQty),
      _fmtToolQty(t.checkedOutQty),
      _fmtToolQty(t.maintenanceQty),
      t.unit,
      t.location,
      t.note,
    ].map(_toolCsvCell).join(','));
  }
  return sb.toString();
}

String buildToolCheckoutsCsv(
  List<ErpToolCheckoutModel> checkouts,
  Map<String, ErpToolItemModel> toolById,
) {
  final sb = StringBuffer('\uFEFF');
  sb.writeln([
    'เลขที่ใบเบิก',
    'วันที่เบิก',
    'รหัสเครื่องมือ',
    'ชื่อเครื่องมือ',
    'ผู้เบิก (ช่าง)',
    'หน้างาน/โปรเจกต์',
    'จำนวนเบิก',
    'คืนแล้ว',
    'ค้างคืน',
    'หน่วย',
    'สถานะ',
    'วันที่คืน',
    'สภาพตอนคืน',
    'หมายเหตุ',
  ].map(_toolCsvCell).join(','));
  for (final c in checkouts) {
    final t = toolById[c.toolId];
    final condTh = c.returnCondition == 'DAMAGED'
        ? 'ชำรุด/ส่งซ่อม'
        : (c.returnCondition == 'LOST' ? 'สูญหาย' : 'ปกติ');
    sb.writeln([
      c.checkoutNo,
      c.checkoutDate,
      t?.toolCode ?? '',
      t?.name ?? '',
      c.borrowerName,
      c.projectName,
      _fmtToolQty(c.qtyOut),
      _fmtToolQty(c.qtyReturned),
      _fmtToolQty(c.openRemainingQty),
      t?.unit ?? 'เครื่อง',
      c.status == 'RETURNED' ? 'คืนครบแล้ว' : 'กำลังเบิกใช้',
      c.returnedDate,
      c.returnedDate.isNotEmpty ? condTh : '',
      [c.note, c.returnNote].where((s) => s.trim().isNotEmpty).join(' | '),
    ].map(_toolCsvCell).join(','));
  }
  return sb.toString();
}

Future<Uint8List> buildToolStockReportPdf({
  required List<ErpToolItemModel> items,
  required List<ErpToolCheckoutModel> activeCheckouts,
  required Map<String, ErpToolItemModel> toolById,
  required ShopInfo shop,
}) async {
  final fonts = await PdfFonts.load();
  final doc = pw.Document();
  final nowLabel = DateFormat('dd/MM/yyyy HH:mm').format(DateTime.now());

  double totalUnits = 0;
  double availUnits = 0;
  double outUnits = 0;
  double maintUnits = 0;
  for (final t in items) {
    totalUnits = ErpCalc.round2(totalUnits + t.totalQty);
    availUnits = ErpCalc.round2(availUnits + t.availableQty);
    outUnits = ErpCalc.round2(outUnits + t.checkedOutQty);
    maintUnits = ErpCalc.round2(maintUnits + t.maintenanceQty);
  }

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(28),
      theme: pw.ThemeData.withFont(base: fonts.regular, bold: fonts.bold),
      header: (ctx) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(
                shop.shopName.trim().isNotEmpty
                    ? shop.shopName.trim()
                    : 'บริษัท อัครพลกระจกอลูมิเนียม จำกัด',
                style: pw.TextStyle(font: fonts.bold, fontSize: 13),
              ),
              pw.Text(
                'พิมพ์เมื่อ $nowLabel น.',
                style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
              ),
            ],
          ),
          pw.SizedBox(height: 2),
          pw.Text(
            'ใบตรวจเช็คสต๊อกเครื่องมือช่าง & รายการเบิกเครื่องมือค้างคืน',
            style: pw.TextStyle(
              font: fonts.bold,
              fontSize: 11.5,
              color: PdfColor.fromInt(0xFF1E3A8A),
            ),
          ),
          pw.SizedBox(height: 6),
          pw.Divider(color: PdfColors.grey300, height: 1),
          pw.SizedBox(height: 8),
        ],
      ),
      build: (ctx) => [
        pw.Container(
          padding: const pw.EdgeInsets.all(8),
          decoration: pw.BoxDecoration(
            color: PdfColor.fromInt(0xFFF8FAFC),
            border: pw.Border.all(color: PdfColors.grey300),
            borderRadius: pw.BorderRadius.circular(6),
          ),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceAround,
            children: [
              pw.Text('เครื่องมือหลัก: ${items.length} รายการ (${_fmtToolQty(totalUnits)} ชิ้น)',
                  style: pw.TextStyle(font: fonts.bold, fontSize: 9.5)),
              pw.Text('พร้อมเบิก: ${_fmtToolQty(availUnits)}',
                  style: pw.TextStyle(font: fonts.bold, fontSize: 9.5, color: PdfColors.green800)),
              pw.Text('กำลังเบิกใช้: ${_fmtToolQty(outUnits)}',
                  style: pw.TextStyle(font: fonts.bold, fontSize: 9.5, color: PdfColors.blue800)),
              pw.Text('ชำรุด/ซ่อม: ${_fmtToolQty(maintUnits)}',
                  style: pw.TextStyle(font: fonts.bold, fontSize: 9.5, color: PdfColors.orange800)),
            ],
          ),
        ),
        pw.SizedBox(height: 12),
        pw.Text('1. ทะเบียนสต๊อกเครื่องมือช่างทั้งหมด',
            style: pw.TextStyle(font: fonts.bold, fontSize: 10.5)),
        pw.SizedBox(height: 6),
        if (items.isEmpty)
          pw.Text('ยังไม่มีรายการเครื่องมือในคลัง', style: const pw.TextStyle(fontSize: 9.5))
        else
          pw.TableHelper.fromTextArray(
            headerStyle: pw.TextStyle(font: fonts.bold, fontSize: 8.5, color: PdfColors.white),
            headerDecoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xFF1E3A8A)),
            cellStyle: const pw.TextStyle(fontSize: 8.5),
            cellPadding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 4),
            headers: const [
              'รหัส',
              'ชื่อเครื่องมือ / รุ่น',
              'หมวดหมู่',
              'ทั้งหมด',
              'พร้อมเบิก',
              'เบิกใช้',
              'ซ่อม',
              'จุดเก็บ',
            ],
            data: items
                .map((t) => [
                      t.toolCode,
                      t.brandModel.isNotEmpty ? '${t.name} (${t.brandModel})' : t.name,
                      t.category,
                      '${_fmtToolQty(t.totalQty)} ${t.unit}',
                      _fmtToolQty(t.availableQty),
                      _fmtToolQty(t.checkedOutQty),
                      _fmtToolQty(t.maintenanceQty),
                      t.location.isNotEmpty ? t.location : '-',
                    ])
                .toList(),
          ),
        if (activeCheckouts.isNotEmpty) ...[
          pw.SizedBox(height: 16),
          pw.Text('2. รายการเครื่องมือที่กำลังเบิกใช้งาน (ค้างคืน)',
              style: pw.TextStyle(font: fonts.bold, fontSize: 10.5)),
          pw.SizedBox(height: 6),
          pw.TableHelper.fromTextArray(
            headerStyle: pw.TextStyle(font: fonts.bold, fontSize: 8.5, color: PdfColors.white),
            headerDecoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xFF0F766E)),
            cellStyle: const pw.TextStyle(fontSize: 8.5),
            cellPadding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 4),
            headers: const [
              'เลขที่ใบเบิก',
              'วันที่เบิก',
              'เครื่องมือ',
              'ผู้เบิก (ช่าง)',
              'หน้างาน / โปรเจกต์',
              'ค้างคืน',
            ],
            data: activeCheckouts.map((c) {
              final t = toolById[c.toolId];
              return [
                c.checkoutNo,
                c.checkoutDate,
                t != null ? '${t.toolCode} · ${t.name}' : c.toolId,
                c.borrowerName,
                c.projectName.isNotEmpty ? c.projectName : '-',
                '${_fmtToolQty(c.openRemainingQty)} ${t?.unit ?? 'เครื่อง'}',
              ];
            }).toList(),
          ),
        ],
      ],
    ),
  );
  return doc.save();
}

void _openToolPhotoZoom(BuildContext context, ErpToolItemModel item) {
  final raw = item.imageUrl.trim();
  if (raw.isEmpty) return;
  final code = item.toolCode.trim();
  final name = item.name.trim();
  final title = code.isNotEmpty && name.isNotEmpty
      ? '$code · $name'
      : (name.isNotEmpty ? name : (code.isNotEmpty ? code : 'รูปเครื่องมือช่าง'));
  final subParts = <String>[
    if (item.category.trim().isNotEmpty) item.category.trim(),
    if (item.brandModel.trim().isNotEmpty) item.brandModel.trim(),
    if (item.location.trim().isNotEmpty) 'เก็บที่: ${item.location.trim()}',
  ];
  showAluproImageZoomDialog(
    context,
    assetPath: raw,
    title: title,
    subtitle: subParts.isNotEmpty ? subParts.join(' · ') : null,
  );
}

Widget _buildToolThumbnail(
  ErpToolItemModel item, {
  double size = 48,
  BuildContext? zoomContext,
  bool showZoomBadge = true,
  Key? zoomTapKey,
}) {
  final raw = item.imageUrl.trim();
  final iconSize = (size * 0.48).clamp(15.0, 24.0);
  final radius = size <= 38 ? 8.0 : 10.0;
  bool hasPhoto = false;
  Widget inner;
  if (raw.startsWith('data:image/')) {
    try {
      final commaIdx = raw.indexOf(',');
      final bytes = base64Decode(commaIdx >= 0 ? raw.substring(commaIdx + 1) : raw);
      hasPhoto = bytes.isNotEmpty;
      inner = Image.memory(
        bytes,
        fit: BoxFit.cover,
        width: size,
        height: size,
        errorBuilder: (_, _, _) => Icon(
          Icons.handyman_rounded,
          color: ToolkitColors.slateMuted,
          size: iconSize,
        ),
      );
    } catch (_) {
      inner = Icon(
        Icons.handyman_rounded,
        color: ToolkitColors.slateMuted,
        size: iconSize,
      );
    }
  } else if (raw.isNotEmpty && raw.startsWith('assets/')) {
    hasPhoto = true;
    inner = Image.asset(raw, fit: BoxFit.cover, width: size, height: size);
  } else if (raw.isNotEmpty && raw.startsWith('/assets/')) {
    hasPhoto = true;
    inner = Image.asset(raw.substring(1), fit: BoxFit.cover, width: size, height: size);
  } else {
    inner = Icon(
      Icons.handyman_rounded,
      color: const Color(0xFF4F46E5),
      size: iconSize,
    );
  }

  final box = Container(
    width: size,
    height: size,
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      color: const Color(0xFFEEF2FF),
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: ToolkitColors.cardBorder),
    ),
    child: hasPhoto && zoomContext != null && showZoomBadge
        ? Stack(
            fit: StackFit.expand,
            children: [
              inner,
              Positioned(
                right: 2,
                bottom: 2,
                child: Container(
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.56),
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Icon(
                    Icons.zoom_in_rounded,
                    size: size <= 38 ? 10 : 12,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
          )
        : inner,
  );

  if (hasPhoto && zoomContext != null) {
    return GestureDetector(
      key: zoomTapKey,
      behavior: HitTestBehavior.opaque,
      onTap: () => _openToolPhotoZoom(zoomContext, item),
      child: Tooltip(
        message: 'แตะเพื่อซูมดูรูปเครื่องมือ',
        child: box,
      ),
    );
  }
  return box;
}

Widget _buildNullableToolThumbnail(
  ErpToolItemModel? item, {
  double size = 36,
  BuildContext? zoomContext,
  bool showZoomBadge = true,
  Key? zoomTapKey,
}) {
  if (item != null) {
    return _buildToolThumbnail(
      item,
      size: size,
      zoomContext: zoomContext,
      showZoomBadge: showZoomBadge,
      zoomTapKey: zoomTapKey,
    );
  }
  final iconSize = (size * 0.48).clamp(15.0, 22.0);
  final radius = size <= 38 ? 8.0 : 10.0;
  return Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: const Color(0xFFEEF2FF),
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: ToolkitColors.cardBorder),
    ),
    child: Icon(
      Icons.handyman_rounded,
      color: const Color(0xFF4F46E5),
      size: iconSize,
    ),
  );
}

class ErpToolsScreen extends StatefulWidget {
  const ErpToolsScreen({super.key});

  @override
  State<ErpToolsScreen> createState() => _ErpToolsScreenState();
}

class _ErpToolsScreenState extends State<ErpToolsScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;
  final TextEditingController _searchCtrl = TextEditingController();

  CloudSession? _session;
  bool _sessionLoaded = false;
  bool _sessionExpired = false;
  bool _sessionFailed = false;
  bool _loading = true;
  bool _syncing = false;
  bool _printing = false;
  int _pendingToolCount = 0;
  String _categoryFilter = 'ทั้งหมด';

  List<ErpToolItemModel> _tools = const [];
  Map<String, ErpToolItemModel> _toolById = const {};
  List<ErpToolCheckoutModel> _checkouts = const [];
  List<ErpEmployeeModel> _employees = const [];
  List<SavedProject> _projects = const [];
  late CloudSyncState _lastSyncState;

  bool get _canEditMaster =>
      _sessionLoaded &&
      !_sessionFailed &&
      !_sessionExpired &&
      (_session != null && _session!.canAccessOffice);

  String get _actorName => _session?.displayName ?? 'ช่างหน้างาน';

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 3, vsync: this);
    _lastSyncState = CloudSyncService.instance.state.value;
    CloudSyncService.instance.state.addListener(_onSyncChanged);
    _initLoadAndAutoSync();
  }

  Future<void> _initLoadAndAutoSync() async {
    await _reload();
    if (!mounted) return;
    if (_session != null && !_sessionExpired && !_sessionFailed) {
      // Automatically pull latest tools/checkouts from other devices on open.
      // When local tool list is empty (e.g. second device / phone), force a full
      // pull without re-uploading cached catalog prices (v0.3.32).
      if (_tools.isEmpty) {
        CloudSyncService.instance.syncNow(forceFullPull: true);
      } else {
        CloudSyncService.instance.syncIfStale(
          minInterval: const Duration(seconds: 5),
        );
      }
    } else {
      // Unauthenticated Technician Mode: auto-pull read-only operational tool
      // stock, active unreturned slips, history & signatures so Technicians
      // see live shop tool status without logging in (v0.3.35).
      final res = await CloudSyncService.instance.pullPublicToolsStatus();
      if (mounted && res.ok) {
        await _reload();
      }
    }
  }

  @override
  void dispose() {
    CloudSyncService.instance.state.removeListener(_onSyncChanged);
    _tabCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onSyncChanged() {
    if (!mounted) return;
    final next = CloudSyncService.instance.state.value;
    final prev = _lastSyncState;
    _lastSyncState = next;
    if (CloudSyncService.didAuthOrSyncChange(prev, next)) {
      _reload();
    }
  }

  Future<void> _reload() async {
    final db = AppDatabase.instance;
    CloudSession? sess;
    bool exp = false;
    bool failed = false;
    try {
      final acc = await db.getCloudAccessState();
      sess = acc.session;
      exp = acc.expired;
    } catch (_) {
      failed = true;
    }
    try {
      final res = await Future.wait<Object?>([
        db.listErpToolItems(includeDeleted: true),
        db.listErpToolCheckouts(limit: 400),
        db.listErpEmployees(),
        db.listProjects(),
        db.countPendingToolSyncItems(
          includeMaster: sess?.canAccessOffice ?? false,
        ),
      ]);
      final allTools = res[0] as List<ErpToolItemModel>;
      final activeTools = allTools.where((t) => t.deletedAt == null).toList();
      final byId = {for (final t in allTools) t.id: t};
      final chks = res[1] as List<ErpToolCheckoutModel>;
      final emps = res[2] as List<ErpEmployeeModel>;
      final projs = res[3] as List<SavedProject>;
      final pendingTools = (res[4] as int?) ?? 0;
      if (!mounted) return;
      setState(() {
        _session = sess;
        _sessionExpired = exp;
        _sessionFailed = failed;
        _sessionLoaded = true;
        _tools = activeTools;
        _toolById = byId;
        _checkouts = chks;
        _employees = emps.where((e) => e.isActive).toList();
        _projects = projs;
        _pendingToolCount = pendingTools;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _session = sess;
        _sessionExpired = exp;
        _sessionFailed = failed;
        _sessionLoaded = true;
        _loading = false;
      });
    }
  }

  Future<void> _syncNow({bool forceFullPull = false}) async {
    if (_syncing) return;
    setState(() => _syncing = true);
    final CloudSyncResult res;
    if (_session != null && !_sessionExpired && !_sessionFailed) {
      res = await CloudSyncService.instance.syncNow(
        forceFullPull: forceFullPull || _tools.isEmpty,
      );
    } else {
      res = await CloudSyncService.instance.pullPublicToolsStatus();
    }
    await _reload();
    if (!mounted) return;
    setState(() => _syncing = false);
    showToolkitSnackBar(context, res.message);
  }

  Future<void> _forceUploadAllTools() async {
    if (_syncing || !_canEditMaster) return;
    setState(() => _syncing = true);
    try {
      final marked =
          await AppDatabase.instance.markAllActiveLocalToolsPendingForReupload();
      final res = await CloudSyncService.instance.syncNow(forceFullPull: true);
      await _reload();
      if (!mounted) return;
      showToolkitSnackBar(
        context,
        res.ok
            ? 'ส่งเครื่องมือในเครื่องขึ้นคลาวด์ครบ $marked รายการแล้ว — เครื่องอื่นเปิดแอปจะเห็นทันที'
            : res.message,
      );
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  void _triggerBackgroundSync() {
    CloudSyncService.instance.syncNow();
  }

  List<ErpToolCheckoutModel> get _openCheckouts => _checkouts
      .where((c) => c.status == 'OPEN' && c.openRemainingQty > 0)
      .toList();

  List<String> get _categories {
    final set = <String>{...kDefaultToolCategories};
    for (final t in _tools) {
      if (t.category.trim().isNotEmpty) set.add(t.category.trim());
    }
    return ['ทั้งหมด', ...set];
  }

  List<ErpToolItemModel> get _filteredTools {
    final q = _searchCtrl.text.trim().toLowerCase();
    return _tools.where((t) {
      if (_categoryFilter != 'ทั้งหมด' && t.category != _categoryFilter) {
        return false;
      }
      if (q.isNotEmpty) {
        final openText = _openCheckouts
            .where((c) => c.toolId == t.id)
            .map((c) => '${c.borrowerName} ${c.projectName}')
            .join(' ')
            .toLowerCase();
        final hay =
            '${t.toolCode} ${t.name} ${t.brandModel} ${t.category} ${t.location} ${t.note} $openText'
                .toLowerCase();
        if (!hay.contains(q)) return false;
      }
      return true;
    }).toList();
  }

  List<ErpToolCheckoutModel> _filterCheckouts(List<ErpToolCheckoutModel> src) {
    final q = _searchCtrl.text.trim().toLowerCase();
    if (q.isEmpty) return src;
    return src.where((c) {
      final t = _toolById[c.toolId];
      final hay =
          '${c.effectiveSlipNo} ${c.checkoutNo} ${c.borrowerName} ${c.projectName} ${t?.toolCode ?? ''} ${t?.name ?? ''} ${c.note} ${c.returnNote}'
              .toLowerCase();
      return hay.contains(q);
    }).toList();
  }

  List<_ToolSlipGroup> _groupSlips(List<ErpToolCheckoutModel> rows) {
    final map = <String, List<ErpToolCheckoutModel>>{};
    for (final r in rows) {
      map.putIfAbsent(r.effectiveSlipNo, () => []).add(r);
    }
    final groups = <_ToolSlipGroup>[];
    for (final entry in map.entries) {
      final sorted = [...entry.value]
        ..sort((a, b) => a.checkoutNo.compareTo(b.checkoutNo));
      String pick(Iterable<String> vals) =>
          vals.firstWhere((v) => v.trim().isNotEmpty, orElse: () => '').trim();
      double outSum = 0;
      double retSum = 0;
      double remSum = 0;
      int openCount = 0;
      for (final l in sorted) {
        outSum = ErpCalc.round2(outSum + l.qtyOut);
        retSum = ErpCalc.round2(retSum + l.qtyReturned);
        remSum = ErpCalc.round2(remSum + l.openRemainingQty);
        if (l.status.toUpperCase() == 'OPEN' && l.openRemainingQty > 0) {
          openCount++;
        }
      }
      groups.add(_ToolSlipGroup(
        slipNo: entry.key,
        lines: sorted,
        borrowerName: pick(sorted.map((l) => l.borrowerName)),
        returnerName: pick(sorted.map((l) => l.returnerName)),
        projectName: pick(sorted.map((l) => l.projectName)),
        checkoutDate: pick(sorted.map((l) => l.checkoutDate)),
        dueDate: pick(sorted.map((l) => l.dueDate)),
        returnedDate: pick(sorted.reversed.map((l) => l.returnedDate)),
        checkedOutBy: pick(sorted.map((l) => l.checkedOutBy)),
        returnedBy: pick(sorted.map((l) => l.returnedBy)),
        receiverSignature: pick(sorted.map((l) => l.receiverSignature)),
        issuerSignature: pick(sorted.map((l) => l.issuerSignature)),
        returnerSignature: pick(sorted.map((l) => l.returnerSignature)),
        returnReceiverSignature:
            pick(sorted.map((l) => l.returnReceiverSignature)),
        totalOut: outSum,
        totalReturned: retSum,
        totalRemaining: remSum,
        openCount: openCount,
      ));
    }
    return groups;
  }

  Future<void> _openToolMasterSheet({ErpToolItemModel? existing}) async {
    if (!_canEditMaster) return;
    final changed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _ToolMasterEditorSheet(existing: existing),
    );
    if (changed == true) {
      await _reload();
      _triggerBackgroundSync();
    }
  }

  Future<void> _openCheckoutSheet([ErpToolItemModel? preselectTool]) async {
    if (!_canEditMaster) {
      showToolkitSnackBar(
        context,
        'ไม่สามารถเบิกเครื่องมือหรือเซ็นรับในโหมดช่างได้ กรุณาสลับเป็นโหมดเจ้าของ/ออฟฟิศ',
      );
      return;
    }
    if (preselectTool != null && preselectTool.availableQty <= 0) {
      showToolkitSnackBar(
          context, 'เครื่องมือนี้ถูกเบิกใช้งานครบแล้ว ไม่มีเหลือพร้อมเบิก');
      return;
    }
    final availTools = _tools.where((t) => t.availableQty > 0).toList();
    if (availTools.isEmpty) {
      showToolkitSnackBar(context, 'ยังไม่มีเครื่องมือที่พร้อมให้เบิกในคลัง');
      return;
    }
    final createdSlipNo = await showModalBottomSheet<String?>(
      context: context,
      isScrollControlled: true,
      enableDrag: false,
      useSafeArea: true,
      builder: (_) => _ToolCheckoutSheet(
        tools: availTools,
        initialTool: preselectTool,
        employees: _employees,
        projects: _projects,
        actorName: _actorName,
      ),
    );
    if (createdSlipNo != null && createdSlipNo.trim().isNotEmpty) {
      await _reload();
      _triggerBackgroundSync();
      if (!mounted) return;
      final group = _groupSlips(_checkouts)
          .where((g) => g.slipNo == createdSlipNo)
          .firstOrNull;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('ออกใบเบิก $createdSlipNo เรียบร้อยแล้ว'),
          action: group != null
              ? SnackBarAction(
                  label: 'พิมพ์ PDF',
                  onPressed: () => _printToolSlip(group),
                )
              : null,
        ),
      );
    }
  }

  Future<void> _openReturnSheet(ErpToolCheckoutModel checkout) async {
    if (!_canEditMaster) {
      showToolkitSnackBar(
        context,
        'ไม่สามารถรับคืนหรือเซ็นรับในโหมดช่างได้ กรุณาสลับเป็นโหมดเจ้าของ/ออฟฟิศ',
      );
      return;
    }
    final tool = _toolById[checkout.toolId];
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      enableDrag: false,
      useSafeArea: true,
      builder: (_) => _ToolReturnSheet(
        checkout: checkout,
        tool: tool,
        actorName: _actorName,
      ),
    );
    if (saved == true) {
      await _reload();
      _triggerBackgroundSync();
    }
  }

  Future<void> _openReturnSlipSheet(_ToolSlipGroup group) async {
    if (!_canEditMaster) {
      showToolkitSnackBar(
        context,
        'ไม่สามารถรับคืนหรือเซ็นรับในโหมดช่างได้ กรุณาสลับเป็นโหมดเจ้าของ/ออฟฟิศ',
      );
      return;
    }
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      enableDrag: false,
      useSafeArea: true,
      builder: (_) => _ToolSlipReturnSheet(
        group: group,
        toolById: _toolById,
        actorName: _actorName,
      ),
    );
    if (saved == true) {
      await _reload();
      _triggerBackgroundSync();
      if (mounted) {
        showToolkitSnackBar(
          context,
          'บันทึกรับคืนใบเบิก ${group.slipNo} เรียบร้อยแล้ว',
        );
      }
    }
  }

  Future<void> _openSignSlipSheet(_ToolSlipGroup group) async {
    if (!_canEditMaster) {
      await _openReadOnlySignViewer(group);
      return;
    }
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      enableDrag: false,
      useSafeArea: true,
      builder: (_) => _ToolSlipSignatureSheet(
        group: group,
        actorName: _actorName,
      ),
    );
    if (saved == true) {
      await _reload();
      _triggerBackgroundSync();
      if (mounted) {
        showToolkitSnackBar(
          context,
          'บันทึกลายเซ็นใบเบิก ${group.slipNo} เรียบร้อยแล้ว',
        );
      }
    }
  }

  Future<void> _openReadOnlySignViewer(_ToolSlipGroup group) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _ToolSlipSignatureReadOnlySheet(
        group: group,
        toolById: _toolById,
      ),
    );
  }

  Future<void> _printToolSlip(_ToolSlipGroup group) async {
    if (_printing) return;
    setState(() => _printing = true);
    try {
      final shop = await AppDatabase.instance.getShopInfo();
      final bytes = await buildToolCheckoutSlipPdf(
        slipNo: group.slipNo,
        lines: group.lines,
        toolById: _toolById,
        shop: shop,
      );
      await Printing.sharePdf(
        bytes: bytes,
        filename: 'ใบเบิกเครื่องมือ_${group.slipNo}.pdf',
      );
    } catch (e) {
      if (mounted) {
        showToolkitSnackBar(context, 'สร้าง PDF ใบเบิกไม่สำเร็จ: $e');
      }
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  Future<void> _shareToolSlipLink(String slipNo) async {
    final res = await CloudSyncService.instance.publishToolSlipShareLink(slipNo);
    if (!mounted) return;
    if (res.ok && res.shareUrl.isNotEmpty) {
      await Clipboard.setData(ClipboardData(text: res.shareUrl));
      if (mounted) {
        showToolkitSnackBar(
          context,
          'คัดลอกลิงก์ใบเบิก $slipNo เรียบร้อย! นำไปวางส่งใน LINE ได้เลย',
        );
      }
    } else {
      showToolkitSnackBar(context, res.message);
    }
  }

  Future<void> _printReport() async {
    if (_printing) return;
    setState(() => _printing = true);
    try {
      final shop = await AppDatabase.instance.getShopInfo();
      final bytes = await buildToolStockReportPdf(
        items: _tools,
        activeCheckouts: _openCheckouts,
        toolById: _toolById,
        shop: shop,
      );
      await Printing.layoutPdf(
        name: 'ใบเช็คสต๊อกเครื่องมือช่าง_${_todayIso()}.pdf',
        onLayout: (_) async => bytes,
      );
    } catch (e) {
      if (mounted) {
        showToolkitSnackBar(context, 'สร้าง PDF ไม่สำเร็จ: $e');
      }
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  Future<void> _copyCsv() async {
    final csv = _tabCtrl.index == 0
        ? buildToolStockCsv(_tools)
        : buildToolCheckoutsCsv(_checkouts, _toolById);
    await Clipboard.setData(ClipboardData(text: csv));
    if (mounted) {
      showToolkitSnackBar(context, 'คัดลอกตาราง CSV ลงคลิปบอร์ดเรียบร้อยแล้ว');
    }
  }

  @override
  Widget build(BuildContext context) {
    double availUnits = 0;
    double outUnits = 0;
    double maintUnits = 0;
    for (final t in _tools) {
      availUnits += t.availableQty;
      outUnits += t.checkedOutQty;
      maintUnits += t.maintenanceQty;
    }
    final openChks = _openCheckouts;
    final allSlips = _groupSlips(_checkouts);
    final openSlips = allSlips.where((g) => g.openCount > 0).toList();

    return Scaffold(
      backgroundColor: ToolkitColors.bgScaffold,
      appBar: AppBar(
        title: const Text('สต๊อกเครื่องมือ & เบิกใช้'),
        actions: [
          if (_canEditMaster)
            IconButton(
              tooltip: 'ออกใบเบิกหลายรายการ',
              onPressed: availUnits > 0 ? () => _openCheckoutSheet() : null,
              icon: const Icon(Icons.playlist_add_check_rounded),
            ),
          IconButton(
            tooltip: 'พิมพ์ใบเช็คเครื่องมือ PDF',
            onPressed: _printing ? null : _printReport,
            icon: const Icon(Icons.picture_as_pdf_outlined),
          ),
          IconButton(
            tooltip: _canEditMaster ? 'ซิงค์คลาวด์' : 'อัปเดตข้อมูลล่าสุด',
            onPressed: _syncing ? null : () => _syncNow(),
            icon: const Icon(Icons.sync_rounded),
          ),
          PopupMenuButton<String>(
            key: const ValueKey('tools_sync_menu'),
            tooltip: 'ตัวเลือกซิงค์และส่งออก',
            onSelected: (val) {
              if (val == 'upload_all') {
                _forceUploadAllTools();
              } else if (val == 'full_pull') {
                _syncNow(forceFullPull: true);
              } else if (val == 'copy_csv') {
                _copyCsv();
              }
            },
            itemBuilder: (_) => [
              if (_canEditMaster)
                PopupMenuItem(
                  value: 'upload_all',
                  child: Row(
                    children: [
                      const Icon(Icons.cloud_upload_outlined, size: 18),
                      const SizedBox(width: 8),
                      Text('ส่งเครื่องมือทั้งหมดขึ้นคลาวด์ (${_tools.length})'),
                    ],
                  ),
                ),
              if (_session != null && !_sessionExpired && !_sessionFailed)
                const PopupMenuItem(
                  value: 'full_pull',
                  child: Row(
                    children: [
                      Icon(Icons.cloud_download_outlined, size: 18),
                      SizedBox(width: 8),
                      Text('ดึงข้อมูลเครื่องมือจากคลาวด์ใหม่ทั้งหมด'),
                    ],
                  ),
                ),
              const PopupMenuItem(
                value: 'copy_csv',
                child: Row(
                  children: [
                    Icon(Icons.table_view_outlined, size: 18),
                    SizedBox(width: 8),
                    Text('คัดลอกตาราง CSV'),
                  ],
                ),
              ),
            ],
          ),
        ],
        bottom: TabBar(
          controller: _tabCtrl,
          onTap: (_) => setState(() {}),
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          labelColor: ToolkitColors.royalBlue,
          unselectedLabelColor: ToolkitColors.slateMuted,
          indicatorColor: ToolkitColors.royalBlue,
          tabs: [
            Tab(text: 'เครื่องมือ (${_tools.length})'),
            Tab(text: 'ใบเบิกค้าง (${openSlips.length})'),
            Tab(text: 'ประวัติ (${allSlips.length})'),
          ],
        ),
      ),
      floatingActionButton: _canEditMaster
          ? FloatingActionButton.extended(
              key: const ValueKey('tools_btn_add_tool'),
              backgroundColor: const Color(0xFF4F46E5),
              foregroundColor: Colors.white,
              onPressed: () => _openToolMasterSheet(),
              icon: const Icon(Icons.add_rounded),
              label: const Text(
                'เพิ่มเครื่องมือ',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            )
          : null,
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                // Cloud Sync / Technician Read-Only Status Strip
                ValueListenableBuilder<CloudSyncState>(
                  valueListenable: CloudSyncService.instance.state,
                  builder: (context, syncSt, _) {
                    final isBusy = _syncing || syncSt.syncing;
                    if (isBusy) {
                      return Container(
                        width: double.infinity,
                        color: const Color(0xFFEFF6FF),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.sync_rounded,
                              size: 16,
                              color: Color(0xFF1D4ED8),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                syncSt.progressMessage ??
                                    'กำลังอัปเดตข้อมูลเครื่องมือและใบเบิกจากคลาวด์...',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF1D4ED8),
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    }
                    if (!_canEditMaster) {
                      return Container(
                        key: const ValueKey('tools_tech_readonly_banner'),
                        width: double.infinity,
                        color: const Color(0xFFECFDF5),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 7,
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.visibility_outlined,
                              size: 16,
                              color: Color(0xFF047857),
                            ),
                            const SizedBox(width: 7),
                            const Expanded(
                              child: Text(
                                'โหมดช่างหน้างาน (ดูอย่างเดียว) · ดูสต๊อก ใบเบิกค้าง ประวัติ และลายเซ็นได้ทุกใบ แต่ไม่สามารถเซ็นหรือเบิก-คืนในโหมดช่างได้',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF065F46),
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    }
                    if (_pendingToolCount > 0) {
                      final hasErr = syncSt.lastError != null &&
                          syncSt.lastError!.trim().isNotEmpty;
                      return Container(
                        key: const ValueKey('tools_pending_sync_banner'),
                        width: double.infinity,
                        color: hasErr
                            ? const Color(0xFFFEF2F2)
                            : const Color(0xFFFFFBEB),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 5,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              hasErr
                                  ? Icons.cloud_off_rounded
                                  : Icons.cloud_upload_outlined,
                              size: 16,
                              color: hasErr
                                  ? const Color(0xFFDC2626)
                                  : const Color(0xFFB45309),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    'มีเครื่องมือ/ใบเบิกรอส่งขึ้นคลาวด์ $_pendingToolCount รายการ',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: hasErr
                                          ? const Color(0xFF991B1B)
                                          : const Color(0xFF92400E),
                                    ),
                                  ),
                                  if (hasErr)
                                    Text(
                                      syncSt.lastError!,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 10.5,
                                        color: Color(0xFFB91C1C),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            TextButton(
                              key: const ValueKey('tools_btn_sync_pending'),
                              style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                backgroundColor: hasErr
                                    ? const Color(0xFFDC2626)
                                    : const Color(0xFFD97706),
                                foregroundColor: Colors.white,
                              ),
                              onPressed: () => _syncNow(),
                              child: Text(
                                hasErr ? 'ลองส่งใหม่' : 'ส่งขึ้นคลาวด์',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    }
                    if (syncSt.lastError != null &&
                        syncSt.lastError!.trim().isNotEmpty) {
                      return Container(
                        key: const ValueKey('tools_error_sync_banner'),
                        width: double.infinity,
                        color: const Color(0xFFFEF2F2),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 5,
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.error_outline_rounded,
                              size: 16,
                              color: Color(0xFFDC2626),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                syncSt.lastError!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF991B1B),
                                ),
                              ),
                            ),
                            TextButton(
                              style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                foregroundColor: const Color(0xFFDC2626),
                              ),
                              onPressed: () => _syncNow(),
                              child: const Text(
                                'ลองใหม่',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    }
                    return const SizedBox.shrink();
                  },
                ),
                // Summary Strip + Search Bar
                Container(
                  color: Colors.white,
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                  child: Column(
                    children: [
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            _ToolKpiChip(
                              label: 'เครื่องมือหลัก',
                              value: '${_tools.length} รายการ',
                              color: ToolkitColors.slateDark,
                              bg: const Color(0xFFF1F5F9),
                            ),
                            const SizedBox(width: 8),
                            _ToolKpiChip(
                              label: 'พร้อมเบิก',
                              value: _fmtToolQty(availUnits),
                              color: const Color(0xFF047857),
                              bg: const Color(0xFFECFDF5),
                            ),
                            const SizedBox(width: 8),
                            _ToolKpiChip(
                              label: 'กำลังเบิกใช้',
                              value: _fmtToolQty(outUnits),
                              color: const Color(0xFF1D4ED8),
                              bg: const Color(0xFFEFF6FF),
                            ),
                            if (maintUnits > 0) ...[
                              const SizedBox(width: 8),
                              _ToolKpiChip(
                                label: 'ชำรุด/ซ่อม',
                                value: _fmtToolQty(maintUnits),
                                color: const Color(0xFFB45309),
                                bg: const Color(0xFFFEF3C7),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (outUnits > 0 && !_canEditMaster) ...[
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFFBEB),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: const Color(0xFFFCD34D)),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.warning_amber_rounded,
                                size: 17,
                                color: Color(0xFFB45309),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  'มีเครื่องมือออกทำงาน ${_fmtToolQty(outUnits)} ชิ้นที่ยังไม่คืน (${openSlips.length} ใบเบิกค้าง)',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF92400E),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                      if (_canEditMaster && availUnits > 0) ...[
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            key: const ValueKey('tools_btn_multi_checkout'),
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFFD97706),
                              foregroundColor: Colors.white,
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 9,
                              ),
                            ),
                            onPressed: () => _openCheckoutSheet(),
                            icon: const Icon(Icons.playlist_add_check_rounded, size: 18),
                            label: const Text(
                              'ออกใบเบิกหลายรายการ + เซ็นรับของ',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                      TextField(
                        key: const ValueKey('tools_search_field'),
                        controller: _searchCtrl,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          isDense: true,
                          hintText: 'ค้นหาชื่อเครื่องมือ, รหัส, ชื่อช่างผู้เบิก, หน้างาน...',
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
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(11),
                          ),
                        ),
                      ),
                      if (_tabCtrl.index == 0) ...[
                        const SizedBox(height: 8),
                        SizedBox(
                          height: 32,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            itemCount: _categories.length,
                            separatorBuilder: (_, _) => const SizedBox(width: 6),
                            itemBuilder: (_, idx) {
                              final cat = _categories[idx];
                              final active = _categoryFilter == cat;
                              return ChoiceChip(
                                label: Text(
                                  cat,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: active ? Colors.white : ToolkitColors.slateDark,
                                  ),
                                ),
                                selected: active,
                                selectedColor: const Color(0xFF4F46E5),
                                backgroundColor: const Color(0xFFF1F5F9),
                                showCheckmark: false,
                                visualDensity: VisualDensity.compact,
                                onSelected: (_) =>
                                    setState(() => _categoryFilter = cat),
                              );
                            },
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const Divider(height: 1, color: ToolkitColors.cardBorder),

                // Tab Views
                Expanded(
                  child: TabBarView(
                    controller: _tabCtrl,
                    children: [
                      _buildToolsListTab(openChks),
                      _buildActiveCheckoutsTab(openChks),
                      _buildHistoryTab(),
                    ],
                  ),
                ),
              ],
            ),
    );
  }

  Widget _buildToolsListTab(List<ErpToolCheckoutModel> openChks) {
    final list = _filteredTools;
    if (list.isEmpty) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Container(
            constraints: const BoxConstraints(maxWidth: 420),
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: ToolkitColors.cardBorder),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEEF2FF),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(
                    Icons.handyman_rounded,
                    color: Color(0xFF4F46E5),
                    size: 30,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  _tools.isEmpty
                      ? 'ยังไม่มีรายการเครื่องมือในคลัง'
                      : 'ไม่พบเครื่องมือที่ค้นหา',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 15.5,
                    color: ToolkitColors.slateDark,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  _tools.isEmpty
                      ? (_canEditMaster
                          ? 'กดปุ่ม "+ เพิ่มเครื่องมือ" ด้านล่างเพื่อลงรายละเอียดเครื่องมือของร้าน (ชื่อ, รุ่น, รูปถ่าย, จำนวน, จุดเก็บ) จากนั้นสามารถกดเบิกไปใช้งานและกดรับคืนได้ทันที'
                          : 'กดปุ่มซิงค์ด้านบนขวาเพื่ออัปเดตรายการเครื่องมือและประวัติใบเบิกล่าสุดจากคลาวด์')
                      : 'ลองเปลี่ยนคำค้นหาหรือเลือกหมวดหมู่ "ทั้งหมด"',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 12.5,
                    height: 1.45,
                    color: ToolkitColors.slateMuted,
                  ),
                ),
                if (_tools.isEmpty && !_canEditMaster) ...[
                  const SizedBox(height: 14),
                  OutlinedButton.icon(
                    onPressed: _syncing ? null : () => _syncNow(),
                    icon: const Icon(Icons.sync_rounded, size: 18),
                    label: const Text('ดึงข้อมูลเครื่องมือล่าสุด'),
                  ),
                ],
                if (_tools.isEmpty && _canEditMaster) ...[
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    onPressed: () => _openToolMasterSheet(),
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF4F46E5),
                      foregroundColor: Colors.white,
                    ),
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('เพิ่มเครื่องมือชิ้นแรก'),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 84),
      itemCount: list.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (_, idx) {
        final t = list[idx];
        final toolOpenChks = openChks.where((c) => c.toolId == t.id).toList();
        return Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: ToolkitColors.cardBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildToolThumbnail(
                    t,
                    size: 46,
                    zoomContext: context,
                    zoomTapKey: ValueKey('tool_list_thumb_zoom_${t.id}'),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFEEF2FF),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                t.toolCode,
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF4338CA),
                                ),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF1F5F9),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                t.category,
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: ToolkitColors.slateDark,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          t.name,
                          style: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            color: ToolkitColors.slateDark,
                          ),
                        ),
                        if (t.brandModel.isNotEmpty || t.location.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              [
                                if (t.brandModel.isNotEmpty) t.brandModel,
                                if (t.location.isNotEmpty) 'เก็บที่: ${t.location}',
                              ].join(' · '),
                              style: const TextStyle(
                                fontSize: 12,
                                color: ToolkitColors.slateMuted,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        '${_fmtToolQty(t.availableQty)} / ${_fmtToolQty(t.totalQty)}',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: t.availableQty > 0
                              ? const Color(0xFF047857)
                              : const Color(0xFFDC2626),
                        ),
                      ),
                      Text(
                        'พร้อมเบิก (${t.unit})',
                        style: const TextStyle(
                          fontSize: 11,
                          color: ToolkitColors.slateMuted,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              if (toolOpenChks.isNotEmpty) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEFF6FF),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFBFDBFE)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'กำลังเบิกใช้งาน (${_fmtToolQty(t.checkedOutQty)} ${t.unit}):',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF1E40AF),
                        ),
                      ),
                      const SizedBox(height: 6),
                      for (final oc in toolOpenChks)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '• ${oc.borrowerName}${oc.projectName.isNotEmpty ? ' (${oc.projectName})' : ''} — ${_fmtToolQty(oc.openRemainingQty)} ${t.unit}',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: ToolkitColors.slateDark,
                                  ),
                                ),
                              ),
                              if (_canEditMaster)
                                TextButton(
                                  key: ValueKey('tool_inline_return_${oc.id}'),
                                  style: TextButton.styleFrom(
                                    visualDensity: VisualDensity.compact,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 4,
                                    ),
                                    backgroundColor: const Color(0xFF059669),
                                    foregroundColor: Colors.white,
                                  ),
                                  onPressed: () => _openReturnSheet(oc),
                                  child: const Text(
                                    'รับคืน',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ],
              if (t.maintenanceQty > 0) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF3C7),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFFCD34D)),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.build_circle_outlined,
                        size: 16,
                        color: Color(0xFFB45309),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'ชำรุด/ส่งซ่อม ${_fmtToolQty(t.maintenanceQty)} ${t.unit}',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF92400E),
                          ),
                        ),
                      ),
                      if (_canEditMaster)
                        TextButton(
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            backgroundColor: const Color(0xFFD97706),
                            foregroundColor: Colors.white,
                          ),
                          onPressed: () async {
                            await AppDatabase.instance.markLocalToolRepaired(
                              toolId: t.id,
                            );
                            await _reload();
                            _triggerBackgroundSync();
                            if (mounted) {
                              showToolkitSnackBar(
                                context,
                                'คืนสถานะพร้อมเบิกให้ "${t.name}" เรียบร้อยแล้ว',
                              );
                            }
                          },
                          child: const Text(
                            'ซ่อมเสร็จ',
                            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
              if (_canEditMaster) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    FilledButton.icon(
                      key: ValueKey('tool_btn_checkout_${t.id}'),
                      onPressed:
                          t.availableQty > 0 ? () => _openCheckoutSheet(t) : null,
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        backgroundColor: const Color(0xFF4F46E5),
                        foregroundColor: Colors.white,
                      ),
                      icon: const Icon(Icons.outbox_rounded, size: 16),
                      label: const Text(
                        'เบิกเครื่องมือใช้',
                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                      ),
                    ),
                    OutlinedButton.icon(
                      key: ValueKey('tool_btn_edit_${t.id}'),
                      onPressed: () => _openToolMasterSheet(existing: t),
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                      icon: const Icon(Icons.edit_outlined, size: 16),
                      label: const Text(
                        'แก้ไขรายละเอียด',
                        style: TextStyle(fontSize: 12.5),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildActiveCheckoutsTab(List<ErpToolCheckoutModel> openChks) {
    final filtered = _filterCheckouts(openChks);
    final slips = _groupSlips(filtered);
    if (slips.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'ไม่มีใบเบิกเครื่องมือที่ค้างคืนอยู่ในขณะนี้',
            style: TextStyle(color: ToolkitColors.slateMuted, fontSize: 13.5),
          ),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 84),
      itemCount: slips.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (_, idx) => _buildSlipCard(slips[idx], showOnlyOpen: false),
    );
  }

  Widget _buildHistoryTab() {
    final filtered = _filterCheckouts(_checkouts);
    final slips = _groupSlips(filtered);
    if (slips.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'ยังไม่มีประวัติใบเบิก-คืนเครื่องมือ',
            style: TextStyle(color: ToolkitColors.slateMuted, fontSize: 13.5),
          ),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 84),
      itemCount: slips.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (_, idx) => _buildSlipCard(slips[idx], showOnlyOpen: false),
    );
  }

  Widget _buildSlipCard(_ToolSlipGroup g, {required bool showOnlyOpen}) {
    final allDone = g.openCount == 0;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: ToolkitColors.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF3C7),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  g.slipNo,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF92400E),
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: allDone
                      ? const Color(0xFFECFDF5)
                      : const Color(0xFFEFF6FF),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  allDone
                      ? 'คืนครบแล้ว (${g.lines.length} รายการ)'
                      : '${g.lines.length} รายการ · ค้าง ${_fmtToolQty(g.totalRemaining)} ชิ้น',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: allDone
                        ? const Color(0xFF047857)
                        : const Color(0xFF1D4ED8),
                  ),
                ),
              ),
              if (g.hasReceiverSig)
                _sigBadge('✓ เซ็นรับ', const Color(0xFF047857), const Color(0xFFECFDF5)),
              if (g.hasReturnerSig)
                _sigBadge('✓ เซ็นคืน', const Color(0xFF0F766E), const Color(0xFFF0FDFA)),
              if (g.hasReturnReceiverSig)
                _sigBadge('✓ ผู้รับคืน', const Color(0xFF4338CA), const Color(0xFFEEF2FF)),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'ผู้เบิก: ${g.borrowerName}${g.projectName.isNotEmpty ? ' · หน้างาน: ${g.projectName}' : ''}',
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: ToolkitColors.slateDark,
            ),
          ),
          Text(
            'วันที่เบิก: ${g.checkoutDate}${g.dueDate.isNotEmpty ? ' · กำหนดคืน: ${g.dueDate}' : ''}${g.returnedDate.isNotEmpty ? ' · คืน: ${g.returnedDate}' : ''}',
            style: const TextStyle(fontSize: 11.5, color: ToolkitColors.slateMuted),
          ),
          const Divider(height: 16, color: ToolkitColors.cardBorder),
          for (int i = 0; i < g.lines.length; i++)
            () {
              final c = g.lines[i];
              if (showOnlyOpen && c.openRemainingQty <= 0) {
                return const SizedBox.shrink();
              }
              final t = _toolById[c.toolId];
              final unit = t?.unit ?? 'เครื่อง';
              final lineDone =
                  c.status.toUpperCase() == 'RETURNED' || c.openRemainingQty <= 0;
              return Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    KeyedSubtree(
                      key: ValueKey('tool_slip_line_thumb_${c.id}'),
                      child: _buildNullableToolThumbnail(
                        t,
                        size: 34,
                        zoomContext: context,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '${i + 1}. ${t != null ? '${t.toolCode} · ${t.name}' : c.toolId} — เบิก ${_fmtToolQty(c.qtyOut)} / คืน ${_fmtToolQty(c.qtyReturned)} $unit',
                        style: const TextStyle(
                          fontSize: 12,
                          color: ToolkitColors.slateDark,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    if (!lineDone && _canEditMaster)
                      TextButton(
                        key: ValueKey('tool_active_return_${c.id}'),
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          backgroundColor: const Color(0xFF059669),
                          foregroundColor: Colors.white,
                        ),
                        onPressed: () => _openReturnSheet(c),
                        child: const Text(
                          'คืนชิ้นนี้',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      )
                    else if (!lineDone)
                      const Text(
                        'ค้างคืน',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFFB45309),
                        ),
                      )
                    else
                      const Text(
                        '✓ คืนครบ',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF047857),
                        ),
                      ),
                  ],
                ),
              );
            }(),
          const SizedBox(height: 6),
          _buildInlineSignaturePanel(g),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              OutlinedButton.icon(
                key: ValueKey('tool_slip_pdf_${g.slipNo}'),
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                ),
                onPressed: _printing ? null : () => _printToolSlip(g),
                icon: const Icon(Icons.picture_as_pdf_outlined, size: 15),
                label: const Text('PDF ใบเบิก', style: TextStyle(fontSize: 11.5)),
              ),
              if (_canEditMaster) ...[
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    foregroundColor: const Color(0xFF06C755),
                    side: const BorderSide(color: Color(0xFF06C755)),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  ),
                  onPressed: () => _shareToolSlipLink(g.slipNo),
                  icon: const Icon(Icons.share_outlined, size: 15),
                  label: const Text('แชร์ LINE', style: TextStyle(fontSize: 11.5)),
                ),
                OutlinedButton.icon(
                  key: ValueKey('tool_slip_sign_${g.slipNo}'),
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    foregroundColor: const Color(0xFFB45309),
                    side: const BorderSide(color: Color(0xFFF59E0B)),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  ),
                  onPressed: () => _openSignSlipSheet(g),
                  icon: const Icon(Icons.draw_outlined, size: 15),
                  label: const Text('เซ็นลายเซ็น', style: TextStyle(fontSize: 11.5)),
                ),
                if (!allDone)
                  FilledButton.icon(
                    key: ValueKey('tool_slip_return_all_${g.slipNo}'),
                    style: FilledButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      backgroundColor: const Color(0xFF059669),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    ),
                    onPressed: () => _openReturnSlipSheet(g),
                    icon: const Icon(Icons.assignment_return_outlined, size: 15),
                    label: Text(
                      'รับคืนทั้งใบ (${g.openCount})',
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
              ] else ...[
                OutlinedButton.icon(
                  key: ValueKey('tool_slip_view_sigs_${g.slipNo}'),
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    foregroundColor: const Color(0xFF1D4ED8),
                    side: const BorderSide(color: Color(0xFF93C5FD)),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  ),
                  onPressed: () => _openReadOnlySignViewer(g),
                  icon: const Icon(Icons.fact_check_outlined, size: 15),
                  label: const Text(
                    'ดูลายเซ็น (อ่านอย่างเดียว)',
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildInlineSignaturePanel(_ToolSlipGroup g) {
    final showReturnRow = g.returnedDate.isNotEmpty ||
        g.hasReturnerSig ||
        g.hasReturnReceiverSig;
    return InkWell(
      key: ValueKey('tool_slip_sig_panel_${g.slipNo}'),
      borderRadius: BorderRadius.circular(10),
      onTap: () => _openReadOnlySignViewer(g),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: ToolkitColors.cardBorder),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.draw_outlined,
                  size: 13.5,
                  color: ToolkitColors.slateMuted,
                ),
                const SizedBox(width: 5),
                const Expanded(
                  child: Text(
                    'หลักฐานลายเซ็นผู้เบิก / ผู้รับ',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: ToolkitColors.slateDark,
                    ),
                  ),
                ),
                Text(
                  _canEditMaster ? 'แตะดูขยาย' : 'ดูอย่างเดียว',
                  style: const TextStyle(
                    fontSize: 10.5,
                    color: ToolkitColors.slateMuted,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: _buildSigMiniTile(
                    label: 'ผู้เบิก / ผู้รับของ',
                    signerName: g.borrowerName,
                    dataUrl: g.receiverSignature,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: _buildSigMiniTile(
                    label: 'ผู้จ่ายเครื่องมือ',
                    signerName: g.checkedOutBy,
                    dataUrl: g.issuerSignature,
                  ),
                ),
              ],
            ),
            if (showReturnRow) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: _buildSigMiniTile(
                      label: 'ผู้ส่งคืน',
                      signerName: g.returnerName.isNotEmpty
                          ? g.returnerName
                          : g.borrowerName,
                      dataUrl: g.returnerSignature,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: _buildSigMiniTile(
                      label: 'ผู้รับคืน',
                      signerName: g.returnedBy,
                      dataUrl: g.returnReceiverSignature,
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSigMiniTile({
    required String label,
    required String signerName,
    required String dataUrl,
  }) {
    final bytes = _decodeSigDataUrlBytes(dataUrl);
    return Container(
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: bytes != null
              ? const Color(0xFFA7F3D0)
              : ToolkitColors.cardBorder,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: ToolkitColors.slateMuted,
            ),
          ),
          const SizedBox(height: 3),
          SizedBox(
            height: 38,
            width: double.infinity,
            child: bytes != null
                ? Image.memory(
                    bytes,
                    fit: BoxFit.contain,
                    gaplessPlayback: true,
                    errorBuilder: (_, _, _) => const Center(
                      child: Text(
                        'เซ็นแล้ว',
                        style: TextStyle(
                          fontSize: 10,
                          color: Color(0xFF047857),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  )
                : const Center(
                    child: Text(
                      'ยังไม่เซ็น',
                      style: TextStyle(
                        fontSize: 10,
                        color: ToolkitColors.slateMuted,
                      ),
                    ),
                  ),
          ),
          const SizedBox(height: 2),
          Text(
            signerName.trim().isNotEmpty ? signerName.trim() : '-',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w600,
              color: ToolkitColors.slateDark,
            ),
          ),
        ],
      ),
    );
  }

  Widget _sigBadge(String label, Color fg, Color bg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: fg,
        ),
      ),
    );
  }
}

class _ToolSlipGroup {
  final String slipNo;
  final List<ErpToolCheckoutModel> lines;
  final String borrowerName;
  final String returnerName;
  final String projectName;
  final String checkoutDate;
  final String dueDate;
  final String returnedDate;
  final String checkedOutBy;
  final String returnedBy;
  final String receiverSignature;
  final String issuerSignature;
  final String returnerSignature;
  final String returnReceiverSignature;
  final double totalOut;
  final double totalReturned;
  final double totalRemaining;
  final int openCount;

  const _ToolSlipGroup({
    required this.slipNo,
    required this.lines,
    required this.borrowerName,
    required this.returnerName,
    required this.projectName,
    required this.checkoutDate,
    required this.dueDate,
    required this.returnedDate,
    required this.checkedOutBy,
    required this.returnedBy,
    required this.receiverSignature,
    required this.issuerSignature,
    required this.returnerSignature,
    required this.returnReceiverSignature,
    required this.totalOut,
    required this.totalReturned,
    required this.totalRemaining,
    required this.openCount,
  });

  bool get hasReceiverSig => receiverSignature.isNotEmpty;
  bool get hasIssuerSig => issuerSignature.isNotEmpty;
  bool get hasReturnerSig => returnerSignature.isNotEmpty;
  bool get hasReturnReceiverSig => returnReceiverSignature.isNotEmpty;
}

class _ToolKpiChip extends StatelessWidget {
  final String label;
  final String value;
  final Color color;
  final Color bg;

  const _ToolKpiChip({
    required this.label,
    required this.value,
    required this.color,
    required this.bg,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '$label: ',
            style: TextStyle(fontSize: 11.5, color: color.withValues(alpha: 0.85)),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _ToolMasterEditorSheet extends StatefulWidget {
  final ErpToolItemModel? existing;

  const _ToolMasterEditorSheet({this.existing});

  @override
  State<_ToolMasterEditorSheet> createState() => _ToolMasterEditorSheetState();
}

class _ToolMasterEditorSheetState extends State<_ToolMasterEditorSheet> {
  late final TextEditingController _codeCtrl;
  late final TextEditingController _nameCtrl;
  late final TextEditingController _catCtrl;
  late final TextEditingController _brandCtrl;
  late final TextEditingController _unitCtrl;
  late final TextEditingController _totalCtrl;
  late final TextEditingController _maintCtrl;
  late final TextEditingController _locCtrl;
  late final TextEditingController _noteCtrl;
  String _imageUrl = '';
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _codeCtrl = TextEditingController(text: e?.toolCode ?? '');
    _nameCtrl = TextEditingController(text: e?.name ?? '');
    _catCtrl = TextEditingController(text: e?.category ?? 'เครื่องมือไฟฟ้า');
    _brandCtrl = TextEditingController(text: e?.brandModel ?? '');
    _unitCtrl = TextEditingController(text: e?.unit ?? 'เครื่อง');
    _totalCtrl = TextEditingController(
      text: e != null ? _fmtToolQty(e.totalQty) : '1',
    );
    _maintCtrl = TextEditingController(
      text: e != null ? _fmtToolQty(e.maintenanceQty) : '0',
    );
    _locCtrl = TextEditingController(text: e?.location ?? '');
    _noteCtrl = TextEditingController(text: e?.note ?? '');
    _imageUrl = e?.imageUrl ?? '';
  }

  @override
  void dispose() {
    _codeCtrl.dispose();
    _nameCtrl.dispose();
    _catCtrl.dispose();
    _brandCtrl.dispose();
    _unitCtrl.dispose();
    _totalCtrl.dispose();
    _maintCtrl.dispose();
    _locCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto(ImageSource source) async {
    try {
      final uri = await pickAndEncodeHardwarePhoto(source);
      if (uri != null && mounted) {
        setState(() => _imageUrl = uri);
      }
    } catch (e) {
      if (mounted) showToolkitSnackBar(context, 'เลือกรูปไม่สำเร็จ: $e');
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      showToolkitSnackBar(context, 'กรุณาระบุชื่อเครื่องมือ');
      return;
    }
    final total =
        double.tryParse(_totalCtrl.text.trim().replaceAll(',', '')) ?? 1.0;
    final maint =
        double.tryParse(_maintCtrl.text.trim().replaceAll(',', '')) ?? 0.0;
    setState(() => _saving = true);
    try {
      await AppDatabase.instance.saveLocalToolItem(
        id: widget.existing?.id,
        toolCode: _codeCtrl.text.trim(),
        name: name,
        category: _catCtrl.text.trim().isNotEmpty
            ? _catCtrl.text.trim()
            : 'เครื่องมือไฟฟ้า',
        brandModel: _brandCtrl.text.trim(),
        unit: _unitCtrl.text.trim().isNotEmpty ? _unitCtrl.text.trim() : 'เครื่อง',
        totalQty: total,
        maintenanceQty: maint,
        location: _locCtrl.text.trim(),
        imageUrl: _imageUrl,
        note: _noteCtrl.text.trim(),
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showToolkitSnackBar(context, 'บันทึกไม่สำเร็จ: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _delete() async {
    final existing = widget.existing;
    if (existing == null || _saving) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ลบรายการเครื่องมือ'),
        content: Text('ยืนยันลบ "${existing.toolCode} · ${existing.name}" ออกจากระบบ?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('ยกเลิก'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFDC2626)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('ลบรายการ'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await AppDatabase.instance.deleteLocalToolItem(existing.id);
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.existing != null;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    isEdit ? 'แก้ไขรายละเอียดเครื่องมือ' : 'เพิ่มเครื่องมือใหม่เข้าคลัง',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: ToolkitColors.slateDark,
                    ),
                  ),
                ),
                if (isEdit)
                  IconButton(
                    tooltip: 'ลบเครื่องมือ',
                    onPressed: _delete,
                    icon: const Icon(Icons.delete_outline_rounded, color: Color(0xFFDC2626)),
                  ),
                IconButton(
                  onPressed: () => Navigator.pop(context, false),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                _buildToolThumbnail(
                  ErpToolItemModel(
                    id: 'preview',
                    toolCode: _codeCtrl.text.trim(),
                    name: _nameCtrl.text.trim(),
                    category: _catCtrl.text.trim(),
                    brandModel: _brandCtrl.text.trim(),
                    location: _locCtrl.text.trim(),
                    imageUrl: _imageUrl,
                    updatedAt: '',
                  ),
                  size: 60,
                  zoomContext: context,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () => _pickPhoto(ImageSource.camera),
                        style: OutlinedButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                        ),
                        icon: const Icon(Icons.camera_alt_outlined, size: 16),
                        label: const Text('ถ่ายรูป'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => _pickPhoto(ImageSource.gallery),
                        style: OutlinedButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                        ),
                        icon: const Icon(Icons.photo_library_outlined, size: 16),
                        label: const Text('เลือกรูป'),
                      ),
                      if (_imageUrl.isNotEmpty)
                        TextButton(
                          onPressed: () => setState(() => _imageUrl = ''),
                          child: const Text(
                            'ลบรูป',
                            style: TextStyle(color: Color(0xFFDC2626)),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('tool_form_name'),
              controller: _nameCtrl,
              decoration: const InputDecoration(
                labelText: 'ชื่อเครื่องมือ *',
                hintText: 'เช่น สว่านโรตารี่ไร้สาย, หินเจียร 4 นิ้ว, ระดับน้ำเลเซอร์',
                isDense: true,
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('tool_form_code'),
                    controller: _codeCtrl,
                    decoration: const InputDecoration(
                      labelText: 'รหัสเครื่องมือ (เว้นว่าง=อัตโนมัติ)',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _brandCtrl,
                    decoration: const InputDecoration(
                      labelText: 'ยี่ห้อ / รุ่น / Serial',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: kDefaultToolCategories.map((cat) {
                final selected = _catCtrl.text.trim() == cat;
                return ActionChip(
                  visualDensity: VisualDensity.compact,
                  backgroundColor: selected
                      ? const Color(0xFFEEF2FF)
                      : const Color(0xFFF8FAFC),
                  label: Text(
                    cat,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: selected
                          ? const Color(0xFF4338CA)
                          : ToolkitColors.slateDark,
                    ),
                  ),
                  onPressed: () => setState(() => _catCtrl.text = cat),
                );
              }).toList(),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _catCtrl,
              decoration: const InputDecoration(
                labelText: 'หมวดหมู่เครื่องมือ',
                isDense: true,
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('tool_form_total_qty'),
                    controller: _totalCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'จำนวนทั้งหมด',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _unitCtrl,
                    decoration: const InputDecoration(
                      labelText: 'หน่วยนับ',
                      hintText: 'เครื่อง / อัน / ชุด',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _maintCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'ชำรุด/ซ่อม',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _locCtrl,
              decoration: const InputDecoration(
                labelText: 'จุดเก็บเครื่องมือ',
                hintText: 'เช่น ตู้เครื่องมือ A / รถติดตั้งคันที่ 1',
                isDense: true,
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _noteCtrl,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'รายละเอียดเพิ่มเติม / หมายเหตุ',
                isDense: true,
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                key: const ValueKey('tool_form_btn_save'),
                onPressed: _saving ? null : _save,
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF4F46E5),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
                icon: const Icon(Icons.save_outlined, size: 18),
                label: Text(
                  _saving ? 'กำลังบันทึก...' : 'บันทึกรายการเครื่องมือ',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ToolCheckoutSheet extends StatefulWidget {
  final List<ErpToolItemModel> tools;
  final ErpToolItemModel? initialTool;
  final List<ErpEmployeeModel> employees;
  final List<SavedProject> projects;
  final String actorName;

  const _ToolCheckoutSheet({
    required this.tools,
    this.initialTool,
    required this.employees,
    required this.projects,
    required this.actorName,
  });

  @override
  State<_ToolCheckoutSheet> createState() => _ToolCheckoutSheetState();
}

class _ToolCheckoutSheetState extends State<_ToolCheckoutSheet> {
  final TextEditingController _toolSearchCtrl = TextEditingController();
  final TextEditingController _borrowerCtrl = TextEditingController();
  final TextEditingController _projCtrl = TextEditingController();
  late final TextEditingController _dateCtrl;
  final TextEditingController _dueCtrl = TextEditingController();
  late final TextEditingController _issuerCtrl;
  final TextEditingController _noteCtrl = TextEditingController();
  final SignaturePadController _receiverSigCtrl = SignaturePadController();
  final SignaturePadController _issuerSigCtrl = SignaturePadController();

  final Map<String, double> _selectedQty = {};
  String? _borrowerId;
  String? _projectId;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _dateCtrl = TextEditingController(text: _todayIso());
    _issuerCtrl = TextEditingController(text: widget.actorName);
    if (widget.initialTool != null) {
      _selectedQty[widget.initialTool!.id] = 1.0;
    }
  }

  @override
  void dispose() {
    _toolSearchCtrl.dispose();
    _borrowerCtrl.dispose();
    _projCtrl.dispose();
    _dateCtrl.dispose();
    _dueCtrl.dispose();
    _issuerCtrl.dispose();
    _noteCtrl.dispose();
    _receiverSigCtrl.dispose();
    _issuerSigCtrl.dispose();
    super.dispose();
  }

  List<ErpToolItemModel> get _filteredTools {
    final q = _toolSearchCtrl.text.trim().toLowerCase();
    if (q.isEmpty) return widget.tools;
    return widget.tools
        .where((t) => '${t.toolCode} ${t.name} ${t.category} ${t.brandModel}'
            .toLowerCase()
            .contains(q))
        .toList();
  }

  Future<void> _submit() async {
    if (_saving) return;
    final picked = _selectedQty.entries
        .where((e) => e.value > 0)
        .map((e) => (toolId: e.key, qtyOut: e.value))
        .toList();
    if (picked.isEmpty) {
      showToolkitSnackBar(context, 'กรุณาเลือกเครื่องมืออย่างน้อย 1 รายการ');
      return;
    }
    final borrower = _borrowerCtrl.text.trim();
    if (borrower.isEmpty) {
      showToolkitSnackBar(context, 'กรุณาระบุชื่อช่างหรือผู้เบิกเครื่องมือ');
      return;
    }
    setState(() => _saving = true);
    try {
      final recSig = await _receiverSigCtrl.exportDataUrl();
      final issSig = await _issuerSigCtrl.exportDataUrl();
      final res = await AppDatabase.instance.recordLocalMultiToolCheckout(
        items: picked,
        borrowerId: _borrowerId,
        borrowerName: borrower,
        projectId: _projectId,
        projectName: _projCtrl.text.trim(),
        checkoutDate: _dateCtrl.text.trim(),
        dueDate: _dueCtrl.text.trim(),
        checkedOutBy: _issuerCtrl.text.trim().isNotEmpty
            ? _issuerCtrl.text.trim()
            : widget.actorName,
        receiverSignature: recSig,
        issuerSignature: issSig,
        note: _noteCtrl.text.trim(),
      );
      if (mounted) Navigator.pop(context, res.slipNo);
    } catch (e) {
      if (mounted) showToolkitSnackBar(context, '$e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final filtered = _filteredTools;
    final selectedCount = _selectedQty.values.where((v) => v > 0).length;
    final totalUnits = _selectedQty.values.fold(0.0, (a, b) => a + b);

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'ออกใบเบิกเครื่องมือ (เลือกได้หลายรายการ)',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: ToolkitColors.slateDark,
                        ),
                      ),
                      Text(
                        'ติ๊กเลือกเครื่องมือหลายอย่างรวมในใบเดียว พร้อมเซ็นรับของบนจอ',
                        style: TextStyle(
                          fontSize: 12,
                          color: ToolkitColors.slateMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context, null),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: 10),

            // Multi-tool selector
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: ToolkitColors.cardBorder),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      const Text(
                        '1. เลือกเครื่องมือที่ต้องการเบิก *',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: ToolkitColors.slateDark,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF3C7),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          'เลือก $selectedCount รายการ (${_fmtToolQty(totalUnits)} ชิ้น)',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF92400E),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (widget.tools.length > 4) ...[
                    const SizedBox(height: 6),
                    TextField(
                      controller: _toolSearchCtrl,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        hintText: 'ค้นหาชื่อหรือรหัสเครื่องมือ...',
                        prefixIcon: Icon(Icons.search_rounded, size: 18),
                        isDense: true,
                        filled: true,
                        fillColor: Colors.white,
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ],
                  const SizedBox(height: 6),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 260),
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: filtered.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (_, idx) {
                        final t = filtered[idx];
                        final qty = _selectedQty[t.id] ?? 0;
                        final picked = qty > 0;
                        void toggleTool() => setState(() {
                              if (picked) {
                                _selectedQty.remove(t.id);
                              } else {
                                _selectedQty[t.id] = 1.0;
                              }
                            });
                        return Container(
                          color: picked
                              ? const Color(0xFFFFFBEB)
                              : Colors.white,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 6,
                          ),
                          child: Row(
                            children: [
                              InkWell(
                                onTap: toggleTool,
                                borderRadius: BorderRadius.circular(6),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 2,
                                    vertical: 8,
                                  ),
                                  child: Icon(
                                    picked
                                        ? Icons.check_box_rounded
                                        : Icons.check_box_outline_blank_rounded,
                                    size: 20,
                                    color: picked
                                        ? const Color(0xFFD97706)
                                        : ToolkitColors.slateMuted,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              KeyedSubtree(
                                key: ValueKey('tool_pick_thumb_${t.id}'),
                                child: _buildToolThumbnail(
                                  t,
                                  size: 42,
                                  zoomContext: context,
                                  zoomTapKey: ValueKey('tool_pick_thumb_zoom_${t.id}'),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: InkWell(
                                  key: ValueKey('tool_pick_${t.id}'),
                                  onTap: toggleTool,
                                  borderRadius: BorderRadius.circular(8),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 4,
                                    ),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          '${t.toolCode} · ${t.name}',
                                          style: const TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w700,
                                            color: ToolkitColors.slateDark,
                                          ),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        Text(
                                          [
                                            'พร้อมเบิก ${_fmtToolQty(t.availableQty)} ${t.unit}',
                                            if (t.brandModel.isNotEmpty) t.brandModel,
                                          ].join(' · '),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 11,
                                            color: ToolkitColors.slateMuted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              if (picked) ...[
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(
                                    minWidth: 28,
                                    minHeight: 28,
                                  ),
                                  onPressed: () => setState(() {
                                    final next = qty - 1;
                                    if (next <= 0) {
                                      _selectedQty.remove(t.id);
                                    } else {
                                      _selectedQty[t.id] = next;
                                    }
                                  }),
                                  icon: const Icon(
                                    Icons.remove_circle_outline,
                                    size: 20,
                                  ),
                                ),
                                Text(
                                  _fmtToolQty(qty),
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(
                                    minWidth: 28,
                                    minHeight: 28,
                                  ),
                                  onPressed: qty < t.availableQty
                                      ? () => setState(() {
                                            _selectedQty[t.id] =
                                                (qty + 1).clamp(1, t.availableQty);
                                          })
                                      : null,
                                  icon: const Icon(
                                    Icons.add_circle_outline,
                                    size: 20,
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
              ),
            ),
            const SizedBox(height: 10),

            if (widget.employees.isNotEmpty) ...[
              const Text(
                '2. เลือกชื่อช่างผู้เบิกด่วน:',
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: widget.employees.take(8).map((emp) {
                  final label = emp.nickname.trim().isNotEmpty
                      ? '${emp.fullName} (${emp.nickname})'
                      : emp.fullName;
                  return ActionChip(
                    visualDensity: VisualDensity.compact,
                    label: Text(
                      emp.nickname.trim().isNotEmpty ? emp.nickname : emp.fullName,
                      style: const TextStyle(fontSize: 11.5),
                    ),
                    onPressed: () => setState(() {
                      _borrowerId = emp.id;
                      _borrowerCtrl.text = label;
                    }),
                  );
                }).toList(),
              ),
              const SizedBox(height: 8),
            ],
            TextField(
              key: const ValueKey('tool_chk_borrower'),
              controller: _borrowerCtrl,
              decoration: const InputDecoration(
                labelText: 'ชื่อช่าง / ผู้เบิกเครื่องมือ *',
                hintText: 'เช่น ช่างเอก',
                isDense: true,
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            if (widget.projects.isNotEmpty) ...[
              SizedBox(
                height: 30,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: widget.projects.take(10).length,
                  separatorBuilder: (_, _) => const SizedBox(width: 6),
                  itemBuilder: (_, idx) {
                    final p = widget.projects[idx];
                    return ActionChip(
                      visualDensity: VisualDensity.compact,
                      label: Text(p.name, style: const TextStyle(fontSize: 11)),
                      onPressed: () async {
                        final cid = p.id != null
                            ? await AppDatabase.instance.getProjectCloudId(p.id!)
                            : null;
                        if (!mounted) return;
                        setState(() {
                          _projectId = cid;
                          _projCtrl.text = p.name;
                        });
                      },
                    );
                  },
                ),
              ),
              const SizedBox(height: 8),
            ],
            TextField(
              key: const ValueKey('tool_chk_project'),
              controller: _projCtrl,
              decoration: const InputDecoration(
                labelText: 'หน้างาน / โปรเจกต์ที่นำไปใช้',
                hintText: 'เช่น บ้านคุณสมชาย / ติดบานเฟี้ยมคลอง 3',
                isDense: true,
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _dateCtrl,
                    decoration: const InputDecoration(
                      labelText: 'วันที่เบิก (YYYY-MM-DD)',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _dueCtrl,
                    decoration: const InputDecoration(
                      labelText: 'กำหนดคืน (ถ้ามี)',
                      hintText: 'YYYY-MM-DD',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _issuerCtrl,
                    decoration: const InputDecoration(
                      labelText: 'ชื่อผู้จ่ายเครื่องมือ',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _noteCtrl,
                    decoration: const InputDecoration(
                      labelText: 'หมายเหตุตอนเบิก',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Digital signatures at checkout
            SignaturePadWidget(
              key: const ValueKey('tool_chk_sig_receiver'),
              label: 'ลายเซ็นผู้เบิก / ผู้รับของ',
              sublabel: _borrowerCtrl.text.trim(),
              controller: _receiverSigCtrl,
              height: 105,
            ),
            const SizedBox(height: 10),
            SignaturePadWidget(
              key: const ValueKey('tool_chk_sig_issuer'),
              label: 'ลายเซ็นผู้จ่ายเครื่องมือ',
              sublabel: _issuerCtrl.text.trim(),
              controller: _issuerSigCtrl,
              height: 95,
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                key: const ValueKey('tool_chk_btn_confirm'),
                onPressed: (_saving || selectedCount == 0) ? null : _submit,
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFD97706),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
                icon: const Icon(Icons.check_circle_outline_rounded, size: 18),
                label: Text(
                  _saving
                      ? 'กำลังออกใบเบิก...'
                      : 'ยืนยันออกใบเบิก ($selectedCount รายการ)',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ToolReturnSheet extends StatefulWidget {
  final ErpToolCheckoutModel checkout;
  final ErpToolItemModel? tool;
  final String actorName;

  const _ToolReturnSheet({
    required this.checkout,
    required this.tool,
    required this.actorName,
  });

  @override
  State<_ToolReturnSheet> createState() => _ToolReturnSheetState();
}

class _ToolReturnSheetState extends State<_ToolReturnSheet> {
  late final TextEditingController _qtyCtrl;
  late final TextEditingController _dateCtrl;
  late final TextEditingController _returnerCtrl;
  late final TextEditingController _returnedByCtrl;
  final TextEditingController _noteCtrl = TextEditingController();
  late final SignaturePadController _returnerSigCtrl;
  late final SignaturePadController _returnReceiverSigCtrl;
  String _condition = 'GOOD';
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _qtyCtrl = TextEditingController(
      text: _fmtToolQty(widget.checkout.openRemainingQty),
    );
    _dateCtrl = TextEditingController(text: _todayIso());
    _returnerCtrl = TextEditingController(
      text: widget.checkout.returnerName.isNotEmpty
          ? widget.checkout.returnerName
          : widget.checkout.borrowerName,
    );
    _returnedByCtrl = TextEditingController(
      text: widget.checkout.returnedBy.isNotEmpty
          ? widget.checkout.returnedBy
          : widget.actorName,
    );
    _returnerSigCtrl = SignaturePadController(
      initialDataUrl: widget.checkout.returnerSignature,
    );
    _returnReceiverSigCtrl = SignaturePadController(
      initialDataUrl: widget.checkout.returnReceiverSignature,
    );
  }

  @override
  void dispose() {
    _qtyCtrl.dispose();
    _dateCtrl.dispose();
    _returnerCtrl.dispose();
    _returnedByCtrl.dispose();
    _noteCtrl.dispose();
    _returnerSigCtrl.dispose();
    _returnReceiverSigCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving) return;
    final qty = double.tryParse(_qtyCtrl.text.trim().replaceAll(',', '')) ?? 0;
    if (qty <= 0) {
      showToolkitSnackBar(context, 'กรุณาระบุจำนวนที่รับคืนมากกว่า 0');
      return;
    }
    setState(() => _saving = true);
    try {
      final retSig = await _returnerSigCtrl.exportDataUrl();
      final recRetSig = await _returnReceiverSigCtrl.exportDataUrl();
      await AppDatabase.instance.recordLocalToolReturn(
        checkoutId: widget.checkout.id,
        returnQty: qty,
        returnCondition: _condition,
        returnedDate: _dateCtrl.text.trim(),
        returnerName: _returnerCtrl.text.trim(),
        returnedBy: _returnedByCtrl.text.trim().isNotEmpty
            ? _returnedByCtrl.text.trim()
            : widget.actorName,
        returnerSignature: retSig,
        returnReceiverSignature: recRetSig,
        returnNote: _noteCtrl.text.trim(),
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showToolkitSnackBar(context, '$e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final unit = widget.tool?.unit ?? 'เครื่อง';
    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                _buildNullableToolThumbnail(
                  widget.tool,
                  size: 42,
                  zoomContext: context,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'รับคืนเครื่องมือเข้าคลัง',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: ToolkitColors.slateDark,
                        ),
                      ),
                      Text(
                        '${widget.checkout.effectiveSlipNo} · ${widget.tool?.name ?? widget.checkout.toolId}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: ToolkitColors.slateMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context, false),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('tool_ret_qty'),
                    controller: _qtyCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText:
                          'จำนวนที่คืน (ค้าง ${_fmtToolQty(widget.checkout.openRemainingQty)} $unit)',
                      isDense: true,
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _dateCtrl,
                    decoration: const InputDecoration(
                      labelText: 'วันที่คืน',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _returnerCtrl,
                    decoration: const InputDecoration(
                      labelText: 'ชื่อผู้คืนของ',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _returnedByCtrl,
                    decoration: const InputDecoration(
                      labelText: 'ชื่อผู้รับคืน / ผู้ตรวจรับ',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            const Text(
              'สภาพเครื่องมือตอนคืน:',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                ChoiceChip(
                  label: const Text('ปกติ (พร้อมใช้ต่อ)'),
                  selected: _condition == 'GOOD',
                  onSelected: (_) => setState(() => _condition = 'GOOD'),
                ),
                ChoiceChip(
                  label: const Text('ชำรุด / ส่งซ่อม'),
                  selected: _condition == 'DAMAGED',
                  onSelected: (_) => setState(() => _condition = 'DAMAGED'),
                ),
                ChoiceChip(
                  label: const Text('สูญหาย (ตัดยอด)'),
                  selected: _condition == 'LOST',
                  onSelected: (_) => setState(() => _condition = 'LOST'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _noteCtrl,
              decoration: const InputDecoration(
                labelText: 'หมายเหตุตอนคืน',
                isDense: true,
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            SignaturePadWidget(
              key: const ValueKey('tool_ret_sig_returner'),
              label: 'ลายเซ็นผู้คืนของ',
              sublabel: _returnerCtrl.text.trim(),
              controller: _returnerSigCtrl,
              height: 100,
            ),
            const SizedBox(height: 10),
            SignaturePadWidget(
              key: const ValueKey('tool_ret_sig_receiver'),
              label: 'ลายเซ็นผู้รับคืน / ผู้ตรวจรับ',
              sublabel: _returnedByCtrl.text.trim(),
              controller: _returnReceiverSigCtrl,
              height: 100,
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                key: const ValueKey('tool_ret_btn_confirm'),
                onPressed: _saving ? null : _submit,
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF059669),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
                icon: const Icon(Icons.assignment_returned_outlined, size: 18),
                label: Text(
                  _saving ? 'กำลังบันทึก...' : 'ยืนยันรับคืนเครื่องมือ',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ToolSlipReturnSheet extends StatefulWidget {
  final _ToolSlipGroup group;
  final Map<String, ErpToolItemModel> toolById;
  final String actorName;

  const _ToolSlipReturnSheet({
    required this.group,
    required this.toolById,
    required this.actorName,
  });

  @override
  State<_ToolSlipReturnSheet> createState() => _ToolSlipReturnSheetState();
}

class _ToolSlipReturnSheetState extends State<_ToolSlipReturnSheet> {
  late final TextEditingController _dateCtrl;
  late final TextEditingController _returnerCtrl;
  late final TextEditingController _returnedByCtrl;
  final TextEditingController _noteCtrl = TextEditingController();
  late final SignaturePadController _returnerSigCtrl;
  late final SignaturePadController _returnReceiverSigCtrl;
  final Map<String, double> _qtyById = {};
  final Map<String, String> _condById = {};
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _dateCtrl = TextEditingController(text: _todayIso());
    _returnerCtrl = TextEditingController(
      text: widget.group.returnerName.isNotEmpty
          ? widget.group.returnerName
          : widget.group.borrowerName,
    );
    _returnedByCtrl = TextEditingController(
      text: widget.group.returnedBy.isNotEmpty
          ? widget.group.returnedBy
          : widget.actorName,
    );
    _returnerSigCtrl = SignaturePadController(
      initialDataUrl: widget.group.returnerSignature,
    );
    _returnReceiverSigCtrl = SignaturePadController(
      initialDataUrl: widget.group.returnReceiverSignature,
    );
    for (final l in widget.group.lines) {
      if (l.openRemainingQty > 0) {
        _qtyById[l.id] = l.openRemainingQty;
        _condById[l.id] = 'GOOD';
      }
    }
  }

  @override
  void dispose() {
    _dateCtrl.dispose();
    _returnerCtrl.dispose();
    _returnedByCtrl.dispose();
    _noteCtrl.dispose();
    _returnerSigCtrl.dispose();
    _returnReceiverSigCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving) return;
    final items = _qtyById.entries
        .where((e) => e.value > 0)
        .map((e) => (
              checkoutId: e.key,
              returnQty: e.value,
              returnCondition: _condById[e.key] ?? 'GOOD',
            ))
        .toList();
    if (items.isEmpty) {
      showToolkitSnackBar(context, 'กรุณาระบุจำนวนคืนอย่างน้อย 1 รายการ');
      return;
    }
    setState(() => _saving = true);
    try {
      final retSig = await _returnerSigCtrl.exportDataUrl();
      final recRetSig = await _returnReceiverSigCtrl.exportDataUrl();
      await AppDatabase.instance.recordLocalToolSlipReturn(
        slipNo: widget.group.slipNo,
        items: items,
        returnedDate: _dateCtrl.text.trim(),
        returnerName: _returnerCtrl.text.trim(),
        returnedBy: _returnedByCtrl.text.trim().isNotEmpty
            ? _returnedByCtrl.text.trim()
            : widget.actorName,
        returnerSignature: retSig,
        returnReceiverSignature: recRetSig,
        returnNote: _noteCtrl.text.trim(),
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showToolkitSnackBar(context, '$e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final openLines =
        widget.group.lines.where((l) => l.openRemainingQty > 0).toList();
    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 22),
        child: Column(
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
                        'รับคืนเครื่องมือทั้งใบ · ${widget.group.slipNo}',
                        style: const TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                          color: ToolkitColors.slateDark,
                        ),
                      ),
                      Text(
                        'ผู้เบิก: ${widget.group.borrowerName} (${openLines.length} รายการค้างคืน)',
                        style: const TextStyle(
                          fontSize: 12,
                          color: ToolkitColors.slateMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context, false),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Container(
              decoration: BoxDecoration(
                border: Border.all(color: ToolkitColors.cardBorder),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                children: [
                  for (final l in openLines)
                    () {
                      final t = widget.toolById[l.toolId];
                      final label = t != null
                          ? (t.toolCode.isNotEmpty ? '${t.toolCode} · ${t.name}' : t.name)
                          : l.toolId;
                      return Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        child: Row(
                          children: [
                            KeyedSubtree(
                              key: ValueKey('tool_slip_ret_thumb_${l.id}'),
                              child: _buildNullableToolThumbnail(
                                t,
                                size: 38,
                                zoomContext: context,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    'คืน ${_fmtToolQty(_qtyById[l.id] ?? 0)} / ${_fmtToolQty(l.openRemainingQty)} ${t?.unit ?? 'ชิ้น'}',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: ToolkitColors.slateMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 6),
                            DropdownButton<String>(
                              value: _condById[l.id] ?? 'GOOD',
                              isDense: true,
                              items: const [
                                DropdownMenuItem(value: 'GOOD', child: Text('ปกติ')),
                                DropdownMenuItem(value: 'DAMAGED', child: Text('ชำรุด')),
                                DropdownMenuItem(value: 'LOST', child: Text('สูญหาย')),
                              ],
                              onChanged: (v) {
                                if (v == null) return;
                                setState(() => _condById[l.id] = v);
                              },
                            ),
                          ],
                        ),
                      );
                    }(),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _returnerCtrl,
                    decoration: const InputDecoration(
                      labelText: 'ชื่อผู้คืนของ',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _returnedByCtrl,
                    decoration: const InputDecoration(
                      labelText: 'ชื่อผู้รับคืน / ผู้ตรวจรับ',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _dateCtrl,
                    decoration: const InputDecoration(
                      labelText: 'วันที่คืน (YYYY-MM-DD)',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _noteCtrl,
                    decoration: const InputDecoration(
                      labelText: 'หมายเหตุตอนคืน',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            SignaturePadWidget(
              key: const ValueKey('tool_slip_ret_sig_returner'),
              label: 'ลายเซ็นผู้คืนของ',
              sublabel: _returnerCtrl.text.trim(),
              controller: _returnerSigCtrl,
              height: 100,
            ),
            const SizedBox(height: 10),
            SignaturePadWidget(
              key: const ValueKey('tool_slip_ret_sig_receiver'),
              label: 'ลายเซ็นผู้รับคืน / ผู้ตรวจรับ',
              sublabel: _returnedByCtrl.text.trim(),
              controller: _returnReceiverSigCtrl,
              height: 100,
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                key: const ValueKey('tool_slip_ret_btn_confirm'),
                onPressed: _saving ? null : _submit,
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF059669),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
                icon: const Icon(Icons.assignment_returned_outlined, size: 18),
                label: Text(
                  _saving ? 'กำลังบันทึก...' : 'ยืนยันรับคืนครบทั้งใบ',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ToolSlipSignatureSheet extends StatefulWidget {
  final _ToolSlipGroup group;
  final String actorName;

  const _ToolSlipSignatureSheet({
    required this.group,
    required this.actorName,
  });

  @override
  State<_ToolSlipSignatureSheet> createState() =>
      _ToolSlipSignatureSheetState();
}

class _ToolSlipSignatureSheetState extends State<_ToolSlipSignatureSheet> {
  late final SignaturePadController _recSigCtrl;
  late final SignaturePadController _issSigCtrl;
  late final SignaturePadController _retSigCtrl;
  late final SignaturePadController _retRecSigCtrl;
  late final TextEditingController _returnerCtrl;
  late final TextEditingController _returnedByCtrl;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _recSigCtrl =
        SignaturePadController(initialDataUrl: widget.group.receiverSignature);
    _issSigCtrl =
        SignaturePadController(initialDataUrl: widget.group.issuerSignature);
    _retSigCtrl =
        SignaturePadController(initialDataUrl: widget.group.returnerSignature);
    _retRecSigCtrl = SignaturePadController(
      initialDataUrl: widget.group.returnReceiverSignature,
    );
    _returnerCtrl = TextEditingController(
      text: widget.group.returnerName.isNotEmpty
          ? widget.group.returnerName
          : widget.group.borrowerName,
    );
    _returnedByCtrl = TextEditingController(
      text: widget.group.returnedBy.isNotEmpty
          ? widget.group.returnedBy
          : widget.actorName,
    );
  }

  @override
  void dispose() {
    _recSigCtrl.dispose();
    _issSigCtrl.dispose();
    _retSigCtrl.dispose();
    _retRecSigCtrl.dispose();
    _returnerCtrl.dispose();
    _returnedByCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await AppDatabase.instance.updateLocalToolSlipSignatures(
        slipNo: widget.group.slipNo,
        receiverSignature: await _recSigCtrl.exportDataUrl(),
        issuerSignature: await _issSigCtrl.exportDataUrl(),
        returnerSignature: await _retSigCtrl.exportDataUrl(),
        returnReceiverSignature: await _retRecSigCtrl.exportDataUrl(),
        returnerName: _returnerCtrl.text.trim(),
        returnedBy: _returnedByCtrl.text.trim(),
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showToolkitSnackBar(context, '$e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 22),
        child: Column(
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
                        'ลงนามลายเซ็นบนใบเบิก · ${widget.group.slipNo}',
                        style: const TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                          color: ToolkitColors.slateDark,
                        ),
                      ),
                      const Text(
                        'ลายเซ็นจะแสดงลงบนไฟล์ PDF ใบเบิก-คืนเครื่องมือให้อัตโนมัติ',
                        style: TextStyle(
                          fontSize: 12,
                          color: ToolkitColors.slateMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context, false),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: 10),
            SignaturePadWidget(
              label: '1. ลายเซ็นผู้เบิก / ผู้รับของ',
              sublabel: widget.group.borrowerName,
              controller: _recSigCtrl,
              height: 95,
            ),
            const SizedBox(height: 10),
            SignaturePadWidget(
              label: '2. ลายเซ็นผู้จ่ายเครื่องมือ',
              sublabel: widget.group.checkedOutBy,
              controller: _issSigCtrl,
              height: 95,
            ),
            const SizedBox(height: 10),
            SignaturePadWidget(
              label: '3. ลายเซ็นผู้คืนของ',
              sublabel: _returnerCtrl.text.trim(),
              controller: _retSigCtrl,
              height: 95,
            ),
            const SizedBox(height: 10),
            SignaturePadWidget(
              label: '4. ลายเซ็นผู้รับคืน / ผู้ตรวจรับ',
              sublabel: _returnedByCtrl.text.trim(),
              controller: _retRecSigCtrl,
              height: 95,
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _returnerCtrl,
                    decoration: const InputDecoration(
                      labelText: 'ชื่อผู้คืนของ',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _returnedByCtrl,
                    decoration: const InputDecoration(
                      labelText: 'ชื่อผู้รับคืน',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _saving ? null : _save,
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFD97706),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
                icon: const Icon(Icons.save_outlined, size: 18),
                label: Text(
                  _saving ? 'กำลังบันทึก...' : 'บันทึกลายเซ็นทั้งหมด',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Uint8List? _decodeSigDataUrlBytes(String raw) {
  final s = raw.trim();
  if (s.isEmpty) return null;
  try {
    final comma = s.indexOf(',');
    final payload = comma >= 0 ? s.substring(comma + 1) : s;
    final bytes = base64Decode(payload);
    return bytes.isNotEmpty ? bytes : null;
  } catch (_) {
    return null;
  }
}

/// Read-only slip & signature detail sheet used in Technician Mode (and when
/// inspecting signatures) so technicians can clearly view every borrowed tool,
/// borrower name, and all 4 signature proofs without being able to sign/edit.
class _ToolSlipSignatureReadOnlySheet extends StatelessWidget {
  final _ToolSlipGroup group;
  final Map<String, ErpToolItemModel> toolById;

  const _ToolSlipSignatureReadOnlySheet({
    required this.group,
    required this.toolById,
  });

  Widget _sigCard({
    required String title,
    required String personName,
    required String dataUrl,
  }) {
    final bytes = _decodeSigDataUrlBytes(dataUrl);
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: bytes != null
              ? const Color(0xFF6EE7B7)
              : ToolkitColors.cardBorder,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: ToolkitColors.slateDark,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: bytes != null
                      ? const Color(0xFFECFDF5)
                      : const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  bytes != null ? '✓ เซ็นแล้ว' : 'ยังไม่เซ็น',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: bytes != null
                        ? const Color(0xFF047857)
                        : ToolkitColors.slateMuted,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Container(
            height: 76,
            width: double.infinity,
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: ToolkitColors.cardBorder),
            ),
            child: bytes != null
                ? Image.memory(
                    bytes,
                    fit: BoxFit.contain,
                    gaplessPlayback: true,
                    errorBuilder: (_, _, _) => const Center(
                      child: Text(
                        'ไม่พบรูปลายเซ็น',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: ToolkitColors.slateMuted,
                        ),
                      ),
                    ),
                  )
                : const Center(
                    child: Text(
                      'ยังไม่มีลายเซ็นในช่องนี้',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: ToolkitColors.slateMuted,
                      ),
                    ),
                  ),
          ),
          const SizedBox(height: 5),
          Text(
            'ลงชื่อ: ${personName.trim().isNotEmpty ? personName.trim() : '-'}',
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: ToolkitColors.slateBody,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.fact_check_outlined,
                  color: ToolkitColors.royalBlue,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'หลักฐานใบเบิก & ลายเซ็น ${group.slipNo}',
                    style: const TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w800,
                      color: ToolkitColors.slateDark,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFFCD34D)),
              ),
              child: const Row(
                children: [
                  Icon(
                    Icons.lock_outline_rounded,
                    size: 16,
                    color: Color(0xFFB45309),
                  ),
                  SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'หน้าจอแสดงหลักฐานแบบอ่านอย่างเดียว — การเซ็นชื่อและการเบิก-คืนทำได้เฉพาะในโหมดเจ้าของ / ออฟฟิศ',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF92400E),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'ผู้เบิก: ${group.borrowerName}${group.projectName.isNotEmpty ? ' · หน้างาน: ${group.projectName}' : ''}',
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: ToolkitColors.slateDark,
              ),
            ),
            Text(
              'วันที่เบิก: ${group.checkoutDate}${group.dueDate.isNotEmpty ? ' · กำหนดคืน: ${group.dueDate}' : ''}${group.returnedDate.isNotEmpty ? ' · วันที่คืน: ${group.returnedDate}' : ''}',
              style: const TextStyle(
                fontSize: 12,
                color: ToolkitColors.slateMuted,
              ),
            ),
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: ToolkitColors.cardBorder),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'รายการที่เบิก (${group.lines.length} รายการ)',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: ToolkitColors.slateDark,
                    ),
                  ),
                  const SizedBox(height: 4),
                  for (int i = 0; i < group.lines.length; i++)
                    () {
                      final l = group.lines[i];
                      final t = toolById[l.toolId];
                      final unit = t?.unit ?? 'เครื่อง';
                      return Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Text(
                          '${i + 1}. ${t != null ? '${t.toolCode} · ${t.name}' : l.toolId} — เบิก ${_fmtToolQty(l.qtyOut)} / คืน ${_fmtToolQty(l.qtyReturned)} $unit',
                          style: const TextStyle(
                            fontSize: 12,
                            color: ToolkitColors.slateBody,
                          ),
                        ),
                      );
                    }(),
                ],
              ),
            ),
            const SizedBox(height: 12),
            _sigCard(
              title: '1. ลายเซ็นผู้เบิก / ผู้รับของ',
              personName: group.borrowerName,
              dataUrl: group.receiverSignature,
            ),
            const SizedBox(height: 8),
            _sigCard(
              title: '2. ลายเซ็นผู้จ่ายเครื่องมือ',
              personName: group.checkedOutBy,
              dataUrl: group.issuerSignature,
            ),
            const SizedBox(height: 8),
            _sigCard(
              title: '3. ลายเซ็นผู้ส่งคืน',
              personName: group.returnerName.isNotEmpty
                  ? group.returnerName
                  : (group.returnedDate.isNotEmpty ? group.borrowerName : ''),
              dataUrl: group.returnerSignature,
            ),
            const SizedBox(height: 8),
            _sigCard(
              title: '4. ลายเซ็นผู้รับคืน / ผู้ตรวจรับ',
              personName: group.returnedBy,
              dataUrl: group.returnReceiverSignature,
            ),
          ],
        ),
      ),
    );
  }
}
