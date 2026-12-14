import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:printing/printing.dart';
import '../data/app_database.dart';
import '../engine/erp_calc.dart';
import '../engine/thai_baht_text.dart';
import '../models/erp_models.dart';
import '../pdf/erp_payroll_pdf.dart';
import '../pdf/erp_wht_50tawi_pdf.dart';
import '../services/cloud_sync_service.dart';
import 'theme_tokens.dart';

final _money = NumberFormat('#,##0.00');
const double _monthlySsoCap = 750.0;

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

String _nextSeqCode(String prefix, Iterable<String> existingCodes, {int pad = 4}) {
  int maxSeq = 0;
  for (final code in existingCodes) {
    if (code.startsWith(prefix)) {
      final tail = code.substring(prefix.length);
      final parsed = int.tryParse(tail) ?? 0;
      if (parsed > maxSeq) maxSeq = parsed;
    }
  }
  return '$prefix${(maxSeq + 1).toString().padLeft(pad, '0')}';
}

/// Computes cumulative employee SSO already deducted in OTHER active runs of the same YYYY-MM month
/// (100% parity with Web `getPriorMonthlySsoMap` in `src/lib/erp-payroll.ts`).
Map<String, double> _computePriorMonthlySso(
  List<ErpPayrollRunModel> runs,
  String periodEnd, {
  String? excludeRunId,
}) {
  final trimmed = periodEnd.trim();
  if (trimmed.length < 7) return const {};
  final ym = trimmed.substring(0, 7);
  final map = <String, double>{};
  for (final r in runs) {
    if (excludeRunId != null && r.id == excludeRunId) continue;
    if (r.deletedAt != null && r.deletedAt!.isNotEmpty) continue;
    if (r.status.toUpperCase() == 'CANCELLED') continue;
    final rEnd = r.periodEnd.trim();
    if (rEnd.length < 7 || rEnd.substring(0, 7) != ym) continue;
    for (final it in r.items) {
      map[it.employeeId] = ErpCalc.round2((map[it.employeeId] ?? 0.0) + it.ssoEmployee);
    }
  }
  return map;
}

double _remainingMonthlySsoCap(Map<String, double> priorMap, String employeeId) {
  final prior = priorMap[employeeId] ?? 0.0;
  return math.max(0.0, ErpCalc.round2(_monthlySsoCap - prior));
}

Widget _buildAccessDeniedView({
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

Widget _buildLoadErrorView({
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

class ErpPayrollScreen extends StatefulWidget {
  const ErpPayrollScreen({super.key});

  @override
  State<ErpPayrollScreen> createState() => _ErpPayrollScreenState();
}

class _ErpPayrollScreenState extends State<ErpPayrollScreen> {
  List<ErpPayrollRunModel> _runs = [];
  List<ErpEmployeeModel> _employees = [];
  CloudSession? _session;
  bool _sessionLoaded = false;
  bool _sessionExpired = false;
  bool _sessionFailed = false;
  bool _loading = true;
  String? _loadError;
  bool _exportingPdf = false;
  bool _openingDialog = false;
  late CloudSyncState _lastSyncState;

  bool get _canPayroll =>
      _sessionLoaded &&
      !_sessionFailed &&
      !_sessionExpired &&
      (_session != null && _session!.canAccessPayroll);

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
    List<ErpPayrollRunModel> nextRuns = _runs;
    List<ErpEmployeeModel> nextEmployees = _employees;
    String? nextError;
    try {
      final db = AppDatabase.instance;
      final sessionFuture = db.getCloudAccessState().then<({CloudSession? value, bool expired, Object? error})>(
            (a) => (value: a.session, expired: a.expired, error: null),
            onError: (Object e) => (value: null, expired: false, error: e),
          );
      final runsFuture =
          db.listErpPayrollRuns().then<({List<ErpPayrollRunModel>? value, Object? error})>(
                (list) => (value: list, error: null),
                onError: (Object e) => (value: null, error: e),
              );
      final empsFuture =
          db.listErpEmployees().then<({List<ErpEmployeeModel>? value, Object? error})>(
                (list) => (value: list, error: null),
                onError: (Object e) => (value: null, error: e),
              );
      final sessionRes = await sessionFuture;
      final runsRes = await runsFuture;
      final empsRes = await empsFuture;
      if (sessionRes.error != null) {
        nextSession = null;
        nextSessionExpired = false;
        nextSessionFailed = true;
        nextRuns = const <ErpPayrollRunModel>[];
        nextEmployees = const <ErpEmployeeModel>[];
        nextError = 'ตรวจสอบสิทธิ์การเข้าถึงไม่สำเร็จ: ${sessionRes.error}';
      } else {
        nextSession = sessionRes.value;
        nextSessionExpired = sessionRes.expired;
        final canPayroll =
            !nextSessionExpired && (nextSession != null && nextSession.canAccessPayroll);
        if (!canPayroll) {
          nextRuns = const <ErpPayrollRunModel>[];
          nextEmployees = const <ErpEmployeeModel>[];
        } else if (runsRes.error != null || empsRes.error != null) {
          nextError = 'โหลดข้อมูลค่าแรงไม่สำเร็จ: ${runsRes.error ?? empsRes.error}';
        } else {
          nextRuns = runsRes.value ?? const <ErpPayrollRunModel>[];
          nextEmployees = empsRes.value ?? const <ErpEmployeeModel>[];
        }
      }
    } catch (e) {
      nextError = 'โหลดข้อมูลค่าแรงไม่สำเร็จ: $e';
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
            _runs = nextRuns;
            _employees = nextEmployees;
          }
        });
      }
    }
  }

  Future<void> _addOrEditEmployee({ErpEmployeeModel? existing}) async {
    if (!_canPayroll || _openingDialog) return;
    setState(() => _openingDialog = true);
    try {
      final db = AppDatabase.instance;
      bool canPayrollNow = false;
      try {
        final access = await db.getCloudAccessState();
        canPayrollNow = !access.expired &&
            (access.session != null && access.session!.canAccessPayroll);
      } catch (_) {
        canPayrollNow = false;
      }
      if (!mounted) return;
      if (!canPayrollNow || !_canPayroll) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('เฉพาะเจ้าของกิจการหรือบัญชีที่ได้รับสิทธิ์ค่าแรงเท่านั้น'),
          ),
        );
        return;
      }
      String defaultCode = existing?.empCode ?? '001';
      if (existing == null) {
        final allEmps = await db.listErpEmployees(includeDeleted: true);
        if (!mounted || !_canPayroll) return;
        int maxSeq = 0;
        for (final e in allEmps) {
          final parsed = int.tryParse(e.empCode.trim()) ?? 0;
          if (parsed > maxSeq) maxSeq = parsed;
        }
        defaultCode = (maxSeq + 1).toString().padLeft(3, '0');
      }
      if (!mounted) return;

      final ok = await showDialog<bool>(
        context: context,
        builder: (_) => _ErpEmployeeDialog(
          existing: existing,
          defaultEmpCode: defaultCode,
        ),
      );
      if (ok == true && mounted) await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('ไม่สามารถเปิดฟอร์มรายชื่อช่างได้: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _openingDialog = false);
    }
  }

  Future<void> _createBiWeeklyPayrollRun() async {
    if (!_canPayroll) return;
    final createdRun = await showDialog<ErpPayrollRunModel?>(
      context: context,
      builder: (_) => _ErpCreatePayrollRunDialog(employees: _employees),
    );
    if (createdRun != null && mounted) {
      await _load();
      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => ErpPayrollRunEditorScreen(run: createdRun)),
      );
      await _load();
    }
  }

  Future<void> _deletePayrollRun(ErpPayrollRunModel run) async {
    if (!_canPayroll) return;
    final isPaid = run.status == 'PAID';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ลบรอบจ่ายค่าแรงนี้?'),
        content: Text(
          '${run.title}\n(${run.runCode} • ${run.items.length} คน • สุทธิ ฿${_money.format(run.totalNetPay)})\n\n'
          '${isPaid ? 'คำเตือน: รอบนี้ยืนยันจ่ายแล้ว ต้องการลบออกจากระบบ (ทั้งในแอปและบนเว็บ) ใช่หรือไม่?' : 'รอบนี้จะถูกลบออกจากทั้งในแอปและบนเว็บอัตโนมัติเมื่อซิงค์'}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('ยกเลิก'),
          ),
          FilledButton.icon(
            key: const ValueKey('payroll_delete_confirm_btn'),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.delete_outline_rounded, size: 18),
            label: const Text('ยืนยันลบ'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      final db = AppDatabase.instance;
      final access = await db.getCloudAccessState();
      final canPayrollNow =
          !access.expired && (access.session != null && access.session!.canAccessPayroll);
      if (!canPayrollNow) {
        if (mounted && ScaffoldMessenger.maybeOf(context) != null) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('เฉพาะเจ้าของกิจการหรือบัญชีที่ได้รับสิทธิ์ค่าแรงเท่านั้น'),
            ),
          );
        }
        return;
      }
      final fresh = await db.getErpPayrollRun(run.id) ?? run;
      final nowIso = DateTime.now().toUtc().toIso8601String();
      final tombstoneJson = fresh.toJson()
        ..['deletedAt'] = nowIso
        ..['updatedAt'] = nowIso;
      await db.upsertErpPayrollRun(
        ErpPayrollRunModel.fromCloudJson(tombstoneJson, syncStatus: 'pending'),
      );
      CloudSyncService.instance.syncNow();
      await _load();
      if (mounted && ScaffoldMessenger.maybeOf(context) != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('ลบรอบจ่ายค่าแรง ${fresh.runCode} เรียบร้อยแล้ว')),
        );
      }
    } catch (e) {
      if (mounted && ScaffoldMessenger.maybeOf(context) != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('ลบรอบจ่ายค่าแรงไม่สำเร็จ: $e')),
        );
      }
    }
  }

  Future<void> _deleteEmployee(ErpEmployeeModel emp) async {
    if (!_canPayroll) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ลบรายชื่อช่างคนนี้?'),
        content: Text(
          '${emp.fullName}${emp.nickname.isNotEmpty ? ' (${emp.nickname})' : ''} [${emp.empCode}]\n\n'
          'ต้องการลบออกจากทะเบียนช่าง (ซิงค์ลบทั้งแอปและเว็บ) ใช่หรือไม่?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('ยกเลิก'),
          ),
          FilledButton.icon(
            key: const ValueKey('payroll_emp_delete_confirm_btn'),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.delete_outline_rounded, size: 18),
            label: const Text('ยืนยันลบ'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      final db = AppDatabase.instance;
      final access = await db.getCloudAccessState();
      final canPayrollNow =
          !access.expired && (access.session != null && access.session!.canAccessPayroll);
      if (!canPayrollNow) return;
      final fresh = await db.getErpEmployee(emp.id) ?? emp;
      final nowIso = DateTime.now().toUtc().toIso8601String();
      final tombstoneJson = fresh.toCloudJson()
        ..['deletedAt'] = nowIso
        ..['updatedAt'] = nowIso;
      await db.upsertErpEmployee(
        ErpEmployeeModel.fromCloudJson(tombstoneJson, syncStatus: 'pending'),
      );
      CloudSyncService.instance.syncNow();
      await _load();
      if (mounted && ScaffoldMessenger.maybeOf(context) != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('ลบรายชื่อ "${fresh.fullName}" เรียบร้อยแล้ว')),
        );
      }
    } catch (e) {
      if (mounted && ScaffoldMessenger.maybeOf(context) != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('ลบรายชื่อไม่สำเร็จ: $e')),
        );
      }
    }
  }

  Future<void> _sharePayslips(ErpPayrollRunModel run) async {
    if (!_canPayroll || _exportingPdf) return;
    setState(() => _exportingPdf = true);
    try {
      bool canPayrollNow = false;
      try {
        final access = await AppDatabase.instance.getCloudAccessState();
        canPayrollNow = !access.expired &&
            (access.session != null && access.session!.canAccessPayroll);
      } catch (_) {
        canPayrollNow = false;
      }
      if (!canPayrollNow) {
        if (mounted && ScaffoldMessenger.maybeOf(context) != null) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('เฉพาะเจ้าของกิจการหรือบัญชีที่ได้รับสิทธิ์ค่าแรงเท่านั้น'),
            ),
          );
        }
        return;
      }
      final shop = await AppDatabase.instance.getShopInfo();
      final bytes = await ErpPayrollPdfGenerator.buildPayslips(
        run: run,
        companyName: shop.shopName.isNotEmpty
            ? shop.shopName
            : 'บริษัท อัครพลกระจกอลูมิเนียม จำกัด',
      );
      await Printing.sharePdf(bytes: bytes, filename: 'payslips-${run.runCode}.pdf');
    } catch (e) {
      if (mounted && ScaffoldMessenger.maybeOf(context) != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('สร้างหรือแชร์สลิป PDF ไม่สำเร็จ: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _exportingPdf = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_sessionLoaded) {
      return Scaffold(
        appBar: AppBar(title: const Text('ลูกน้อง & ค่าแรงครึ่งเดือน')),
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
        appBar: AppBar(title: const Text('ลูกน้อง & ค่าแรงครึ่งเดือน')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    if (_loadError != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('ลูกน้อง & ค่าแรงครึ่งเดือน')),
        body: _buildLoadErrorView(
          message: _loadError!,
          onRetry: _load,
        ),
      );
    }
    if (!_canPayroll) {
      return Scaffold(
        appBar: AppBar(title: const Text('ลูกน้อง & ค่าแรงครึ่งเดือน')),
        body: _buildAccessDeniedView(
          title: 'จำกัดสิทธิ์การเข้าถึงข้อมูลค่าแรง',
          message:
              'เมนูทะเบียนช่างและรอบจ่ายค่าแรงสงวนสิทธิ์เฉพาะเจ้าของกิจการ (OWNER) หรือบัญชีสำนักงานที่ได้รับสิทธิ์เข้าถึงค่าแรงเท่านั้น',
        ),
      );
    }

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('ลูกน้อง & ค่าแรงครึ่งเดือน'),
          bottom: const TabBar(
            tabs: [
              Tab(text: 'รอบจ่ายค่าแรง (สลิป PDF)'),
              Tab(text: 'ทะเบียนช่าง'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            // Tab 1: Payroll Runs
            Scaffold(
              floatingActionButton: FloatingActionButton.extended(
                heroTag: 'createPayrollRun',
                onPressed: _createBiWeeklyPayrollRun,
                backgroundColor: ToolkitColors.royalBlue,
                foregroundColor: Colors.white,
                icon: const Icon(Icons.add_card_rounded),
                label: const Text('สร้างรอบจ่ายครึ่งเดือน'),
              ),
              body: _runs.isEmpty
                  ? const Center(child: Text('ยังไม่มีรอบจ่ายค่าแรง — กดปุ่มสร้างรอบจ่ายครึ่งเดือนด้านล่าง'))
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(14, 14, 14, 80),
                      itemCount: _runs.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (_, idx) {
                        final r = _runs[idx];
                        return InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: () async {
                            await Navigator.push(
                              context,
                              MaterialPageRoute(builder: (_) => ErpPayrollRunEditorScreen(run: r)),
                            );
                            await _load();
                          },
                          child: Container(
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
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Expanded(
                                      child: Text(
                                        r.title,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      '฿${_money.format(r.totalNetPay)}',
                                      style: const TextStyle(fontWeight: FontWeight.w700, color: ToolkitColors.royalBlue, fontSize: 15),
                                    ),
                                  ],
                                ),
                                Text(
                                  '${r.runCode} • สถานะ: ${r.status} • ${r.items.length} คน • ปกส. ฿${_money.format(r.totalSso)}',
                                  style: const TextStyle(fontSize: 12, color: ToolkitColors.slateMuted),
                                ),
                                const SizedBox(height: 8),
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: Wrap(
                                    spacing: 8,
                                    runSpacing: 6,
                                    alignment: WrapAlignment.end,
                                    children: [
                                      OutlinedButton.icon(
                                        key: ValueKey('payroll_run_delete_${r.id}'),
                                        onPressed: () => _deletePayrollRun(r),
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor: const Color(0xFFDC2626),
                                          side: const BorderSide(color: Color(0xFFFCA5A5)),
                                        ),
                                        icon: const Icon(Icons.delete_outline_rounded, size: 16),
                                        label: const Text('ลบ', style: TextStyle(fontSize: 12)),
                                      ),
                                      OutlinedButton.icon(
                                        onPressed: () async {
                                          await Navigator.push(
                                            context,
                                            MaterialPageRoute(builder: (_) => ErpPayrollRunEditorScreen(run: r)),
                                          );
                                          await _load();
                                        },
                                        icon: const Icon(Icons.edit_calendar_outlined, size: 16),
                                        label: const Text('กรอกวันทำงาน/แก้ไข', style: TextStyle(fontSize: 12)),
                                      ),
                                      ElevatedButton.icon(
                                        onPressed: _exportingPdf ? null : () => _sharePayslips(r),
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: ToolkitColors.royalBlue,
                                          foregroundColor: Colors.white,
                                        ),
                                        icon: const Icon(Icons.picture_as_pdf_outlined, size: 16),
                                        label: const Text('สลิป PDF', style: TextStyle(fontSize: 12)),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),

            // Tab 2: Employees
            Scaffold(
              floatingActionButton: FloatingActionButton.extended(
                heroTag: 'addEmployee',
                onPressed: () => _addOrEditEmployee(),
                backgroundColor: ToolkitColors.royalBlue,
                foregroundColor: Colors.white,
                icon: const Icon(Icons.person_add_rounded),
                label: const Text('เพิ่มช่าง'),
              ),
              body: _employees.isEmpty
                  ? const Center(child: Text('ยังไม่มีรายชื่อช่าง — กดปุ่มเพิ่มช่างด้านล่าง'))
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(14, 14, 14, 80),
                      itemCount: _employees.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (_, idx) {
                        final e = _employees[idx];
                        return ListTile(
                          onTap: () => _addOrEditEmployee(existing: e),
                          tileColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                            side: const BorderSide(color: ToolkitColors.cardBorder),
                          ),
                          leading: CircleAvatar(
                            backgroundColor: ToolkitColors.royalBlue.withValues(alpha: 0.12),
                            child: Text(e.empCode, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: ToolkitColors.royalBlue)),
                          ),
                          title: Text(
                            '${e.fullName}${e.nickname.isNotEmpty ? ' (${e.nickname})' : ''}',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle: Text(
                            '฿${_money.format(e.baseWageRate)}/${e.wageType == 'DAILY' ? 'วัน' : 'เดือน'} • ${e.paymentMethod == 'TRANSFER' ? 'เงินโอน' : 'เงินสด'} • ${e.ssoEnabled ? 'ประกันสังคม 5%' : 'ไม่หัก ปกส.'}',
                            style: const TextStyle(fontSize: 12),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: 'แก้ไขข้อมูลช่าง',
                                icon: const Icon(Icons.edit_outlined, size: 18, color: ToolkitColors.slateMuted),
                                onPressed: () => _addOrEditEmployee(existing: e),
                              ),
                              IconButton(
                                key: ValueKey('payroll_emp_delete_${e.id}'),
                                tooltip: 'ลบรายชื่อช่าง',
                                icon: const Icon(Icons.delete_outline_rounded, size: 19, color: Color(0xFFDC2626)),
                                onPressed: () => _deleteEmployee(e),
                              ),
                            ],
                          ),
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

class ErpPayrollRunEditorScreen extends StatefulWidget {
  final ErpPayrollRunModel run;
  const ErpPayrollRunEditorScreen({super.key, required this.run});

  @override
  State<ErpPayrollRunEditorScreen> createState() => _ErpPayrollRunEditorScreenState();
}

class _ErpPayrollRunEditorScreenState extends State<ErpPayrollRunEditorScreen> {
  late ErpPayrollRunModel _run;
  late String _status;
  late List<ErpPayrollItemModel> _items;
  Map<String, double> _priorMonthlySso = const {};
  CloudSession? _session;
  bool _sessionLoaded = false;
  bool _sessionExpired = false;
  bool _sessionFailed = false;
  bool _loading = true;
  String? _loadError;
  bool _saving = false;
  bool _exportingPdf = false;
  bool _itemsCleared = false;
  bool _hasLocalEdits = false;
  bool _syncingEmps = false;
  late CloudSyncState _lastSyncState;

  bool get _canPayroll =>
      _sessionLoaded &&
      !_sessionFailed &&
      !_sessionExpired &&
      (_session != null && _session!.canAccessPayroll);

  @override
  void initState() {
    super.initState();
    _run = widget.run;
    _status = _run.status;
    _items = List<ErpPayrollItemModel>.from(_run.items);
    _lastSyncState = CloudSyncService.instance.state.value;
    CloudSyncService.instance.state.addListener(_onSyncStateChanged);
    _initEditor();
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
      _initEditor();
    }
  }

  Future<void> _initEditor() async {
    if (mounted && (_loadError != null || !_sessionLoaded)) {
      setState(() {
        _loading = true;
        _loadError = null;
      });
    }
    CloudSession? nextSession = _session;
    bool nextSessionExpired = false;
    bool nextSessionFailed = false;
    Map<String, double> nextPriorMap = _priorMonthlySso;
    bool clearSensitiveItems = false;
    ErpPayrollRunModel? freshRunFromDb;
    String? nextError;
    try {
      final db = AppDatabase.instance;
      final sessionFuture = db.getCloudAccessState().then<({CloudSession? value, bool expired, Object? error})>(
            (a) => (value: a.session, expired: a.expired, error: null),
            onError: (Object e) => (value: null, expired: false, error: e),
          );
      final runsFuture =
          db.listErpPayrollRuns().then<({List<ErpPayrollRunModel>? value, Object? error})>(
                (list) => (value: list, error: null),
                onError: (Object e) => (value: null, error: e),
              );
      final sessionRes = await sessionFuture;
      final runsRes = await runsFuture;
      if (sessionRes.error != null) {
        nextSession = null;
        nextSessionExpired = false;
        nextSessionFailed = true;
        clearSensitiveItems = true;
        nextPriorMap = const <String, double>{};
        nextError = 'ตรวจสอบสิทธิ์การเข้าถึงไม่สำเร็จ: ${sessionRes.error}';
      } else {
        nextSession = sessionRes.value;
        nextSessionExpired = sessionRes.expired;
        final canPayroll =
            !nextSessionExpired && (nextSession != null && nextSession.canAccessPayroll);
        if (!canPayroll) {
          clearSensitiveItems = true;
          nextPriorMap = const <String, double>{};
        } else if (runsRes.error != null) {
          nextError = 'โหลดข้อมูลรอบค่าแรงไม่สำเร็จ: ${runsRes.error}';
        } else {
          final allRuns = runsRes.value ?? const <ErpPayrollRunModel>[];
          for (final r in allRuns) {
            if (r.id == _run.id) {
              freshRunFromDb = r;
              break;
            }
          }
          if (freshRunFromDb == null) {
            clearSensitiveItems = true;
            nextPriorMap = const <String, double>{};
            nextError = 'รอบจ่ายค่าแรงนี้ถูกลบออกจากระบบแล้ว';
          } else {
            nextPriorMap = _computePriorMonthlySso(
              allRuns,
              freshRunFromDb.periodEnd,
              excludeRunId: _run.id,
            );
          }
        }
      }
    } catch (e) {
      nextError = 'โหลดข้อมูลรอบค่าแรงไม่สำเร็จ: $e';
    } finally {
      if (mounted) {
        setState(() {
          _session = nextSession;
          _sessionExpired = nextSessionExpired;
          _sessionFailed = nextSessionFailed;
          _sessionLoaded = true;
          _loading = false;
          _loadError = nextError;
          if (clearSensitiveItems) {
            _items = <ErpPayrollItemModel>[];
            _itemsCleared = true;
          } else if (nextError == null && (_itemsCleared || !_hasLocalEdits)) {
            final restored = freshRunFromDb ?? widget.run;
            _run = restored;
            _status = restored.status;
            _items = List<ErpPayrollItemModel>.from(restored.items);
            _itemsCleared = false;
            _hasLocalEdits = false;
          } else if (nextError == null && freshRunFromDb != null) {
            // Keep unsaved local item/status edits while refreshing run header metadata (e.g. rekeyed runCode, title, payDate, note)
            _run = freshRunFromDb;
          }
          if (nextError == null || nextSessionFailed || nextSessionExpired) {
            _priorMonthlySso = nextPriorMap;
          }
        });
      }
    }
  }

  ErpPayrollItemModel _recalc(
    ErpPayrollItemModel it, {
    double? workDays,
    double? otAmount,
    double? allowanceAmount,
    double? otherAddAmount,
    double? advanceDeduct,
    double? absenceDeduct,
    bool? ssoEnabled,
  }) {
    double cleanVal(double v, {double max = ErpCalc.maxSafeBaht}) {
      if (!v.isFinite || v < 0) return 0.0;
      return ErpCalc.round2(math.min(v, max));
    }

    final days = cleanVal(workDays ?? it.workDays, max: 366.0);
    final ot = cleanVal(otAmount ?? it.otAmount);
    final allow = cleanVal(allowanceAmount ?? it.allowanceAmount);
    final otherAdd = cleanVal(otherAddAmount ?? it.otherAddAmount);
    final adv = cleanVal(advanceDeduct ?? it.advanceDeduct);
    final abs = cleanVal(absenceDeduct ?? it.absenceDeduct);
    final sso = ssoEnabled ?? it.ssoEnabled;
    final ssoToggled = ssoEnabled != null && ssoEnabled != it.ssoEnabled;
    final keepManualOverride = !ssoToggled && it.ssoManualOverride;
    final remainingCap = _remainingMonthlySsoCap(_priorMonthlySso, it.employeeId);
    final calc = ErpCalc.calculatePayrollItem(
      workDays: days,
      wageRate: it.wageRate,
      otAmount: ot,
      allowanceAmount: allow,
      otherAddAmount: otherAdd,
      advanceDeduct: adv,
      absenceDeduct: abs,
      otherDeduct: it.otherDeduct,
      ssoEnabled: sso,
      ssoCapForRun: remainingCap,
      ssoManualOverride: keepManualOverride,
      ssoManualAmount: keepManualOverride ? it.ssoEmployee : 0.0,
    );
    return ErpPayrollItemModel(
      id: it.id,
      employeeId: it.employeeId,
      empCode: it.empCode,
      employeeName: it.employeeName,
      nickname: it.nickname,
      department: it.department,
      wageType: it.wageType,
      paymentMethod: it.paymentMethod,
      bankName: it.bankName,
      bankAccountNo: it.bankAccountNo,
      workDays: days,
      wageRate: it.wageRate,
      basePay: calc.basePay,
      otAmount: ot,
      allowanceAmount: allow,
      otherAddAmount: otherAdd,
      advanceDeduct: adv,
      absenceDeduct: abs,
      otherDeduct: it.otherDeduct,
      ssoEnabled: sso,
      ssoManualOverride: keepManualOverride,
      ssoEmployee: calc.ssoEmployee,
      ssoEmployer: calc.ssoEmployer,
      grossPay: calc.grossPay,
      netPay: calc.netPay,
      note: it.note,
    );
  }

  void _bulkFillDailyDays(double days) {
    if (!_canPayroll || _saving) return;
    setState(() {
      _hasLocalEdits = true;
      _items = _items
          .map((it) => it.wageType == 'DAILY' ? _recalc(it, workDays: days) : it)
          .toList();
    });
  }

  Future<void> _syncNewEmployees() async {
    if (!_canPayroll || _saving || _syncingEmps) return;
    setState(() => _syncingEmps = true);
    try {
      final db = AppDatabase.instance;
      bool canPayrollNow = false;
      try {
        final access = await db.getCloudAccessState();
        canPayrollNow = !access.expired &&
            (access.session != null && access.session!.canAccessPayroll);
      } catch (_) {
        canPayrollNow = false;
      }
      if (!mounted) return;
      if (!canPayrollNow || !_canPayroll || _itemsCleared) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('เฉพาะเจ้าของกิจการหรือบัญชีที่ได้รับสิทธิ์ค่าแรงเท่านั้น'),
          ),
        );
        return;
      }
      final results = await Future.wait<Object?>([
        db.listErpEmployees(),
        db.listErpPayrollRuns(),
      ]);
      if (!mounted) return;
      // Re-verify live access after SQLite await so revocation mid-fetch never leaks rows
      bool stillAllowed = false;
      try {
        final postAccess = await db.getCloudAccessState();
        stillAllowed = !postAccess.expired &&
            (postAccess.session != null && postAccess.session!.canAccessPayroll);
      } catch (_) {
        stillAllowed = false;
      }
      if (!mounted || !stillAllowed || !_canPayroll || _itemsCleared) return;

      final allEmps = results[0] as List<ErpEmployeeModel>;
      final allRuns = results[1] as List<ErpPayrollRunModel>;
      _priorMonthlySso = _computePriorMonthlySso(
        allRuns,
        _run.periodEnd,
        excludeRunId: _run.id,
      );
      final active = allEmps.where((e) {
        if (!e.isActive) return false;
        if (_run.paymentChannel != 'ALL' && e.paymentMethod != _run.paymentChannel) {
          return false;
        }
        return true;
      }).toList();
      final existingIds = _items.map((e) => e.employeeId).toSet();
      int added = 0;
      for (final emp in active) {
        if (existingIds.contains(emp.id)) continue;
        final days = emp.wageType == 'MONTHLY'
            ? (_run.cycleType == 'MONTHLY' ? 1.0 : 0.5)
            : 13.0;
        final remainingCap = _remainingMonthlySsoCap(_priorMonthlySso, emp.id);
        final calc = ErpCalc.calculatePayrollItem(
          workDays: days,
          wageRate: emp.baseWageRate,
          ssoEnabled: emp.ssoEnabled,
          ssoCapForRun: remainingCap,
        );
        _items.add(ErpPayrollItemModel(
          id: db.generateLocalId('pri'),
          employeeId: emp.id,
          empCode: emp.empCode,
          employeeName: emp.fullName,
          nickname: emp.nickname,
          department: emp.department,
          wageType: emp.wageType,
          paymentMethod: emp.paymentMethod,
          bankName: emp.bankName,
          bankAccountNo: emp.bankAccountNo,
          workDays: days,
          wageRate: emp.baseWageRate,
          basePay: calc.basePay,
          ssoEnabled: emp.ssoEnabled,
          ssoEmployee: calc.ssoEmployee,
          ssoEmployer: calc.ssoEmployer,
          grossPay: calc.grossPay,
          netPay: calc.netPay,
        ));
        added++;
      }
      if (mounted) {
        setState(() {
          if (added > 0) _hasLocalEdits = true;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              added > 0 ? 'ดึงช่างเพิ่มใหม่เข้ารอบแล้ว $added คน' : 'รายชื่อช่างครบทุกคนแล้ว',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('ดึงรายชื่อช่างเพิ่มไม่สำเร็จ: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _syncingEmps = false);
    }
  }

  Future<void> _editItemDialog(int idx) async {
    if (!_canPayroll || _saving || _itemsCleared || idx < 0 || idx >= _items.length) return;
    final it = _items[idx];
    final targetId = it.id;
    final targetEmpId = it.employeeId;
    final res = await showDialog<
        ({
          double workDays,
          double otAmount,
          double allowanceAmount,
          double otherAddAmount,
          double advanceDeduct,
          double absenceDeduct,
          bool ssoEnabled,
        })?>(
      context: context,
      builder: (_) => _ErpEditPayrollItemDialog(item: it),
    );
    if (res != null && mounted && _canPayroll && !_itemsCleared) {
      final liveIdx = _items.indexWhere(
        (x) => (targetId.isNotEmpty && x.id == targetId) || x.employeeId == targetEmpId,
      );
      if (liveIdx < 0) return;
      final liveItem = _items[liveIdx];
      setState(() {
        _hasLocalEdits = true;
        _items[liveIdx] = _recalc(
          liveItem,
          workDays: res.workDays,
          otAmount: res.otAmount,
          allowanceAmount: res.allowanceAmount,
          otherAddAmount: res.otherAddAmount,
          advanceDeduct: res.advanceDeduct,
          absenceDeduct: res.absenceDeduct,
          ssoEnabled: res.ssoEnabled,
        );
      });
    }
  }

  ErpPayrollRunModel _buildUpdatedRun({ErpPayrollRunModel? baseRun}) {
    final base = baseRun ?? _run;
    final totalGross = ErpCalc.round2(_items.fold(0.0, (a, b) => a + b.grossPay));
    final totalSso = ErpCalc.round2(_items.fold(0.0, (a, b) => a + b.ssoEmployee));
    final totalNet = ErpCalc.round2(_items.fold(0.0, (a, b) => a + b.netPay));
    return ErpPayrollRunModel(
      id: base.id,
      runCode: base.runCode,
      title: base.title,
      cycleType: base.cycleType,
      periodStart: base.periodStart,
      periodEnd: base.periodEnd,
      payDate: base.payDate,
      paymentChannel: base.paymentChannel,
      status: _status,
      totalGross: totalGross,
      totalSso: totalSso,
      totalNetPay: totalNet,
      note: base.note,
      items: _items,
      updatedAt: DateTime.now().toUtc().toIso8601String(),
      syncStatus: 'pending',
    );
  }

  Future<void> _saveRun() async {
    if (!_canPayroll || _saving) return;
    setState(() => _saving = true);
    try {
      final db = AppDatabase.instance;
      CloudSession? preSession;
      bool preExpired = false;
      bool preFailed = false;
      try {
        final preAccess = await db.getCloudAccessState();
        preSession = preAccess.session;
        preExpired = preAccess.expired;
      } catch (_) {
        preFailed = true;
      }
      final preAllowed = !preFailed &&
          !preExpired &&
          (preSession != null && preSession.canAccessPayroll);
      if (!preAllowed) {
        if (!mounted) return;
        setState(() {
          _session = preSession;
          _sessionExpired = preExpired;
          _sessionFailed = preFailed;
          _items = <ErpPayrollItemModel>[];
          _itemsCleared = true;
          _priorMonthlySso = const <String, double>{};
          _saving = false;
        });
        return;
      }
      final activeRun = await db.getErpPayrollRun(_run.id);
      if (activeRun == null) {
        if (!mounted) return;
        setState(() {
          _items = <ErpPayrollItemModel>[];
          _itemsCleared = true;
          _loadError = 'รอบจ่ายค่าแรงนี้ถูกลบออกจากระบบแล้ว ไม่สามารถบันทึกได้';
          _saving = false;
        });
        return;
      }
      final updated = _buildUpdatedRun(baseRun: activeRun);
      await db.upsertErpPayrollRun(updated);
      final res = await CloudSyncService.instance.syncNow();
      CloudSession? postSession;
      bool postExpired = false;
      bool postFailed = false;
      try {
        final postAccess = await db.getCloudAccessState();
        postSession = postAccess.session;
        postExpired = postAccess.expired;
      } catch (_) {
        postFailed = true;
      }
      final postAllowed = !postFailed &&
          !postExpired &&
          (postSession != null && postSession.canAccessPayroll);
      if (!postAllowed) {
        if (!mounted) return;
        setState(() {
          _session = postSession;
          _sessionExpired = postExpired;
          _sessionFailed = postFailed;
          _items = <ErpPayrollItemModel>[];
          _itemsCleared = true;
          _priorMonthlySso = const <String, double>{};
          _saving = false;
        });
        return;
      }
      final allRuns = await db.listErpPayrollRuns();
      ErpPayrollRunModel? reloaded;
      for (final r in allRuns) {
        if (r.id == _run.id) {
          reloaded = r;
          break;
        }
      }
      final nextPrior = _computePriorMonthlySso(
        allRuns,
        reloaded?.periodEnd ?? _run.periodEnd,
        excludeRunId: _run.id,
      );
      if (!mounted) return;
      if (reloaded == null) {
        setState(() {
          _session = postSession;
          _sessionExpired = postExpired;
          _sessionFailed = postFailed;
          _priorMonthlySso = nextPrior;
          _items = <ErpPayrollItemModel>[];
          _itemsCleared = true;
          _loadError = 'รอบจ่ายค่าแรงนี้ถูกลบออกจากระบบแล้ว';
          _hasLocalEdits = false;
          _saving = false;
        });
        return;
      }
      setState(() {
        _session = postSession;
        _sessionExpired = postExpired;
        _sessionFailed = postFailed;
        _priorMonthlySso = nextPrior;
        _run = reloaded!;
        _status = reloaded.status;
        _items = List<ErpPayrollItemModel>.from(reloaded.items);
        _itemsCleared = false;
        _hasLocalEdits = false;
        _saving = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            res.ok
                ? 'บันทึกรอบค่าแรงและซิงค์ขึ้นคลาวด์แล้ว'
                : 'บันทึกลงเครื่องแล้ว (จะซิงค์ขึ้นคลาวด์เมื่อออนไลน์)',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('บันทึกรอบค่าแรงไม่สำเร็จ: $e')),
      );
    }
  }

  Future<void> _shareRunPayslipsPdf() async {
    if (!_canPayroll || _saving || _exportingPdf) return;
    setState(() => _exportingPdf = true);
    try {
      CloudSession? liveSession;
      bool liveExpired = false;
      bool liveFailed = false;
      try {
        final access = await AppDatabase.instance.getCloudAccessState();
        liveSession = access.session;
        liveExpired = access.expired;
      } catch (_) {
        liveFailed = true;
      }
      final allowed = !liveFailed &&
          !liveExpired &&
          (liveSession != null && liveSession.canAccessPayroll);
      if (!allowed) {
        if (!mounted) return;
        setState(() {
          _session = liveSession;
          _sessionExpired = liveExpired;
          _sessionFailed = liveFailed;
          _items = <ErpPayrollItemModel>[];
          _itemsCleared = true;
          _priorMonthlySso = const <String, double>{};
        });
        return;
      }
      final shop = await AppDatabase.instance.getShopInfo();
      final bytes = await ErpPayrollPdfGenerator.buildPayslips(
        run: _buildUpdatedRun(),
        companyName: shop.shopName.isNotEmpty
            ? shop.shopName
            : 'บริษัท อัครพลกระจกอลูมิเนียม จำกัด',
      );
      await Printing.sharePdf(
        bytes: bytes,
        filename: 'payslips-${_run.runCode}.pdf',
      );
    } catch (e) {
      if (mounted && ScaffoldMessenger.maybeOf(context) != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('สร้างหรือแชร์สลิป PDF ไม่สำเร็จ: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _exportingPdf = false);
    }
  }

  Future<void> _deleteCurrentRun() async {
    if (_saving || _exportingPdf) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ลบรอบจ่ายค่าแรงนี้?'),
        content: Text(
          '${_run.title}\n(${_run.runCode})\n\nต้องการลบรอบจ่ายค่าแรงนี้ออกจากระบบ (ทั้งแอปและเว็บ) ใช่หรือไม่?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('ยกเลิก'),
          ),
          FilledButton.icon(
            key: const ValueKey('payroll_editor_delete_confirm_btn'),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.delete_outline_rounded, size: 18),
            label: const Text('ยืนยันลบ'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _saving = true);
    try {
      final db = AppDatabase.instance;
      final access = await db.getCloudAccessState();
      final canPayrollNow =
          !access.expired && (access.session != null && access.session!.canAccessPayroll);
      if (!canPayrollNow) return;
      final fresh = await db.getErpPayrollRun(_run.id) ?? _run;
      final nowIso = DateTime.now().toUtc().toIso8601String();
      final tombstoneJson = fresh.toJson()
        ..['deletedAt'] = nowIso
        ..['updatedAt'] = nowIso;
      await db.upsertErpPayrollRun(
        ErpPayrollRunModel.fromCloudJson(tombstoneJson, syncStatus: 'pending'),
      );
      CloudSyncService.instance.syncNow();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('ลบรอบจ่ายค่าแรง ${fresh.runCode} เรียบร้อยแล้ว')),
      );
      Navigator.pop(context, true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_sessionLoaded) {
      return Scaffold(
        appBar: AppBar(title: Text(_run.runCode)),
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
        appBar: AppBar(title: Text(_run.runCode)),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    if (_loadError != null) {
      return Scaffold(
        appBar: AppBar(title: Text(_run.runCode)),
        body: _buildLoadErrorView(
          message: _loadError!,
          onRetry: _initEditor,
        ),
      );
    }
    if (!_canPayroll) {
      return Scaffold(
        appBar: AppBar(title: Text(_run.runCode)),
        body: _buildAccessDeniedView(
          title: 'จำกัดสิทธิ์การเข้าถึงข้อมูลค่าแรง',
          message:
              'เมนูแก้ไขรอบจ่ายค่าแรงสงวนสิทธิ์เฉพาะเจ้าของกิจการ (OWNER) หรือบัญชีสำนักงานที่ได้รับสิทธิ์เข้าถึงค่าแรงเท่านั้น',
        ),
      );
    }

    final totalGross = ErpCalc.round2(_items.fold(0.0, (a, b) => a + b.grossPay));
    final totalSso = ErpCalc.round2(_items.fold(0.0, (a, b) => a + b.ssoEmployee));
    final totalNet = ErpCalc.round2(_items.fold(0.0, (a, b) => a + b.netPay));

    return Scaffold(
      appBar: AppBar(
        title: Text(_run.runCode),
        actions: [
          IconButton(
            key: const ValueKey('payroll_editor_delete_btn'),
            tooltip: 'ลบรอบจ่ายค่าแรงนี้',
            icon: const Icon(Icons.delete_outline_rounded, color: Color(0xFFDC2626)),
            onPressed: (_saving || _exportingPdf) ? null : _deleteCurrentRun,
          ),
          IconButton(
            tooltip: 'พิมพ์สลิป PDF',
            icon: _exportingPdf
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.picture_as_pdf_outlined),
            onPressed: (_saving || _exportingPdf) ? null : _shareRunPayslipsPdf,
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(top: BorderSide(color: ToolkitColors.cardBorder)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'จ่ายสุทธิรวม ฿${_money.format(totalNet)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                        color: ToolkitColors.royalBlue,
                      ),
                    ),
                    Text(
                      'รวมรับ ฿${_money.format(totalGross)} • ปกส. ฿${_money.format(totalSso)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11.5, color: ToolkitColors.slateMuted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton.icon(
                onPressed: _saving ? null : _saveRun,
                style: ElevatedButton.styleFrom(
                  backgroundColor: ToolkitColors.royalBlue,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                ),
                icon: const Icon(Icons.cloud_upload_outlined, size: 18),
                label: Text(_saving ? 'กำลังบันทึก...' : 'บันทึก & ซิงค์'),
              ),
            ],
          ),
        ),
      ),
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Container(
              padding: const EdgeInsets.all(12),
              color: const Color(0xFFF8FAFC),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_run.title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                  const SizedBox(height: 8),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        const Text('เติมวันรายวันทุกคน:', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                        const SizedBox(width: 6),
                        for (final d in [12.0, 13.0, 14.0, 15.0])
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ActionChip(
                              label: Text('${d.toInt()} วัน', style: const TextStyle(fontSize: 11.5)),
                              onPressed: () => _bulkFillDailyDays(d),
                            ),
                          ),
                        ActionChip(
                          avatar: const Icon(Icons.person_add_alt_1_outlined, size: 15),
                          label: const Text('ดึงช่างใหม่', style: TextStyle(fontSize: 11.5)),
                          onPressed: _syncNewEmployees,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      const Text('สถานะรอบ:', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                      for (final st in ['DRAFT', 'APPROVED', 'PAID'])
                        ChoiceChip(
                          label: Text(
                            st == 'DRAFT' ? 'ร่าง' : (st == 'APPROVED' ? 'อนุมัติแล้ว' : 'จ่ายเงินแล้ว'),
                            style: const TextStyle(fontSize: 11.5),
                          ),
                          selected: _status == st,
                          onSelected: _saving
                              ? null
                              : (_) => setState(() {
                                    _status = st;
                                    _hasLocalEdits = true;
                                  }),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          if (_items.isEmpty)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('ไม่มีรายชื่อช่างในรอบนี้ — กด "ดึงช่างใหม่" ด้านบน'),
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.all(14),
              sliver: SliverList.separated(
                itemCount: _items.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (_, idx) {
                  final it = _items[idx];
                  return InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => _editItemDialog(idx),
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: ToolkitColors.cardBorder),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${it.empCode} ${it.employeeName}${it.nickname.isNotEmpty ? ' (${it.nickname})' : ''}',
                                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                                ),
                                Text(
                                  '${it.workDays} ${it.wageType == 'DAILY' ? 'วัน' : 'เดือน'} × ฿${_money.format(it.wageRate)} • OT ฿${_money.format(it.otAmount)} • เบิกล่วงหน้า ฿${_money.format(it.advanceDeduct)} • ปกส. ฿${_money.format(it.ssoEmployee)}',
                                  style: const TextStyle(fontSize: 11.5, color: ToolkitColors.slateMuted),
                                ),
                              ],
                            ),
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                '฿${_money.format(it.netPay)}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 14.5,
                                  color: ToolkitColors.royalBlue,
                                ),
                              ),
                              const Text('แตะเพื่อแก้', style: TextStyle(fontSize: 10.5, color: ToolkitColors.slateMuted)),
                            ],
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
    );
  }
}

class ErpExpensesAndWhtScreen extends StatefulWidget {
  const ErpExpensesAndWhtScreen({super.key});

  @override
  State<ErpExpensesAndWhtScreen> createState() => _ErpExpensesAndWhtScreenState();
}

class _ErpExpensesAndWhtScreenState extends State<ErpExpensesAndWhtScreen> {
  List<ErpExpenseModel> _expenses = [];
  List<ErpWhtCertModel> _certs = [];
  CloudSession? _session;
  bool _sessionLoaded = false;
  bool _sessionExpired = false;
  bool _sessionFailed = false;
  bool _loading = true;
  String? _loadError;
  bool _exportingPdf = false;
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
    List<ErpExpenseModel> nextExpenses = _expenses;
    List<ErpWhtCertModel> nextCerts = _certs;
    String? nextError;
    try {
      final db = AppDatabase.instance;
      final sessionFuture = db.getCloudAccessState().then<({CloudSession? value, bool expired, Object? error})>(
            (a) => (value: a.session, expired: a.expired, error: null),
            onError: (Object e) => (value: null, expired: false, error: e),
          );
      final expensesFuture =
          db.listErpExpenses().then<({List<ErpExpenseModel>? value, Object? error})>(
                (list) => (value: list, error: null),
                onError: (Object e) => (value: null, error: e),
              );
      final certsFuture =
          db.listErpWhtCerts().then<({List<ErpWhtCertModel>? value, Object? error})>(
                (list) => (value: list, error: null),
                onError: (Object e) => (value: null, error: e),
              );
      final sessionRes = await sessionFuture;
      final expensesRes = await expensesFuture;
      final certsRes = await certsFuture;
      if (sessionRes.error != null) {
        nextSession = null;
        nextSessionExpired = false;
        nextSessionFailed = true;
        nextExpenses = const <ErpExpenseModel>[];
        nextCerts = const <ErpWhtCertModel>[];
        nextError = 'ตรวจสอบสิทธิ์การเข้าถึงไม่สำเร็จ: ${sessionRes.error}';
      } else {
        nextSession = sessionRes.value;
        nextSessionExpired = sessionRes.expired;
        final canOffice =
            !nextSessionExpired && (nextSession != null && nextSession.canAccessOffice);
        if (!canOffice) {
          nextExpenses = const <ErpExpenseModel>[];
          nextCerts = const <ErpWhtCertModel>[];
        } else if (expensesRes.error != null || certsRes.error != null) {
          nextError =
              'โหลดข้อมูลค่าใช้จ่ายและ 50 ทวิ ไม่สำเร็จ: ${expensesRes.error ?? certsRes.error}';
        } else {
          nextExpenses = expensesRes.value ?? const <ErpExpenseModel>[];
          nextCerts = certsRes.value ?? const <ErpWhtCertModel>[];
        }
      }
    } catch (e) {
      nextError = 'โหลดข้อมูลค่าใช้จ่ายและ 50 ทวิ ไม่สำเร็จ: $e';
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
            _expenses = nextExpenses;
            _certs = nextCerts;
          }
        });
      }
    }
  }

  Future<void> _addOrEditExpense({ErpExpenseModel? existing}) async {
    if (!_canOffice) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => _ErpExpenseDialog(existing: existing),
    );
    if (ok == true) await _load();
  }

  Future<void> _addOrEditWhtCert({ErpWhtCertModel? existing}) async {
    if (!_canOffice) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => _ErpWhtCertDialog(existing: existing),
    );
    if (ok == true) await _load();
  }

  Future<void> _shareWhtPdf(ErpWhtCertModel cert) async {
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
      final bytes = await ErpWht50TawiPdfGenerator.build(cert: cert, shop: shop);
      await Printing.sharePdf(bytes: bytes, filename: '50tawi-${cert.certNumber}.pdf');
    } catch (e) {
      if (mounted && ScaffoldMessenger.maybeOf(context) != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('สร้างหรือแชร์ 50 ทวิ PDF ไม่สำเร็จ: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _exportingPdf = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_sessionLoaded) {
      return Scaffold(
        appBar: AppBar(title: const Text('ค่าใช้จ่าย & 50 ทวิ')),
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
        appBar: AppBar(title: const Text('ค่าใช้จ่าย & 50 ทวิ')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    if (_loadError != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('ค่าใช้จ่าย & 50 ทวิ')),
        body: _buildLoadErrorView(
          message: _loadError!,
          onRetry: _load,
        ),
      );
    }
    if (!_canOffice) {
      return Scaffold(
        appBar: AppBar(title: const Text('ค่าใช้จ่าย & 50 ทวิ')),
        body: _buildAccessDeniedView(
          title: 'จำกัดสิทธิ์การเข้าถึงข้อมูลบัญชี',
          message:
              'เมนูค่าใช้จ่ายและหนังสือรับรอง 50 ทวิ สงวนสิทธิ์เฉพาะบัญชีสำนักงาน (OFFICE) หรือเจ้าของกิจการ (OWNER) เท่านั้น',
        ),
      );
    }

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('ค่าใช้จ่าย & 50 ทวิ'),
          bottom: const TabBar(
            tabs: [
              Tab(text: 'ค่าใช้จ่าย (EXP)'),
              Tab(text: 'หนังสือรับรอง 50 ทวิ'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            // Tab 1: Expenses
            Scaffold(
              floatingActionButton: FloatingActionButton.extended(
                heroTag: 'addExp',
                onPressed: () => _addOrEditExpense(),
                backgroundColor: ToolkitColors.royalBlue,
                foregroundColor: Colors.white,
                icon: const Icon(Icons.add_rounded),
                label: const Text('บันทึกค่าใช้จ่าย'),
              ),
              body: _expenses.isEmpty
                  ? const Center(child: Text('ยังไม่มีรายการค่าใช้จ่าย'))
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(14, 14, 14, 80),
                      itemCount: _expenses.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (_, idx) {
                        final e = _expenses[idx];
                        return ListTile(
                          onTap: () => _addOrEditExpense(existing: e),
                          tileColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                            side: const BorderSide(color: ToolkitColors.cardBorder),
                          ),
                          title: Text(e.vendorName, style: const TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: Text('${e.expNumber} • ${e.description}'),
                          trailing: Text(
                            '฿${_money.format(e.totalAmount)}',
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                          ),
                        );
                      },
                    ),
            ),

            // Tab 2: 50 Tawi
            Scaffold(
              floatingActionButton: FloatingActionButton.extended(
                heroTag: 'addWht',
                onPressed: () => _addOrEditWhtCert(),
                backgroundColor: const Color(0xFF0F766E),
                foregroundColor: Colors.white,
                icon: const Icon(Icons.add_rounded),
                label: const Text('ออก 50 ทวิ'),
              ),
              body: _certs.isEmpty
                  ? const Center(child: Text('ยังไม่มีหนังสือรับรอง 50 ทวิ'))
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(14, 14, 14, 80),
                      itemCount: _certs.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (_, idx) {
                        final c = _certs[idx];
                        return InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () => _addOrEditWhtCert(existing: c),
                          child: Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: ToolkitColors.cardBorder),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Expanded(
                                      child: Text(
                                        '${c.certNumber} (${c.formType})',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                          color: ToolkitColors.royalBlue,
                                        ),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      'หัก ฿${_money.format(c.whtAmount)}',
                                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(c.payeeName, style: const TextStyle(fontWeight: FontWeight.w600)),
                                Text(
                                  'จ่าย ฿${_money.format(c.amountPaid)} • อัตรา ${_fmtRate(c.whtRate)}%',
                                  style: const TextStyle(fontSize: 12, color: ToolkitColors.slateMuted),
                                ),
                                const SizedBox(height: 8),
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: Wrap(
                                    spacing: 8,
                                    runSpacing: 6,
                                    alignment: WrapAlignment.end,
                                    children: [
                                      OutlinedButton.icon(
                                        onPressed: () => _addOrEditWhtCert(existing: c),
                                        icon: const Icon(Icons.edit_outlined, size: 16),
                                        label: const Text('แก้ไข', style: TextStyle(fontSize: 12)),
                                      ),
                                      ElevatedButton.icon(
                                        onPressed: _exportingPdf ? null : () => _shareWhtPdf(c),
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: ToolkitColors.royalBlue,
                                          foregroundColor: Colors.white,
                                        ),
                                        icon: const Icon(Icons.picture_as_pdf_outlined, size: 16),
                                        label: const Text('50 ทวิ PDF', style: TextStyle(fontSize: 12)),
                                      ),
                                    ],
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
    );
  }
}

class _ErpEmployeeDialog extends StatefulWidget {
  final ErpEmployeeModel? existing;
  final String defaultEmpCode;

  const _ErpEmployeeDialog({
    required this.existing,
    required this.defaultEmpCode,
  });

  @override
  State<_ErpEmployeeDialog> createState() => _ErpEmployeeDialogState();
}

class _ErpEmployeeDialogState extends State<_ErpEmployeeDialog> {
  static const _wageTypes = ['DAILY', 'MONTHLY'];
  static const _payMethods = ['TRANSFER', 'CASH'];

  late final TextEditingController _codeCtrl;
  late final TextEditingController _nameCtrl;
  late final TextEditingController _nickCtrl;
  late final TextEditingController _rateCtrl;
  late String _wageType;
  late String _payMethod;
  late bool _sso;
  String? _errorText;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final ex = widget.existing;
    _codeCtrl = TextEditingController(text: ex?.empCode ?? widget.defaultEmpCode);
    _nameCtrl = TextEditingController(text: ex?.fullName ?? '');
    _nickCtrl = TextEditingController(text: ex?.nickname ?? '');
    _rateCtrl = TextEditingController(
      text: ex != null ? _fmtRate(ex.baseWageRate) : '500',
    );
    final rawWage = ex?.wageType ?? 'DAILY';
    _wageType = _wageTypes.contains(rawWage) ? rawWage : 'DAILY';
    final rawPay = ex?.paymentMethod ?? 'TRANSFER';
    _payMethod = _payMethods.contains(rawPay) ? rawPay : 'TRANSFER';
    _sso = ex?.ssoEnabled ?? true;
  }

  @override
  void dispose() {
    _codeCtrl.dispose();
    _nameCtrl.dispose();
    _nickCtrl.dispose();
    _rateCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ex = widget.existing;
    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        title: Text(ex != null ? 'แก้ไขข้อมูลช่าง' : 'เพิ่มช่าง / พนักงาน'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(controller: _codeCtrl, decoration: const InputDecoration(labelText: 'รหัส (เช่น 001)')),
              TextField(controller: _nameCtrl, decoration: const InputDecoration(labelText: 'ชื่อ-นามสกุล *')),
              TextField(controller: _nickCtrl, decoration: const InputDecoration(labelText: 'ชื่อเล่น')),
              DropdownButtonFormField<String>(
                initialValue: _wageTypes.contains(_wageType) ? _wageType : 'DAILY',
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'รูปแบบค่าจ้าง'),
                items: const [
                  DropdownMenuItem(value: 'DAILY', child: Text('รายวัน (บาท/วัน)', overflow: TextOverflow.ellipsis)),
                  DropdownMenuItem(value: 'MONTHLY', child: Text('รายเดือน (บาท/เดือน)', overflow: TextOverflow.ellipsis)),
                ],
                onChanged: (v) => setState(() => _wageType = v ?? 'DAILY'),
              ),
              TextField(
                controller: _rateCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: _wageType == 'DAILY' ? 'ค่าแรงรายวัน (บาท/วัน)' : 'เงินเดือนเต็มเดือน (บาท)',
                ),
              ),
              DropdownButtonFormField<String>(
                initialValue: _payMethods.contains(_payMethod) ? _payMethod : 'TRANSFER',
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'ช่องทางการจ่ายเงิน'),
                items: const [
                  DropdownMenuItem(value: 'TRANSFER', child: Text('เงินโอน (Transfer)', overflow: TextOverflow.ellipsis)),
                  DropdownMenuItem(value: 'CASH', child: Text('เงินสด (Cash)', overflow: TextOverflow.ellipsis)),
                ],
                onChanged: (v) => setState(() => _payMethod = v ?? 'TRANSFER'),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _sso,
                onChanged: (v) => setState(() => _sso = v ?? true),
                title: const Text('หักประกันสังคม 5%'),
              ),
              if (_errorText != null) ...[
                const SizedBox(height: 6),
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
                      setState(() => _errorText = 'กรุณากรอกชื่อ-นามสกุลช่าง / พนักงาน');
                      return;
                    }
                    final parsedRate = _parseNum(_rateCtrl.text);
                    final roundedRate =
                        (parsedRate != null && parsedRate.isFinite)
                            ? ErpCalc.round2(parsedRate)
                            : 0.0;
                    if (parsedRate == null ||
                        !parsedRate.isFinite ||
                        roundedRate < 0.01 ||
                        parsedRate > ErpCalc.maxSafeBaht) {
                      setState(() => _errorText = 'กรุณากรอกอัตราค่าจ้างตั้งแต่ 0.01 บาทขึ้นไปและไม่เกินขอบเขต');
                      return;
                    }
                    setState(() {
                      _errorText = null;
                      _saving = true;
                    });
                    try {
                      final access = await AppDatabase.instance.getCloudAccessState();
                      final canPayrollNow = !access.expired &&
                          (access.session != null && access.session!.canAccessPayroll);
                      if (!canPayrollNow) {
                        if (mounted) {
                          setState(() {
                            _saving = false;
                            _errorText = 'เฉพาะเจ้าของกิจการหรือบัญชีที่ได้รับสิทธิ์ค่าแรงเท่านั้น';
                          });
                        }
                        return;
                      }
                      final db = AppDatabase.instance;
                      ErpEmployeeModel? baseEmp;
                      if (ex != null) {
                        baseEmp = await db.getErpEmployee(ex.id);
                        if (baseEmp == null) {
                          if (mounted) {
                            setState(() {
                              _saving = false;
                              _errorText = 'รายชื่อช่างนี้ถูกลบออกจากระบบแล้ว ไม่สามารถบันทึกการแก้ไขได้';
                            });
                          }
                          return;
                        }
                      }
                      await db.upsertErpEmployee(ErpEmployeeModel(
                        id: baseEmp?.id ?? db.generateLocalId('emp'),
                        empCode: _codeCtrl.text.trim().isNotEmpty
                            ? _codeCtrl.text.trim()
                            : widget.defaultEmpCode,
                        fullName: _nameCtrl.text.trim(),
                        nickname: _nickCtrl.text.trim(),
                        idCardNo: baseEmp?.idCardNo ?? '',
                        department: baseEmp?.department ?? 'ประกอบติดตั้ง',
                        position: baseEmp?.position ?? 'ช่างอลูมิเนียม',
                        phone: baseEmp?.phone ?? '',
                        wageType: _wageType,
                        baseWageRate: ErpCalc.round2(parsedRate),
                        paymentMethod: _payMethod,
                        bankName: baseEmp?.bankName ?? '',
                        bankAccountNo: baseEmp?.bankAccountNo ?? '',
                        ssoEnabled: _sso,
                        isActive: baseEmp?.isActive ?? true,
                        startDate: baseEmp?.startDate ?? '',
                        note: baseEmp?.note ?? '',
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
                          _errorText = 'บันทึกข้อมูลไม่สำเร็จ: $e';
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

class _ErpCreatePayrollRunDialog extends StatefulWidget {
  final List<ErpEmployeeModel> employees;
  const _ErpCreatePayrollRunDialog({required this.employees});

  @override
  State<_ErpCreatePayrollRunDialog> createState() => _ErpCreatePayrollRunDialogState();
}

class _ErpCreatePayrollRunDialogState extends State<_ErpCreatePayrollRunDialog> {
  static const _cycleTypes = ['FIRST_HALF', 'SECOND_HALF'];

  late final DateTime _now;
  late String _cycleType;
  late final TextEditingController _titleCtrl;
  String? _errorText;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _now = DateTime.now();
    _cycleType = _now.day <= 15 ? 'FIRST_HALF' : 'SECOND_HALF';
    _titleCtrl = TextEditingController();
    _syncTitle(_cycleType);
  }

  DateTime _calcStart(String c) {
    if (c == 'FIRST_HALF') {
      return DateTime(_now.year, _now.month - 1, 26);
    }
    return DateTime(_now.year, _now.month, 11);
  }

  DateTime _calcEnd(String c) {
    if (c == 'FIRST_HALF') return DateTime(_now.year, _now.month, 10);
    return DateTime(_now.year, _now.month, 25);
  }

  void _syncTitle(String c) {
    final s = DateFormat('yyyy-MM-dd').format(_calcStart(c));
    final e = DateFormat('yyyy-MM-dd').format(_calcEnd(c));
    final label = c == 'FIRST_HALF' ? 'รอบครึ่งเดือนแรก' : 'รอบครึ่งเดือนหลัง';
    _titleCtrl.text = 'ค่าแรง$label (${ErpCalc.formatThaiDate(s)} – ${ErpCalc.formatThaiDate(e)})';
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final activeCount = widget.employees.where((e) => e.isActive).length;
    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        title: const Text('สร้างรอบจ่ายค่าแรงครึ่งเดือน'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DropdownButtonFormField<String>(
                initialValue: _cycleTypes.contains(_cycleType) ? _cycleType : 'SECOND_HALF',
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'รอบตัดยอด'),
                items: const [
                  DropdownMenuItem(
                    value: 'FIRST_HALF',
                    child: Text('รอบที่ 1: วันที่ 26 – 10 (จ่ายวันที่ 15)', overflow: TextOverflow.ellipsis),
                  ),
                  DropdownMenuItem(
                    value: 'SECOND_HALF',
                    child: Text('รอบที่ 2: วันที่ 11 – 25 (จ่ายสิ้นเดือน)', overflow: TextOverflow.ellipsis),
                  ),
                ],
                onChanged: _saving
                    ? null
                    : (v) {
                        if (v == null) return;
                        setState(() {
                          _cycleType = v;
                          _syncTitle(v);
                        });
                      },
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _titleCtrl,
                decoration: const InputDecoration(labelText: 'ชื่อรอบจ่ายค่าแรง'),
              ),
              const SizedBox(height: 8),
              Text(
                'ระบบจะดึงรายชื่อช่างที่ใช้งานอยู่ $activeCount คนเข้าตารางให้อัตโนมัติ',
                style: const TextStyle(fontSize: 12, color: ToolkitColors.slateMuted),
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
            onPressed: _saving ? null : () => Navigator.pop(context, null),
            child: const Text('ยกเลิก'),
          ),
          ElevatedButton(
            onPressed: _saving
                ? null
                : () async {
                    setState(() {
                      _errorText = null;
                      _saving = true;
                    });
                    try {
                      final db = AppDatabase.instance;
                      final access = await db.getCloudAccessState();
                      final canPayrollNow = !access.expired &&
                          (access.session != null && access.session!.canAccessPayroll);
                      if (!canPayrollNow) {
                        if (mounted) {
                          setState(() {
                            _saving = false;
                            _errorText = 'เฉพาะเจ้าของกิจการหรือบัญชีที่ได้รับสิทธิ์ค่าแรงเท่านั้น';
                          });
                        }
                        return;
                      }
                      final sIso = DateFormat('yyyy-MM-dd').format(_calcStart(_cycleType));
                      final eIso = DateFormat('yyyy-MM-dd').format(_calcEnd(_cycleType));
                      final payIso = DateFormat('yyyy-MM-dd').format(_now);
                      final ym = DateFormat('yyyyMM').format(_now);
                      final allRuns = await db.listErpPayrollRuns(includeDeleted: true);
                      final runCode = _nextSeqCode('PR$ym', allRuns.map((r) => r.runCode));
                      final activeRuns = allRuns.where((r) => r.deletedAt == null).toList();
                      final priorMonthlySso = _computePriorMonthlySso(activeRuns, eIso);
                      final freshEmps = await db.listErpEmployees();
                      final activeEmps = freshEmps.where((e) => e.isActive).toList();
                      final items = activeEmps.map((emp) {
                        final defaultDays = emp.wageType == 'MONTHLY'
                            ? (_cycleType == 'MONTHLY' ? 1.0 : 0.5)
                            : 13.0;
                        final remainingCap = _remainingMonthlySsoCap(priorMonthlySso, emp.id);
                        final calc = ErpCalc.calculatePayrollItem(
                          workDays: defaultDays,
                          wageRate: emp.baseWageRate,
                          ssoEnabled: emp.ssoEnabled,
                          ssoCapForRun: remainingCap,
                        );
                        return ErpPayrollItemModel(
                          id: db.generateLocalId('pri'),
                          employeeId: emp.id,
                          empCode: emp.empCode,
                          employeeName: emp.fullName,
                          nickname: emp.nickname,
                          department: emp.department,
                          wageType: emp.wageType,
                          paymentMethod: emp.paymentMethod,
                          bankName: emp.bankName,
                          bankAccountNo: emp.bankAccountNo,
                          workDays: defaultDays,
                          wageRate: emp.baseWageRate,
                          basePay: calc.basePay,
                          ssoEnabled: emp.ssoEnabled,
                          ssoEmployee: calc.ssoEmployee,
                          ssoEmployer: calc.ssoEmployer,
                          grossPay: calc.grossPay,
                          netPay: calc.netPay,
                        );
                      }).toList();
                      final totalGross = ErpCalc.round2(items.fold(0.0, (a, b) => a + b.grossPay));
                      final totalSso = ErpCalc.round2(items.fold(0.0, (a, b) => a + b.ssoEmployee));
                      final totalNet = ErpCalc.round2(items.fold(0.0, (a, b) => a + b.netPay));
                      final run = ErpPayrollRunModel(
                        id: db.generateLocalId('pr'),
                        runCode: runCode,
                        title: _titleCtrl.text.trim().isNotEmpty ? _titleCtrl.text.trim() : 'ค่าแรงรอบ $ym',
                        cycleType: _cycleType,
                        periodStart: sIso,
                        periodEnd: eIso,
                        payDate: payIso,
                        status: 'DRAFT',
                        totalGross: totalGross,
                        totalSso: totalSso,
                        totalNetPay: totalNet,
                        items: items,
                        updatedAt: DateTime.now().toUtc().toIso8601String(),
                        syncStatus: 'pending',
                      );
                      await db.upsertErpPayrollRun(run);
                      CloudSyncService.instance.syncNow();
                      if (context.mounted && ModalRoute.of(context)?.isCurrent == true) {
                        Navigator.pop(context, run);
                      }
                    } catch (e) {
                      if (mounted) {
                        setState(() {
                          _saving = false;
                          _errorText = 'สร้างรอบค่าแรงไม่สำเร็จ: $e';
                        });
                      }
                    }
                  },
            child: const Text('สร้างและกรอกวันทำงาน'),
          ),
        ],
      ),
    );
  }
}

class _ErpEditPayrollItemDialog extends StatefulWidget {
  final ErpPayrollItemModel item;
  const _ErpEditPayrollItemDialog({required this.item});

  @override
  State<_ErpEditPayrollItemDialog> createState() => _ErpEditPayrollItemDialogState();
}

class _ErpEditPayrollItemDialogState extends State<_ErpEditPayrollItemDialog> {
  late final TextEditingController _daysCtrl;
  late final TextEditingController _otCtrl;
  late final TextEditingController _allowCtrl;
  late final TextEditingController _otherAddCtrl;
  late final TextEditingController _advCtrl;
  late final TextEditingController _absCtrl;
  late bool _sso;

  @override
  void initState() {
    super.initState();
    final it = widget.item;
    _daysCtrl = TextEditingController(text: _fmtRate(it.workDays));
    _otCtrl = TextEditingController(text: _fmtRate(it.otAmount));
    _allowCtrl = TextEditingController(text: _fmtRate(it.allowanceAmount));
    _otherAddCtrl = TextEditingController(text: _fmtRate(it.otherAddAmount));
    _advCtrl = TextEditingController(text: _fmtRate(it.advanceDeduct));
    _absCtrl = TextEditingController(text: _fmtRate(it.absenceDeduct));
    _sso = it.ssoEnabled;
  }

  @override
  void dispose() {
    _daysCtrl.dispose();
    _otCtrl.dispose();
    _allowCtrl.dispose();
    _otherAddCtrl.dispose();
    _advCtrl.dispose();
    _absCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final it = widget.item;
    return AlertDialog(
      title: Text('${it.empCode} ${it.employeeName}'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _daysCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: it.wageType == 'DAILY'
                    ? 'จำนวนวันทำงาน (รองรับครึ่งวัน เช่น 12.5)'
                    : 'สัดส่วนเดือน (ครึ่งเดือน = 0.5)',
              ),
            ),
            TextField(
              controller: _otCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'ค่าล่วงเวลา OT (บาท)'),
            ),
            TextField(
              controller: _allowCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'เบี้ยเลี้ยง / ค่าเดินทาง (บาท)'),
            ),
            TextField(
              controller: _otherAddCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'เงินเพิ่มอื่นๆ (บาท)'),
            ),
            TextField(
              controller: _advCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'หักเบิกล่วงหน้า (บาท)'),
            ),
            TextField(
              controller: _absCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'หักขาด/สาย (บาท)'),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _sso,
              onChanged: (v) => setState(() => _sso = v ?? false),
              title: const Text('หักประกันสังคม 5% (เพดานสูงสุด 750฿/เดือน)'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, null), child: const Text('ยกเลิก')),
        ElevatedButton(
          onPressed: () {
            double clampField(String raw, double fallback, {double max = ErpCalc.maxSafeBaht}) {
              final v = _parseNum(raw);
              if (v == null || !v.isFinite || v < 0) {
                return fallback.isFinite && fallback >= 0
                    ? ErpCalc.round2(math.min(fallback, max))
                    : 0.0;
              }
              return ErpCalc.round2(math.min(v, max));
            }

            Navigator.pop(context, (
              workDays: clampField(_daysCtrl.text, it.workDays, max: 366.0),
              otAmount: clampField(_otCtrl.text, 0.0),
              allowanceAmount: clampField(_allowCtrl.text, 0.0),
              otherAddAmount: clampField(_otherAddCtrl.text, 0.0),
              advanceDeduct: clampField(_advCtrl.text, 0.0),
              absenceDeduct: clampField(_absCtrl.text, 0.0),
              ssoEnabled: _sso,
            ));
          },
          child: const Text('อัปเดตแถวนี้'),
        ),
      ],
    );
  }
}

class _ErpExpenseDialog extends StatefulWidget {
  final ErpExpenseModel? existing;
  const _ErpExpenseDialog({required this.existing});

  @override
  State<_ErpExpenseDialog> createState() => _ErpExpenseDialogState();
}

class _ErpExpenseDialogState extends State<_ErpExpenseDialog> {
  static const _vatModes = ['NO_VAT', 'EXCLUDE_VAT', 'INCLUDE_VAT'];
  static const _presetWhtRates = <double>[0.0, 1.0, 2.0, 3.0, 5.0];

  late final TextEditingController _vendorCtrl;
  late final TextEditingController _descCtrl;
  late final TextEditingController _amountCtrl;
  late String _vatMode;
  late double _whtRate;
  late List<double> _whtOptions;
  String? _errorText;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final ex = widget.existing;
    final rawVat = ex?.vatMode ?? 'NO_VAT';
    _vatMode = _vatModes.contains(rawVat) ? rawVat : 'NO_VAT';
    _vendorCtrl = TextEditingController(text: ex?.vendorName ?? '');
    _descCtrl = TextEditingController(text: ex?.description ?? '');
    final initAmt = ex != null
        ? (_vatMode == 'EXCLUDE_VAT' ? ex.amountBeforeVat : ex.totalAmount)
        : null;
    _amountCtrl = TextEditingController(
      text: initAmt != null ? initAmt.toStringAsFixed(2) : '',
    );
    _whtRate = ex?.whtRate ?? 0.0;
    final opts = List<double>.from(_presetWhtRates);
    if (!opts.any((r) => (r - _whtRate).abs() < 1e-6)) {
      opts.add(_whtRate);
      opts.sort();
    } else {
      _whtRate = opts.firstWhere((r) => (r - _whtRate).abs() < 1e-6);
    }
    _whtOptions = opts;
  }

  @override
  void dispose() {
    _vendorCtrl.dispose();
    _descCtrl.dispose();
    _amountCtrl.dispose();
    super.dispose();
  }

  String _whtLabel(double rate) {
    if ((rate - 0.0).abs() < 1e-6) return 'ไม่หัก (0%)';
    if ((rate - 1.0).abs() < 1e-6) return '1% (ขนส่ง)';
    if ((rate - 2.0).abs() < 1e-6) return '2% (โฆษณา)';
    if ((rate - 3.0).abs() < 1e-6) return '3% (ค่าบริการ/รับเหมา)';
    if ((rate - 5.0).abs() < 1e-6) return '5% (ค่าเช่า)';
    return '${_fmtRate(rate)}% (กำหนดเอง)';
  }

  @override
  Widget build(BuildContext context) {
    final ex = widget.existing;
    final amtLabel = _vatMode == 'EXCLUDE_VAT'
        ? 'จำนวนเงินก่อน VAT (บาท) *'
        : (_vatMode == 'INCLUDE_VAT' ? 'จำนวนเงินรวม VAT (บาท) *' : 'จำนวนเงิน (บาท) *');

    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        title: Text(ex != null ? 'แก้ไขค่าใช้จ่าย (${ex.expNumber})' : 'บันทึกค่าใช้จ่าย (EXP)'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(controller: _vendorCtrl, decoration: const InputDecoration(labelText: 'ชื่อผู้รับเงิน / ร้านค้า *')),
              TextField(controller: _descCtrl, decoration: const InputDecoration(labelText: 'รายละเอียดค่าใช้จ่าย *')),
              DropdownButtonFormField<String>(
                initialValue: _vatModes.contains(_vatMode) ? _vatMode : 'NO_VAT',
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'ภาษีมูลค่าเพิ่ม (VAT)'),
                items: const [
                  DropdownMenuItem(value: 'NO_VAT', child: Text('ไม่มี VAT (0%)', overflow: TextOverflow.ellipsis)),
                  DropdownMenuItem(value: 'EXCLUDE_VAT', child: Text('แยก VAT 7% (Exclude)', overflow: TextOverflow.ellipsis)),
                  DropdownMenuItem(value: 'INCLUDE_VAT', child: Text('รวม VAT 7% แล้ว (Include)', overflow: TextOverflow.ellipsis)),
                ],
                onChanged: (v) => setState(() => _vatMode = v ?? 'NO_VAT'),
              ),
              TextField(
                controller: _amountCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(labelText: amtLabel),
              ),
              DropdownButtonFormField<double>(
                initialValue: _whtOptions.contains(_whtRate) ? _whtRate : _whtOptions.first,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'หัก ณ ที่จ่าย'),
                items: _whtOptions
                    .map((r) => DropdownMenuItem<double>(
                          value: r,
                          child: Text(_whtLabel(r), overflow: TextOverflow.ellipsis),
                        ))
                    .toList(),
                onChanged: (v) => setState(() => _whtRate = v ?? 0.0),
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
                    if (_vendorCtrl.text.trim().isEmpty) {
                      setState(() => _errorText = 'กรุณากรอกชื่อผู้รับเงิน / ร้านค้า');
                      return;
                    }
                    if (_descCtrl.text.trim().isEmpty) {
                      setState(() => _errorText = 'กรุณากรอกรายละเอียดค่าใช้จ่าย');
                      return;
                    }
                    final parsedAmt = _parseNum(_amountCtrl.text);
                    final roundedAmt =
                        (parsedAmt != null && parsedAmt.isFinite)
                            ? ErpCalc.round2(parsedAmt)
                            : 0.0;
                    if (parsedAmt == null ||
                        !parsedAmt.isFinite ||
                        roundedAmt < 0.01 ||
                        parsedAmt > ErpCalc.maxSafeBaht) {
                      setState(() => _errorText = 'กรุณากรอกจำนวนเงินตั้งแต่ 0.01 บาทขึ้นไปและไม่เกินขอบเขต');
                      return;
                    }
                    setState(() {
                      _errorText = null;
                      _saving = true;
                    });
                    try {
                      final db = AppDatabase.instance;
                      final access = await db.getCloudAccessState();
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
                      ErpExpenseModel? baseExp;
                      if (ex != null) {
                        baseExp = await db.getErpExpense(ex.id);
                        if (baseExp == null) {
                          if (mounted) {
                            setState(() {
                              _saving = false;
                              _errorText = 'รายการค่าใช้จ่ายนี้ถูกลบออกจากระบบแล้ว ไม่สามารถบันทึกการแก้ไขได้';
                            });
                          }
                          return;
                        }
                      }
                      final now = DateTime.now();
                      final amt = ErpCalc.round2(parsedAmt);
                      final vatRate = baseExp?.vatRate ?? 7.0;
                      final calc = ErpCalc.calculateExpenseTotals(
                        amount: amt,
                        vatMode: _vatMode,
                        vatRate: vatRate,
                        whtRate: _whtRate,
                      );
                      String expNumber = baseExp?.expNumber ?? '';
                      if (expNumber.isEmpty) {
                        final allExps = await db.listErpExpenses(includeDeleted: true);
                        expNumber = _nextSeqCode(
                          'EXP${DateFormat('yyyyMM').format(now)}',
                          allExps.map((e) => e.expNumber),
                        );
                      }
                      await db.upsertErpExpense(ErpExpenseModel(
                        id: baseExp?.id ?? db.generateLocalId('exp'),
                        expNumber: expNumber,
                        expenseDate: baseExp?.expenseDate ?? DateFormat('yyyy-MM-dd').format(now),
                        vendorContactId: baseExp?.vendorContactId,
                        vendorName: _vendorCtrl.text.trim(),
                        vendorTaxId: baseExp?.vendorTaxId ?? '',
                        vendorAddress: baseExp?.vendorAddress ?? '',
                        category: baseExp?.category ?? 'ค่าวัสดุอุปกรณ์ (อลูมิเนียม/กระจก/ฮาร์ดแวร์)',
                        description: _descCtrl.text.trim(),
                        referenceNo: baseExp?.referenceNo ?? '',
                        vatMode: _vatMode,
                        vatRate: vatRate,
                        amountBeforeVat: calc.amountBeforeVat,
                        vatAmount: calc.vatAmount,
                        totalAmount: calc.totalAmount,
                        whtRate: _whtRate,
                        whtAmount: calc.whtAmount,
                        netPaid: calc.netPaid,
                        paymentMethod: baseExp?.paymentMethod ?? 'TRANSFER',
                        status: baseExp?.status ?? 'PAID',
                        note: baseExp?.note ?? '',
                        updatedAt: now.toUtc().toIso8601String(),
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
                          _errorText = 'บันทึกค่าใช้จ่ายไม่สำเร็จ: $e';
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

class _ErpWhtCertDialog extends StatefulWidget {
  final ErpWhtCertModel? existing;
  const _ErpWhtCertDialog({required this.existing});

  @override
  State<_ErpWhtCertDialog> createState() => _ErpWhtCertDialogState();
}

class _ErpWhtCertDialogState extends State<_ErpWhtCertDialog> {
  static const _formTypes = ['PND3', 'PND53', 'PND1A'];
  static const _quickRates = [0.0, 1.0, 2.0, 3.0, 5.0, 10.0];

  late final TextEditingController _nameCtrl;
  late final TextEditingController _taxCtrl;
  late final TextEditingController _addrCtrl;
  late final TextEditingController _descCtrl;
  late final TextEditingController _amtCtrl;
  late final TextEditingController _rateCtrl;
  late String _formType;
  String? _errorText;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final ex = widget.existing;
    _nameCtrl = TextEditingController(text: ex?.payeeName ?? '');
    _taxCtrl = TextEditingController(text: ex?.payeeTaxId ?? '');
    _addrCtrl = TextEditingController(text: ex?.payeeAddress ?? '');
    _descCtrl = TextEditingController(
      text: ex?.incomeDescription ?? 'ค่าจ้างทำของ / ค่าบริการติดตั้ง',
    );
    _amtCtrl = TextEditingController(
      text: ex != null ? ex.amountPaid.toStringAsFixed(2) : '',
    );
    final initRate = ex?.whtRate ?? 3.0;
    _rateCtrl = TextEditingController(text: _fmtRate(initRate));
    final rawForm = ex?.formType ?? 'PND3';
    _formType = _formTypes.contains(rawForm) ? rawForm : 'PND3';
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _taxCtrl.dispose();
    _addrCtrl.dispose();
    _descCtrl.dispose();
    _amtCtrl.dispose();
    _rateCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ex = widget.existing;
    final parsedRate = _parseNum(_rateCtrl.text);

    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        title: Text(ex != null ? 'แก้ไข 50 ทวิ (${ex.certNumber})' : 'ออกหนังสือรับรอง 50 ทวิ'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DropdownButtonFormField<String>(
                initialValue: _formTypes.contains(_formType) ? _formType : 'PND3',
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'ประเภทแบบ'),
                items: const [
                  DropdownMenuItem(value: 'PND3', child: Text('ภ.ง.ด.3 (บุคคลธรรมดา)', overflow: TextOverflow.ellipsis)),
                  DropdownMenuItem(value: 'PND53', child: Text('ภ.ง.ด.53 (นิติบุคคล)', overflow: TextOverflow.ellipsis)),
                  DropdownMenuItem(value: 'PND1A', child: Text('ภ.ง.ด.1ก (เงินเดือน)', overflow: TextOverflow.ellipsis)),
                ],
                onChanged: (v) => setState(() => _formType = v ?? 'PND3'),
              ),
              TextField(controller: _nameCtrl, decoration: const InputDecoration(labelText: 'ชื่อผู้ถูกหักภาษี *')),
              TextField(controller: _taxCtrl, decoration: const InputDecoration(labelText: 'เลขบัตร ปชช. / Tax ID')),
              TextField(controller: _addrCtrl, decoration: const InputDecoration(labelText: 'ที่อยู่')),
              TextField(controller: _descCtrl, decoration: const InputDecoration(labelText: 'ประเภทเงินได้')),
              TextField(
                controller: _amtCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'จำนวนเงินที่จ่าย (บาท) *'),
              ),
              TextField(
                controller: _rateCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(labelText: 'อัตราภาษีหัก ณ ที่จ่าย (%)'),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: _quickRates.map((r) {
                  final selected = parsedRate != null && (parsedRate - r).abs() < 1e-6;
                  return ChoiceChip(
                    label: Text('${_fmtRate(r)}%', style: const TextStyle(fontSize: 11.5)),
                    selected: selected,
                    onSelected: (_) => setState(() => _rateCtrl.text = _fmtRate(r)),
                  );
                }).toList(),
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
                      setState(() => _errorText = 'กรุณากรอกชื่อผู้ถูกหักภาษี');
                      return;
                    }
                    final parsedPaid = _parseNum(_amtCtrl.text);
                    final roundedPaid =
                        (parsedPaid != null && parsedPaid.isFinite)
                            ? ErpCalc.round2(parsedPaid)
                            : 0.0;
                    if (parsedPaid == null ||
                        !parsedPaid.isFinite ||
                        roundedPaid < 0.01 ||
                        parsedPaid > ErpCalc.maxSafeBaht) {
                      setState(() => _errorText = 'กรุณากรอกจำนวนเงินที่จ่ายตั้งแต่ 0.01 บาทขึ้นไปและไม่เกินขอบเขต');
                      return;
                    }
                    final rawRate = _parseNum(_rateCtrl.text);
                    if (rawRate == null || !rawRate.isFinite || rawRate < 0 || rawRate > 100) {
                      setState(() => _errorText = 'กรุณากรอกอัตราภาษีระหว่าง 0 - 100%');
                      return;
                    }
                    setState(() {
                      _errorText = null;
                      _saving = true;
                    });
                    try {
                      final db = AppDatabase.instance;
                      final access = await db.getCloudAccessState();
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
                      final now = DateTime.now();
                      final paid = roundedPaid;
                      final rate = ErpCalc.round2(rawRate.clamp(0.0, 100.0));
                      ErpWhtCertModel? baseCert;
                      if (ex != null) {
                        baseCert = await db.getErpWhtCert(ex.id);
                        if (baseCert == null) {
                          if (mounted) {
                            setState(() {
                              _saving = false;
                              _errorText = 'หนังสือรับรอง 50 ทวิ นี้ถูกลบออกจากระบบแล้ว ไม่สามารถบันทึกการแก้ไขได้';
                            });
                          }
                          return;
                        }
                      }
                      final cond = baseCert?.payerCondition ?? 'WITHHOLD';
                      final amountAndRateUnchanged = baseCert != null &&
                          (paid - baseCert.amountPaid).abs() < 0.005 &&
                          (rate - baseCert.whtRate).abs() < 0.005;
                      final double tax;
                      if (amountAndRateUnchanged &&
                          baseCert.whtAmount.isFinite &&
                          baseCert.whtAmount >= 0) {
                        tax = ErpCalc.round2(baseCert.whtAmount);
                      } else if (cond == 'PAY_ALWAYS' && rate > 0 && rate < 100) {
                        tax = ErpCalc.round2(paid * (rate / (100.0 - rate)));
                      } else {
                        tax = ErpCalc.round2(paid * (rate / 100.0));
                      }
                      String certNumber = baseCert?.certNumber ?? '';
                      if (certNumber.isEmpty) {
                        final allCerts = await db.listErpWhtCerts(includeDeleted: true);
                        certNumber = _nextSeqCode(
                          'WT${DateFormat('yyyyMM').format(now)}',
                          allCerts.map((c) => c.certNumber),
                        );
                      }
                      await db.upsertErpWhtCert(ErpWhtCertModel(
                        id: baseCert?.id ?? db.generateLocalId('wht'),
                        certNumber: certNumber,
                        bookNo: baseCert?.bookNo ?? '',
                        seqNo: baseCert?.seqNo ?? '',
                        formType: _formType,
                        payeeContactId: baseCert?.payeeContactId,
                        payeeName: _nameCtrl.text.trim(),
                        payeeTaxId: _taxCtrl.text.trim(),
                        payeeAddress: _addrCtrl.text.trim(),
                        paymentDate: baseCert?.paymentDate ?? DateFormat('yyyy-MM-dd').format(now),
                        incomeTypeCode: baseCert?.incomeTypeCode ?? '40_8_SERVICE',
                        incomeDescription: _descCtrl.text.trim(),
                        amountPaid: paid,
                        whtRate: rate,
                        whtAmount: tax,
                        bahtText: ThaiBahtText.convert(tax),
                        payerCondition: baseCert?.payerCondition ?? 'WITHHOLD',
                        linkedExpenseId: baseCert?.linkedExpenseId,
                        status: baseCert?.status ?? 'ISSUED',
                        note: baseCert?.note ?? '',
                        updatedAt: now.toUtc().toIso8601String(),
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
                          _errorText = 'บันทึก 50 ทวิ ไม่สำเร็จ: $e';
                        });
                      }
                    }
                  },
            child: Text(ex != null ? 'บันทึกการแก้ไข' : 'ออก 50 ทวิ'),
          ),
        ],
      ),
    );
  }
}
