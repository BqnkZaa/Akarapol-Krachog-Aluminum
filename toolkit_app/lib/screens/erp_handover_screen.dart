import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:printing/printing.dart';
import '../data/app_database.dart';
import '../engine/erp_calc.dart';
import '../models/erp_models.dart';
import '../pdf/erp_document_pdf.dart';
import '../services/cloud_sync_service.dart';
import '../widgets/signature_pad_widget.dart';
import 'alupro_thumbnail_widgets.dart';
import 'theme_tokens.dart';

String _fmtQty(double v) {
  if (!v.isFinite) return '0';
  if ((v - v.roundToDouble()).abs() < 1e-6) return v.round().toString();
  final s = v.toStringAsFixed(2);
  if (s.endsWith('00')) return s.substring(0, s.length - 3);
  if (s.endsWith('0')) return s.substring(0, s.length - 1);
  return s;
}

class HandoverSignOutcome {
  final bool saved;
  final bool synced;
  final String message;

  const HandoverSignOutcome({
    required this.saved,
    required this.synced,
    required this.message,
  });
}

/// Mobile-first Work Handover (`HO`) Signing Screen for BOTH Technician Mode
/// (no login required, strictly non-financial — zero prices) and Owner/Office Mode.
class ErpHandoverScreen extends StatefulWidget {
  const ErpHandoverScreen({super.key});

  @override
  State<ErpHandoverScreen> createState() => _ErpHandoverScreenState();
}

class _ErpHandoverScreenState extends State<ErpHandoverScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  List<ErpDocumentModel> _docs = const [];
  CloudSession? _session;
  bool _sessionLoaded = false;
  bool _sessionExpired = false;
  bool _loading = true;
  bool _syncing = false;
  bool _exportingPdf = false;
  bool _copyingLink = false;
  bool _deleting = false;
  String _filter = 'ALL'; // PENDING | SIGNED | ALL
  String _lastTechName = '';
  String? _statusNotice;
  late CloudSyncState _lastSyncState;

  bool get _canOffice =>
      _sessionLoaded &&
      !_sessionExpired &&
      _session != null &&
      _session!.canAccessOffice;

  @override
  void initState() {
    super.initState();
    _lastSyncState = CloudSyncService.instance.state.value;
    CloudSyncService.instance.state.addListener(_onSyncChanged);
    _initLoad();
  }

  @override
  void dispose() {
    CloudSyncService.instance.state.removeListener(_onSyncChanged);
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onSyncChanged() {
    if (!mounted) return;
    final next = CloudSyncService.instance.state.value;
    final prev = _lastSyncState;
    _lastSyncState = next;
    if (CloudSyncService.didAuthOrSyncChange(prev, next) ||
        prev.syncRevision != next.syncRevision) {
      _loadLocal();
    }
  }

  Future<void> _initLoad() async {
    await _loadLocal();
    await _syncFromCloud(silent: true);
  }

  Future<void> _loadLocal() async {
    final db = AppDatabase.instance;
    CloudSession? session;
    bool expired = false;
    try {
      final access = await db.getCloudAccessState();
      session = access.session;
      expired = access.expired;
    } catch (_) {
      session = null;
      expired = false;
    }
    final docs = await db.listHandoverDocuments();
    final lastTech = await db.getLastHandoverTechnicianName();
    if (!mounted) return;
    setState(() {
      _session = session;
      _sessionExpired = expired;
      _sessionLoaded = true;
      _docs = docs;
      _lastTechName = lastTech;
      _loading = false;
    });
  }

  Future<void> _syncFromCloud({bool silent = false}) async {
    if (_syncing) return;
    if (mounted) setState(() => _syncing = true);
    try {
      final CloudSyncResult res;
      if (_canOffice) {
        res = await CloudSyncService.instance.syncNow();
      } else {
        res = await CloudSyncService.instance.syncPublicHandovers();
      }
      await _loadLocal();
      if (!mounted) return;
      setState(() => _statusNotice = res.message);
      if (!silent) {
        showToolkitSnackBar(context, res.message);
      }
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  Future<void> _openSignSheet(ErpDocumentModel doc) async {
    final defaultTech = _lastTechName.isNotEmpty
        ? _lastTechName
        : (_session?.displayName ?? '');
    final outcome = await showModalBottomSheet<HandoverSignOutcome>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => HandoverSignSheet(
        doc: doc,
        canEditLockedSlots: _canOffice,
        defaultTechnicianName: defaultTech,
      ),
    );
    if (outcome != null && outcome.saved) {
      await _loadLocal();
      if (mounted) {
        showToolkitSnackBar(context, outcome.message);
      }
    }
  }

  Future<void> _openDetailViewer(ErpDocumentModel doc) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => HandoverReadOnlyDetailSheet(
        doc: doc,
        canOffice: _canOffice,
      ),
    );
  }

  Future<void> _exportPdf(ErpDocumentModel doc) async {
    if (_exportingPdf) return;
    setState(() => _exportingPdf = true);
    try {
      final shop = await AppDatabase.instance.getShopInfo();
      final safeDoc = _canOffice ? doc : doc.sanitizedForTechnicianMode();
      final bytes = await ErpDocumentPdfGenerator.build(
        doc: safeDoc,
        shop: shop,
        copyMode: 'ORIGINAL',
      );
      await Printing.sharePdf(
        bytes: bytes,
        filename: '${doc.docNumber}.pdf',
      );
    } catch (e) {
      if (mounted) {
        showToolkitSnackBar(context, 'สร้างไฟล์ PDF ไม่สำเร็จ: $e');
      }
    } finally {
      if (mounted) setState(() => _exportingPdf = false);
    }
  }

  Future<void> _copyShareLink(ErpDocumentModel doc) async {
    if (_copyingLink || !_canOffice) return;
    setState(() => _copyingLink = true);
    try {
      final res = await CloudSyncService.instance.publishErpDocShareLink(doc);
      if (res.ok && res.shareUrl.isNotEmpty) {
        await Clipboard.setData(ClipboardData(text: res.shareText));
      }
      if (mounted) {
        showToolkitSnackBar(context, res.message);
      }
    } finally {
      if (mounted) setState(() => _copyingLink = false);
    }
  }

  Future<void> _deleteHandover(ErpDocumentModel doc) async {
    if (!_canOffice || _deleting) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('ลบใบส่งมอบงาน ${doc.docNumber}?'),
        content: Text(
          'ต้องการลบใบส่งมอบงาน ${doc.docNumber} (${doc.customerName}) ออกจากระบบใช่หรือไม่?\n\n'
          'การลบจะมีผลและซิงค์ขึ้นระบบคลาวด์/เว็บ ERP อัตโนมัติ',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('ยกเลิก'),
          ),
          FilledButton(
            key: ValueKey('handover_confirm_del_${doc.id}'),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('ยืนยันลบ'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _deleting = true);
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
      if (!canOfficeNow) {
        if (mounted) {
          showToolkitSnackBar(
            context,
            'เฉพาะฝ่ายออฟฟิศ (OFFICE) หรือเจ้าของกิจการ (OWNER) เท่านั้น',
          );
        }
        return;
      }
      await db.deleteLocalErpDocument(doc.id);
      CloudSyncService.instance.syncNow();
      if (!mounted) return;
      await _loadLocal();
      if (mounted) {
        showToolkitSnackBar(
          context,
          'ลบใบส่งมอบงาน ${doc.docNumber} เรียบร้อยแล้ว',
        );
      }
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  List<ErpDocumentModel> get _filteredDocs {
    final q = _searchCtrl.text.trim().toLowerCase();
    return _docs.where((d) {
      if (_filter == 'PENDING' && d.isFullySignedHandover) return false;
      if (_filter == 'SIGNED' && !d.hasAnyHandoverSignature) return false;
      if (q.isEmpty) return true;
      if (d.docNumber.toLowerCase().contains(q)) return true;
      if (d.customerName.toLowerCase().contains(q)) return true;
      if (d.projectName.toLowerCase().contains(q)) return true;
      if (d.referenceNo.toLowerCase().contains(q)) return true;
      return d.items.any((it) => it.description.toLowerCase().contains(q));
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final pendingUploadCount =
        _docs.where((d) => d.syncStatus != 'synced').length;
    final unsignedCount = _docs.where((d) => !d.isFullySignedHandover).length;
    final signedCount = _docs.where((d) => d.hasAnyHandoverSignature).length;
    final visible = _filteredDocs;

    return Scaffold(
      backgroundColor: ToolkitColors.bgScaffold,
      appBar: AppBar(
        title: const Text('ใบส่งมอบงาน (เซ็นหน้างาน)'),
        actions: [
          IconButton(
            key: const ValueKey('handover_refresh_btn'),
            tooltip: 'ซิงค์ใบส่งมอบงานล่าสุด',
            onPressed: _syncing ? null : () => _syncFromCloud(silent: false),
            icon: _syncing
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.sync_rounded),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => _syncFromCloud(silent: false),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
          children: [
            // Mode / Security Info Banner
            Container(
              key: const ValueKey('handover_mode_banner'),
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: _canOffice
                    ? const Color(0xFFECFEFF)
                    : const Color(0xFFF0FDF4),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: _canOffice
                      ? const Color(0xFF67E8F9)
                      : const Color(0xFF86EFAC),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    _canOffice
                        ? Icons.verified_user_outlined
                        : Icons.draw_rounded,
                    size: 18,
                    color: _canOffice
                        ? const Color(0xFF0E7490)
                        : const Color(0xFF15803D),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _canOffice
                              ? 'โหมดเจ้าของ/ออฟฟิศ · ดู เซ็น แก้ไขลายเซ็น พิมพ์ PDF และแชร์ LINE ได้ครบ'
                              : 'โหมดช่างหน้างาน (ไม่ต้อง Login · ไม่แสดงราคา) · ยื่นให้ลูกค้าและช่างเซ็นรับมอบบนหน้าจอได้เลย',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: _canOffice
                                ? const Color(0xFF155E75)
                                : const Color(0xFF166534),
                          ),
                        ),
                        if (_statusNotice != null &&
                            _statusNotice!.trim().isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            _statusNotice!,
                            style: const TextStyle(
                              fontSize: 11,
                              color: ToolkitColors.slateMuted,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // Pending offline signature sync strip
            if (pendingUploadCount > 0) ...[
              const SizedBox(height: 8),
              InkWell(
                key: const ValueKey('handover_pending_sync_banner'),
                borderRadius: BorderRadius.circular(12),
                onTap: _syncing ? null : () => _syncFromCloud(silent: false),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFFBEB),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFFCD34D)),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.cloud_upload_outlined,
                        size: 18,
                        color: Color(0xFFB45309),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'มีลายเซ็นใบส่งมอบรอซิงค์ขึ้นคลาวด์ $pendingUploadCount ฉบับ · แตะเพื่อส่งทันที',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF92400E),
                          ),
                        ),
                      ),
                      const Icon(
                        Icons.refresh_rounded,
                        size: 16,
                        color: Color(0xFFB45309),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            const SizedBox(height: 10),

            // KPI Summary Chips
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                _HandoverKpiPill(
                  label: 'รอเซ็น',
                  value: '$unsignedCount',
                  color: const Color(0xFFB45309),
                  bg: const Color(0xFFFEF3C7),
                ),
                _HandoverKpiPill(
                  label: 'มีลายเซ็นแล้ว',
                  value: '$signedCount',
                  color: const Color(0xFF047857),
                  bg: const Color(0xFFECFDF5),
                ),
                _HandoverKpiPill(
                  label: 'ทั้งหมด',
                  value: '${_docs.length}',
                  color: const Color(0xFF0E7490),
                  bg: const Color(0xFFECFEFF),
                ),
              ],
            ),
            const SizedBox(height: 10),

            // Search Field
            TextField(
              controller: _searchCtrl,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: 'ค้นหาเลขที่ HO, ชื่อลูกค้า, ชื่อโครงการ...',
                prefixIcon: const Icon(Icons.search_rounded, size: 20),
                suffixIcon: _searchCtrl.text.isNotEmpty
                    ? IconButton(
                        onPressed: () {
                          _searchCtrl.clear();
                          setState(() {});
                        },
                        icon: const Icon(Icons.close_rounded, size: 18),
                      )
                    : null,
                isDense: true,
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: ToolkitColors.cardBorder),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: ToolkitColors.cardBorder),
                ),
              ),
            ),
            const SizedBox(height: 8),

            // Filter Chips
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                ChoiceChip(
                  label: Text('ทั้งหมด (${_docs.length})'),
                  selected: _filter == 'ALL',
                  onSelected: (_) => setState(() => _filter = 'ALL'),
                ),
                ChoiceChip(
                  label: Text('รอเซ็น ($unsignedCount)'),
                  selected: _filter == 'PENDING',
                  onSelected: (_) => setState(() => _filter = 'PENDING'),
                ),
                ChoiceChip(
                  label: Text('เซ็นแล้ว ($signedCount)'),
                  selected: _filter == 'SIGNED',
                  onSelected: (_) => setState(() => _filter = 'SIGNED'),
                ),
              ],
            ),
            const SizedBox(height: 12),

            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 48),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (visible.isEmpty)
              Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: ToolkitColors.cardBorder),
                ),
                child: Column(
                  children: [
                    const Icon(
                      Icons.assignment_turned_in_outlined,
                      size: 40,
                      color: ToolkitColors.slateMuted,
                    ),
                    const SizedBox(height: 10),
                    Text(
                      _docs.isEmpty
                          ? 'ยังไม่มีใบส่งมอบงาน (HO) ในระบบ'
                          : 'ไม่พบใบส่งมอบงานตามตัวกรองที่เลือก',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: ToolkitColors.slateDark,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'เมื่อออฟฟิศหรือเจ้าของสร้างใบส่งมอบงาน (HO) ไว้ในระบบ ให้ลากหน้าจอลงหรือกดปุ่มซิงค์มุมขวาบนเพื่อดึงรายการล่าสุด',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12,
                        color: ToolkitColors.slateMuted,
                      ),
                    ),
                  ],
                ),
              )
            else
              for (final doc in visible) _buildHandoverCard(doc),
          ],
        ),
      ),
    );
  }

  Widget _buildHandoverCard(ErpDocumentModel doc) {
    final isLockedTech = !_canOffice &&
        doc.isFullySignedHandover &&
        doc.syncStatus == 'synced';
    final isPendingSync = doc.syncStatus != 'synced';
    final statusBadgeText = doc.isFullySignedHandover
        ? '✓ เซ็นครบแล้ว'
        : doc.hasAnyHandoverSignature
            ? 'เซ็นแล้ว 1/2 ฝ่าย'
            : 'รอเซ็นรับมอบ';
    final statusFg = doc.isFullySignedHandover
        ? const Color(0xFF047857)
        : doc.hasAnyHandoverSignature
            ? const Color(0xFF1D4ED8)
            : const Color(0xFFB45309);
    final statusBg = doc.isFullySignedHandover
        ? const Color(0xFFECFDF5)
        : doc.hasAnyHandoverSignature
            ? const Color(0xFFEFF6FF)
            : const Color(0xFFFEF3C7);

    final previewItems = doc.items.take(4).toList();
    final extraCount = doc.items.length - previewItems.length;

    return Container(
      key: ValueKey('handover_card_${doc.id}'),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: doc.isFullySignedHandover
              ? const Color(0xFFA7F3D0)
              : ToolkitColors.cardBorder,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Top row: docNumber + status pill + sync pill (Wrap prevents overflow on narrow 360dp screens)
          Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFFECFEFF),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFF67E8F9)),
                ),
                child: Text(
                  doc.docNumber,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF0E7490),
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: statusBg,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  statusBadgeText,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: statusFg,
                  ),
                ),
              ),
              if (isPendingSync)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF3C7),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: const Text(
                    'รอซิงค์',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFFB45309),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),

          // Customer & Project Details (strictly non-financial)
          Text(
            doc.customerName,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: ToolkitColors.slateDark,
            ),
          ),
          if (doc.projectName.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                'โครงการ: ${doc.projectName}',
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF0E7490),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              'วันที่ส่งมอบ: ${ErpCalc.formatThaiDate(doc.issueDate)}'
              '${doc.referenceNo.trim().isNotEmpty ? ' · อ้างอิง ${doc.referenceNo}' : ''}'
              '${doc.customerPhone.trim().isNotEmpty ? ' · โทร. ${doc.customerPhone}' : ''}',
              style: const TextStyle(
                fontSize: 11.5,
                color: ToolkitColors.slateMuted,
              ),
            ),
          ),
          if (doc.customerAddress.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                doc.customerAddress.trim(),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11.5,
                  color: ToolkitColors.slateMuted,
                ),
              ),
            ),
          const SizedBox(height: 8),

          // Scope items preview (zero prices!)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: ToolkitColors.cardBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'รายการงานที่ส่งมอบ (${doc.items.length} รายการ)',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: ToolkitColors.slateDark,
                  ),
                ),
                const SizedBox(height: 4),
                for (int i = 0; i < previewItems.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (previewItems[i].imageUrl.trim().isNotEmpty) ...[
                          Container(
                            width: 28,
                            height: 28,
                            padding: const EdgeInsets.all(2),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: ToolkitColors.cardBorder,
                              ),
                            ),
                            child: buildAssetOrFileImage(
                              previewItems[i].imageUrl,
                              fit: BoxFit.contain,
                              errorBuilder: (_, _, _) => const SizedBox.shrink(),
                            ),
                          ),
                          const SizedBox(width: 6),
                        ],
                        Expanded(
                          child: Text(
                            '${i + 1}. ${previewItems[i].description}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              color: ToolkitColors.slateBody,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '${_fmtQty(previewItems[i].quantity)} ${previewItems[i].unit}',
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: ToolkitColors.slateDark,
                          ),
                        ),
                      ],
                    ),
                  ),
                if (extraCount > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      '+ อีก $extraCount รายการ (แตะดูรายละเอียดทั้งหมด)',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: ToolkitColors.royalBlue,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),

          // Inline 2-column Signature Preview Panel
          InkWell(
            key: ValueKey('handover_sig_panel_${doc.id}'),
            borderRadius: BorderRadius.circular(10),
            onTap: () => isLockedTech ? _openDetailViewer(doc) : _openSignSheet(doc),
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
                        size: 14,
                        color: ToolkitColors.slateMuted,
                      ),
                      const SizedBox(width: 5),
                      const Expanded(
                        child: Text(
                          'ลายเซ็นรับมอบงาน (ลูกค้า & ช่างติดตั้ง)',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: ToolkitColors.slateDark,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        isLockedTech ? 'ล็อกแล้ว · แตะดู' : 'แตะเพื่อเซ็น',
                        style: const TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF0E7490),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: _HandoverSigMiniTile(
                          label: 'ผู้รับมอบงาน (ลูกค้า)',
                          signerName: doc.customerSignedName.isNotEmpty
                              ? doc.customerSignedName
                              : doc.customerName,
                          signedAt: doc.customerSignedAt,
                          dataUrl: doc.customerSignature,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: _HandoverSigMiniTile(
                          label: 'ผู้ส่งมอบงาน (ช่าง)',
                          signerName: doc.delivererSignedName,
                          signedAt: doc.delivererSignedAt,
                          dataUrl: doc.delivererSignature,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),

          // Action buttons
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              if (!isLockedTech)
                FilledButton.icon(
                  key: ValueKey('handover_sign_btn_${doc.id}'),
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    backgroundColor: const Color(0xFFD97706),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                  ),
                  onPressed: () => _openSignSheet(doc),
                  icon: const Icon(Icons.draw_rounded, size: 16),
                  label: Text(
                    doc.isFullySignedHandover
                        ? 'ดู/แก้ไขลายเซ็น'
                        : doc.hasAnyHandoverSignature
                            ? 'เซ็นช่องที่เหลือ'
                            : 'เซ็นรับมอบงาน',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                )
              else
                OutlinedButton.icon(
                  key: ValueKey('handover_view_locked_btn_${doc.id}'),
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    foregroundColor: const Color(0xFF047857),
                    side: const BorderSide(color: Color(0xFF6EE7B7)),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                  ),
                  onPressed: () => _openDetailViewer(doc),
                  icon: const Icon(Icons.verified_outlined, size: 15),
                  label: const Text(
                    'ดูลายเซ็น (ล็อกแล้ว)',
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                  ),
                ),
              OutlinedButton.icon(
                key: ValueKey('handover_pdf_btn_${doc.id}'),
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                ),
                onPressed: _exportingPdf ? null : () => _exportPdf(doc),
                icon: const Icon(Icons.picture_as_pdf_outlined, size: 15),
                label: const Text('PDF ใบส่งมอบ', style: TextStyle(fontSize: 11.5)),
              ),
              if (_canOffice)
                OutlinedButton.icon(
                  key: ValueKey('handover_share_btn_${doc.id}'),
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    foregroundColor: ToolkitColors.lineGreenDark,
                    side: const BorderSide(color: Color(0xFF6EE7B7)),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                  ),
                  onPressed: _copyingLink ? null : () => _copyShareLink(doc),
                  icon: const Icon(Icons.link_rounded, size: 15),
                  label: const Text('แชร์ LINE', style: TextStyle(fontSize: 11.5)),
                ),
              if (_canOffice)
                OutlinedButton.icon(
                  key: ValueKey('handover_del_btn_${doc.id}'),
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    foregroundColor: const Color(0xFFDC2626),
                    side: const BorderSide(color: Color(0xFFFCA5A5)),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                  ),
                  onPressed: _deleting ? null : () => _deleteHandover(doc),
                  icon: const Icon(Icons.delete_outline_rounded, size: 15),
                  label: const Text('ลบ', style: TextStyle(fontSize: 11.5)),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _HandoverKpiPill extends StatelessWidget {
  final String label;
  final String value;
  final Color color;
  final Color bg;

  const _HandoverKpiPill({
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
            style: TextStyle(
              fontSize: 11.5,
              color: color.withValues(alpha: 0.85),
            ),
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

class _HandoverSigMiniTile extends StatelessWidget {
  final String label;
  final String signerName;
  final String signedAt;
  final String dataUrl;

  const _HandoverSigMiniTile({
    required this.label,
    required this.signerName,
    required this.signedAt,
    required this.dataUrl,
  });

  @override
  Widget build(BuildContext context) {
    final Uint8List? bytes = decodeSignatureDataUrl(dataUrl);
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
            height: 40,
            width: double.infinity,
            child: bytes != null
                ? Image.memory(
                    bytes,
                    fit: BoxFit.contain,
                    gaplessPlayback: true,
                    errorBuilder: (_, _, _) => const Center(
                      child: Text(
                        '✓ เซ็นแล้ว',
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
          if (signedAt.trim().isNotEmpty)
            Text(
              ErpCalc.formatThaiDate(signedAt),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 9.5,
                color: ToolkitColors.slateMuted,
              ),
            ),
        ],
      ),
    );
  }
}

/// Reusable Work Handover (`HO`) Signing Bottom Sheet using the exact same
/// scroll-locked + expandable full-screen `SignaturePadWidget` as Tool Slips.
class HandoverSignSheet extends StatefulWidget {
  final ErpDocumentModel doc;
  final bool canEditLockedSlots;
  final String defaultTechnicianName;

  const HandoverSignSheet({
    super.key,
    required this.doc,
    required this.canEditLockedSlots,
    this.defaultTechnicianName = '',
  });

  @override
  State<HandoverSignSheet> createState() => _HandoverSignSheetState();
}

class _HandoverSignSheetState extends State<HandoverSignSheet> {
  late final SignaturePadController _customerSigCtrl;
  late final SignaturePadController _delivererSigCtrl;
  late final TextEditingController _customerNameCtrl;
  late final TextEditingController _delivererNameCtrl;
  bool _saving = false;

  bool get _customerSlotLocked =>
      !widget.canEditLockedSlots &&
      widget.doc.hasCustomerSignature &&
      widget.doc.syncStatus == 'synced';

  bool get _delivererSlotLocked =>
      !widget.canEditLockedSlots &&
      widget.doc.hasDelivererSignature &&
      widget.doc.syncStatus == 'synced';

  @override
  void initState() {
    super.initState();
    _customerSigCtrl = SignaturePadController(
      initialDataUrl: widget.doc.customerSignature,
    );
    _delivererSigCtrl = SignaturePadController(
      initialDataUrl: widget.doc.delivererSignature,
    );
    _customerNameCtrl = TextEditingController(
      text: widget.doc.customerSignedName.trim().isNotEmpty
          ? widget.doc.customerSignedName.trim()
          : widget.doc.customerName.trim(),
    );
    _delivererNameCtrl = TextEditingController(
      text: widget.doc.delivererSignedName.trim().isNotEmpty
          ? widget.doc.delivererSignedName.trim()
          : widget.defaultTechnicianName.trim(),
    );
  }

  @override
  void dispose() {
    _customerSigCtrl.dispose();
    _delivererSigCtrl.dispose();
    _customerNameCtrl.dispose();
    _delivererNameCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final String nextCustomerSig = _customerSlotLocked
          ? widget.doc.customerSignature
          : await _customerSigCtrl.exportDataUrl();
      final String nextDelivererSig = _delivererSlotLocked
          ? widget.doc.delivererSignature
          : await _delivererSigCtrl.exportDataUrl();

      if (!widget.canEditLockedSlots) {
        final bool newlySignedCustomer =
            !_customerSlotLocked && nextCustomerSig.trim().isNotEmpty;
        final bool newlySignedDeliverer =
            !_delivererSlotLocked && nextDelivererSig.trim().isNotEmpty;
        if (!newlySignedCustomer && !newlySignedDeliverer) {
          if (mounted) {
            showToolkitSnackBar(
              context,
              'กรุณาเซ็นลายเซ็นอย่างน้อย 1 ช่องก่อนกดบันทึก',
            );
          }
          return;
        }
      }

      final techName = _delivererNameCtrl.text.trim();
      if (techName.isNotEmpty) {
        await AppDatabase.instance.saveLastHandoverTechnicianName(techName);
      }

      await AppDatabase.instance.updateLocalHandoverSignatures(
        docId: widget.doc.id,
        customerSignature: _customerSlotLocked ? null : nextCustomerSig,
        customerSignedName:
            _customerSlotLocked ? null : _customerNameCtrl.text.trim(),
        delivererSignature: _delivererSlotLocked ? null : nextDelivererSig,
        delivererSignedName: _delivererSlotLocked ? null : techName,
        markPending: true,
      );

      final CloudSyncResult syncRes = widget.canEditLockedSlots
          ? await CloudSyncService.instance.syncNow()
          : await CloudSyncService.instance.pushPendingHandoverSignatures();

      if (!mounted) return;
      final msg = syncRes.ok
          ? 'บันทึกลายเซ็นใบส่งมอบงานและซิงค์ขึ้นคลาวด์เรียบร้อยแล้ว'
          : 'บันทึกลายเซ็นในเครื่องแล้ว (จะซิงค์ขึ้นคลาวด์อัตโนมัติเมื่อมีอินเทอร์เน็ต)';
      Navigator.pop(
        context,
        HandoverSignOutcome(saved: true, synced: syncRes.ok, message: msg),
      );
    } catch (e) {
      if (mounted) {
        showToolkitSnackBar(context, 'บันทึกลายเซ็นไม่สำเร็จ: $e');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _buildLockedSigPreview({
    required String title,
    required String signerName,
    required String signedAt,
    required String dataUrl,
  }) {
    final bytes = decodeSignatureDataUrl(dataUrl);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFFECFDF5),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF6EE7B7)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.lock_outline_rounded,
                size: 15,
                color: Color(0xFF047857),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '$title (เซ็นและล็อกแล้ว)',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF065F46),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Container(
            height: 70,
            width: double.infinity,
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFA7F3D0)),
            ),
            child: bytes != null
                ? Image.memory(bytes, fit: BoxFit.contain, gaplessPlayback: true)
                : const Center(
                    child: Text(
                      '✓ เซ็นรับรองแล้ว',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: Color(0xFF047857),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
          ),
          const SizedBox(height: 4),
          Text(
            'ลงชื่อ: ${signerName.isNotEmpty ? signerName : '-'}'
            '${signedAt.isNotEmpty ? ' · ${ErpCalc.formatThaiDate(signedAt)}' : ''}',
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: Color(0xFF065F46),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final doc = widget.doc;
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(bottom: bottomInset),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 22),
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
                          'ลงนามใบส่งมอบงาน · ${doc.docNumber}',
                          style: const TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w800,
                            color: ToolkitColors.slateDark,
                          ),
                        ),
                        Text(
                          '${doc.customerName}${doc.projectName.trim().isNotEmpty ? ' · ${doc.projectName}' : ''}',
                          style: const TextStyle(
                            fontSize: 12,
                            color: ToolkitColors.slateMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 6),

              // Collapsible scope checklist for customer verification before signing
              Material(
                color: const Color(0xFFF8FAFC),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: const BorderSide(color: ToolkitColors.cardBorder),
                ),
                clipBehavior: Clip.antiAlias,
                child: ExpansionTile(
                  tilePadding: const EdgeInsets.symmetric(horizontal: 12),
                  childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                  dense: true,
                  title: Text(
                    'ตรวจสอบรายการส่งมอบ (${doc.items.length} รายการ)',
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: ToolkitColors.slateDark,
                    ),
                  ),
                  children: [
                    for (int i = 0; i < doc.items.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Text(
                                '${i + 1}. ${doc.items[i].description}',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: ToolkitColors.slateBody,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              '${_fmtQty(doc.items[i].quantity)} ${doc.items[i].unit}',
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: ToolkitColors.slateDark,
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (doc.paymentTerms.trim().isNotEmpty) ...[
                      const Divider(height: 14),
                      Text(
                        doc.paymentTerms.trim(),
                        style: const TextStyle(
                          fontSize: 11,
                          height: 1.4,
                          color: ToolkitColors.slateMuted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // Slot 1: Customer Signature
              if (_customerSlotLocked)
                _buildLockedSigPreview(
                  title: '1. ลายเซ็นผู้รับมอบงาน (ลูกค้า)',
                  signerName: doc.customerSignedName.isNotEmpty
                      ? doc.customerSignedName
                      : doc.customerName,
                  signedAt: doc.customerSignedAt,
                  dataUrl: doc.customerSignature,
                )
              else ...[
                SignaturePadWidget(
                  key: const ValueKey('ho_sig_pad_customer'),
                  label: '1. ลายเซ็นผู้รับมอบงาน (ลูกค้าตรวจรับ)',
                  sublabel: _customerNameCtrl.text.trim(),
                  controller: _customerSigCtrl,
                  height: 115,
                  showExpandButton: true,
                ),
                const SizedBox(height: 8),
                TextField(
                  key: const ValueKey('ho_input_customer_name'),
                  controller: _customerNameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'ชื่อผู้รับมอบงาน (ลูกค้า)',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
              const SizedBox(height: 14),

              // Slot 2: Deliverer / Technician Signature
              if (_delivererSlotLocked)
                _buildLockedSigPreview(
                  title: '2. ลายเซ็นผู้ส่งมอบงาน (ช่างติดตั้ง)',
                  signerName: doc.delivererSignedName,
                  signedAt: doc.delivererSignedAt,
                  dataUrl: doc.delivererSignature,
                )
              else ...[
                SignaturePadWidget(
                  key: const ValueKey('ho_sig_pad_deliverer'),
                  label: '2. ลายเซ็นผู้ส่งมอบงาน (หัวหน้าช่างติดตั้ง)',
                  sublabel: _delivererNameCtrl.text.trim(),
                  controller: _delivererSigCtrl,
                  height: 115,
                  showExpandButton: true,
                ),
                const SizedBox(height: 8),
                TextField(
                  key: const ValueKey('ho_input_deliverer_name'),
                  controller: _delivererNameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'ชื่อผู้ส่งมอบงาน (ช่าง/หัวหน้าช่าง)',
                    hintText: 'เช่น ช่างสมชาย / หัวหน้าช่างติดตั้ง',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
              const SizedBox(height: 16),

              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  key: const ValueKey('ho_sign_btn_save'),
                  onPressed: _saving ? null : _save,
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF059669),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                  ),
                  icon: const Icon(Icons.check_circle_outline_rounded, size: 19),
                  label: Text(
                    _saving
                        ? 'กำลังบันทึกและซิงค์...'
                        : 'บันทึกลายเซ็นใบส่งมอบงาน',
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Read-only Handover Detail & Signature Proof Sheet (shown when both slots are
/// already signed & locked in Technician Mode).
class HandoverReadOnlyDetailSheet extends StatelessWidget {
  final ErpDocumentModel doc;
  final bool canOffice;

  const HandoverReadOnlyDetailSheet({
    super.key,
    required this.doc,
    required this.canOffice,
  });

  Widget _sigCard({
    required String title,
    required String signerName,
    required String signedAt,
    required String dataUrl,
  }) {
    final bytes = decodeSignatureDataUrl(dataUrl);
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
                ? Image.memory(bytes, fit: BoxFit.contain, gaplessPlayback: true)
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
            'ลงชื่อ: ${signerName.trim().isNotEmpty ? signerName.trim() : '-'}'
            '${signedAt.trim().isNotEmpty ? ' · วันที่ ${ErpCalc.formatThaiDate(signedAt)}' : ''}',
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
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.verified_rounded,
                    color: Color(0xFF059669),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'หลักฐานใบส่งมอบงาน ${doc.docNumber}',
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
              if (!canOffice)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFECFDF5),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFF6EE7B7)),
                  ),
                  child: const Row(
                    children: [
                      Icon(
                        Icons.lock_outline_rounded,
                        size: 16,
                        color: Color(0xFF047857),
                      ),
                      SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'ใบส่งมอบนี้ลงนามครบทั้ง 2 ฝ่ายและล็อกป้องกันแก้ไขแล้ว (หากต้องการแก้ไข กรุณาสลับเข้าโหมดเจ้าของ/ออฟฟิศ)',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF065F46),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              Text(
                'ลูกค้า: ${doc.customerName}${doc.projectName.trim().isNotEmpty ? ' · โครงการ: ${doc.projectName}' : ''}',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: ToolkitColors.slateDark,
                ),
              ),
              Text(
                'วันที่ส่งมอบ: ${ErpCalc.formatThaiDate(doc.issueDate)}'
                '${doc.dueDate.trim().isNotEmpty ? ' · วันที่ตรวจรับ: ${ErpCalc.formatThaiDate(doc.dueDate)}' : ''}',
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
                      'รายการงานที่ส่งมอบ (${doc.items.length} รายการ)',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: ToolkitColors.slateDark,
                      ),
                    ),
                    const SizedBox(height: 4),
                    for (int i = 0; i < doc.items.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Text(
                          '${i + 1}. ${doc.items[i].description} — ${_fmtQty(doc.items[i].quantity)} ${doc.items[i].unit}',
                          style: const TextStyle(
                            fontSize: 12,
                            color: ToolkitColors.slateBody,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              _sigCard(
                title: '1. ลายเซ็นผู้รับมอบงาน (ลูกค้าตรวจรับ)',
                signerName: doc.customerSignedName.isNotEmpty
                    ? doc.customerSignedName
                    : doc.customerName,
                signedAt: doc.customerSignedAt,
                dataUrl: doc.customerSignature,
              ),
              const SizedBox(height: 8),
              _sigCard(
                title: '2. ลายเซ็นผู้ส่งมอบงาน (หัวหน้าช่างติดตั้ง)',
                signerName: doc.delivererSignedName,
                signedAt: doc.delivererSignedAt,
                dataUrl: doc.delivererSignature,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
