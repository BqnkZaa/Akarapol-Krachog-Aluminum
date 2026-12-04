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

  Future<void> _addEmployee() async {
    final codeCtrl = TextEditingController(
      text: (_employees.length + 1).toString().padLeft(3, '0'),
    );
    final nameCtrl = TextEditingController();
    final nickCtrl = TextEditingController();
    final rateCtrl = TextEditingController(text: '500');
    String payMethod = 'TRANSFER';
    bool sso = true;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('เพิ่มช่าง / พนักงาน'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: codeCtrl, decoration: const InputDecoration(labelText: 'รหัส (เช่น 001)')),
                TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'ชื่อ-นามสกุล *')),
                TextField(controller: nickCtrl, decoration: const InputDecoration(labelText: 'ชื่อเล่น')),
                TextField(
                  controller: rateCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'ค่าแรงรายวัน (บาท/วัน)'),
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
                  id: AppDatabase.instance.generateLocalId('emp'),
                  empCode: codeCtrl.text.trim(),
                  fullName: nameCtrl.text.trim(),
                  nickname: nickCtrl.text.trim(),
                  baseWageRate: double.tryParse(rateCtrl.text) ?? 500,
                  paymentMethod: payMethod,
                  ssoEnabled: sso,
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
    if (ok == true) await _load();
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
        floatingActionButton: FloatingActionButton.extended(
          onPressed: _addEmployee,
          backgroundColor: ToolkitColors.royalBlue,
          foregroundColor: Colors.white,
          icon: const Icon(Icons.person_add_rounded),
          label: const Text('เพิ่มช่าง'),
        ),
        body: TabBarView(
          children: [
            // Tab 1: Payroll Runs
            _runs.isEmpty
                ? const Center(child: Text('ยังไม่มีรอบจ่ายค่าแรง — สร้างรอบจ่ายบนคอมหรือกดซิงค์'))
                : ListView.separated(
                    padding: const EdgeInsets.all(14),
                    itemCount: _runs.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (_, idx) {
                      final r = _runs[idx];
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
                              '${r.runCode} • ${r.items.length} คน • ประกันสังคม ฿${_money.format(r.totalSso)}',
                              style: const TextStyle(fontSize: 12, color: ToolkitColors.slateMuted),
                            ),
                            const SizedBox(height: 8),
                            Align(
                              alignment: Alignment.centerRight,
                              child: ElevatedButton.icon(
                                onPressed: () => _sharePayslips(r),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: ToolkitColors.royalBlue,
                                  foregroundColor: Colors.white,
                                ),
                                icon: const Icon(Icons.picture_as_pdf_outlined, size: 16),
                                label: const Text('แชร์/พิมพ์สลิปค่าจ้าง PDF', style: TextStyle(fontSize: 12)),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),

            // Tab 2: Employees
            _employees.isEmpty
                ? const Center(child: Text('ยังไม่มีรายชื่อช่าง — กดปุ่มเพิ่มช่างด้านล่าง'))
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(14, 14, 14, 80),
                    itemCount: _employees.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (_, idx) {
                      final e = _employees[idx];
                      return ListTile(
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
                      );
                    },
                  ),
          ],
        ),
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

  Future<void> _addExpense() async {
    final vendorCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    final amountCtrl = TextEditingController();
    double whtRate = 0;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('บันทึกค่าใช้จ่าย (EXP)'),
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
                  id: AppDatabase.instance.generateLocalId('exp'),
                  expNumber: 'EXP${DateFormat('yyyyMM').format(now)}$seq',
                  expenseDate: DateFormat('yyyy-MM-dd').format(now),
                  vendorName: vendorCtrl.text.trim(),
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
    if (ok == true) await _load();
  }

  Future<void> _addWhtCert() async {
    final nameCtrl = TextEditingController();
    final taxCtrl = TextEditingController();
    final addrCtrl = TextEditingController();
    final descCtrl = TextEditingController(text: 'ค่าจ้างทำของ / ค่าบริการติดตั้ง');
    final amtCtrl = TextEditingController();
    String formType = 'PND3';
    double rate = 3.0;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('ออกหนังสือรับรอง 50 ทวิ'),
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
                  id: AppDatabase.instance.generateLocalId('wht'),
                  certNumber: 'WT${DateFormat('yyyyMM').format(now)}$seq',
                  formType: formType,
                  payeeName: nameCtrl.text.trim(),
                  payeeTaxId: taxCtrl.text.trim(),
                  payeeAddress: addrCtrl.text.trim(),
                  paymentDate: DateFormat('yyyy-MM-dd').format(now),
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
              child: const Text('ออก 50 ทวิ'),
            ),
          ],
        ),
      ),
    );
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
                onPressed: _addExpense,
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
                onPressed: _addWhtCert,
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
                        return Container(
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
