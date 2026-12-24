import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:printing/printing.dart';
import '../data/alupro_image_registry.dart';
import '../data/app_database.dart';
import '../data/seed_repository.dart';
import '../engine/erp_calc.dart';
import '../engine/pricing_engine.dart';
import '../engine/quotation_spec_formatter.dart';
import '../models/app_models.dart';
import '../models/erp_models.dart';
import '../pdf/erp_document_pdf.dart';
import '../services/cloud_sync_service.dart';
import '../services/thai_tax_lookup_service.dart';
import 'alupro_thumbnail_widgets.dart';
import 'cloud_auth_and_sync_screen.dart';
import 'erp_inventory_screen.dart';
import 'erp_handover_screen.dart';
import 'erp_payroll_and_wht_screens.dart';
import 'erp_tools_screen.dart';
import 'theme_tokens.dart';

final _moneyFmt = NumberFormat('#,##0.00');

double? _parseNum(String raw) {
  final v = double.tryParse(raw.trim().replaceAll(',', ''));
  return (v != null && v.isFinite) ? v : null;
}

String _fmtRate(double v) {
  if (!v.isFinite) return '0';
  if ((v - v.roundToDouble()).abs() < 1e-6) return v.round().toString();
  final s = v.toStringAsFixed(2);
  if (s.endsWith('00')) return s.substring(0, s.length - 3);
  if (s.endsWith('0')) return s.substring(0, s.length - 1);
  return s;
}

Widget _buildOfficeAccessDeniedCard({
  required String title,
  required String message,
}) {
  return Center(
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
                  color: const Color(0xFFFEF3C7),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.lock_outline_rounded,
                  color: Color(0xFFD97706),
                  size: 28,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 15.5,
                  color: ToolkitColors.slateDark,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 13,
                  height: 1.45,
                  color: ToolkitColors.slateMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

Widget _buildLoadErrorCard({
  required String message,
  required VoidCallback onRetry,
}) {
  return Center(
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
                'ไม่สามารถโหลดข้อมูลได้',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 15.5,
                  color: ToolkitColors.slateDark,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 13,
                  height: 1.45,
                  color: ToolkitColors.slateMuted,
                ),
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: onRetry,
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
  );
}

class ErpHubScreen extends StatefulWidget {
  const ErpHubScreen({super.key});

  @override
  State<ErpHubScreen> createState() => _ErpHubScreenState();
}

class _ErpHubScreenState extends State<ErpHubScreen> {
  int _salesCount = 0;
  int _poCount = 0;
  int _empCount = 0;
  int _expCount = 0;
  int _whtCount = 0;
  int _invCount = 0;
  int _invLowCount = 0;
  int _toolCount = 0;
  int _toolOpenCount = 0;
  int _hoTotalCount = 0;
  int _hoPendingCount = 0;
  CloudSession? _session;
  bool _sessionLoaded = false;
  bool _sessionExpired = false;
  bool _sessionFailed = false;
  late CloudSyncState _lastSyncState;

  @override
  void initState() {
    super.initState();
    _lastSyncState = CloudSyncService.instance.state.value;
    CloudSyncService.instance.state.addListener(_onSyncStateChanged);
    _loadCounts();
  }

  @override
  void dispose() {
    CloudSyncService.instance.state.removeListener(_onSyncStateChanged);
    super.dispose();
  }

  void _onSyncStateChanged() {
    if (!mounted) return;
    final next = CloudSyncService.instance.state.value;
    final prev = _lastSyncState;
    _lastSyncState = next;
    if (CloudSyncService.didAuthOrSyncChange(prev, next)) {
      _loadCounts();
    }
  }

  Future<void> _loadCounts() async {
    final db = AppDatabase.instance;
    CloudSession? session;
    bool expired = false;
    bool sessionFailed = false;
    try {
      final access = await db.getCloudAccessState();
      session = access.session;
      expired = access.expired;
    } catch (_) {
      session = null;
      expired = false;
      sessionFailed = true;
    }
    if (!mounted) return;
    final canOffice =
        !sessionFailed && !expired && (session != null && session.canAccessOffice);
    final canPayroll =
        !sessionFailed && !expired && (session != null && session.canAccessPayroll);
    setState(() {
      _session = session;
      _sessionExpired = expired;
      _sessionFailed = sessionFailed;
      _sessionLoaded = true;
      if (!canOffice) {
        _salesCount = 0;
        _poCount = 0;
        _expCount = 0;
        _whtCount = 0;
      }
      if (!canPayroll) {
        _empCount = 0;
      }
    });

    if (sessionFailed) return;

    try {
      await db.ensureHardwareInventorySeeded(
        SeedRepository.instance.visibleHardwareRates,
      );
      final results = await Future.wait<Object?>([
        canOffice ? db.listErpDocuments(salesOnly: true) : Future.value(const <ErpDocumentModel>[]),
        canOffice ? db.listErpDocuments(poOnly: true) : Future.value(const <ErpDocumentModel>[]),
        canPayroll ? db.listErpEmployees() : Future.value(const <ErpEmployeeModel>[]),
        canOffice ? db.listErpExpenses() : Future.value(const <ErpExpenseModel>[]),
        canOffice ? db.listErpWhtCerts() : Future.value(const <ErpWhtCertModel>[]),
        db.listErpInventoryItems(),
        db.listErpToolItems(),
        db.listErpToolCheckouts(status: 'OPEN', limit: 400),
        db.listHandoverDocuments(),
      ]);
      final sales = results[0] as List<ErpDocumentModel>;
      final pos = results[1] as List<ErpDocumentModel>;
      final emps = results[2] as List<ErpEmployeeModel>;
      final exps = results[3] as List<ErpExpenseModel>;
      final whts = results[4] as List<ErpWhtCertModel>;
      final invItems = results[5] as List<ErpInventoryItemModel>;
      final toolItems = results[6] as List<ErpToolItemModel>;
      final openChks = results[7] as List<ErpToolCheckoutModel>;
      final hoDocs = results[8] as List<ErpDocumentModel>;
      if (!mounted) return;
      setState(() {
        _salesCount = sales.length;
        _poCount = pos.length;
        _empCount = emps.length;
        _expCount = exps.length;
        _whtCount = whts.length;
        _invCount = invItems.length;
        _invLowCount = invItems.where((i) => i.isLowStock).length;
        _toolCount = toolItems.length;
        _toolOpenCount = openChks.where((c) => c.openRemainingQty > 0).length;
        _hoTotalCount = hoDocs.length;
        _hoPendingCount = hoDocs.where((h) => !h.isFullySignedHandover).length;
      });
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final canOffice = _sessionLoaded &&
        !_sessionFailed &&
        !_sessionExpired &&
        (_session != null && _session!.canAccessOffice);
    final canPayroll = _sessionLoaded &&
        !_sessionFailed &&
        !_sessionExpired &&
        (_session != null && _session!.canAccessPayroll);

    return Scaffold(
      appBar: AppBar(
        title: const Text('ระบบธุรกิจ ERP ออนไลน์'),
        actions: [
          IconButton(
            tooltip: 'ซิงค์คลาวด์',
            icon: const Icon(Icons.sync_rounded),
            onPressed: () async {
              final res = await CloudSyncService.instance.syncNow();
              await _loadCounts();
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(res.message)),
              );
            },
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          await CloudSyncService.instance.syncNow();
          await _loadCounts();
        },
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            ValueListenableBuilder<CloudSyncState>(
              valueListenable: CloudSyncService.instance.state,
              builder: (_, st, _) => InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () async {
                  await Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const CloudAuthAndSyncScreen()),
                  );
                  await _loadCounts();
                },
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: st.loggedIn
                        ? const Color(0xFFECFDF5)
                        : (st.sessionExpired || st.sessionError)
                            ? const Color(0xFFFEF2F2)
                            : const Color(0xFFEFF6FF),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: st.loggedIn
                          ? const Color(0xFF6EE7B7)
                          : (st.sessionExpired || st.sessionError)
                              ? const Color(0xFFFCA5A5)
                              : const Color(0xFF93C5FD),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        st.loggedIn
                            ? Icons.cloud_done_rounded
                            : (st.sessionExpired || st.sessionError)
                                ? Icons.lock_clock_rounded
                                : Icons.cloud_queue_rounded,
                        color: st.loggedIn
                            ? const Color(0xFF059669)
                            : (st.sessionExpired || st.sessionError)
                                ? const Color(0xFFDC2626)
                                : ToolkitColors.royalBlue,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              st.loggedIn
                                  ? 'ออนไลน์: ${st.userDisplayName ?? ''} (${st.userRole})'
                                  : (st.sessionExpired || st.sessionError)
                                      ? 'เซสชันหมดอายุ — กดเพื่อเข้าสู่ระบบใหม่'
                                      : 'กดเพื่อเข้าสู่ระบบซิงค์กับคอมพิวเตอร์',
                              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                            ),
                            Text(
                              st.pendingCount > 0
                                  ? 'มีรายการรอซิงค์ ${st.pendingCount} รายการ • กดปุ่มซิงค์มุมขวาบน'
                                  : 'ทำงานออฟไลน์ได้ 100% และซิงค์อัตโนมัติเมื่อออนไลน์',
                              style: const TextStyle(fontSize: 12, color: ToolkitColors.slateMuted),
                            ),
                          ],
                        ),
                      ),
                      const Icon(Icons.chevron_right_rounded),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),

            _ErpMenuTile(
              key: const ValueKey('erp_hub_inventory_tile'),
              icon: Icons.inventory_2_outlined,
              color: const Color(0xFF059669),
              title: 'คลังสต็อกอุปกรณ์ (${_invCount > 0 ? '$_invCount รายการ' : 'แยกนับตามสี'})',
              subtitle: canOffice
                  ? 'แยกสีขาว/ดำ/ชา/บรอนซ์ • รับเข้าจาก PO • เบิกตามโปรเจกต์ • Stock Card'
                  : 'ดูจำนวนคงเหลือแยกตามสี • เบิก/คืนอุปกรณ์ตามโปรเจกต์ (ซ่อนต้นทุน)',
              badgeText: _invLowCount > 0 ? 'ใกล้หมด $_invLowCount' : null,
              badgeColor: const Color(0xFFDC2626),
              onTap: () async {
                await Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const ErpInventoryScreen()),
                );
                await _loadCounts();
              },
            ),
            const SizedBox(height: 10),

            _ErpMenuTile(
              key: const ValueKey('erp_hub_tools_tile'),
              icon: Icons.handyman_outlined,
              color: const Color(0xFF4F46E5),
              title: 'สต๊อกเครื่องมือช่าง & เบิกใช้ (${_toolCount > 0 ? '$_toolCount รายการ' : 'เพิ่มเครื่องมือได้เอง'})',
              subtitle: canOffice
                  ? 'ลงทะเบียนเครื่องมือร้าน • บันทึกช่างเบิกใช้หน้างาน • รับคืน/ซ่อม'
                  : 'เช็คเครื่องมือพร้อมใช้ • เบิกเครื่องมือไปหน้างาน • คืนเครื่องมือ',
              badgeText: _toolOpenCount > 0 ? 'กำลังเบิก $_toolOpenCount' : null,
              badgeColor: const Color(0xFF1D4ED8),
              onTap: () async {
                await Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const ErpToolsScreen()),
                );
                await _loadCounts();
              },
            ),
            const SizedBox(height: 10),

            _ErpMenuTile(
              key: const ValueKey('erp_hub_handover_tile'),
              icon: Icons.assignment_turned_in_outlined,
              color: const Color(0xFF0E7490),
              title: 'ใบส่งมอบงาน · เซ็นรับมอบหน้างาน (${_hoTotalCount > 0 ? '$_hoTotalCount ฉบับ' : 'HO'})',
              subtitle: canOffice
                  ? 'ดู/เซ็นรับมอบงานบนหน้าจอ • ซิงค์ลายเซ็นจากมือถือช่าง • PDF / แชร์ LINE'
                  : 'เปิดใบส่งมอบให้ลูกค้าและช่างเซ็นบนหน้าจอได้เลย (ซ่อนราคาทั้งหมด)',
              badgeText: _hoPendingCount > 0 ? 'รอเซ็น $_hoPendingCount' : null,
              badgeColor: const Color(0xFFD97706),
              onTap: () async {
                await Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const ErpHandoverScreen()),
                );
                await _loadCounts();
              },
            ),
            const SizedBox(height: 10),

            if (canOffice) ...[
              _ErpMenuTile(
                icon: Icons.description_outlined,
                color: ToolkitColors.royalBlue,
                title: 'เอกสารขาย · ส่งมอบ · รับประกัน',
                subtitle: 'QT/BL/TIV/RC • ใบส่งมอบงาน (HO) • ใบรับประกัน (WR) • PDF/แชร์ LINE ($_salesCount ฉบับ)',
                onTap: () async {
                  await Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const ErpSalesDocsScreen(poOnly: false)),
                  );
                  await _loadCounts();
                },
              ),
              const SizedBox(height: 10),
              _ErpMenuTile(
                icon: Icons.shopping_cart_outlined,
                color: const Color(0xFF334155),
                title: 'ใบสั่งซื้อ (PO)',
                subtitle: 'ออกใบสั่งซื้อเส้นอลูมิเนียม กระจก และผู้รับเหมา ($_poCount ฉบับ)',
                onTap: () async {
                  await Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const ErpSalesDocsScreen(poOnly: true)),
                  );
                  await _loadCounts();
                },
              ),
              const SizedBox(height: 10),
              _ErpMenuTile(
                icon: Icons.contacts_outlined,
                color: const Color(0xFF0D9488),
                title: 'ฐานข้อมูลลูกค้า / คู่ค้า',
                subtitle: 'เก็บชื่อ เลขผู้เสียภาษี สาขา ที่อยู่ สำหรับออกเอกสาร',
                onTap: () async {
                  await Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const ErpContactsScreen()),
                  );
                },
              ),
              const SizedBox(height: 10),
              _ErpMenuTile(
                icon: Icons.receipt_long_outlined,
                color: const Color(0xFFD97706),
                title: 'ค่าใช้จ่าย (EXP) & หนังสือรับรอง 50 ทวิ',
                subtitle: 'บันทึกค่าใช้จ่าย ($_expCount) • ออก 50 ทวิ ภ.ง.ด.3/53/1ก PDF ($_whtCount)',
                onTap: () async {
                  await Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const ErpExpensesAndWhtScreen()),
                  );
                  await _loadCounts();
                },
              ),
              const SizedBox(height: 10),
            ],

            if (canPayroll)
              _ErpMenuTile(
                icon: Icons.payments_outlined,
                color: const Color(0xFF4F46E5),
                title: 'ลูกน้อง & ค่าแรงครึ่งเดือน (FlowPayroll)',
                subtitle: 'ทะเบียนช่าง ($_empCount คน) • รอบ 26–10 / 11–25 • สลิปค่าจ้าง PDF',
                onTap: () async {
                  await Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const ErpPayrollScreen()),
                  );
                  await _loadCounts();
                },
              ),

            if (_sessionLoaded && !canOffice && !canPayroll)
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: ToolkitColors.cardBorder),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFEF3C7),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(
                            Icons.lock_outline_rounded,
                            color: Color(0xFFD97706),
                            size: 24,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            _sessionFailed
                                ? 'ตรวจสอบสิทธิ์การเข้าถึงไม่สำเร็จ'
                                : _sessionExpired
                                    ? 'เซสชันหมดอายุหรือถูกยกเลิกสิทธิ์'
                                    : _session == null
                                        ? 'โหมดช่างหน้างาน (ใช้งานได้ทันทีโดยไม่ต้อง Login)'
                                        : 'บัญชีสิทธิ์ช่างหน้างาน (STAFF)',
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 15,
                              color: ToolkitColors.slateDark,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      _sessionFailed || _sessionExpired
                          ? 'เมนูเอกสารบัญชี ต้นทุน และค่าแรงถูกล็อกชั่วคราว กรุณากดแถบคลาวด์ด้านบนเพื่อเข้าสู่ระบบใหม่อีกครั้ง'
                          : _session == null
                              ? 'สามารถใช้งานคำนวณสูตรตัด 700 แบบ วัดขนาด จัดเส้น และตรวจ/เบิกคลังอุปกรณ์หน้างานได้ทันทีโดยไม่แสดงราคาต้นทุน '
                                  'หากต้องการดูราคา ทำราคา หรือจัดการเอกสารบัญชี ERP กรุณากดการ์ดคลาวด์ด้านบนเพื่อเข้าสู่ระบบบัญชีเจ้าของกิจการ (OWNER) หรือสำนักงาน (OFFICE)'
                              : 'บัญชีนี้สามารถใช้งานคำนวณสูตรตัด วัดขนาด ซิงค์โปรเจกต์หน้างาน และเบิก/คืนอุปกรณ์จากคลังสต็อกได้ตามปกติ '
                                  'ส่วนเมนูเอกสารบัญชี ใบเสนอราคา ค่าใช้จ่าย ต้นทุน และค่าแรงสงวนสิทธิ์เฉพาะบัญชีสำนักงาน (OFFICE) หรือเจ้าของกิจการ (OWNER)',
                      style: const TextStyle(
                        fontSize: 13,
                        height: 1.45,
                        color: ToolkitColors.slateMuted,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ErpMenuTile extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final String? badgeText;
  final Color? badgeColor;
  final VoidCallback onTap;

  const _ErpMenuTile({
    super.key,
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    this.badgeText,
    this.badgeColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final badgeCol = badgeColor ?? const Color(0xFFDC2626);
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: ToolkitColors.cardBorder),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: color, size: 24),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 14.5,
                        ),
                      ),
                      if (badgeText != null && badgeText!.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: badgeCol.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: badgeCol.withValues(alpha: 0.35),
                            ),
                          ),
                          child: Text(
                            badgeText!,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: badgeCol,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 12,
                      color: ToolkitColors.slateMuted,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded, color: ToolkitColors.slateMuted),
          ],
        ),
      ),
    );
  }
}

class _EditableDocLine {
  final TextEditingController descCtrl;
  final TextEditingController qtyCtrl;
  final TextEditingController unitCtrl;
  final TextEditingController priceCtrl;
  final String itemCode;
  final String subText;
  final String imageUrl;
  final double discount;

  _EditableDocLine({
    String desc = '',
    double qty = 1,
    String unit = 'ชุด',
    double price = 0,
    this.itemCode = '',
    this.subText = '',
    this.imageUrl = '',
    this.discount = 0.0,
  })  : descCtrl = TextEditingController(text: desc),
        qtyCtrl = TextEditingController(
            text: qty == qty.roundToDouble() ? qty.toInt().toString() : qty.toString()),
        unitCtrl = TextEditingController(text: unit),
        priceCtrl = TextEditingController(text: price > 0 ? price.toStringAsFixed(2) : '');

  void dispose() {
    descCtrl.dispose();
    qtyCtrl.dispose();
    unitCtrl.dispose();
    priceCtrl.dispose();
  }
}

class ErpSalesDocsScreen extends StatefulWidget {
  final bool poOnly;
  const ErpSalesDocsScreen({super.key, this.poOnly = false});

  @override
  State<ErpSalesDocsScreen> createState() => _ErpSalesDocsScreenState();
}

class _ErpSalesDocsScreenState extends State<ErpSalesDocsScreen> {
  List<ErpDocumentModel> _allDocs = [];
  List<ErpDocumentModel> _docs = [];
  String _typeFilter = 'ALL';
  CloudSession? _session;
  bool _sessionLoaded = false;
  bool _sessionExpired = false;
  bool _sessionFailed = false;
  bool _loading = true;
  String? _loadError;
  bool _busy = false;
  bool _exportingPdf = false;
  bool _copyingLink = false;
  late CloudSyncState _lastSyncState;

  bool get _canOffice =>
      _sessionLoaded &&
      !_sessionFailed &&
      !_sessionExpired &&
      (_session != null && _session!.canAccessOffice);

  @override
  void initState() {
    super.initState();
    _lastSyncState = CloudSyncService.instance.state.value;
    CloudSyncService.instance.state.addListener(_onSyncStateChanged);
    _load();
  }

  @override
  void dispose() {
    CloudSyncService.instance.state.removeListener(_onSyncStateChanged);
    super.dispose();
  }

  void _onSyncStateChanged() {
    if (!mounted) return;
    final next = CloudSyncService.instance.state.value;
    final prev = _lastSyncState;
    _lastSyncState = next;
    if (CloudSyncService.didAuthOrSyncChange(prev, next)) {
      _load();
    }
  }

  Future<void> _load() async {
    if (mounted && (_loadError != null || !_sessionLoaded)) {
      setState(() {
        _loading = true;
        _loadError = null;
      });
    }
    CloudSession? nextSession = _session;
    bool nextSessionExpired = false;
    bool nextSessionFailed = false;
    List<ErpDocumentModel> nextAllDocs = _allDocs;
    List<ErpDocumentModel> nextDocs = _docs;
    String? nextError;
    try {
      final db = AppDatabase.instance;
      final sessionFuture = db.getCloudAccessState().then<({CloudSession? value, bool expired, Object? error})>(
            (a) => (value: a.session, expired: a.expired, error: null),
            onError: (Object e) => (value: null, expired: false, error: e),
          );
      final docsFuture = db
          .listErpDocuments(
            docType: widget.poOnly ? 'PO' : null,
            poOnly: widget.poOnly,
            salesOnly: !widget.poOnly,
          )
          .then<({List<ErpDocumentModel>? value, Object? error})>(
            (list) => (value: list, error: null),
            onError: (Object e) => (value: null, error: e),
          );
      final sessionRes = await sessionFuture;
      final docsRes = await docsFuture;
      if (sessionRes.error != null) {
        nextSession = null;
        nextSessionExpired = false;
        nextSessionFailed = true;
        nextAllDocs = const <ErpDocumentModel>[];
        nextDocs = const <ErpDocumentModel>[];
        nextError = 'ตรวจสอบสิทธิ์การเข้าถึงไม่สำเร็จ: ${sessionRes.error}';
      } else {
        nextSession = sessionRes.value;
        nextSessionExpired = sessionRes.expired;
        final canOffice =
            !nextSessionExpired && (nextSession != null && nextSession.canAccessOffice);
        if (!canOffice) {
          nextAllDocs = const <ErpDocumentModel>[];
          nextDocs = const <ErpDocumentModel>[];
        } else if (docsRes.error != null) {
          nextError = 'โหลดรายการเอกสารไม่สำเร็จ: ${docsRes.error}';
        } else {
          nextAllDocs = docsRes.value ?? const <ErpDocumentModel>[];
          nextDocs = (!widget.poOnly && _typeFilter != 'ALL')
              ? nextAllDocs.where((d) => d.docType == _typeFilter).toList()
              : nextAllDocs;
        }
      }
    } catch (e) {
      nextError = 'โหลดรายการเอกสารไม่สำเร็จ: $e';
    } finally {
      if (mounted) {
        setState(() {
          _session = nextSession;
          _sessionExpired = nextSessionExpired;
          _sessionFailed = nextSessionFailed;
          _sessionLoaded = true;
          _loading = false;
          _loadError = nextError;
          if (nextError == null || nextSessionFailed || nextSessionExpired) {
            _allDocs = nextAllDocs;
            _docs = nextDocs;
          }
        });
      }
    }
  }

  static List<ErpDocumentModel> _activeSalesChildrenOf(
    List<ErpDocumentModel> allDocs,
    ErpDocumentModel src,
  ) {
    return allDocs.where((c) {
      if (c.id == src.id || c.status == 'CANCELLED' || c.deletedAt != null) {
        return false;
      }
      if (c.docType != 'BL' && c.docType != 'TIV' && c.docType != 'RC') {
        return false;
      }
      if (src.docType == 'QT') {
        return c.parentDocId == src.id || c.rootQtId == src.id;
      }
      return c.parentDocId == src.id;
    }).toList();
  }

  Future<String> _nextLocalDocNumber(String docType) async {
    final now = DateTime.now();
    final ym = DateFormat('yyyyMM').format(now);
    final prefix = '$docType$ym';
    final all = await AppDatabase.instance.listErpDocuments(includeDeleted: true);
    int maxSeq = 0;
    for (final d in all) {
      if (d.docNumber.startsWith(prefix)) {
        final tail = d.docNumber.substring(prefix.length);
        final parsed = int.tryParse(tail) ?? 0;
        if (parsed > maxSeq) maxSeq = parsed;
      }
    }
    return '$prefix${(maxSeq + 1).toString().padLeft(4, '0')}';
  }

  Future<void> _openDocFormSheet({
    ErpDocumentModel? existing,
    ErpDocumentModel? duplicateFrom,
  }) async {
    if (!_canOffice || _busy) return;
    setState(() => _busy = true);
    bool? saved;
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
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('เฉพาะฝ่ายออฟฟิศ (OFFICE) หรือเจ้าของกิจการ (OWNER) เท่านั้น'),
          ),
        );
        return;
      }
      final projects = await db.listProjects();
      final contacts = await db.listErpContacts();
      if (!mounted) return;

      saved = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        enableDrag: false,
        builder: (_) => _ErpDocFormSheet(
          poOnly: widget.poOnly,
          defaultTypeFilter: _typeFilter,
          existing: existing,
          duplicateFrom: duplicateFrom,
          projects: projects,
          contacts: contacts,
          nextDocNumber: _nextLocalDocNumber,
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (saved == true && mounted) await _load();
  }

  Future<void> _deleteDocument(ErpDocumentModel doc) async {
    if (!_canOffice || _busy) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('ลบเอกสาร ${doc.docNumber}?'),
        content: Text(
          'ต้องการลบเอกสาร ${doc.docNumber} (${doc.customerName}) ออกจากระบบใช่หรือไม่?\n\n'
          'การลบจะซ่อนเอกสารนี้และซิงค์ขึ้นระบบคลาวด์/เว็บ ERP อัตโนมัติ',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('ยกเลิก'),
          ),
          FilledButton(
            key: ValueKey('erp_doc_confirm_del_${doc.id}'),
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
    setState(() => _busy = true);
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
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('เฉพาะฝ่ายออฟฟิศ (OFFICE) หรือเจ้าของกิจการ (OWNER) เท่านั้น'),
            ),
          );
        }
        return;
      }
      await db.deleteLocalErpDocument(doc.id);
      CloudSyncService.instance.syncNow();
      if (!mounted) return;
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('ลบเอกสาร ${doc.docNumber} เรียบร้อยแล้ว (ซิงค์คลาวด์อัตโนมัติ)'),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openSplitInstallmentsSheet(ErpDocumentModel qt) async {
    if (!_canOffice || _busy || qt.status == 'CANCELLED') return;
    final presets = <String, List<({String label, double percent})>>{
      '50/50 (มัดจำ 50% + ส่งมอบ 50%)': [
        (label: 'งวดที่ 1 มัดจำเริ่มงาน 50%', percent: 50),
        (label: 'งวดที่ 2 ส่งมอบงาน 50%', percent: 50),
      ],
      '50/30/20 (มัดจำ 50% + ติดตั้ง 30% + ส่งมอบ 20%)': [
        (label: 'งวดที่ 1 มัดจำเริ่มงาน 50%', percent: 50),
        (label: 'งวดที่ 2 ติดตั้งโครงสร้าง 30%', percent: 30),
        (label: 'งวดที่ 3 ส่งมอบงานเสร็จสิ้น 20%', percent: 20),
      ],
      '30/40/30 (มัดจำ 30% + กลางงาน 40% + ส่งมอบ 30%)': [
        (label: 'งวดที่ 1 มัดจำเริ่มงาน 30%', percent: 30),
        (label: 'งวดที่ 2 ระหว่างติดตั้ง 40%', percent: 40),
        (label: 'งวดที่ 3 ส่งมอบงาน 30%', percent: 30),
      ],
    };
    String selectedKey = presets.keys.first;
    bool saving = false;
    String? errorText;
    final Set<int> completedSplits = <int>{};
    bool parentUpdated = false;
    List<ErpComputedInstallment>? lockedSplits;

    final baseForSplit = qt.vatMode == 'INCLUDE_VAT'
        ? qt.grandTotal
        : (qt.priceBeforeVat > 0 ? qt.priceBeforeVat : qt.grandTotal);

    final result = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => PopScope(
          canPop: !saving,
          child: AlertDialog(
            title: Text('แบ่งงวดวางบิล (${qt.docNumber})'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    qt.vatMode == 'INCLUDE_VAT'
                        ? 'ยอดตั้งต้นรวม VAT: ฿${_moneyFmt.format(baseForSplit)}'
                        : 'ยอดตั้งต้นก่อน VAT: ฿${_moneyFmt.format(baseForSplit)}',
                    style: const TextStyle(fontSize: 13, color: ToolkitColors.slateMuted),
                  ),
                  const SizedBox(height: 10),
                  ...presets.keys.map(
                    (k) => ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        selectedKey == k ? Icons.radio_button_checked : Icons.radio_button_off,
                        color: ToolkitColors.royalBlue,
                        size: 20,
                      ),
                      title: Text(k, style: const TextStyle(fontSize: 13)),
                      onTap: (saving || completedSplits.isNotEmpty)
                          ? null
                          : () => setDlg(() => selectedKey = k),
                    ),
                  ),
                  if (errorText != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      errorText!,
                      style: const TextStyle(
                        color: Color(0xFFB91C1C),
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: saving
                    ? null
                    : () {
                        if (ctx.mounted && ModalRoute.of(ctx)?.isCurrent == true) {
                          Navigator.pop(ctx, 'cancel');
                        }
                      },
                child: const Text('ยกเลิก'),
              ),
              ElevatedButton(
                onPressed: saving
                    ? null
                    : () async {
                        setDlg(() {
                          saving = true;
                          errorText = null;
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
                          if (!canOfficeNow) {
                            if (ctx.mounted) {
                              setDlg(() {
                                saving = false;
                                errorText = 'เฉพาะฝ่ายออฟฟิศ (OFFICE) หรือเจ้าของกิจการ (OWNER) เท่านั้น';
                              });
                            }
                            return;
                          }

                          final freshQt = await db.getErpDocument(qt.id);
                          if (freshQt == null ||
                              freshQt.status == 'CANCELLED' ||
                              (completedSplits.isEmpty &&
                                  (freshQt.status == 'COMPLETED' || freshQt.status == 'PAID'))) {
                            if (ctx.mounted) {
                              setDlg(() {
                                saving = false;
                                errorText = freshQt == null
                                    ? 'ไม่พบใบเสนอราคาต้นฉบับในระบบแล้ว'
                                    : 'ไม่สามารถแบ่งงวดจากเอกสารสถานะ ${freshQt.status} ได้';
                              });
                            }
                            return;
                          }
                          if (completedSplits.isEmpty) {
                            final allSales = await db.listErpDocuments(salesOnly: true);
                            final existingChildren = _activeSalesChildrenOf(allSales, freshQt);
                            if (existingChildren.isNotEmpty) {
                              if (ctx.mounted) {
                                setDlg(() {
                                  saving = false;
                                  errorText =
                                      'ใบเสนอราคานี้มีเอกสารปลายทางที่ใช้งานอยู่แล้ว (${existingChildren.first.docNumber}) กรุณายกเลิกฉบับเดิมก่อนแบ่งงวดใหม่';
                                });
                              }
                              return;
                            }
                          }

                          final freshBaseForSplit = freshQt.vatMode == 'INCLUDE_VAT'
                              ? freshQt.grandTotal
                              : (freshQt.priceBeforeVat > 0
                                  ? freshQt.priceBeforeVat
                                  : freshQt.grandTotal);
                          final splits = lockedSplits ??= ErpCalc.calculateInstallmentSplit(
                            freshBaseForSplit,
                            presets[selectedKey]!,
                          );
                          final now = DateTime.now();
                          final isoDate = DateFormat('yyyy-MM-dd').format(now);
                          final rootQtId = freshQt.rootQtId ?? freshQt.id;

                          for (int i = 0; i < splits.length; i++) {
                            if (completedSplits.contains(i)) continue;
                            final sp = splits[i];
                            final blNum = await _nextLocalDocNumber('BL');
                            final totals = ErpCalc.calculateDocumentTotals(
                              items: [(quantity: 1, unitPrice: sp.baseAmount, discount: 0)],
                              vatMode: freshQt.vatMode,
                              vatRate: freshQt.vatRate,
                              whtEnabled: freshQt.whtEnabled,
                              whtRate: freshQt.whtRate,
                            );
                            await db.upsertErpDocument(ErpDocumentModel(
                              id: db.generateLocalId('doc'),
                              docType: 'BL',
                              docNumber: blNum,
                              status: 'PENDING',
                              issueDate: isoDate,
                              referenceNo: freshQt.docNumber,
                              parentDocId: freshQt.id,
                              rootQtId: rootQtId,
                              projectId: freshQt.projectId,
                              contactId: freshQt.contactId,
                              customerName: freshQt.customerName,
                              customerTaxId: freshQt.customerTaxId,
                              customerBranch: freshQt.customerBranch,
                              customerAddress: freshQt.customerAddress,
                              customerPhone: freshQt.customerPhone,
                              projectName: freshQt.projectName,
                              installmentNo: sp.installmentNo,
                              installmentTotal: sp.installmentTotal,
                              installmentLabel: sp.label,
                              installmentPercent: sp.percent,
                              vatMode: freshQt.vatMode,
                              vatRate: freshQt.vatRate,
                              subtotal: totals.subtotal,
                              priceBeforeVat: totals.priceBeforeVat,
                              vatAmount: totals.vatAmount,
                              grandTotal: totals.grandTotal,
                              whtEnabled: freshQt.whtEnabled,
                              whtRate: freshQt.whtRate,
                              whtAmount: totals.whtAmount,
                              netPayable: totals.netPayable,
                              bahtText: totals.bahtText,
                              notes: freshQt.notes,
                              paymentTerms: freshQt.paymentTerms,
                              internalRemark: freshQt.internalRemark,
                              showStamp: freshQt.showStamp,
                              items: [
                                ErpDocLineModel(
                                  itemCode: '01',
                                  description: '${sp.label} — อ้างอิง ${freshQt.docNumber}',
                                  quantity: 1,
                                  unit: 'งวด',
                                  unitPrice: sp.baseAmount,
                                  lineTotal: sp.baseAmount,
                                ),
                              ],
                              updatedAt: now.toUtc().toIso8601String(),
                              syncStatus: 'pending',
                            ));
                            completedSplits.add(i);
                          }

                          // Mark parent QT as PARTIAL (matches Web convert/route.ts)
                          if (!parentUpdated) {
                            final qtJson = freshQt.toCloudJson();
                            qtJson['status'] = 'PARTIAL';
                            qtJson['updatedAt'] = now.toUtc().toIso8601String();
                            await db.upsertErpDocument(
                              ErpDocumentModel.fromCloudJson(qtJson, syncStatus: 'pending'),
                            );
                            parentUpdated = true;
                          }
                          CloudSyncService.instance.syncNow();
                          if (ctx.mounted && ModalRoute.of(ctx)?.isCurrent == true) {
                            Navigator.pop(ctx, 'ok');
                          }
                        } catch (e) {
                          if (ctx.mounted) {
                            setDlg(() {
                              saving = false;
                              errorText = 'สร้างใบวางบิลไม่สำเร็จ: $e';
                            });
                          }
                        }
                      },
                child: Text(saving ? 'กำลังสร้าง...' : 'สร้างใบวางบิลทุกงวด'),
              ),
            ],
          ),
        ),
      ),
    );
    if (result == 'ok') {
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('สร้างใบวางบิลแบ่งงวดเรียบร้อย (ซิงค์คลาวด์อัตโนมัติ)')),
        );
      }
    } else if (completedSplits.isNotEmpty) {
      // Runs on BOTH Cancel button and Android Back so partial splits always update QT & sync
      if (!parentUpdated) {
        try {
          final db = AppDatabase.instance;
          final curQt = await db.getErpDocument(qt.id);
          if (curQt != null && curQt.status != 'CANCELLED') {
            final qtJson = curQt.toCloudJson();
            qtJson['status'] = 'PARTIAL';
            qtJson['updatedAt'] = DateTime.now().toUtc().toIso8601String();
            await db.upsertErpDocument(
              ErpDocumentModel.fromCloudJson(qtJson, syncStatus: 'pending'),
            );
            parentUpdated = true;
          }
        } catch (_) {}
      }
      CloudSyncService.instance.syncNow();
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'สร้างใบวางบิลได้บางส่วน (${completedSplits.length} งวด) และสั่งซิงค์แล้ว กรุณาตรวจสอบเอกสารที่สร้าง',
            ),
          ),
        );
      }
    }
  }

  Future<void> _convertDocument(ErpDocumentModel src, String targetType) async {
    if (!_canOffice || _busy || src.status == 'CANCELLED') return;
    setState(() => _busy = true);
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
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('เฉพาะฝ่ายออฟฟิศ (OFFICE) หรือเจ้าของกิจการ (OWNER) เท่านั้น'),
            ),
          );
        }
        return;
      }
      final allSales = await db.listErpDocuments(salesOnly: true);
      final freshSrc = allSales.where((d) => d.id == src.id).firstOrNull;
      if (freshSrc == null || freshSrc.status == 'CANCELLED') {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('ไม่สามารถแปลงเอกสารที่ถูกยกเลิกหรือถูกลบแล้วได้')),
          );
        }
        return;
      }
      final activeChildren = _activeSalesChildrenOf(allSales, freshSrc);
      final isNonFinancialTarget = isNonFinancialErpDocType(targetType);
      if (isNonFinancialTarget) {
        final allowedSrc = targetType == 'HO'
            ? const {'QT', 'BL', 'INV', 'TIV', 'RC'}
            : const {'QT', 'BL', 'INV', 'TIV', 'RC', 'HO'};
        if (!allowedSrc.contains(freshSrc.docType)) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('ไม่สามารถออกเอกสาร $targetType จากประเภท ${freshSrc.docType} ได้'),
              ),
            );
          }
          return;
        }
      } else if (targetType == 'RC') {
        final existingRc = activeChildren.where((c) => c.docType == 'RC').firstOrNull;
        if (existingRc != null) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('เอกสารนี้มีใบเสร็จรับเงินที่ใช้งานอยู่แล้ว (${existingRc.docNumber})'),
              ),
            );
          }
          return;
        }
        if (freshSrc.docType == 'QT' || freshSrc.docType == 'BL' || freshSrc.docType == 'INV') {
          final existingStep = activeChildren
              .where((c) => c.docType == 'TIV' || c.docType == 'BL')
              .firstOrNull;
          if (existingStep != null) {
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    'เอกสารนี้ถูกแปลงเป็น ${existingStep.docNumber} แล้ว กรุณาออกใบเสร็จรับเงินจากเอกสารล่าสุด',
                  ),
                ),
              );
            }
            return;
          }
        }
      } else {
        if (freshSrc.status == 'COMPLETED' || freshSrc.status == 'PAID') {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('เอกสารต้นทางปิดรายการแล้ว ไม่สามารถแปลงซ้ำได้')),
            );
          }
          return;
        }
        if (activeChildren.isNotEmpty) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  'เอกสารนี้มีเอกสารปลายทางที่ใช้งานอยู่แล้ว (${activeChildren.first.docNumber}) กรุณายกเลิกฉบับเดิมก่อนแปลงใหม่',
                ),
              ),
            );
          }
          return;
        }
        if ((freshSrc.docType == 'BL' || freshSrc.docType == 'INV') &&
            targetType == 'TIV' &&
            freshSrc.paidAmount > 0.01) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  'เอกสารนี้มีการรับชำระเงินแล้ว (฿${_moneyFmt.format(freshSrc.paidAmount)}) ไม่สามารถแปลงเป็นใบกำกับภาษีได้ กรุณารับชำระส่วนที่เหลือหรือออกใบเสร็จรับเงิน (RC) แทน',
                ),
              ),
            );
          }
          return;
        }
      }
      final now = DateTime.now();
      final issueIso = DateFormat('yyyy-MM-dd').format(now);
      final newNum = await _nextLocalDocNumber(targetType);
      final newDoc = ErpDocumentModel(
        id: db.generateLocalId('doc'),
        docType: targetType,
        docNumber: newNum,
        status: targetType == 'RC' || targetType == 'WR' ? 'COMPLETED' : 'PENDING',
        issueDate: issueIso,
        dueDate: targetType == 'WR'
            ? addYearsToIsoDate(issueIso, kDefaultWrYears)
            : (targetType == 'HO' ? '' : freshSrc.dueDate),
        referenceNo: freshSrc.docNumber,
        parentDocId: freshSrc.id,
        rootQtId: freshSrc.rootQtId ??
            (freshSrc.docType == 'QT'
                ? freshSrc.id
                : (freshSrc.parentDocId ?? freshSrc.id)),
        projectId: freshSrc.projectId,
        contactId: freshSrc.contactId,
        customerName: freshSrc.customerName,
        customerTaxId: freshSrc.customerTaxId,
        customerBranch: freshSrc.customerBranch,
        customerAddress: freshSrc.customerAddress,
        customerPhone: freshSrc.customerPhone,
        projectName: freshSrc.projectName,
        installmentNo: isNonFinancialTarget ? null : freshSrc.installmentNo,
        installmentTotal: isNonFinancialTarget ? null : freshSrc.installmentTotal,
        installmentLabel: targetType == 'HO'
            ? kDefaultHoLabel
            : targetType == 'WR'
                ? kDefaultWrLabel
                : freshSrc.installmentLabel,
        installmentPercent: isNonFinancialTarget ? null : freshSrc.installmentPercent,
        vatMode: isNonFinancialTarget ? 'NO_VAT' : freshSrc.vatMode,
        vatRate: isNonFinancialTarget ? 0 : freshSrc.vatRate,
        discountType: isNonFinancialTarget ? 'AMOUNT' : freshSrc.discountType,
        discountValue: isNonFinancialTarget ? 0 : freshSrc.discountValue,
        discountAmount: isNonFinancialTarget ? 0 : freshSrc.discountAmount,
        subtotal: isNonFinancialTarget ? 0 : freshSrc.subtotal,
        priceBeforeVat: isNonFinancialTarget ? 0 : freshSrc.priceBeforeVat,
        vatAmount: isNonFinancialTarget ? 0 : freshSrc.vatAmount,
        grandTotal: isNonFinancialTarget ? 0 : freshSrc.grandTotal,
        whtEnabled: isNonFinancialTarget ? false : freshSrc.whtEnabled,
        whtRate: isNonFinancialTarget ? 0 : freshSrc.whtRate,
        whtAmount: isNonFinancialTarget ? 0 : freshSrc.whtAmount,
        netPayable: isNonFinancialTarget ? 0 : freshSrc.netPayable,
        paidAmount: targetType == 'RC' ? freshSrc.grandTotal : 0,
        bahtText: isNonFinancialTarget ? '' : freshSrc.bahtText,
        notes: targetType == 'HO'
            ? kDefaultHoNotes
            : targetType == 'WR'
                ? kDefaultWrNotes
                : freshSrc.notes,
        paymentTerms: targetType == 'HO'
            ? kDefaultHoTerms
            : targetType == 'WR'
                ? kDefaultWrTerms
                : freshSrc.paymentTerms,
        internalRemark: freshSrc.internalRemark,
        showStamp: freshSrc.showStamp,
        items: isNonFinancialTarget
            ? freshSrc.items
                .map(
                  (it) => ErpDocLineModel(
                    itemCode: it.itemCode,
                    description: it.description,
                    subText: it.subText,
                    imageUrl: it.imageUrl,
                    quantity: it.quantity,
                    unit: it.unit,
                    unitPrice: 0,
                    discount: 0,
                    lineTotal: 0,
                  ),
                )
                .toList()
            : freshSrc.items,
        updatedAt: now.toUtc().toIso8601String(),
        syncStatus: 'pending',
      );
      await db.upsertErpDocument(newDoc);

      // Update source status cleanly (aligned with Web convert/route.ts; HO/WR never alter billing parent)
      if (!isNonFinancialTarget) {
        final srcJson = freshSrc.toCloudJson();
        if (targetType == 'RC') {
          srcJson['status'] = 'COMPLETED';
          srcJson['paidAmount'] = math.max(freshSrc.paidAmount, freshSrc.grandTotal);
        } else if (freshSrc.docType == 'QT' ||
            freshSrc.docType == 'BL' ||
            freshSrc.docType == 'INV') {
          srcJson['status'] = 'PARTIAL';
        }
        srcJson['updatedAt'] = now.toUtc().toIso8601String();
        await db.upsertErpDocument(
          ErpDocumentModel.fromCloudJson(srcJson, syncStatus: 'pending'),
        );
      }
      CloudSyncService.instance.syncNow();
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('สร้างเอกสาร $newNum เรียบร้อย')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('แปลงเอกสารไม่สำเร็จ: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _markHandoverCompleted(ErpDocumentModel doc) async {
    if (!_canOffice || _busy || doc.docType != 'HO' || doc.status != 'PENDING') return;
    setState(() => _busy = true);
    try {
      final db = AppDatabase.instance;
      final fresh = await db.getErpDocument(doc.id);
      if (fresh == null || fresh.status != 'PENDING') return;
      final updatedJson = fresh.toCloudJson();
      updatedJson['status'] = 'COMPLETED';
      updatedJson['updatedAt'] = DateTime.now().toUtc().toIso8601String();
      await db.upsertErpDocument(
        ErpDocumentModel.fromCloudJson(updatedJson, syncStatus: 'pending'),
      );
      CloudSyncService.instance.syncNow();
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('ยืนยันส่งมอบงาน ${fresh.docNumber} เรียบร้อยแล้ว')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _recordPaymentDialog(ErpDocumentModel doc) async {
    if (!_canOffice || _busy || doc.status == 'CANCELLED') return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => _ErpRecordPaymentDialog(doc: doc),
    );
    if (ok == true) await _load();
  }

  Future<void> _shareDocPdf(ErpDocumentModel doc, String copyMode) async {
    if (!_canOffice || _exportingPdf) return;
    setState(() => _exportingPdf = true);
    try {
      bool canOfficeNow = false;
      try {
        final access = await AppDatabase.instance.getCloudAccessState();
        canOfficeNow = !access.expired &&
            (access.session != null && access.session!.canAccessOffice);
      } catch (_) {
        canOfficeNow = false;
      }
      if (!canOfficeNow) {
        if (mounted && ScaffoldMessenger.maybeOf(context) != null) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('เฉพาะฝ่ายออฟฟิศ (OFFICE) หรือเจ้าของกิจการ (OWNER) เท่านั้น'),
            ),
          );
        }
        return;
      }
      final shop = await AppDatabase.instance.getShopInfo();
      final bytes = await ErpDocumentPdfGenerator.build(
        doc: doc,
        shop: shop,
        copyMode: copyMode,
      );
      await Printing.sharePdf(bytes: bytes, filename: '${doc.docNumber}.pdf');
    } catch (e) {
      if (mounted && ScaffoldMessenger.maybeOf(context) != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('สร้างหรือแชร์ PDF ไม่สำเร็จ: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _exportingPdf = false);
    }
  }

  Future<void> _copyDocShareLink(ErpDocumentModel doc) async {
    if (!_canOffice || _copyingLink || doc.status == 'CANCELLED') return;
    setState(() => _copyingLink = true);
    try {
      final res = await CloudSyncService.instance.publishErpDocShareLink(doc);
      if (!mounted) return;
      if (!res.ok || res.shareUrl.isEmpty) {
        showToolkitSnackBar(context, res.message);
        return;
      }
      await copyAndShowShareLinkSheet(
        context,
        docTitle: '${doc.docNumber} — ${doc.customerName}',
        shareUrl: res.shareUrl,
        shareText: res.shareText,
      );
    } finally {
      if (mounted) setState(() => _copyingLink = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final screenTitle = widget.poOnly ? 'ใบสั่งซื้อ (PO)' : 'เอกสารขาย / ส่งมอบ / รับประกัน';
    if (!_sessionLoaded) {
      return Scaffold(
        appBar: AppBar(title: Text(screenTitle)),
        body: const Center(
          child: Text(
            'กำลังตรวจสอบสิทธิ์...',
            style: TextStyle(color: ToolkitColors.slateMuted),
          ),
        ),
      );
    }
    if (_loading) {
      return Scaffold(
        appBar: AppBar(title: Text(screenTitle)),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    if (_loadError != null) {
      return Scaffold(
        appBar: AppBar(title: Text(screenTitle)),
        body: _buildLoadErrorCard(
          message: _loadError!,
          onRetry: _load,
        ),
      );
    }
    if (!_canOffice) {
      return Scaffold(
        appBar: AppBar(title: Text(screenTitle)),
        body: _buildOfficeAccessDeniedCard(
          title: 'จำกัดสิทธิ์การเข้าถึงเอกสารบัญชี',
          message:
              'เมนูเอกสารขายและใบสั่งซื้อสงวนสิทธิ์เฉพาะบัญชีสำนักงาน (OFFICE) หรือเจ้าของกิจการ (OWNER) เท่านั้น',
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: Text(screenTitle)),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _busy ? null : () => _openDocFormSheet(),
        backgroundColor: ToolkitColors.royalBlue,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add_rounded),
        label: Text(widget.poOnly ? 'สร้าง PO' : 'สร้างเอกสาร'),
      ),
      body: Column(
        children: [
          if (!widget.poOnly)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
              child: Row(
                children: ['ALL', 'QT', 'BL', 'TIV', 'RC', 'HO', 'WR', 'CN', 'DN'].map((t) {
                  final active = _typeFilter == t;
                  final chipLabel = t == 'ALL'
                      ? 'ทั้งหมด'
                      : t == 'HO'
                          ? 'ส่งมอบ (HO)'
                          : t == 'WR'
                              ? 'รับประกัน (WR)'
                              : t;
                  return Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      key: ValueKey('erp_sales_chip_$t'),
                      label: Text(chipLabel),
                      selected: active,
                      onSelected: (_) {
                        setState(() => _typeFilter = t);
                        _load();
                      },
                    ),
                  );
                }).toList(),
              ),
            ),
          Expanded(
            child: _docs.isEmpty
                ? const Center(child: Text('ยังไม่มีเอกสาร — กดปุ่ม + หรือซิงค์จากคลาวด์'))
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(14, 8, 14, 80),
                    itemCount: _docs.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (_, idx) {
                      final d = _docs[idx];
                      final isNonFinancial = isNonFinancialErpDocType(d.docType);
                      final isCancelled = d.status == 'CANCELLED';
                      final isSettled = d.status == 'PAID' || d.status == 'COMPLETED';
                      final canIssueHo = !isCancelled &&
                          const {'QT', 'BL', 'INV', 'TIV', 'RC'}.contains(d.docType);
                      final canIssueWr = !isCancelled &&
                          const {'QT', 'BL', 'INV', 'TIV', 'RC', 'HO'}.contains(d.docType);
                      final activeChildren = _activeSalesChildrenOf(_allDocs, d);
                      final hasAnyActiveChild = activeChildren.isNotEmpty;
                      final hasActiveStep = activeChildren.any(
                        (c) => c.docType == 'TIV' || c.docType == 'BL',
                      );
                      final hasActiveRc = activeChildren.any((c) => c.docType == 'RC');
                      final hasActiveSuperseded = activeChildren.any(
                        (c) => c.docType == 'TIV' || c.docType == 'RC',
                      );
                      return Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: ToolkitColors.cardBorder),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    d.docNumber,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      color: ToolkitColors.royalBlue,
                                      fontSize: 14,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Flexible(
                                  flex: 0,
                                  child: isNonFinancial
                                      ? Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 3,
                                          ),
                                          decoration: BoxDecoration(
                                            color: d.docType == 'HO'
                                                ? const Color(0xFFECFEFF)
                                                : const Color(0xFFEEF2FF),
                                            borderRadius: BorderRadius.circular(8),
                                            border: Border.all(
                                              color: d.docType == 'HO'
                                                  ? const Color(0xFF67E8F9)
                                                  : const Color(0xFFA5B4FC),
                                            ),
                                          ),
                                          child: Text(
                                            d.docType == 'HO' ? 'ใบส่งมอบงาน' : 'ใบรับประกัน',
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w700,
                                              color: d.docType == 'HO'
                                                  ? const Color(0xFF0E7490)
                                                  : const Color(0xFF4338CA),
                                            ),
                                          ),
                                        )
                                      : Text(
                                          '฿${_moneyFmt.format(d.grandTotal)}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w700,
                                            fontSize: 15,
                                          ),
                                        ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(d.customerName, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
                            Text(
                              '${ErpCalc.formatThaiDate(d.issueDate)}${d.docType == 'WR' && d.dueDate.isNotEmpty ? ' ถึง ${ErpCalc.formatThaiDate(d.dueDate)}' : ''} • สถานะ: ${d.status}${d.installmentLabel.isNotEmpty ? ' • ${d.installmentLabel}' : ''}${!isNonFinancial && d.paidAmount > 0 ? ' • รับแล้ว ฿${_moneyFmt.format(d.paidAmount)}' : ''}',
                              style: const TextStyle(fontSize: 12, color: ToolkitColors.slateMuted),
                            ),
                            if (d.docType == 'HO') ...[
                              const SizedBox(height: 4),
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: d.hasCustomerSignature
                                          ? const Color(0xFFECFDF5)
                                          : const Color(0xFFFEF3C7),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      d.hasCustomerSignature ? '✓ ลูกค้าเซ็นแล้ว' : 'รอลูกค้าเซ็น',
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w700,
                                        color: d.hasCustomerSignature
                                            ? const Color(0xFF047857)
                                            : const Color(0xFFB45309),
                                      ),
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: d.hasDelivererSignature
                                          ? const Color(0xFFECFDF5)
                                          : const Color(0xFFF1F5F9),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      d.hasDelivererSignature ? '✓ ช่างเซ็นแล้ว' : 'รอช่างเซ็น',
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w700,
                                        color: d.hasDelivererSignature
                                            ? const Color(0xFF047857)
                                            : ToolkitColors.slateMuted,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              alignment: WrapAlignment.end,
                              children: [
                                OutlinedButton.icon(
                                  onPressed: _busy ? null : () => _openDocFormSheet(existing: d),
                                  icon: const Icon(Icons.edit_outlined, size: 15),
                                  label: const Text('แก้ไข', style: TextStyle(fontSize: 11.5)),
                                ),
                                OutlinedButton.icon(
                                  key: ValueKey('erp_doc_dup_${d.id}'),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: const Color(0xFF0E7490),
                                    side: const BorderSide(color: Color(0xFF67E8F9)),
                                  ),
                                  onPressed: _busy
                                      ? null
                                      : () => _openDocFormSheet(duplicateFrom: d),
                                  icon: const Icon(Icons.copy_all_rounded, size: 15),
                                  label: const Text('คัดลอก', style: TextStyle(fontSize: 11.5)),
                                ),
                                OutlinedButton.icon(
                                  key: ValueKey('erp_doc_del_${d.id}'),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: const Color(0xFFDC2626),
                                    side: const BorderSide(color: Color(0xFFFCA5A5)),
                                  ),
                                  onPressed: _busy ? null : () => _deleteDocument(d),
                                  icon: const Icon(Icons.delete_outline_rounded, size: 15),
                                  label: const Text('ลบ', style: TextStyle(fontSize: 11.5)),
                                ),
                                if (d.docType == 'PO' && !isCancelled)
                                  OutlinedButton.icon(
                                    key: ValueKey('po_receive_stock_${d.id}'),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: const Color(0xFF047857),
                                      side: const BorderSide(color: Color(0xFF6EE7B7)),
                                    ),
                                    onPressed: _busy
                                        ? null
                                        : () async {
                                            if (_busy) return;
                                            setState(() => _busy = true);
                                            try {
                                              await openPoStockReceiveSheet(context, d);
                                              if (mounted) await _load();
                                            } finally {
                                              if (mounted) setState(() => _busy = false);
                                            }
                                          },
                                    icon: const Icon(Icons.move_to_inbox_rounded, size: 15),
                                    label: const Text('รับเข้าสต็อก', style: TextStyle(fontSize: 11.5)),
                                  ),
                                if (d.docType == 'QT' && !isCancelled && !isSettled && !hasAnyActiveChild)
                                  OutlinedButton.icon(
                                    onPressed: _busy ? null : () => _openSplitInstallmentsSheet(d),
                                    icon: const Icon(Icons.call_split_rounded, size: 15),
                                    label: const Text('แบ่งงวด', style: TextStyle(fontSize: 11.5)),
                                  ),
                                if (d.docType == 'QT' && !isCancelled && !isSettled && !hasAnyActiveChild)
                                  OutlinedButton.icon(
                                    onPressed: _busy ? null : () => _convertDocument(d, 'BL'),
                                    icon: const Icon(Icons.arrow_forward_rounded, size: 15),
                                    label: const Text('→ BL', style: TextStyle(fontSize: 11.5)),
                                  ),
                                if (d.docType == 'BL' &&
                                    !isCancelled &&
                                    !isSettled &&
                                    !hasAnyActiveChild &&
                                    d.paidAmount <= 0.01)
                                  OutlinedButton.icon(
                                    onPressed: _busy ? null : () => _convertDocument(d, 'TIV'),
                                    icon: const Icon(Icons.arrow_forward_rounded, size: 15),
                                    label: const Text('→ ใบกำกับ', style: TextStyle(fontSize: 11.5)),
                                  ),
                                if ((d.docType == 'BL' || d.docType == 'TIV' || d.docType == 'INV') &&
                                    !isCancelled &&
                                    !hasActiveRc &&
                                    !((d.docType == 'BL' || d.docType == 'INV') && hasActiveStep))
                                  OutlinedButton.icon(
                                    onPressed: _busy ? null : () => _convertDocument(d, 'RC'),
                                    icon: const Icon(Icons.receipt_outlined, size: 15),
                                    label: const Text('→ ใบเสร็จ', style: TextStyle(fontSize: 11.5)),
                                  ),
                                if ((d.docType == 'BL' || d.docType == 'TIV' || d.docType == 'INV') &&
                                    !isCancelled &&
                                    !isSettled &&
                                    !hasActiveRc &&
                                    !((d.docType == 'BL' || d.docType == 'INV') && hasActiveSuperseded))
                                  OutlinedButton.icon(
                                    onPressed: _busy ? null : () => _recordPaymentDialog(d),
                                    icon: const Icon(Icons.payments_outlined, size: 15),
                                    label: const Text('รับเงิน', style: TextStyle(fontSize: 11.5)),
                                  ),
                                if (d.docType == 'HO' && !isCancelled)
                                  OutlinedButton.icon(
                                    key: ValueKey('erp_doc_ho_sign_${d.id}'),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: const Color(0xFFB45309),
                                      side: const BorderSide(color: Color(0xFFF59E0B)),
                                    ),
                                    onPressed: _busy
                                        ? null
                                        : () async {
                                            final lastTech = await AppDatabase.instance
                                                .getLastHandoverTechnicianName();
                                            if (!context.mounted) return;
                                            final outcome = await showModalBottomSheet<HandoverSignOutcome>(
                                              context: context,
                                              isScrollControlled: true,
                                              backgroundColor: Colors.white,
                                              shape: const RoundedRectangleBorder(
                                                borderRadius: BorderRadius.vertical(
                                                  top: Radius.circular(20),
                                                ),
                                              ),
                                              builder: (_) => HandoverSignSheet(
                                                doc: d,
                                                canEditLockedSlots: true,
                                                defaultTechnicianName: lastTech.isNotEmpty
                                                    ? lastTech
                                                    : (_session?.displayName ?? ''),
                                              ),
                                            );
                                            if (outcome != null && outcome.saved) {
                                              await _load();
                                              if (context.mounted) {
                                                ScaffoldMessenger.of(context).showSnackBar(
                                                  SnackBar(content: Text(outcome.message)),
                                                );
                                              }
                                            }
                                          },
                                    icon: const Icon(Icons.draw_outlined, size: 15),
                                    label: Text(
                                      d.hasAnyHandoverSignature ? 'ดู/แก้ไขลายเซ็น' : 'เซ็นรับมอบ',
                                      style: const TextStyle(fontSize: 11.5),
                                    ),
                                  ),
                                if (d.docType == 'HO' && d.status == 'PENDING')
                                  OutlinedButton.icon(
                                    key: ValueKey('erp_doc_ho_complete_${d.id}'),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: const Color(0xFF047857),
                                      side: const BorderSide(color: Color(0xFF6EE7B7)),
                                    ),
                                    onPressed: _busy ? null : () => _markHandoverCompleted(d),
                                    icon: const Icon(Icons.task_alt_rounded, size: 15),
                                    label: const Text('ยืนยันส่งมอบแล้ว', style: TextStyle(fontSize: 11.5)),
                                  ),
                                if (canIssueHo)
                                  OutlinedButton.icon(
                                    key: ValueKey('erp_doc_to_ho_${d.id}'),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: const Color(0xFF0E7490),
                                      side: const BorderSide(color: Color(0xFF67E8F9)),
                                    ),
                                    onPressed: _busy ? null : () => _convertDocument(d, 'HO'),
                                    icon: const Icon(Icons.assignment_turned_in_outlined, size: 15),
                                    label: const Text('→ ส่งมอบ (HO)', style: TextStyle(fontSize: 11.5)),
                                  ),
                                if (canIssueWr)
                                  OutlinedButton.icon(
                                    key: ValueKey('erp_doc_to_wr_${d.id}'),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: const Color(0xFF4338CA),
                                      side: const BorderSide(color: Color(0xFFA5B4FC)),
                                    ),
                                    onPressed: _busy ? null : () => _convertDocument(d, 'WR'),
                                    icon: const Icon(Icons.verified_user_outlined, size: 15),
                                    label: const Text('→ รับประกัน (WR)', style: TextStyle(fontSize: 11.5)),
                                  ),
                                if (!isCancelled)
                                  OutlinedButton.icon(
                                    key: ValueKey('erp_doc_copy_link_${d.id}'),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: ToolkitColors.lineGreenDark,
                                      side: const BorderSide(color: Color(0xFF6EE7B7)),
                                      backgroundColor: const Color(0xFFF0FDF4),
                                    ),
                                    onPressed: (_busy || _copyingLink)
                                        ? null
                                        : () => _copyDocShareLink(d),
                                    icon: const Icon(Icons.link_rounded, size: 15),
                                    label: const Text(
                                      'คัดลอกลิงก์ (LINE@)',
                                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                                    ),
                                  ),
                                OutlinedButton.icon(
                                  onPressed: (_busy || _exportingPdf)
                                      ? null
                                      : () => _shareDocPdf(d, 'ORIGINAL'),
                                  icon: const Icon(Icons.picture_as_pdf_outlined, size: 15),
                                  label: const Text('PDF ต้นฉบับ', style: TextStyle(fontSize: 11.5)),
                                ),
                                ElevatedButton.icon(
                                  onPressed: (_busy || _exportingPdf)
                                      ? null
                                      : () => _shareDocPdf(d, 'BOTH'),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: ToolkitColors.royalBlue,
                                    foregroundColor: Colors.white,
                                  ),
                                  icon: const Icon(Icons.print_outlined, size: 15),
                                  label: const Text('ต้นฉบับ+สำเนา', style: TextStyle(fontSize: 11.5)),
                                ),
                              ],
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class ErpContactsScreen extends StatefulWidget {
  const ErpContactsScreen({super.key});

  @override
  State<ErpContactsScreen> createState() => _ErpContactsScreenState();
}

class _ErpContactsScreenState extends State<ErpContactsScreen> {
  List<ErpContactModel> _contacts = [];
  CloudSession? _session;
  bool _sessionLoaded = false;
  bool _sessionExpired = false;
  bool _sessionFailed = false;
  bool _loading = true;
  String? _loadError;
  late CloudSyncState _lastSyncState;

  bool get _canOffice =>
      _sessionLoaded &&
      !_sessionFailed &&
      !_sessionExpired &&
      (_session != null && _session!.canAccessOffice);

  @override
  void initState() {
    super.initState();
    _lastSyncState = CloudSyncService.instance.state.value;
    CloudSyncService.instance.state.addListener(_onSyncStateChanged);
    _load();
  }

  @override
  void dispose() {
    CloudSyncService.instance.state.removeListener(_onSyncStateChanged);
    super.dispose();
  }

  void _onSyncStateChanged() {
    if (!mounted) return;
    final next = CloudSyncService.instance.state.value;
    final prev = _lastSyncState;
    _lastSyncState = next;
    if (CloudSyncService.didAuthOrSyncChange(prev, next)) {
      _load();
    }
  }

  Future<void> _load() async {
    if (mounted && (_loadError != null || !_sessionLoaded)) {
      setState(() {
        _loading = true;
        _loadError = null;
      });
    }
    CloudSession? nextSession = _session;
    bool nextSessionExpired = false;
    bool nextSessionFailed = false;
    List<ErpContactModel> nextContacts = _contacts;
    String? nextError;
    try {
      final db = AppDatabase.instance;
      final sessionFuture = db.getCloudAccessState().then<({CloudSession? value, bool expired, Object? error})>(
            (a) => (value: a.session, expired: a.expired, error: null),
            onError: (Object e) => (value: null, expired: false, error: e),
          );
      final contactsFuture =
          db.listErpContacts().then<({List<ErpContactModel>? value, Object? error})>(
                (list) => (value: list, error: null),
                onError: (Object e) => (value: null, error: e),
              );
      final sessionRes = await sessionFuture;
      final contactsRes = await contactsFuture;
      if (sessionRes.error != null) {
        nextSession = null;
        nextSessionExpired = false;
        nextSessionFailed = true;
        nextContacts = const <ErpContactModel>[];
        nextError = 'ตรวจสอบสิทธิ์การเข้าถึงไม่สำเร็จ: ${sessionRes.error}';
      } else {
        nextSession = sessionRes.value;
        nextSessionExpired = sessionRes.expired;
        final canOffice =
            !nextSessionExpired && (nextSession != null && nextSession.canAccessOffice);
        if (!canOffice) {
          nextContacts = const <ErpContactModel>[];
        } else if (contactsRes.error != null) {
          nextError = 'โหลดรายชื่อลูกค้า/คู่ค้าไม่สำเร็จ: ${contactsRes.error}';
        } else {
          nextContacts = contactsRes.value ?? const <ErpContactModel>[];
        }
      }
    } catch (e) {
      nextError = 'โหลดรายชื่อลูกค้า/คู่ค้าไม่สำเร็จ: $e';
    } finally {
      if (mounted) {
        setState(() {
          _session = nextSession;
          _sessionExpired = nextSessionExpired;
          _sessionFailed = nextSessionFailed;
          _sessionLoaded = true;
          _loading = false;
          _loadError = nextError;
          if (nextError == null || nextSessionFailed || nextSessionExpired) {
            _contacts = nextContacts;
          }
        });
      }
    }
  }

  Future<void> _addContact() async {
    if (!_canOffice) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => const _ErpAddContactDialog(),
    );
    if (ok == true) await _load();
  }

  @override
  Widget build(BuildContext context) {
    if (!_sessionLoaded) {
      return Scaffold(
        appBar: AppBar(title: const Text('ฐานข้อมูลลูกค้า / คู่ค้า')),
        body: const Center(
          child: Text(
            'กำลังตรวจสอบสิทธิ์...',
            style: TextStyle(color: ToolkitColors.slateMuted),
          ),
        ),
      );
    }
    if (_loading) {
      return Scaffold(
        appBar: AppBar(title: const Text('ฐานข้อมูลลูกค้า / คู่ค้า')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    if (_loadError != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('ฐานข้อมูลลูกค้า / คู่ค้า')),
        body: _buildLoadErrorCard(
          message: _loadError!,
          onRetry: _load,
        ),
      );
    }
    if (!_canOffice) {
      return Scaffold(
        appBar: AppBar(title: const Text('ฐานข้อมูลลูกค้า / คู่ค้า')),
        body: _buildOfficeAccessDeniedCard(
          title: 'จำกัดสิทธิ์การเข้าถึงข้อมูลลูกค้า',
          message:
              'เมนูฐานข้อมูลลูกค้า/คู่ค้า สงวนสิทธิ์เฉพาะบัญชีสำนักงาน (OFFICE) หรือเจ้าของกิจการ (OWNER) เท่านั้น',
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('ฐานข้อมูลลูกค้า / คู่ค้า')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _addContact,
        backgroundColor: ToolkitColors.royalBlue,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.person_add_alt_1_rounded),
        label: const Text('เพิ่มรายชื่อ'),
      ),
      body: _contacts.isEmpty
          ? const Center(child: Text('ยังไม่มีรายชื่อลูกค้า/คู่ค้า'))
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 80),
              itemCount: _contacts.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (_, idx) {
                final c = _contacts[idx];
                return ListTile(
                  tileColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: const BorderSide(color: ToolkitColors.cardBorder),
                  ),
                  title: Text(c.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text('${c.contactType} • Tax: ${c.taxId.isEmpty ? '-' : c.taxId} • ${c.phone}'),
                );
              },
            ),
    );
  }
}

class _ErpDocFormSheet extends StatefulWidget {
  final bool poOnly;
  final String defaultTypeFilter;
  final ErpDocumentModel? existing;
  final ErpDocumentModel? duplicateFrom;
  final List<SavedProject> projects;
  final List<ErpContactModel> contacts;
  final Future<String> Function(String docType) nextDocNumber;

  const _ErpDocFormSheet({
    required this.poOnly,
    required this.defaultTypeFilter,
    required this.existing,
    this.duplicateFrom,
    required this.projects,
    required this.contacts,
    required this.nextDocNumber,
  });

  @override
  State<_ErpDocFormSheet> createState() => _ErpDocFormSheetState();
}

class _ErpDocFormSheetState extends State<_ErpDocFormSheet> {
  static const _salesDocTypes = ['QT', 'BL', 'TIV', 'RC', 'HO', 'WR', 'CN', 'DN'];
  static const _vatModes = ['EXCLUDE_VAT', 'INCLUDE_VAT', 'NO_VAT'];
  static const _whtRateOptions = [1.0, 1.5, 2.0, 3.0, 5.0];

  late final TextEditingController _customerCtrl;
  late final TextEditingController _taxCtrl;
  late final TextEditingController _addrCtrl;
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _projectNameCtrl;
  late final TextEditingController _dueDateCtrl;
  late final TextEditingController _installmentLabelCtrl;
  late final TextEditingController _referenceNoCtrl;
  late final TextEditingController _paymentTermsCtrl;
  late final TextEditingController _notesCtrl;
  late final TextEditingController _discountCtrl;

  late String _docType;
  late String _vatMode;
  late String _lastActiveVatMode;
  late double _vatRate;
  late String _discountType;
  late double _discountValue;
  late bool _whtEnabled;
  late double _whtRate;
  late bool _showStamp;
  late bool _autoSaveContact;
  String? _contactId;
  String? _pickedContactName;
  late String _customerBranch;
  int? _selectedProjectId;
  late List<_EditableDocLine> _lines;
  String? _errorText;
  bool _saving = false;
  bool _lookingUpTaxId = false;

  Future<void> _lookupDocCustomerByTaxId() async {
    if (_lookingUpTaxId || _saving) return;
    final clean = ThaiTaxLookupService.sanitizeTaxId(_taxCtrl.text);
    if (!ThaiTaxLookupService.isValid13DigitTaxId(clean)) {
      showToolkitSnackBar(
        context,
        'กรุณากรอกเลขประจำตัวผู้เสียภาษีให้ครบ 13 หลักก่อนกดค้นหา',
      );
      return;
    }
    setState(() => _lookingUpTaxId = true);
    try {
      final res = await ThaiTaxLookupService.instance.lookupByTaxId(clean);
      if (!mounted) return;
      if (!res.ok || res.profile == null) {
        showToolkitSnackBar(context, res.message);
        return;
      }
      final p = res.profile!;
      setState(() {
        _contactId = null;
        _pickedContactName = null;
        _taxCtrl.text = p.taxId;
        _customerCtrl.text = p.companyName;
        _customerBranch =
            p.branchName.isNotEmpty ? p.branchName : 'สำนักงานใหญ่';
        _addrCtrl.text = p.fullAddress;
        if (p.phone.isNotEmpty && _phoneCtrl.text.trim().isEmpty) {
          _phoneCtrl.text = p.phone;
        }
        _autoSaveContact = true;
      });
      showToolkitSnackBar(context, res.message);
    } finally {
      if (mounted) setState(() => _lookingUpTaxId = false);
    }
  }

  double _parseLineQty(String raw) {
    final v = _parseNum(raw);
    if (v == null || !v.isFinite || v < 0) return 0.0;
    return ErpCalc.round2(math.min(v, ErpCalc.maxSafeBaht));
  }

  double _parseLinePrice(String raw) {
    final v = _parseNum(raw);
    if (v == null || !v.isFinite || v < 0) return 0.0;
    return ErpCalc.round2(math.min(v, ErpCalc.maxSafeBaht));
  }

  static String _composeOnlineQtDefaultNote(ShopSelectionDefaults? defs) {
    final lead =
        ShopSelectionDefaults.resolveEffectiveLeadTime(defs?.qtLeadTime);
    final warranty =
        ShopSelectionDefaults.resolveEffectiveWarranty(defs?.qtWarranty);
    final remarks =
        ShopSelectionDefaults.resolveEffectiveRemarks(defs?.qtRemarks);
    final parts = <String>['ยืนราคา 30 วัน นับจากวันที่เสนอราคา'];
    if (lead.isNotEmpty) parts.add('ระยะเวลาดำเนินงาน $lead');
    if (warranty.isNotEmpty) parts.add(warranty);
    if (remarks.isNotEmpty) parts.add(remarks);
    return parts.join(' · ');
  }

  Future<void> _loadShopDefaultOnlineQtTerms({
    required String initialPayTerms,
    required String initialNotes,
  }) async {
    try {
      final defs = await AppDatabase.instance.getShopSelectionDefaults();
      if (!mounted ||
          widget.existing != null ||
          widget.duplicateFrom != null ||
          widget.poOnly ||
          _docType != 'QT') {
        return;
      }
      final resolvedPay =
          ShopSelectionDefaults.resolveEffectivePaymentTerms(defs.qtPaymentTerms);
      final resolvedNotes = _composeOnlineQtDefaultNote(defs);
      setState(() {
        if (_paymentTermsCtrl.text == initialPayTerms) {
          _paymentTermsCtrl.text = resolvedPay;
        }
        if (_notesCtrl.text == initialNotes) {
          _notesCtrl.text = resolvedNotes;
        }
      });
    } catch (_) {}
  }

  @override
  void initState() {
    super.initState();
    final ex = widget.existing;
    final seed = ex ?? widget.duplicateFrom;
    _customerCtrl = TextEditingController(text: seed?.customerName ?? '');
    _taxCtrl = TextEditingController(text: seed?.customerTaxId ?? '');
    _addrCtrl = TextEditingController(text: seed?.customerAddress ?? '');
    _phoneCtrl = TextEditingController(text: seed?.customerPhone ?? '');
    _projectNameCtrl = TextEditingController(text: seed?.projectName ?? '');

    final rawDocType = seed?.docType ??
        (widget.poOnly ? 'PO' : (widget.defaultTypeFilter == 'ALL' ? 'QT' : widget.defaultTypeFilter));
    _docType = ex != null
        ? ex.docType
        : (widget.poOnly
            ? 'PO'
            : (_salesDocTypes.contains(rawDocType) ? rawDocType : 'QT'));

    final isFreshBlank = seed == null;
    final isNewQt = isFreshBlank && !widget.poOnly && _docType == 'QT';
    final isNewHo = isFreshBlank && !widget.poOnly && _docType == 'HO';
    final isNewWr = isFreshBlank && !widget.poOnly && _docType == 'WR';
    final todayIso = DateFormat('yyyy-MM-dd').format(DateTime.now());
    final initDueDate = ex != null
        ? ex.dueDate
        : (_docType == 'WR' ? addYearsToIsoDate(todayIso, kDefaultWrYears) : '');
    final initInstLabel = seed != null
        ? seed.installmentLabel
        : (isNewHo ? kDefaultHoLabel : (isNewWr ? kDefaultWrLabel : ''));
    final initPayTerms = seed != null
        ? seed.paymentTerms
        : (isNewQt
            ? ShopSelectionDefaults.defaultQuotationPaymentTerms
            : (isNewHo ? kDefaultHoTerms : (isNewWr ? kDefaultWrTerms : '')));
    final initNotes = seed != null
        ? seed.notes
        : (isNewQt
            ? _composeOnlineQtDefaultNote(null)
            : (isNewHo ? kDefaultHoNotes : (isNewWr ? kDefaultWrNotes : '')));
    _dueDateCtrl = TextEditingController(text: initDueDate);
    _installmentLabelCtrl = TextEditingController(text: initInstLabel);
    _referenceNoCtrl = TextEditingController(text: ex?.referenceNo ?? '');
    _paymentTermsCtrl = TextEditingController(text: initPayTerms);
    _notesCtrl = TextEditingController(text: initNotes);
    if (isNewQt) {
      _loadShopDefaultOnlineQtTerms(
        initialPayTerms: initPayTerms,
        initialNotes: initNotes,
      );
    }
    final rawVat = seed?.vatMode ?? 'EXCLUDE_VAT';
    _vatMode = _vatModes.contains(rawVat) ? rawVat : 'EXCLUDE_VAT';
    _lastActiveVatMode = _vatMode == 'INCLUDE_VAT' ? 'INCLUDE_VAT' : 'EXCLUDE_VAT';
    _vatRate = seed?.vatRate ?? 7.0;
    final rawDiscountType = seed?.discountType ?? 'PERCENT';
    _discountType = rawDiscountType == 'AMOUNT' ? 'AMOUNT' : 'PERCENT';
    _discountValue = (seed?.discountValue ?? 0.0).clamp(0.0, double.infinity);
    _discountCtrl = TextEditingController(
      text: _discountValue > 0 ? _fmtRate(_discountValue) : '',
    );
    _whtEnabled = seed?.whtEnabled ?? false;
    _whtRate = seed?.whtRate ?? 3.0;
    _showStamp = seed?.showStamp ?? true;
    _autoSaveContact = seed == null || seed.contactId == null;
    _contactId = seed?.contactId;
    _pickedContactName = seed?.contactId != null ? seed?.customerName : null;
    _customerBranch = (seed?.customerBranch ?? '').trim().isNotEmpty
        ? seed!.customerBranch.trim()
        : 'สำนักงานใหญ่';

    _lines = seed != null && seed.items.isNotEmpty
        ? seed.items
            .map((it) => _EditableDocLine(
                  desc: it.description,
                  qty: it.quantity,
                  unit: it.unit.isNotEmpty ? it.unit : 'ชุด',
                  price: it.unitPrice,
                  itemCode: it.itemCode,
                  subText: it.subText,
                  imageUrl: it.imageUrl,
                  discount: it.discount,
                ))
            .toList()
        : [_EditableDocLine()];
  }

  @override
  void dispose() {
    for (final l in _lines) {
      l.dispose();
    }
    _customerCtrl.dispose();
    _taxCtrl.dispose();
    _addrCtrl.dispose();
    _phoneCtrl.dispose();
    _projectNameCtrl.dispose();
    _dueDateCtrl.dispose();
    _installmentLabelCtrl.dispose();
    _referenceNoCtrl.dispose();
    _paymentTermsCtrl.dispose();
    _notesCtrl.dispose();
    _discountCtrl.dispose();
    super.dispose();
  }

  List<double> _availableWhtRates() {
    final rates = List<double>.from(_whtRateOptions);
    if (!rates.any((r) => (r - _whtRate).abs() < 1e-6)) {
      rates.add(_whtRate);
      rates.sort();
    }
    return rates;
  }

  void _disposeLinesAfterFrame(List<_EditableDocLine> removed) {
    if (removed.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final l in removed) {
        l.dispose();
      }
    });
  }

  Future<void> _importFromProject(SavedProject proj) async {
    if (_saving) return;
    _projectNameCtrl.text = proj.name;
    double totalSelling = 0;
    ProjectPricingConfig? cfg;
    List<ProjectItemPricingBreakdown> breakdowns = const [];
    try {
      final db = AppDatabase.instance;
      await db.getShopSelectionDefaults();
      final activeDiscounts = PricingEngine.activeBrandProfileDiscounts;
      if (proj.id != null) {
        cfg = await db.getProjectPricingConfig(proj.id!);
      }
      if (proj.items.isNotEmpty &&
          SeedRepository.instance.allCatalogPrices.isNotEmpty) {
        final defaults = await db.getPricingMarkupDefaults();
        final customPrices = await db.getAllCustomPrices();
        final matRates = await db.getAllCustomMaterialRates();
        final useItemOwnSpecs = cfg?.useItemOwnMaterialSpecs ?? true;
        final fallbackGlassKey = cfg?.selectedGlassKey ?? 'GLASS|กระจกใส 6 มม.';
        final fallbackGlassRate = PricingEngine.resolveFallbackGlassRate(
          fallbackGlassKey: fallbackGlassKey,
          glassCatalog: SeedRepository.instance.glassRates,
          materialOverrides: matRates,
        );
        final summary = PricingEngine.evaluateProject(
          items: proj.items,
          mode: cfg?.modeName == 'fullBars' ? PricingMode.fullBars : PricingMode.actualLength,
          wastePercent: cfg?.wastePercent ?? 20.0,
          fallbackThickness:
              (cfg?.selectedThickness ?? '').isNotEmpty ? cfg!.selectedThickness : '1.2 มม.',
          fallbackColor:
              (cfg?.selectedColor ?? '').isNotEmpty ? cfg!.selectedColor : 'อบดำ (8816)',
          ormCatalog: SeedRepository.instance.allCatalogPrices,
          customOverrides: customPrices,
          includeGlass: cfg?.includeGlass ?? true,
          fallbackGlassKey: fallbackGlassKey,
          fallbackGlassRatePerSqM: fallbackGlassRate,
          includeHardware: cfg?.includeHardware ?? true,
          glassCatalog: SeedRepository.instance.glassRates,
          hardwareCatalog: SeedRepository.instance.hardwareRates,
          materialOverrides: matRates,
          useItemOwnMaterialSpecs: useItemOwnSpecs,
          laborMode: cfg?.laborMode ?? defaults.laborMode,
          laborRate: cfg?.laborRate ?? defaults.laborRate,
          profitPercent: cfg?.profitPercent ?? defaults.profitPercent,
          profitBaseMode: cfg?.profitBaseMode ?? defaults.profitBaseMode,
          brandProfileDiscounts: activeDiscounts,
        );
        breakdowns = PricingEngine.evaluateProjectBreakdown(
          items: proj.items,
          projectSummary: summary,
          ormCatalog: SeedRepository.instance.allCatalogPrices,
          customOverrides: customPrices,
          glassCatalog: SeedRepository.instance.glassRates,
          hardwareCatalog: SeedRepository.instance.hardwareRates,
          materialOverrides: matRates,
          useItemOwnMaterialSpecs: useItemOwnSpecs,
          brandProfileDiscounts: activeDiscounts,
        );
        totalSelling = summary.suggestedSellingPrice;
      }
    } catch (_) {}

    if (!mounted || _saving) return;
    final oldLines = List<_EditableDocLine>.from(_lines);
    final nextLines = <_EditableDocLine>[];
    if (proj.items.isEmpty) {
      nextLines.add(_EditableDocLine(
        desc: 'งานติดตั้งกระจกอลูมิเนียม — ${proj.name}',
        qty: 1,
        unit: 'งาน',
        price: totalSelling,
      ));
    } else {
      final fallbackUnitPrices = PricingEngine.allocateUnitSellingPrices(
        items: proj.items
            .map((it) => (
                  areaSqM: it.totalOpeningAreaSqM,
                  qty: it.totalUnits > 0 ? it.totalUnits : 1,
                ))
            .toList(),
        targetTotal: totalSelling,
      );
      for (int i = 0; i < proj.items.length; i++) {
        final it = proj.items[i];
        final b = i < breakdowns.length ? breakdowns[i] : null;
        final title = QuotationSpecFormatter.formatLineTitle(it, i + 1);
        final specSub = QuotationSpecFormatter.buildItemSpecSubtitleForProject(
          item: it,
          pricingConfig: cfg,
        );
        final sizeSummary = QuotationSpecFormatter.formatQuotationSize(it);
        final fullSubText = (sizeSummary.isNotEmpty && sizeSummary != '-')
            ? (specSub.isNotEmpty
                ? '$specSub\nขนาด: $sizeSummary'
                : 'ขนาด: $sizeSummary')
            : specSub;
        final rawAsset = AluproImageRegistry.instance
                .resolvePatternAsset(it.patternId)
                ?.trim() ??
            '';
        final imageUrl =
            rawAsset.startsWith('assets/') ? '/$rawAsset' : rawAsset;
        final qty = (b?.totalUnits ?? (it.totalUnits > 0 ? it.totalUnits : 1))
            .toDouble();
        final unitPrice = (b != null && b.unitSellingPrice > 0)
            ? b.unitSellingPrice
            : (i < fallbackUnitPrices.length ? fallbackUnitPrices[i] : 0.0);
        final itemCode = it.refCode.trim().isNotEmpty
            ? it.refCode.trim()
            : (i + 1).toString().padLeft(2, '0');
        nextLines.add(_EditableDocLine(
          itemCode: itemCode,
          desc: title,
          subText: fullSubText,
          imageUrl: imageUrl,
          qty: qty,
          unit: 'ชุด',
          price: unitPrice,
        ));
      }
    }
    setState(() {
      _lines = nextLines;
    });
    _disposeLinesAfterFrame(oldLines);
  }

  Future<void> _save() async {
    if (_saving) return;
    final cleanCustomer = _customerCtrl.text.trim();
    final validLines = _lines.where((l) => l.descCtrl.text.trim().isNotEmpty).toList();
    if (cleanCustomer.isEmpty) {
      setState(() => _errorText = widget.poOnly
          ? 'กรุณากรอกชื่อผู้ขาย / ผู้รับเหมา'
          : 'กรุณากรอกชื่อลูกค้า / บริษัท');
      return;
    }
    if (validLines.isEmpty) {
      setState(() => _errorText = 'กรุณากรอกรายละเอียดรายการสินค้า/งานอย่างน้อย 1 รายการ');
      return;
    }

    // Snapshot all controller values before any async awaits so disposal/unmount
    // or UI edits cannot race with saving.
    final cleanTaxId = _taxCtrl.text.trim();
    final cleanAddr = _addrCtrl.text.trim();
    final cleanPhone = _phoneCtrl.text.trim();
    final cleanProjectName = _projectNameCtrl.text.trim();
    final cleanDueDate = _dueDateCtrl.text.trim();
    final cleanInstallmentLabel = _installmentLabelCtrl.text.trim();
    final cleanReferenceNo = _referenceNoCtrl.text.trim();
    final cleanPaymentTerms = _paymentTermsCtrl.text.trim();
    final cleanNotes = _notesCtrl.text.trim();
    final rawDiscountText = _discountCtrl.text;
    final docType = _docType;
    final nonFinancial = isNonFinancialErpDocType(docType);
    final vatMode = nonFinancial ? 'NO_VAT' : _vatMode;
    final vatRate = nonFinancial ? 0.0 : _vatRate;
    final discountType = nonFinancial ? 'AMOUNT' : _discountType;
    final whtEnabled = nonFinancial ? false : _whtEnabled;
    final whtRate = nonFinancial ? 0.0 : _whtRate;
    final showStamp = _showStamp;
    final autoSaveContact = _autoSaveContact;
    final customerBranch = _customerBranch;
    final selectedProjectId = _selectedProjectId;
    final contactId = _contactId;
    final lineSnapshots = validLines
        .map((l) => (
              itemCode: l.itemCode,
              description: l.descCtrl.text.trim(),
              subText: l.subText,
              imageUrl: l.imageUrl,
              quantity: _parseLineQty(l.qtyCtrl.text),
              unit: l.unitCtrl.text.trim().isNotEmpty
                  ? l.unitCtrl.text.trim()
                  : 'ชุด',
              unitPrice: _parseLinePrice(l.priceCtrl.text),
              discount: (l.discount.isFinite && l.discount >= 0)
                  ? ErpCalc.round2(math.min(l.discount, ErpCalc.maxSafeBaht))
                  : 0.0,
            ))
        .toList();

    setState(() {
      _errorText = null;
      _saving = true;
    });

    try {
      final ex = widget.existing;
      final db = AppDatabase.instance;
      final access = await db.getCloudAccessState();
      final canOfficeNow =
          !access.expired && (access.session != null && access.session!.canAccessOffice);
      if (!canOfficeNow) {
        if (mounted) {
          setState(() {
            _saving = false;
            _errorText = 'เฉพาะฝ่ายออฟฟิศ (OFFICE) หรือเจ้าของกิจการ (OWNER) เท่านั้น';
          });
        }
        return;
      }
      // Re-read fresh document on edit so background sync (CANCELLED / deleted / payment)
      // is never clobbered by a stale snapshot (0 extra awaits when creating new docs).
      ErpDocumentModel? baseDoc;
      if (ex != null) {
        baseDoc = await db.getErpDocument(ex.id);
        if (baseDoc == null) {
          if (mounted) {
            setState(() {
              _saving = false;
              _errorText = 'ไม่พบเอกสารนี้ในระบบแล้ว (อาจถูกลบจากอุปกรณ์อื่น)';
            });
          }
          return;
        }
      }
      final calcInputs = lineSnapshots
          .map((l) => (
                quantity: l.quantity,
                unitPrice: nonFinancial ? 0.0 : l.unitPrice,
                discount: nonFinancial ? 0.0 : l.discount,
              ))
          .toList();
      final parsedDiscount = _parseNum(rawDiscountText);
      final effectiveDiscount = nonFinancial
          ? 0.0
          : (parsedDiscount != null && parsedDiscount.isFinite && parsedDiscount > 0)
              ? ErpCalc.round2(
                  math.min(
                    parsedDiscount,
                    discountType == 'PERCENT' ? 100.0 : ErpCalc.maxSafeBaht,
                  ),
                )
              : 0.0;
      _discountValue = effectiveDiscount;
      final totals = ErpCalc.calculateDocumentTotals(
        items: calcInputs,
        vatMode: vatMode,
        vatRate: vatRate,
        discountType: discountType,
        discountValue: effectiveDiscount,
        whtEnabled: whtEnabled,
        whtRate: whtRate,
      );
      final now = DateTime.now();
      final isoDate = baseDoc?.issueDate ?? DateFormat('yyyy-MM-dd').format(now);
      final docNumber = baseDoc?.docNumber ?? await widget.nextDocNumber(docType);
      if (!mounted) return;

      String? resolvedProjectId = baseDoc?.projectId ?? widget.duplicateFrom?.projectId;
      if (selectedProjectId != null) {
        resolvedProjectId =
            await db.getProjectCloudId(selectedProjectId) ?? resolvedProjectId;
        if (!mounted) return;
      }

      String? resolvedContactId = contactId;
      ErpContactModel? newContactToSave;
      if (autoSaveContact && baseDoc == null) {
        final dup = widget.contacts.any(
          (c) => c.name.trim().toLowerCase() == cleanCustomer.toLowerCase(),
        );
        if (!dup) {
          final newCid = db.generateLocalId('cnt');
          resolvedContactId ??= newCid;
          newContactToSave = ErpContactModel(
            id: newCid,
            contactType: widget.poOnly ? 'VENDOR' : 'CUSTOMER',
            name: cleanCustomer,
            branchName: customerBranch,
            taxId: cleanTaxId,
            address: cleanAddr,
            phone: cleanPhone,
            updatedAt: now.toUtc().toIso8601String(),
            syncStatus: 'pending',
          );
        }
      }

      final isNewStandaloneRc = baseDoc == null && docType == 'RC';
      final double resolvedPaidAmount;
      final String resolvedStatus;
      if (baseDoc == null) {
        resolvedPaidAmount = isNewStandaloneRc ? totals.grandTotal : 0.0;
        resolvedStatus = (isNewStandaloneRc || docType == 'WR') ? 'COMPLETED' : 'PENDING';
      } else if (baseDoc.status == 'CANCELLED') {
        resolvedPaidAmount = baseDoc.paidAmount;
        resolvedStatus = 'CANCELLED';
      } else if (docType == 'RC') {
        resolvedPaidAmount = totals.grandTotal;
        resolvedStatus = 'COMPLETED';
      } else if (docType == 'BL' || docType == 'TIV' || docType == 'INV') {
        resolvedPaidAmount = baseDoc.paidAmount;
        if (resolvedPaidAmount > 0.001) {
          resolvedStatus = resolvedPaidAmount >= totals.grandTotal - 0.01
              ? 'COMPLETED'
              : 'PARTIAL';
        } else {
          // Preserve PARTIAL on BL/INV converted to TIV (matching Web PATCH /documents/[id])
          resolvedStatus = baseDoc.status;
        }
      } else {
        resolvedPaidAmount = nonFinancial ? 0.0 : baseDoc.paidAmount;
        resolvedStatus = baseDoc.status;
      }

      final doc = ErpDocumentModel(
        id: baseDoc?.id ?? db.generateLocalId('doc'),
        docType: docType,
        docNumber: docNumber,
        status: resolvedStatus,
        issueDate: isoDate,
        dueDate: cleanDueDate.isNotEmpty
            ? cleanDueDate
            : (docType == 'WR'
                ? addYearsToIsoDate(isoDate, kDefaultWrYears)
                : (baseDoc?.dueDate ?? '')),
        referenceNo: cleanReferenceNo,
        parentDocId: baseDoc?.parentDocId,
        rootQtId: baseDoc?.rootQtId,
        projectId: resolvedProjectId,
        contactId: resolvedContactId,
        customerName: cleanCustomer,
        customerTaxId: cleanTaxId,
        customerBranch: customerBranch,
        customerAddress: cleanAddr,
        customerPhone: cleanPhone,
        projectName: cleanProjectName,
        installmentNo: nonFinancial ? null : baseDoc?.installmentNo,
        installmentTotal: nonFinancial ? null : baseDoc?.installmentTotal,
        installmentLabel: cleanInstallmentLabel.isNotEmpty
            ? cleanInstallmentLabel
            : (docType == 'HO'
                ? kDefaultHoLabel
                : (docType == 'WR'
                    ? kDefaultWrLabel
                    : (baseDoc?.installmentLabel ?? ''))),
        installmentPercent: nonFinancial ? null : baseDoc?.installmentPercent,
        vatMode: vatMode,
        vatRate: vatRate,
        discountType: discountType,
        discountValue: effectiveDiscount,
        discountAmount: totals.discountAmount,
        subtotal: totals.subtotal,
        priceBeforeVat: totals.priceBeforeVat,
        vatAmount: totals.vatAmount,
        grandTotal: totals.grandTotal,
        whtEnabled: whtEnabled,
        whtRate: whtRate,
        whtAmount: totals.whtAmount,
        netPayable: totals.netPayable,
        paidAmount: resolvedPaidAmount,
        bahtText: nonFinancial ? '' : totals.bahtText,
        notes: cleanNotes,
        paymentTerms: widget.poOnly ? (baseDoc?.paymentTerms ?? '') : cleanPaymentTerms,
        internalRemark: baseDoc?.internalRemark ?? '',
        showStamp: showStamp,
        customerSignature: baseDoc?.customerSignature ?? '',
        customerSignedName: baseDoc?.customerSignedName ?? '',
        customerSignedAt: baseDoc?.customerSignedAt ?? '',
        delivererSignature: baseDoc?.delivererSignature ?? '',
        delivererSignedName: baseDoc?.delivererSignedName ?? '',
        delivererSignedAt: baseDoc?.delivererSignedAt ?? '',
        items: List.generate(
          lineSnapshots.length,
          (i) => ErpDocLineModel(
            itemCode: lineSnapshots[i].itemCode.isNotEmpty
                ? lineSnapshots[i].itemCode
                : (i + 1).toString().padLeft(2, '0'),
            description: lineSnapshots[i].description,
            subText: lineSnapshots[i].subText,
            imageUrl: lineSnapshots[i].imageUrl,
            quantity: lineSnapshots[i].quantity,
            unit: lineSnapshots[i].unit,
            unitPrice: nonFinancial ? 0.0 : lineSnapshots[i].unitPrice,
            discount: nonFinancial ? 0.0 : lineSnapshots[i].discount,
            lineTotal: nonFinancial ? 0.0 : totals.itemTotals[i],
          ),
        ),
        updatedAt: now.toUtc().toIso8601String(),
        syncStatus: 'pending',
      );
      await db.upsertErpDocumentWithOptionalContact(doc, newContactToSave);
      if (!mounted) return;
      CloudSyncService.instance.syncNow();
      if (ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _errorText = 'บันทึกเอกสารไม่สำเร็จ: $e';
        });
      }
    }
  }

  Widget _buildFlowTotalsCard(ErpDocTotals previewTotals) {
    final vatEnabled = _vatMode != 'NO_VAT';
    final whtRates = _availableWhtRates();
    final selectedWhtRate = whtRates.firstWhere(
      (r) => (r - _whtRate).abs() < 1e-6,
      orElse: () => whtRates.first,
    );

    return Container(
      key: const ValueKey('flow_totals_card'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: ToolkitColors.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. รวมเป็นเงิน
          Row(
            children: [
              const Expanded(
                child: Text(
                  'รวมเป็นเงิน',
                  style: TextStyle(fontSize: 13, color: ToolkitColors.slateBody),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '฿${_moneyFmt.format(previewTotals.subtotal)}',
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: ToolkitColors.slateDark,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // 2. ส่วนลด + compact numeric TextField + % / ฿ toggle chip
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const Text(
                      'ส่วนลด',
                      style: TextStyle(fontSize: 13, color: ToolkitColors.slateBody),
                    ),
                    SizedBox(
                      width: 68,
                      child: TextField(
                        key: const ValueKey('flow_discount_field'),
                        controller: _discountCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        textAlign: TextAlign.right,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: ToolkitColors.slateDark,
                        ),
                        onChanged: (v) {
                          final parsed = _parseNum(v);
                          setState(() {
                            _discountValue = (parsed == null || parsed < 0) ? 0.0 : parsed;
                          });
                        },
                        decoration: InputDecoration(
                          hintText: '0.00',
                          hintStyle: const TextStyle(
                            fontSize: 12.5,
                            color: ToolkitColors.slateMuted,
                          ),
                          isDense: true,
                          filled: true,
                          fillColor: Colors.white,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 6,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(6),
                            borderSide: const BorderSide(color: ToolkitColors.cardBorder),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(6),
                            borderSide: const BorderSide(color: ToolkitColors.cardBorder),
                          ),
                        ),
                      ),
                    ),
                    InkWell(
                      key: const ValueKey('flow_discount_type_chip'),
                      borderRadius: BorderRadius.circular(6),
                      onTap: _saving
                          ? null
                          : () {
                              setState(() {
                                _discountType =
                                    _discountType == 'PERCENT' ? 'AMOUNT' : 'PERCENT';
                              });
                            },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                        decoration: BoxDecoration(
                          color: ToolkitColors.softBlueBg,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: const Color(0xFF93C5FD)),
                        ),
                        child: Text(
                          _discountType == 'PERCENT' ? '%' : '฿',
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: ToolkitColors.royalBlue,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '฿${_moneyFmt.format(previewTotals.discountAmount)}',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: previewTotals.discountAmount > 0
                      ? ToolkitColors.royalBlue
                      : ToolkitColors.slateMuted,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // 3. จำนวนเงินหลังหักส่วนลด
          Row(
            children: [
              const Expanded(
                child: Text(
                  'จำนวนเงินหลังหักส่วนลด',
                  style: TextStyle(fontSize: 13, color: ToolkitColors.slateBody),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '฿${_moneyFmt.format(previewTotals.afterDiscount)}',
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: ToolkitColors.slateDark,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),

          // 4. ภาษีมูลค่าเพิ่ม 7% + Switch.adaptive
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 2,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'ภาษีมูลค่าเพิ่ม ${_fmtRate(_vatRate)}%',
                      style: const TextStyle(
                        fontSize: 13,
                        color: ToolkitColors.slateBody,
                      ),
                    ),
                    SizedBox(
                      height: 30,
                      child: FittedBox(
                        fit: BoxFit.contain,
                        child: Switch.adaptive(
                          key: const ValueKey('flow_vat_switch'),
                          value: vatEnabled,
                          activeTrackColor: ToolkitColors.royalBlue,
                          onChanged: _saving
                              ? null
                              : (on) {
                                  setState(() {
                                    _vatMode = on ? _lastActiveVatMode : 'NO_VAT';
                                  });
                                },
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '฿${_moneyFmt.format(previewTotals.vatAmount)}',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: vatEnabled ? ToolkitColors.slateDark : ToolkitColors.slateMuted,
                ),
              ),
            ],
          ),
          if (vatEnabled) ...[
            const SizedBox(height: 4),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                ChoiceChip(
                  key: const ValueKey('flow_vat_exclude_chip'),
                  label: const Text('ไม่รวมภาษี', style: TextStyle(fontSize: 11.5)),
                  selected: _vatMode == 'EXCLUDE_VAT',
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  onSelected: _saving
                      ? null
                      : (_) {
                          setState(() {
                            _vatMode = 'EXCLUDE_VAT';
                            _lastActiveVatMode = 'EXCLUDE_VAT';
                          });
                        },
                ),
                ChoiceChip(
                  key: const ValueKey('flow_vat_include_chip'),
                  label: const Text('รวมภาษีแล้ว', style: TextStyle(fontSize: 11.5)),
                  selected: _vatMode == 'INCLUDE_VAT',
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  onSelected: _saving
                      ? null
                      : (_) {
                          setState(() {
                            _vatMode = 'INCLUDE_VAT';
                            _lastActiveVatMode = 'INCLUDE_VAT';
                          });
                        },
                ),
              ],
            ),
            if (_vatMode == 'INCLUDE_VAT') ...[
              const SizedBox(height: 4),
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'มูลค่าก่อนภาษีมูลค่าเพิ่ม',
                      style: TextStyle(fontSize: 12, color: ToolkitColors.slateMuted),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '฿${_moneyFmt.format(previewTotals.priceBeforeVat)}',
                    style: const TextStyle(fontSize: 12.5, color: ToolkitColors.slateMuted),
                  ),
                ],
              ),
            ],
          ],
          const SizedBox(height: 8),

          // 5. รวมทั้งสิ้น (bold blue)
          Row(
            children: [
              const Expanded(
                child: Text(
                  'รวมทั้งสิ้น',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: ToolkitColors.royalBlue,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '฿${_moneyFmt.format(previewTotals.grandTotal)}',
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: ToolkitColors.royalBlue,
                ),
              ),
            ],
          ),

          const Divider(height: 18, color: ToolkitColors.cardBorder),

          // 6. หัก ณ ที่จ่าย + Switch.adaptive + compact rate DropdownButton<double>
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 2,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const Text(
                      'หัก ณ ที่จ่าย',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: ToolkitColors.slateDark,
                      ),
                    ),
                    SizedBox(
                      height: 30,
                      child: FittedBox(
                        fit: BoxFit.contain,
                        child: Switch.adaptive(
                          key: const ValueKey('flow_wht_switch'),
                          value: _whtEnabled,
                          activeTrackColor: ToolkitColors.royalBlue,
                          onChanged: _saving
                              ? null
                              : (v) => setState(() => _whtEnabled = v),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                constraints: const BoxConstraints(minHeight: 34),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: _whtEnabled
                        ? ToolkitColors.royalBlue
                        : ToolkitColors.cardBorder,
                  ),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<double>(
                    key: const ValueKey('flow_wht_rate_dropdown'),
                    value: selectedWhtRate,
                    isDense: true,
                    icon: Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 18,
                      color: _whtEnabled
                          ? ToolkitColors.slateDark
                          : ToolkitColors.slateMuted,
                    ),
                    style: TextStyle(
                      fontFamily: 'Sarabun',
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: _whtEnabled
                          ? ToolkitColors.slateDark
                          : ToolkitColors.slateMuted,
                    ),
                    items: whtRates
                        .map(
                          (r) => DropdownMenuItem<double>(
                            value: r,
                            child: Text('${_fmtRate(r)}%'),
                          ),
                        )
                        .toList(),
                    onChanged: _saving
                        ? null
                        : (v) {
                            if (v == null) return;
                            setState(() {
                              _whtRate = v;
                              _whtEnabled = true;
                            });
                          },
                  ),
                ),
              ),
            ],
          ),

          if (_whtEnabled) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'ภาษีหัก ณ ที่จ่าย ${_fmtRate(_whtRate)}%',
                    style: const TextStyle(
                      fontSize: 13,
                      color: ToolkitColors.slateBody,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '฿${_moneyFmt.format(previewTotals.whtAmount)}',
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: ToolkitColors.slateDark,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'ยอดชำระ',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: ToolkitColors.slateDark,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '฿${_moneyFmt.format(previewTotals.netPayable)}',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: ToolkitColors.successGreen,
                  ),
                ),
              ],
            ),
          ],

          const Divider(height: 18, color: ToolkitColors.cardBorder),

          // 7. ลายเซ็นอิเล็กทรอนิกส์และตรายาง + Switch.adaptive
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              const Expanded(
                child: Text(
                  'ลายเซ็นอิเล็กทรอนิกส์และตรายาง',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: ToolkitColors.slateDark,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                height: 30,
                child: FittedBox(
                  fit: BoxFit.contain,
                  child: Switch.adaptive(
                    key: const ValueKey('flow_show_stamp_switch'),
                    value: _showStamp,
                    activeTrackColor: ToolkitColors.royalBlue,
                    onChanged:
                        _saving ? null : (v) => setState(() => _showStamp = v),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final previewTotals = ErpCalc.calculateDocumentTotals(
      items: _lines
          .map((l) => (
                quantity: _parseLineQty(l.qtyCtrl.text),
                unitPrice: _parseLinePrice(l.priceCtrl.text),
                discount: l.discount,
              ))
          .toList(),
      vatMode: _vatMode,
      vatRate: _vatRate,
      discountType: _discountType,
      discountValue: _discountValue,
      whtEnabled: _whtEnabled,
      whtRate: _whtRate,
    );

    return PopScope(
      canPop: !_saving,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          16,
          16,
          MediaQuery.of(context).viewInsets.bottom + 20,
        ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    widget.existing != null
                        ? 'แก้ไขเอกสาร ${widget.existing!.docNumber}'
                        : widget.duplicateFrom != null
                            ? 'สร้างซ้ำ / คัดลอกจาก ${widget.duplicateFrom!.docNumber}'
                            : (widget.poOnly ? 'สร้างใบสั่งซื้อ (PO)' : 'สร้างเอกสารขายใหม่'),
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                ),
                IconButton(
                  tooltip: 'ปิด',
                  onPressed: _saving ? null : () => Navigator.pop(context, false),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (!widget.poOnly && widget.existing == null) ...[
              DropdownButtonFormField<String>(
                key: const ValueKey('erp_doc_type_dropdown'),
                initialValue: _salesDocTypes.contains(_docType) ? _docType : 'QT',
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'ประเภทเอกสาร',
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(value: 'QT', child: Text('QT — ใบเสนอราคา', overflow: TextOverflow.ellipsis)),
                  DropdownMenuItem(value: 'BL', child: Text('BL — ใบวางบิล / แจ้งหนี้', overflow: TextOverflow.ellipsis)),
                  DropdownMenuItem(value: 'TIV', child: Text('TIV — ใบกำกับภาษี', overflow: TextOverflow.ellipsis)),
                  DropdownMenuItem(value: 'RC', child: Text('RC — ใบเสร็จรับเงิน', overflow: TextOverflow.ellipsis)),
                  DropdownMenuItem(value: 'HO', child: Text('HO — ใบส่งมอบงาน', overflow: TextOverflow.ellipsis)),
                  DropdownMenuItem(value: 'WR', child: Text('WR — ใบรับประกันผลงาน', overflow: TextOverflow.ellipsis)),
                  DropdownMenuItem(value: 'CN', child: Text('CN — ใบลดหนี้', overflow: TextOverflow.ellipsis)),
                  DropdownMenuItem(value: 'DN', child: Text('DN — ใบเพิ่มหนี้', overflow: TextOverflow.ellipsis)),
                ],
                onChanged: _saving
                    ? null
                    : (v) {
                        final next = v ?? 'QT';
                        final prev = _docType;
                        setState(() {
                          _docType = next;
                          final todayIso = DateFormat('yyyy-MM-dd').format(DateTime.now());
                          if (next == 'HO') {
                            _dueDateCtrl.text = '';
                            _installmentLabelCtrl.text = kDefaultHoLabel;
                            _paymentTermsCtrl.text = kDefaultHoTerms;
                            _notesCtrl.text = kDefaultHoNotes;
                          } else if (next == 'WR') {
                            _dueDateCtrl.text = addYearsToIsoDate(todayIso, kDefaultWrYears);
                            _installmentLabelCtrl.text = kDefaultWrLabel;
                            _paymentTermsCtrl.text = kDefaultWrTerms;
                            _notesCtrl.text = kDefaultWrNotes;
                          } else if (isNonFinancialErpDocType(prev)) {
                            _dueDateCtrl.text = '';
                            _installmentLabelCtrl.text = '';
                            _paymentTermsCtrl.text =
                                ShopSelectionDefaults.defaultQuotationPaymentTerms;
                            _notesCtrl.text = _composeOnlineQtDefaultNote(null);
                          }
                        });
                      },
              ),
              const SizedBox(height: 10),
            ],

            if (!widget.poOnly && widget.projects.isNotEmpty) ...[
              DropdownButtonFormField<int?>(
                initialValue: widget.projects.any((p) => p.id == _selectedProjectId)
                    ? _selectedProjectId
                    : null,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'ดึงรายการจากโปรเจกต์ถอดแบบ (ไม่บังคับ)',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.architecture_outlined, size: 18),
                ),
                items: [
                  const DropdownMenuItem<int?>(
                    value: null,
                    child: Text('-- กรอกรายการเอง --', overflow: TextOverflow.ellipsis),
                  ),
                  ...widget.projects.map(
                    (p) => DropdownMenuItem<int?>(
                      value: p.id,
                      child: Text(
                        '${p.name} (${p.items.length} รายการ)',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
                onChanged: _saving
                    ? null
                    : (pid) async {
                        if (_saving) return;
                        setState(() => _selectedProjectId = pid);
                        if (pid != null) {
                          final found = widget.projects.firstWhere((p) => p.id == pid);
                          await _importFromProject(found);
                        }
                      },
              ),
              const SizedBox(height: 10),
            ],

            if (widget.contacts.isNotEmpty) ...[
              DropdownButtonFormField<String?>(
                initialValue: null,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'เลือกลูกค้า/คู่ค้าที่บันทึกไว้ (เติมอัตโนมัติ)',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.contacts_outlined, size: 18),
                ),
                items: [
                  const DropdownMenuItem<String?>(
                    value: null,
                    child: Text('-- พิมพ์ชื่อลูกค้าใหม่ด้านล่าง --', overflow: TextOverflow.ellipsis),
                  ),
                  ...widget.contacts.map(
                    (c) => DropdownMenuItem<String?>(
                      value: c.id,
                      child: Text(c.name, overflow: TextOverflow.ellipsis),
                    ),
                  ),
                ],
                onChanged: _saving
                    ? null
                    : (cid) {
                        if (cid == null) {
                          setState(() {
                            _contactId = null;
                            _pickedContactName = null;
                          });
                          return;
                        }
                        final c = widget.contacts.firstWhere((e) => e.id == cid);
                        setState(() {
                          _contactId = c.id;
                          _pickedContactName = c.name;
                          _customerBranch = c.branchName.trim().isNotEmpty
                              ? c.branchName.trim()
                              : 'สำนักงานใหญ่';
                          _customerCtrl.text = c.name;
                          _taxCtrl.text = c.taxId;
                          _addrCtrl.text = c.address;
                          _phoneCtrl.text = c.phone;
                          _autoSaveContact = false;
                        });
                      },
              ),
              const SizedBox(height: 10),
            ],

            TextField(
              controller: _customerCtrl,
              onChanged: (val) {
                if (_contactId != null &&
                    _pickedContactName != null &&
                    val.trim() != _pickedContactName!.trim()) {
                  setState(() {
                    _contactId = null;
                    _pickedContactName = null;
                    _customerBranch = 'สำนักงานใหญ่';
                  });
                }
              },
              decoration: InputDecoration(
                labelText: widget.poOnly ? 'ชื่อผู้ขาย / ผู้รับเหมา *' : 'ชื่อลูกค้า / บริษัท *',
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('erp_doc_tax_id_field'),
                    controller: _taxCtrl,
                    keyboardType: TextInputType.number,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => _lookupDocCustomerByTaxId(),
                    decoration: const InputDecoration(
                      labelText: 'เลขผู้เสียภาษี (13 หลัก)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  key: const ValueKey('erp_doc_tax_lookup_btn'),
                  style: FilledButton.styleFrom(
                    backgroundColor: ToolkitColors.royalBlue,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 15,
                    ),
                  ),
                  onPressed: (_saving || _lookingUpTaxId)
                      ? null
                      : _lookupDocCustomerByTaxId,
                  icon: _lookingUpTaxId
                      ? const SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.search_rounded, size: 18),
                  label: Text(_lookingUpTaxId ? 'ค้นหา...' : 'ค้นหาบริษัท'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _phoneCtrl,
              decoration: const InputDecoration(
                labelText: 'เบอร์โทร / ผู้ติดต่อ',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _addrCtrl,
              decoration: const InputDecoration(
                labelText: 'ที่อยู่ลูกค้า / หน่วยงาน',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _projectNameCtrl,
              decoration: const InputDecoration(
                labelText: 'ชื่อโครงการ / หน้างาน',
                border: OutlineInputBorder(),
              ),
            ),
            if (widget.existing == null)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                value: _autoSaveContact,
                onChanged: _saving
                    ? null
                    : (v) => setState(() => _autoSaveContact = v ?? false),
                title: const Text(
                  'บันทึกชื่อลูกค้านี้ลงสมุดรายชื่ออัตโนมัติ (แบบ FlowAccount)',
                  style: TextStyle(fontSize: 12.5),
                ),
              ),
            const Divider(height: 18),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    'รายการสินค้า/งาน (${_lines.length} รายการ)',
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                TextButton.icon(
                  onPressed:
                      _saving ? null : () => setState(() => _lines.add(_EditableDocLine())),
                  icon: const Icon(Icons.add_circle_outline, size: 16),
                  label: const Text('เพิ่มรายการ'),
                ),
              ],
            ),
            ...List.generate(_lines.length, (i) {
              final l = _lines[i];
              return Container(
                key: ValueKey(l),
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: ToolkitColors.cardBorder),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        if (l.imageUrl.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: AluproThumbnail(
                              assetPath: l.imageUrl,
                              width: 42,
                              height: 42,
                              borderRadius: 6,
                              padding: const EdgeInsets.all(2),
                              showZoomBadge: true,
                              zoomTitle: l.descCtrl.text.trim().isNotEmpty
                                  ? l.descCtrl.text.trim()
                                  : 'รูปแบบรายการที่ ${i + 1}',
                              zoomSubtitle: l.subText.trim(),
                            ),
                          ),
                        Expanded(
                          child: TextField(
                            controller: l.descCtrl,
                            decoration: InputDecoration(
                              labelText: 'รายการที่ ${i + 1} *',
                              isDense: true,
                              border: const OutlineInputBorder(),
                            ),
                          ),
                        ),
                        if (_lines.length > 1)
                          IconButton(
                            icon: const Icon(Icons.delete_outline, color: Colors.redAccent, size: 20),
                            onPressed: _saving
                                ? null
                                : () {
                                    late _EditableDocLine removed;
                                    setState(() {
                                      removed = _lines.removeAt(i);
                                    });
                                    _disposeLinesAfterFrame([removed]);
                                  },
                          ),
                      ],
                    ),
                    if (l.subText.trim().isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 5),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                              color: ToolkitColors.cardBorder.withValues(alpha: 0.7)),
                        ),
                        child: Text(
                          l.subText.trim(),
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: ToolkitColors.slateMuted,
                            height: 1.35,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: l.qtyCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            onChanged: (_) => setState(() {}),
                            decoration: const InputDecoration(
                              labelText: 'จำนวน',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: TextField(
                            controller: l.unitCtrl,
                            decoration: const InputDecoration(
                              labelText: 'หน่วย',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        if (!isNonFinancialErpDocType(_docType)) ...[
                          const SizedBox(width: 6),
                          Expanded(
                            flex: 2,
                            child: TextField(
                              controller: l.priceCtrl,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              onChanged: (_) => setState(() {}),
                              decoration: const InputDecoration(
                                labelText: 'ราคา/หน่วย (฿)',
                                isDense: true,
                                border: OutlineInputBorder(),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              );
            }),
            const SizedBox(height: 6),
            if (isNonFinancialErpDocType(_docType)) ...[
              TextField(
                key: const ValueKey('erp_doc_installment_label_field'),
                controller: _installmentLabelCtrl,
                decoration: InputDecoration(
                  labelText: _docType == 'HO'
                      ? 'สถานะการส่งมอบ / งวดงาน'
                      : 'ระยะเวลารับประกัน (เช่น รับประกันผลงาน 5 ปี)',
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              if (_docType == 'WR') ...[
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [1, 2, 3, 5].map((yr) {
                    return ActionChip(
                      key: ValueKey('erp_doc_wr_preset_$yr'),
                      label: Text('+$yr ปี'),
                      onPressed: _saving
                          ? null
                          : () {
                              final baseIso = widget.existing?.issueDate ??
                                  DateFormat('yyyy-MM-dd').format(DateTime.now());
                              setState(() {
                                _dueDateCtrl.text = addYearsToIsoDate(baseIso, yr);
                                _installmentLabelCtrl.text = 'รับประกันผลงาน $yr ปี';
                              });
                            },
                    );
                  }).toList(),
                ),
                const SizedBox(height: 8),
              ],
              TextField(
                key: const ValueKey('erp_doc_due_date_field'),
                controller: _dueDateCtrl,
                decoration: InputDecoration(
                  labelText: _docType == 'WR'
                      ? 'วันสิ้นสุดการรับประกัน (YYYY-MM-DD)'
                      : 'วันที่ตรวจรับ (YYYY-MM-DD ถ้ามี)',
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const ValueKey('erp_doc_reference_no_field'),
                controller: _referenceNoCtrl,
                decoration: const InputDecoration(
                  labelText: 'เลขที่เอกสารอ้างอิง (เช่น QT2026120001)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
            ],
            if (!widget.poOnly) ...[
              TextField(
                key: const ValueKey('erp_doc_payment_terms_field'),
                controller: _paymentTermsCtrl,
                maxLines: isNonFinancialErpDocType(_docType) ? 4 : 2,
                decoration: InputDecoration(
                  labelText: _docType == 'HO'
                      ? 'คำรับรองการตรวจรับและส่งมอบงาน'
                      : _docType == 'WR'
                          ? 'ขอบเขตและเงื่อนไขการรับประกันผลงาน'
                          : 'เงื่อนไขการชำระเงิน',
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
            ],
            TextField(
              key: const ValueKey('erp_doc_notes_field'),
              controller: _notesCtrl,
              maxLines: 2,
              decoration: InputDecoration(
                labelText: widget.poOnly
                    ? 'หมายเหตุ / เงื่อนไขชำระเงิน'
                    : _docType == 'HO'
                        ? 'หมายเหตุการส่งมอบ / รายการแก้ไขเพิ่มเติม'
                        : _docType == 'WR'
                            ? 'ช่องทางแจ้งเคลม / หมายเหตุใบรับประกัน'
                            : 'หมายเหตุ / ระยะเวลาติดตั้ง / การรับประกัน',
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            if (isNonFinancialErpDocType(_docType))
              Container(
                key: const ValueKey('erp_doc_non_financial_summary'),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: _docType == 'HO'
                      ? const Color(0xFFECFEFF)
                      : const Color(0xFFEEF2FF),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: _docType == 'HO'
                        ? const Color(0xFF67E8F9)
                        : const Color(0xFFA5B4FC),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      _docType == 'HO'
                          ? 'ใบส่งมอบงาน — ไม่แสดงราคาเงินและ VAT บนใบ PDF / ลิงก์แชร์'
                          : 'ใบรับประกันผลงาน — แสดงระยะเวลาคุ้มครองและเงื่อนไขรับประกันบนใบ PDF / ลิงก์แชร์',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: _docType == 'HO'
                            ? const Color(0xFF155E75)
                            : const Color(0xFF3730A3),
                      ),
                    ),
                    const SizedBox(height: 6),
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      value: _showStamp,
                      onChanged: _saving
                          ? null
                          : (v) => setState(() => _showStamp = v),
                      title: const Text(
                        'แสดงตราประทับและลายเซ็นอิเล็กทรอนิกส์',
                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              )
            else
              _buildFlowTotalsCard(previewTotals),
            if (_errorText != null) ...[
              const SizedBox(height: 8),
              Text(
                _errorText!,
                style: const TextStyle(color: Color(0xFFB91C1C), fontSize: 12.5, fontWeight: FontWeight.w600),
              ),
            ],
            const SizedBox(height: 12),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: ToolkitColors.royalBlue,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 13),
              ),
              onPressed: _saving ? null : _save,
              child: Text(
                widget.existing != null
                    ? 'บันทึกการแก้ไข (ออฟไลน์ + ซิงค์คลาวด์)'
                    : 'บันทึกเอกสาร (ออฟไลน์ + ซิงค์คลาวด์)',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      ),
      ),
    );
  }
}

class _ErpRecordPaymentDialog extends StatefulWidget {
  final ErpDocumentModel doc;
  const _ErpRecordPaymentDialog({required this.doc});

  @override
  State<_ErpRecordPaymentDialog> createState() => _ErpRecordPaymentDialogState();
}

class _ErpRecordPaymentDialogState extends State<_ErpRecordPaymentDialog> {
  late final TextEditingController _amtCtrl;
  String? _errorText;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final remaining = (widget.doc.grandTotal - widget.doc.paidAmount).clamp(0.0, double.infinity);
    _amtCtrl = TextEditingController(text: remaining.toStringAsFixed(2));
  }

  @override
  void dispose() {
    _amtCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final doc = widget.doc;
    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        title: Text('บันทึกรับเงิน (${doc.docNumber})'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                doc.whtEnabled && doc.whtAmount > 0
                    ? 'ยอดรวมเอกสาร: ฿${_moneyFmt.format(doc.grandTotal)} (หัก ณ ที่จ่าย ฿${_moneyFmt.format(doc.whtAmount)} • สุทธิ ฿${_moneyFmt.format(doc.netPayable)})\nรับแล้ว: ฿${_moneyFmt.format(doc.paidAmount)}'
                    : 'ยอดรวมเอกสาร: ฿${_moneyFmt.format(doc.grandTotal)} • รับแล้ว: ฿${_moneyFmt.format(doc.paidAmount)}',
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _amtCtrl,
                enabled: !_saving,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'ยอดเงินที่รับครั้งนี้ (บาท)',
                  border: OutlineInputBorder(),
                ),
              ),
              if (_errorText != null) ...[
                const SizedBox(height: 8),
                Text(
                  _errorText!,
                  style: const TextStyle(color: Color(0xFFB91C1C), fontSize: 12.5, fontWeight: FontWeight.w600),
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
          ElevatedButton(
            onPressed: _saving
                ? null
                : () async {
                    if (doc.status == 'CANCELLED') {
                      setState(() => _errorText = 'ไม่สามารถบันทึกรับเงินสำหรับเอกสารที่ถูกยกเลิกแล้วได้');
                      return;
                    }
                    final rawAmt = _parseNum(_amtCtrl.text);
                    final amt = (rawAmt != null && rawAmt.isFinite)
                        ? ErpCalc.round2(rawAmt)
                        : 0.0;
                    if (rawAmt == null || !rawAmt.isFinite || amt < 0.01) {
                      setState(() => _errorText = 'กรุณากรอกยอดเงินตั้งแต่ 0.01 บาทขึ้นไป');
                      return;
                    }
                    final rawNewPaid = doc.paidAmount + amt;
                    if (!rawNewPaid.isFinite ||
                        !(rawNewPaid * 100.0).isFinite ||
                        rawNewPaid > ErpCalc.maxSafeBaht) {
                      setState(() => _errorText = 'ยอดเงินเกินขอบเขตที่ระบบรองรับ');
                      return;
                    }
                    setState(() {
                      _errorText = null;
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
                      if (!canOfficeNow) {
                        if (mounted) {
                          setState(() {
                            _saving = false;
                            _errorText = 'เฉพาะฝ่ายออฟฟิศ (OFFICE) หรือเจ้าของกิจการ (OWNER) เท่านั้น';
                          });
                        }
                        return;
                      }
                      final fresh = await db.getErpDocument(doc.id);
                      if (fresh == null) {
                        if (mounted) {
                          setState(() {
                            _saving = false;
                            _errorText = 'ไม่พบเอกสารนี้ในระบบแล้ว';
                          });
                        }
                        return;
                      }
                      if (fresh.status == 'CANCELLED') {
                        if (mounted) {
                          setState(() {
                            _saving = false;
                            _errorText = 'ไม่สามารถบันทึกรับเงินสำหรับเอกสารที่ถูกยกเลิกแล้วได้';
                          });
                        }
                        return;
                      }
                      if (fresh.status == 'COMPLETED' || fresh.status == 'PAID') {
                        if (mounted) {
                          setState(() {
                            _saving = false;
                            _errorText = 'เอกสารนี้ชำระครบถ้วนแล้ว';
                          });
                        }
                        return;
                      }
                      if (fresh.docType == 'BL' || fresh.docType == 'INV' || fresh.docType == 'TIV') {
                        final allSales = await db.listErpDocuments(salesOnly: true);
                        final supersededChild = allSales
                            .where(
                              (c) =>
                                  c.parentDocId == fresh.id &&
                                  c.deletedAt == null &&
                                  c.status != 'CANCELLED' &&
                                  (fresh.docType == 'TIV'
                                      ? c.docType == 'RC'
                                      : (c.docType == 'TIV' || c.docType == 'RC')),
                            )
                            .firstOrNull;
                        if (supersededChild != null) {
                          if (mounted) {
                            setState(() {
                              _saving = false;
                              _errorText = fresh.docType == 'TIV'
                                  ? 'เอกสารนี้ถูกออกใบเสร็จรับเงิน ${supersededChild.docNumber} แล้ว กรุณายกเลิกใบเสร็จรับเงินก่อนบันทึกรับชำระ'
                                  : 'เอกสารนี้ถูกแปลงเป็น ${supersededChild.docNumber} แล้ว กรุณาบันทึกรับชำระที่เอกสารล่าสุด';
                            });
                          }
                          return;
                        }
                      }
                      if (fresh.grandTotal <= 0) {
                        if (mounted) {
                          setState(() {
                            _saving = false;
                            _errorText = 'เอกสารมียอดสุทธิ 0.00 บาท ไม่สามารถบันทึกรับเงินได้';
                          });
                        }
                        return;
                      }
                      final freshNewPaid = fresh.paidAmount + amt;
                      if (!freshNewPaid.isFinite ||
                          !(freshNewPaid * 100.0).isFinite ||
                          freshNewPaid > ErpCalc.maxSafeBaht) {
                        if (mounted) {
                          setState(() {
                            _saving = false;
                            _errorText = 'ยอดเงินเกินขอบเขตที่ระบบรองรับ';
                          });
                        }
                        return;
                      }
                      if (freshNewPaid > fresh.grandTotal + 0.01) {
                        if (mounted) {
                          setState(() {
                            _saving = false;
                            _errorText = 'ยอดชำระรวมเกินยอดสุทธิของเอกสาร';
                          });
                        }
                        return;
                      }
                      final newPaid = ErpCalc.round2(freshNewPaid);
                      final newStatus =
                          newPaid >= fresh.grandTotal - 0.01 ? 'COMPLETED' : 'PARTIAL';
                      final json = fresh.toCloudJson();
                      json['paidAmount'] = newPaid;
                      json['status'] = newStatus;
                      json['updatedAt'] = DateTime.now().toUtc().toIso8601String();
                      await db.upsertErpDocument(
                        ErpDocumentModel.fromCloudJson(json, syncStatus: 'pending'),
                      );
                      CloudSyncService.instance.syncNow();
                      if (context.mounted && ModalRoute.of(context)?.isCurrent == true) {
                        Navigator.pop(context, true);
                      }
                    } catch (e) {
                      if (mounted) {
                        setState(() {
                          _saving = false;
                          _errorText = 'บันทึกรับเงินไม่สำเร็จ: $e';
                        });
                      }
                    }
                  },
            child: const Text('บันทึกรับเงิน'),
          ),
        ],
      ),
    );
  }
}

class _ErpAddContactDialog extends StatefulWidget {
  const _ErpAddContactDialog();

  @override
  State<_ErpAddContactDialog> createState() => _ErpAddContactDialogState();
}

class _ErpAddContactDialogState extends State<_ErpAddContactDialog> {
  static const _contactTypes = ['CUSTOMER', 'VENDOR', 'BOTH'];
  final _nameCtrl = TextEditingController();
  final _taxCtrl = TextEditingController();
  final _branchCtrl = TextEditingController(text: 'สำนักงานใหญ่');
  final _contactPersonCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _addrCtrl = TextEditingController();
  final _postalCtrl = TextEditingController();
  String _type = 'CUSTOMER';
  String? _errorText;
  bool _saving = false;
  bool _lookingUpTaxId = false;

  Future<void> _lookupContactByTaxId() async {
    if (_lookingUpTaxId || _saving) return;
    final clean = ThaiTaxLookupService.sanitizeTaxId(_taxCtrl.text);
    if (!ThaiTaxLookupService.isValid13DigitTaxId(clean)) {
      setState(() {
        _errorText = 'กรุณากรอกเลขประจำตัวผู้เสียภาษีให้ครบ 13 หลักก่อนกดค้นหา';
      });
      return;
    }
    setState(() {
      _errorText = null;
      _lookingUpTaxId = true;
    });
    try {
      final res = await ThaiTaxLookupService.instance.lookupByTaxId(clean);
      if (!mounted) return;
      if (!res.ok || res.profile == null) {
        setState(() => _errorText = res.message);
        return;
      }
      final p = res.profile!;
      setState(() {
        _taxCtrl.text = p.taxId;
        _nameCtrl.text = p.companyName;
        _branchCtrl.text =
            p.branchName.isNotEmpty ? p.branchName : 'สำนักงานใหญ่';
        _addrCtrl.text = p.streetAddress;
        _postalCtrl.text = p.postalCode;
        if (p.contactPerson.isNotEmpty &&
            _contactPersonCtrl.text.trim().isEmpty) {
          _contactPersonCtrl.text = p.contactPerson;
        }
        if (p.phone.isNotEmpty && _phoneCtrl.text.trim().isEmpty) {
          _phoneCtrl.text = p.phone;
        }
        if (p.email.isNotEmpty && _emailCtrl.text.trim().isEmpty) {
          _emailCtrl.text = p.email;
        }
      });
    } finally {
      if (mounted) setState(() => _lookingUpTaxId = false);
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _taxCtrl.dispose();
    _branchCtrl.dispose();
    _contactPersonCtrl.dispose();
    _phoneCtrl.dispose();
    _emailCtrl.dispose();
    _addrCtrl.dispose();
    _postalCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        title: const Text('เพิ่มลูกค้า / คู่ค้า'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DropdownButtonFormField<String>(
                initialValue: _contactTypes.contains(_type) ? _type : 'CUSTOMER',
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'ประเภทผู้ติดต่อ'),
                items: const [
                  DropdownMenuItem(value: 'CUSTOMER', child: Text('ลูกค้า', overflow: TextOverflow.ellipsis)),
                  DropdownMenuItem(value: 'VENDOR', child: Text('คู่ค้า / ผู้รับเหมา', overflow: TextOverflow.ellipsis)),
                  DropdownMenuItem(value: 'BOTH', child: Text('ทั้งสองอย่าง', overflow: TextOverflow.ellipsis)),
                ],
                onChanged: (v) => setState(() => _type = v ?? 'CUSTOMER'),
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: TextField(
                      key: const ValueKey('erp_add_contact_tax_field'),
                      controller: _taxCtrl,
                      keyboardType: TextInputType.number,
                      onSubmitted: (_) => _lookupContactByTaxId(),
                      decoration: const InputDecoration(
                        labelText: 'เลขผู้เสียภาษี (13 หลัก)',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.tonalIcon(
                    key: const ValueKey('erp_add_contact_tax_lookup_btn'),
                    onPressed: (_saving || _lookingUpTaxId)
                        ? null
                        : _lookupContactByTaxId,
                    icon: _lookingUpTaxId
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.search_rounded, size: 16),
                    label: Text(_lookingUpTaxId ? 'ค้นหา...' : 'ค้นหา'),
                  ),
                ],
              ),
              TextField(
                controller: _nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'ชื่อบริษัท / ชื่อ-นามสกุล *',
                ),
              ),
              TextField(
                controller: _addrCtrl,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'ที่อยู่'),
              ),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _postalCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'รหัสไปรษณีย์',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _branchCtrl,
                      decoration: const InputDecoration(
                        labelText: 'ชื่อ/รหัสสาขา',
                      ),
                    ),
                  ),
                ],
              ),
              TextField(
                controller: _contactPersonCtrl,
                decoration: const InputDecoration(labelText: 'ชื่อผู้ติดต่อ'),
              ),
              TextField(
                controller: _phoneCtrl,
                decoration: const InputDecoration(labelText: 'เบอร์มือถือ / โทรศัพท์'),
              ),
              TextField(
                controller: _emailCtrl,
                decoration: const InputDecoration(labelText: 'อีเมล'),
              ),
              if (_errorText != null) ...[
                const SizedBox(height: 8),
                Text(
                  _errorText!,
                  style: const TextStyle(color: Color(0xFFB91C1C), fontSize: 12.5, fontWeight: FontWeight.w600),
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
          ElevatedButton(
            onPressed: _saving
                ? null
                : () async {
                    if (_nameCtrl.text.trim().isEmpty) {
                      setState(() => _errorText = 'กรุณากรอกชื่อลูกค้า / คู่ค้า');
                      return;
                    }
                    setState(() {
                      _errorText = null;
                      _saving = true;
                    });
                    try {
                      final access = await AppDatabase.instance.getCloudAccessState();
                      final canOfficeNow = !access.expired &&
                          (access.session != null && access.session!.canAccessOffice);
                      if (!canOfficeNow) {
                        if (mounted) {
                          setState(() {
                            _saving = false;
                            _errorText = 'เฉพาะฝ่ายออฟฟิศ (OFFICE) หรือเจ้าของกิจการ (OWNER) เท่านั้น';
                          });
                        }
                        return;
                      }
                      final cleanStreet = _addrCtrl.text.trim();
                      final cleanZip = _postalCtrl.text.trim();
                      final fullAddr = (cleanZip.isNotEmpty &&
                              cleanStreet.isNotEmpty &&
                              !cleanStreet.endsWith(cleanZip))
                          ? '$cleanStreet $cleanZip'
                          : (cleanStreet.isNotEmpty ? cleanStreet : cleanZip);
                      await AppDatabase.instance.upsertErpContact(ErpContactModel(
                        id: AppDatabase.instance.generateLocalId('cnt'),
                        contactType: _type,
                        name: _nameCtrl.text.trim(),
                        branchName: _branchCtrl.text.trim().isNotEmpty
                            ? _branchCtrl.text.trim()
                            : 'สำนักงานใหญ่',
                        taxId: _taxCtrl.text.trim(),
                        contactName: _contactPersonCtrl.text.trim(),
                        phone: _phoneCtrl.text.trim(),
                        email: _emailCtrl.text.trim(),
                        address: fullAddr,
                        updatedAt: DateTime.now().toUtc().toIso8601String(),
                        syncStatus: 'pending',
                      ));
                      CloudSyncService.instance.syncNow();
                      if (context.mounted && ModalRoute.of(context)?.isCurrent == true) {
                        Navigator.pop(context, true);
                      }
                    } catch (e) {
                      if (mounted) {
                        setState(() {
                          _saving = false;
                          _errorText = 'บันทึกรายชื่อไม่สำเร็จ: $e';
                        });
                      }
                    }
                  },
            child: const Text('บันทึก'),
          ),
        ],
      ),
    );
  }
}
