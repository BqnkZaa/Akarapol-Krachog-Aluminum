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

class ErpPayrollScreen extends StatefulWidget {
  const ErpPayrollScreen({super.key});

  @override
  State<ErpPayrollScreen> createState() => _ErpPayrollScreenState();
}

class _ErpPayrollScreenState extends State<ErpPayrollScreen> {
  List<ErpPayrollRunModel> _runs = [];
  List<ErpEmployeeModel> _employees = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = AppDatabase.instance;
    final runs = await db.listErpPayrollRuns();
    final emps = await db.listErpEmployees();
    if (mounted) {
      setState(() {
        _runs = runs;
        _employees = emps;
      });
    }
  }

  Future<void> _addOrEditEmployee({ErpEmployeeModel? existing}) async {
    final codeCtrl = TextEditingController(
      text: existing?.empCode ?? (_employees.length + 1).toString().padLeft(3, '0'),
    );
    final nameCtrl = TextEditingController(text: existing?.fullName ?? '');
    final nickCtrl = TextEditingController(text: existing?.nickname ?? '');
    final rateCtrl = TextEditingController(
      text: existing != null ? existing.baseWageRate.toStringAsFixed(0) : '500',
    );
    String wageType = existing?.wageType ?? 'DAILY';
    String payMethod = existing?.paymentMethod ?? 'TRANSFER';
    bool sso = existing?.ssoEnabled ?? true;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text(existing != null ? 'แก้ไขข้อมูลช่าง' : 'เพิ่มช่าง / พนักงาน'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: codeCtrl, decoration: const InputDecoration(labelText: 'รหัส (เช่น 001)')),
                TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'ชื่อ-นามสกุล *')),
                TextField(controller: nickCtrl, decoration: const InputDecoration(labelText: 'ชื่อเล่น')),
                DropdownButtonFormField<String>(
                  initialValue: wageType,
                  decoration: const InputDecoration(labelText: 'รูปแบบค่าจ้าง'),
                  items: const [
                    DropdownMenuItem(value: 'DAILY', child: Text('รายวัน (บาท/วัน)')),
                    DropdownMenuItem(value: 'MONTHLY', child: Text('รายเดือน (บาท/เดือน)')),
                  ],
                  onChanged: (v) => setDlg(() => wageType = v ?? 'DAILY'),
                ),
                TextField(
                  controller: rateCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: wageType == 'DAILY' ? 'ค่าแรงรายวัน (บาท/วัน)' : 'เงินเดือนเต็มเดือน (บาท)',
                  ),
                ),
                DropdownButtonFormField<String>(
                  initialValue: payMethod,
                  items: const [
                    DropdownMenuItem(value: 'TRANSFER', child: Text('เงินโอน (Transfer)')),
                    DropdownMenuItem(value: 'CASH', child: Text('เงินสด (Cash)')),
                  ],
                  onChanged: (v) => setDlg(() => payMethod = v ?? 'TRANSFER'),
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: sso,
                  onChanged: (v) => setDlg(() => sso = v ?? true),
                  title: const Text('หักประกันสังคม 5%'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('ยกเลิก')),
            ElevatedButton(
              onPressed: () async {
                if (nameCtrl.text.trim().isEmpty) return;
                await AppDatabase.instance.upsertErpEmployee(ErpEmployeeModel(
                  id: existing?.id ?? AppDatabase.instance.generateLocalId('emp'),
                  empCode: codeCtrl.text.trim(),
                  fullName: nameCtrl.text.trim(),
                  nickname: nickCtrl.text.trim(),
                  department: existing?.department ?? 'ประกอบติดตั้ง',
                  wageType: wageType,
                  baseWageRate: double.tryParse(rateCtrl.text) ?? 500,
                  paymentMethod: payMethod,
                  bankName: existing?.bankName ?? '',
                  bankAccountNo: existing?.bankAccountNo ?? '',
                  ssoEnabled: sso,
                  isActive: existing?.isActive ?? true,
                  updatedAt: DateTime.now().toUtc().toIso8601String(),
                  syncStatus: 'pending',
                ));
                CloudSyncService.instance.syncNow();
                if (ctx.mounted) Navigator.pop(ctx, true);
              },
              child: const Text('บันทึก'),
            ),
          ],
        ),
      ),
    );
    codeCtrl.dispose();
    nameCtrl.dispose();
    nickCtrl.dispose();
    rateCtrl.dispose();
    if (ok == true) await _load();
  }

  Future<void> _createBiWeeklyPayrollRun() async {
    final now = DateTime.now();
    String cycleType = now.day <= 15 ? 'FIRST_HALF' : 'SECOND_HALF';
    DateTime calcStart(String c) {
      if (c == 'FIRST_HALF') {
        final prevMonth = DateTime(now.year, now.month - 1, 26);
        return prevMonth;
      }
      return DateTime(now.year, now.month, 11);
    }

    DateTime calcEnd(String c) {
      if (c == 'FIRST_HALF') return DateTime(now.year, now.month, 10);
      return DateTime(now.year, now.month, 25);
    }

    final titleCtrl = TextEditingController();
    void syncTitle(String c) {
      final s = DateFormat('yyyy-MM-dd').format(calcStart(c));
      final e = DateFormat('yyyy-MM-dd').format(calcEnd(c));
      final label = c == 'FIRST_HALF' ? 'รอบครึ่งเดือนแรก' : 'รอบครึ่งเดือนหลัง';
      titleCtrl.text = 'ค่าแรง$label (${ErpCalc.formatThaiDate(s)} – ${ErpCalc.formatThaiDate(e)})';
    }

    syncTitle(cycleType);

    final createdRun = await showDialog<ErpPayrollRunModel?>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('สร้างรอบจ่ายค่าแรงครึ่งเดือน'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: cycleType,
                  decoration: const InputDecoration(labelText: 'รอบตัดยอด'),
                  items: const [
                    DropdownMenuItem(value: 'FIRST_HALF', child: Text('รอบที่ 1: วันที่ 26 – 10 (จ่ายวันที่ 15)')),
                    DropdownMenuItem(value: 'SECOND_HALF', child: Text('รอบที่ 2: วันที่ 11 – 25 (จ่ายสิ้นเดือน)')),
                  ],
                  onChanged: (v) {
                    if (v == null) return;
                    setDlg(() {
                      cycleType = v;
                      syncTitle(v);
                    });
                  },
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: titleCtrl,
                  decoration: const InputDecoration(labelText: 'ชื่อรอบจ่ายค่าแรง'),
                ),
                const SizedBox(height: 8),
                Text(
                  'ระบบจะดึงรายชื่อช่างที่ใช้งานอยู่ ${_employees.where((e) => e.isActive).length} คนเข้าตารางให้อัตโนมัติ',
                  style: const TextStyle(fontSize: 12, color: ToolkitColors.slateMuted),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, null), child: const Text('ยกเลิก')),
            ElevatedButton(
              onPressed: () async {
                final db = AppDatabase.instance;
                final sIso = DateFormat('yyyy-MM-dd').format(calcStart(cycleType));
                final eIso = DateFormat('yyyy-MM-dd').format(calcEnd(cycleType));
                final payIso = DateFormat('yyyy-MM-dd').format(now);
                final ym = DateFormat('yyyyMM').format(now);
                final seq = (_runs.length + 1).toString().padLeft(4, '0');
                final activeEmps = _employees.where((e) => e.isActive).toList();
                final items = activeEmps.map((emp) {
                  final defaultDays = emp.wageType == 'MONTHLY' ? 0.5 : 13.0;
                  final calc = ErpCalc.calculatePayrollItem(
                    workDays: defaultDays,
                    wageRate: emp.baseWageRate,
                    ssoEnabled: emp.ssoEnabled,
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
                    grossPay: calc.grossPay,
                    netPay: calc.netPay,
                  );
                }).toList();
                final totalGross = ErpCalc.round2(items.fold(0.0, (a, b) => a + b.grossPay));
                final totalSso = ErpCalc.round2(items.fold(0.0, (a, b) => a + b.ssoEmployee));
                final totalNet = ErpCalc.round2(items.fold(0.0, (a, b) => a + b.netPay));
                final run = ErpPayrollRunModel(
                  id: db.generateLocalId('pr'),
                  runCode: 'PR$ym$seq',
                  title: titleCtrl.text.trim().isNotEmpty ? titleCtrl.text.trim() : 'ค่าแรงรอบ $ym',
                  cycleType: cycleType,
                  periodStart: sIso,
                  periodEnd: eIso,
                  payDate: payIso,
                  status: 'DRAFT',
                  totalGross: totalGross,
                  totalSso: totalSso,
                  totalNetPay: totalNet,
                  items: items,
                  updatedAt: now.toUtc().toIso8601String(),
                  syncStatus: 'pending',
                );
                await db.upsertErpPayrollRun(run);
                CloudSyncService.instance.syncNow();
                if (ctx.mounted) Navigator.pop(ctx, run);
              },
              child: const Text('สร้างและกรอกวันทำงาน'),
            ),
          ],
        ),
      ),
    );
    titleCtrl.dispose();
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

  Future<void> _sharePayslips(ErpPayrollRunModel run) async {
    final shop = await AppDatabase.instance.getShopInfo();
    final bytes = await ErpPayrollPdfGenerator.buildPayslips(
      run: run,
      companyName: shop.shopName.isNotEmpty ? shop.shopName : 'บริษัท อัครพลกระจกอลูมิเนียม จำกัด',
    );
    await Printing.sharePdf(bytes: bytes, filename: 'payslips-${run.runCode}.pdf');
  }

  @override
  Widget build(BuildContext context) {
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
                                      child: Text(r.title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5)),
                                    ),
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
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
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
                                    const SizedBox(width: 8),
                                    ElevatedButton.icon(
                                      onPressed: () => _sharePayslips(r),
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: ToolkitColors.royalBlue,
                                        foregroundColor: Colors.white,
                                      ),
                                      icon: const Icon(Icons.picture_as_pdf_outlined, size: 16),
                                      label: const Text('สลิป PDF', style: TextStyle(fontSize: 12)),
                                    ),
                                  ],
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
                          trailing: const Icon(Icons.edit_outlined, size: 18, color: ToolkitColors.slateMuted),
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
  late String _status;
  late List<ErpPayrollItemModel> _items;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _status = widget.run.status;
    _items = List<ErpPayrollItemModel>.from(widget.run.items);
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
    final days = workDays ?? it.workDays;
    final ot = otAmount ?? it.otAmount;
    final allow = allowanceAmount ?? it.allowanceAmount;
    final otherAdd = otherAddAmount ?? it.otherAddAmount;
    final adv = advanceDeduct ?? it.advanceDeduct;
    final abs = absenceDeduct ?? it.absenceDeduct;
    final sso = ssoEnabled ?? it.ssoEnabled;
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
      ssoEmployee: calc.ssoEmployee,
      grossPay: calc.grossPay,
      netPay: calc.netPay,
      note: it.note,
    );
  }

  void _bulkFillDailyDays(double days) {
    setState(() {
      _items = _items
          .map((it) => it.wageType == 'DAILY' ? _recalc(it, workDays: days) : it)
          .toList();
    });
  }

  Future<void> _syncNewEmployees() async {
    final db = AppDatabase.instance;
    final active = (await db.listErpEmployees()).where((e) => e.isActive).toList();
    final existingIds = _items.map((e) => e.employeeId).toSet();
    int added = 0;
    for (final emp in active) {
      if (existingIds.contains(emp.id)) continue;
      final days = emp.wageType == 'MONTHLY' ? 0.5 : 13.0;
      final calc = ErpCalc.calculatePayrollItem(
        workDays: days,
        wageRate: emp.baseWageRate,
        ssoEnabled: emp.ssoEnabled,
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
        grossPay: calc.grossPay,
        netPay: calc.netPay,
      ));
      added++;
    }
    if (mounted) {
      setState(() {});
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            added > 0 ? 'ดึงช่างเพิ่มใหม่เข้ารอบแล้ว $added คน' : 'รายชื่อช่างครบทุกคนแล้ว',
          ),
        ),
      );
    }
  }

  Future<void> _editItemDialog(int idx) async {
    final it = _items[idx];
    final daysCtrl = TextEditingController(text: it.workDays.toString());
    final otCtrl = TextEditingController(text: it.otAmount.toStringAsFixed(0));
    final allowCtrl = TextEditingController(text: it.allowanceAmount.toStringAsFixed(0));
    final otherAddCtrl = TextEditingController(text: it.otherAddAmount.toStringAsFixed(0));
    final advCtrl = TextEditingController(text: it.advanceDeduct.toStringAsFixed(0));
    final absCtrl = TextEditingController(text: it.absenceDeduct.toStringAsFixed(0));
    bool sso = it.ssoEnabled;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text('${it.empCode} ${it.employeeName}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: daysCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: it.wageType == 'DAILY'
                        ? 'จำนวนวันทำงาน (รองรับครึ่งวัน เช่น 12.5)'
                        : 'สัดส่วนเดือน (ครึ่งเดือน = 0.5)',
                  ),
                ),
                TextField(
                  controller: otCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'ค่าล่วงเวลา OT (บาท)'),
                ),
                TextField(
                  controller: allowCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'เบี้ยเลี้ยง / ค่าเดินทาง (บาท)'),
                ),
                TextField(
                  controller: otherAddCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'เงินเพิ่มอื่นๆ (บาท)'),
                ),
                TextField(
                  controller: advCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'หักเบิกล่วงหน้า (บาท)'),
                ),
                TextField(
                  controller: absCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'หักขาด/สาย (บาท)'),
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: sso,
                  onChanged: (v) => setDlg(() => sso = v ?? false),
                  title: const Text('หักประกันสังคม 5% (เพดานครึ่งเดือน 375฿)'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('ยกเลิก')),
            ElevatedButton(
              onPressed: () {
                setState(() {
                  _items[idx] = _recalc(
                    it,
                    workDays: double.tryParse(daysCtrl.text) ?? it.workDays,
                    otAmount: double.tryParse(otCtrl.text) ?? 0,
                    allowanceAmount: double.tryParse(allowCtrl.text) ?? 0,
                    otherAddAmount: double.tryParse(otherAddCtrl.text) ?? 0,
                    advanceDeduct: double.tryParse(advCtrl.text) ?? 0,
                    absenceDeduct: double.tryParse(absCtrl.text) ?? 0,
                    ssoEnabled: sso,
                  );
                });
                Navigator.pop(ctx, true);
              },
              child: const Text('อัปเดตแถวนี้'),
            ),
          ],
        ),
      ),
    );
    daysCtrl.dispose();
    otCtrl.dispose();
    allowCtrl.dispose();
    otherAddCtrl.dispose();
    advCtrl.dispose();
    absCtrl.dispose();
    if (ok == true) setState(() {});
  }

  ErpPayrollRunModel _buildUpdatedRun() {
    final totalGross = ErpCalc.round2(_items.fold(0.0, (a, b) => a + b.grossPay));
    final totalSso = ErpCalc.round2(_items.fold(0.0, (a, b) => a + b.ssoEmployee));
    final totalNet = ErpCalc.round2(_items.fold(0.0, (a, b) => a + b.netPay));
    return ErpPayrollRunModel(
      id: widget.run.id,
      runCode: widget.run.runCode,
      title: widget.run.title,
      cycleType: widget.run.cycleType,
      periodStart: widget.run.periodStart,
      periodEnd: widget.run.periodEnd,
      payDate: widget.run.payDate,
      status: _status,
      totalGross: totalGross,
      totalSso: totalSso,
      totalNetPay: totalNet,
      items: _items,
      updatedAt: DateTime.now().toUtc().toIso8601String(),
      syncStatus: 'pending',
    );
  }

  Future<void> _saveRun() async {
    setState(() => _saving = true);
    final updated = _buildUpdatedRun();
    await AppDatabase.instance.upsertErpPayrollRun(updated);
    final res = await CloudSyncService.instance.syncNow();
    if (!mounted) return;
    setState(() => _saving = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          res.ok
              ? 'บันทึกรอบค่าแรงและซิงค์ขึ้นคลาวด์แล้ว'
              : 'บันทึกลงเครื่องแล้ว (จะซิงค์ขึ้นคลาวด์เมื่อออนไลน์)',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final totalGross = ErpCalc.round2(_items.fold(0.0, (a, b) => a + b.grossPay));
    final totalSso = ErpCalc.round2(_items.fold(0.0, (a, b) => a + b.ssoEmployee));
    final totalNet = ErpCalc.round2(_items.fold(0.0, (a, b) => a + b.netPay));

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.run.runCode),
        actions: [
          IconButton(
            tooltip: 'พิมพ์สลิป PDF',
            icon: const Icon(Icons.picture_as_pdf_outlined),
            onPressed: () async {
              final shop = await AppDatabase.instance.getShopInfo();
              final bytes = await ErpPayrollPdfGenerator.buildPayslips(
                run: _buildUpdatedRun(),
                companyName: shop.shopName.isNotEmpty
                    ? shop.shopName
                    : 'บริษัท อัครพลกระจกอลูมิเนียม จำกัด',
              );
              await Printing.sharePdf(bytes: bytes, filename: 'payslips-${widget.run.runCode}.pdf');
            },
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
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                        color: ToolkitColors.royalBlue,
                      ),
                    ),
                    Text(
                      'รวมรับ ฿${_money.format(totalGross)} • ปกส. ฿${_money.format(totalSso)}',
                      style: const TextStyle(fontSize: 11.5, color: ToolkitColors.slateMuted),
                    ),
                  ],
                ),
              ),
              ElevatedButton.icon(
                onPressed: _saving ? null : _saveRun,
                style: ElevatedButton.styleFrom(
                  backgroundColor: ToolkitColors.royalBlue,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                ),
                icon: const Icon(Icons.cloud_upload_outlined, size: 18),
                label: Text(_saving ? 'กำลังบันทึก...' : 'บันทึก & ซิงค์'),
              ),
            ],
          ),
        ),
      ),
      body: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            color: const Color(0xFFF8FAFC),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(widget.run.title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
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
                Row(
                  children: [
                    const Text('สถานะรอบ:', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                    const SizedBox(width: 8),
                    for (final st in ['DRAFT', 'APPROVED', 'PAID'])
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          label: Text(
                            st == 'DRAFT' ? 'ร่าง' : (st == 'APPROVED' ? 'อนุมัติแล้ว' : 'จ่ายเงินแล้ว'),
                            style: const TextStyle(fontSize: 11.5),
                          ),
                          selected: _status == st,
                          onSelected: (_) => setState(() => _status = st),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: _items.isEmpty
                ? const Center(child: Text('ไม่มีรายชื่อช่างในรอบนี้ — กด "ดึงช่างใหม่" ด้านบน'))
                : ListView.separated(
                    padding: const EdgeInsets.all(14),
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

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = AppDatabase.instance;
    final exps = await db.listErpExpenses();
    final certs = await db.listErpWhtCerts();
    if (mounted) {
      setState(() {
        _expenses = exps;
        _certs = certs;
      });
    }
  }

  Future<void> _addOrEditExpense({ErpExpenseModel? existing}) async {
    final vendorCtrl = TextEditingController(text: existing?.vendorName ?? '');
    final descCtrl = TextEditingController(text: existing?.description ?? '');
    final amountCtrl = TextEditingController(
      text: existing != null ? existing.totalAmount.toStringAsFixed(2) : '',
    );
    double whtRate = existing?.whtRate ?? 0;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text(existing != null ? 'แก้ไขค่าใช้จ่าย (${existing.expNumber})' : 'บันทึกค่าใช้จ่าย (EXP)'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: vendorCtrl, decoration: const InputDecoration(labelText: 'ชื่อผู้รับเงิน / ร้านค้า *')),
                TextField(controller: descCtrl, decoration: const InputDecoration(labelText: 'รายละเอียดค่าใช้จ่าย *')),
                TextField(
                  controller: amountCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'จำนวนเงิน (บาท) *'),
                ),
                DropdownButtonFormField<double>(
                  initialValue: whtRate,
                  decoration: const InputDecoration(labelText: 'หัก ณ ที่จ่าย'),
                  items: const [
                    DropdownMenuItem(value: 0, child: Text('ไม่หัก (0%)')),
                    DropdownMenuItem(value: 1, child: Text('1% (ขนส่ง)')),
                    DropdownMenuItem(value: 3, child: Text('3% (ค่าบริการ/รับเหมา)')),
                    DropdownMenuItem(value: 5, child: Text('5% (ค่าเช่า)')),
                  ],
                  onChanged: (v) => setDlg(() => whtRate = v ?? 0),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('ยกเลิก')),
            ElevatedButton(
              onPressed: () async {
                if (vendorCtrl.text.trim().isEmpty || descCtrl.text.trim().isEmpty) return;
                final now = DateTime.now();
                final amt = double.tryParse(amountCtrl.text) ?? 0;
                final calc = ErpCalc.calculateExpenseTotals(amount: amt, whtRate: whtRate);
                final seq = (_expenses.length + 1).toString().padLeft(4, '0');
                await AppDatabase.instance.upsertErpExpense(ErpExpenseModel(
                  id: existing?.id ?? AppDatabase.instance.generateLocalId('exp'),
                  expNumber: existing?.expNumber ?? 'EXP${DateFormat('yyyyMM').format(now)}$seq',
                  expenseDate: existing?.expenseDate ?? DateFormat('yyyy-MM-dd').format(now),
                  vendorName: vendorCtrl.text.trim(),
                  vendorTaxId: existing?.vendorTaxId ?? '',
                  vendorAddress: existing?.vendorAddress ?? '',
                  category: existing?.category ?? 'ค่าวัสดุอุปกรณ์ (อลูมิเนียม/กระจก/ฮาร์ดแวร์)',
                  description: descCtrl.text.trim(),
                  amountBeforeVat: calc.amountBeforeVat,
                  vatAmount: calc.vatAmount,
                  totalAmount: calc.totalAmount,
                  whtRate: whtRate,
                  whtAmount: calc.whtAmount,
                  netPaid: calc.netPaid,
                  updatedAt: now.toUtc().toIso8601String(),
                  syncStatus: 'pending',
                ));
                CloudSyncService.instance.syncNow();
                if (ctx.mounted) Navigator.pop(ctx, true);
              },
              child: const Text('บันทึก'),
            ),
          ],
        ),
      ),
    );
    vendorCtrl.dispose();
    descCtrl.dispose();
    amountCtrl.dispose();
    if (ok == true) await _load();
  }

  Future<void> _addOrEditWhtCert({ErpWhtCertModel? existing}) async {
    final nameCtrl = TextEditingController(text: existing?.payeeName ?? '');
    final taxCtrl = TextEditingController(text: existing?.payeeTaxId ?? '');
    final addrCtrl = TextEditingController(text: existing?.payeeAddress ?? '');
    final descCtrl = TextEditingController(
      text: existing?.incomeDescription ?? 'ค่าจ้างทำของ / ค่าบริการติดตั้ง',
    );
    final amtCtrl = TextEditingController(
      text: existing != null ? existing.amountPaid.toStringAsFixed(2) : '',
    );
    String formType = existing?.formType ?? 'PND3';
    double rate = existing?.whtRate ?? 3.0;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text(existing != null ? 'แก้ไข 50 ทวิ (${existing.certNumber})' : 'ออกหนังสือรับรอง 50 ทวิ'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: formType,
                  decoration: const InputDecoration(labelText: 'ประเภทแบบ'),
                  items: const [
                    DropdownMenuItem(value: 'PND3', child: Text('ภ.ง.ด.3 (บุคคลธรรมดา)')),
                    DropdownMenuItem(value: 'PND53', child: Text('ภ.ง.ด.53 (นิติบุคคล)')),
                    DropdownMenuItem(value: 'PND1A', child: Text('ภ.ง.ด.1ก (เงินเดือน)')),
                  ],
                  onChanged: (v) => setDlg(() => formType = v ?? 'PND3'),
                ),
                TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'ชื่อผู้ถูกหักภาษี *')),
                TextField(controller: taxCtrl, decoration: const InputDecoration(labelText: 'เลขบัตร ปชช. / Tax ID')),
                TextField(controller: addrCtrl, decoration: const InputDecoration(labelText: 'ที่อยู่')),
                TextField(controller: descCtrl, decoration: const InputDecoration(labelText: 'ประเภทเงินได้')),
                TextField(
                  controller: amtCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'จำนวนเงินที่จ่าย (บาท) *'),
                ),
                DropdownButtonFormField<double>(
                  initialValue: rate,
                  decoration: const InputDecoration(labelText: 'อัตราหัก (%)'),
                  items: const [
                    DropdownMenuItem(value: 1.0, child: Text('1%')),
                    DropdownMenuItem(value: 2.0, child: Text('2%')),
                    DropdownMenuItem(value: 3.0, child: Text('3%')),
                    DropdownMenuItem(value: 5.0, child: Text('5%')),
                  ],
                  onChanged: (v) => setDlg(() => rate = v ?? 3.0),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('ยกเลิก')),
            ElevatedButton(
              onPressed: () async {
                if (nameCtrl.text.trim().isEmpty) return;
                final now = DateTime.now();
                final paid = ErpCalc.round2(double.tryParse(amtCtrl.text) ?? 0);
                final tax = ErpCalc.round2(paid * (rate / 100.0));
                final seq = (_certs.length + 1).toString().padLeft(4, '0');
                await AppDatabase.instance.upsertErpWhtCert(ErpWhtCertModel(
                  id: existing?.id ?? AppDatabase.instance.generateLocalId('wht'),
                  certNumber: existing?.certNumber ?? 'WT${DateFormat('yyyyMM').format(now)}$seq',
                  formType: formType,
                  payeeName: nameCtrl.text.trim(),
                  payeeTaxId: taxCtrl.text.trim(),
                  payeeAddress: addrCtrl.text.trim(),
                  paymentDate: existing?.paymentDate ?? DateFormat('yyyy-MM-dd').format(now),
                  incomeDescription: descCtrl.text.trim(),
                  amountPaid: paid,
                  whtRate: rate,
                  whtAmount: tax,
                  bahtText: ThaiBahtText.convert(tax),
                  updatedAt: now.toUtc().toIso8601String(),
                  syncStatus: 'pending',
                ));
                CloudSyncService.instance.syncNow();
                if (ctx.mounted) Navigator.pop(ctx, true);
              },
              child: Text(existing != null ? 'บันทึกการแก้ไข' : 'ออก 50 ทวิ'),
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();
    taxCtrl.dispose();
    addrCtrl.dispose();
    descCtrl.dispose();
    amtCtrl.dispose();
    if (ok == true) await _load();
  }

  Future<void> _shareWhtPdf(ErpWhtCertModel cert) async {
    final shop = await AppDatabase.instance.getShopInfo();
    final bytes = await ErpWht50TawiPdfGenerator.build(cert: cert, shop: shop);
    await Printing.sharePdf(bytes: bytes, filename: '50tawi-${cert.certNumber}.pdf');
  }

  @override
  Widget build(BuildContext context) {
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
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text('${c.certNumber} (${c.formType})', style: const TextStyle(fontWeight: FontWeight.w700, color: ToolkitColors.royalBlue)),
                                      Text(c.payeeName, style: const TextStyle(fontWeight: FontWeight.w600)),
                                      Text(
                                        'จ่าย ฿${_money.format(c.amountPaid)} • หัก ${c.whtRate}% = ฿${_money.format(c.whtAmount)}',
                                        style: const TextStyle(fontSize: 12, color: ToolkitColors.slateMuted),
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'แก้ไข 50 ทวิ',
                                  onPressed: () => _addOrEditWhtCert(existing: c),
                                  icon: const Icon(Icons.edit_outlined, size: 18),
                                ),
                                ElevatedButton.icon(
                                  onPressed: () => _shareWhtPdf(c),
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
