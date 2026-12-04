import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:printing/printing.dart';
import '../data/app_database.dart';
import '../engine/erp_calc.dart';
import '../models/erp_models.dart';
import '../pdf/erp_document_pdf.dart';
import '../services/cloud_sync_service.dart';
import 'cloud_auth_and_sync_screen.dart';
import 'erp_payroll_and_wht_screens.dart';
import 'theme_tokens.dart';

final _moneyFmt = NumberFormat('#,##0.00');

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
  CloudSession? _session;

  @override
  void initState() {
    super.initState();
    _loadCounts();
  }

  Future<void> _loadCounts() async {
    final db = AppDatabase.instance;
    final session = await db.getCloudSession();
    final sales = await db.listErpDocuments(salesOnly: true);
    final pos = await db.listErpDocuments(poOnly: true);
    final emps = await db.listErpEmployees();
    final exps = await db.listErpExpenses();
    final whts = await db.listErpWhtCerts();
    if (!mounted) return;
    setState(() {
      _session = session;
      _salesCount = sales.length;
      _poCount = pos.length;
      _empCount = emps.length;
      _expCount = exps.length;
      _whtCount = whts.length;
    });
  }

  @override
  Widget build(BuildContext context) {
    final canOffice = _session == null || _session!.canAccessOffice;
    final canPayroll = _session == null || _session!.canAccessPayroll;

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
                    color: st.loggedIn ? const Color(0xFFECFDF5) : const Color(0xFFEFF6FF),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: st.loggedIn ? const Color(0xFF6EE7B7) : const Color(0xFF93C5FD),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        st.loggedIn ? Icons.cloud_done_rounded : Icons.cloud_queue_rounded,
                        color: st.loggedIn ? const Color(0xFF059669) : ToolkitColors.royalBlue,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              st.loggedIn
                                  ? 'ออนไลน์: ${st.userDisplayName ?? ''} (${st.userRole})'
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

            if (canOffice) ...[
              _ErpMenuTile(
                icon: Icons.description_outlined,
                color: ToolkitColors.royalBlue,
                title: 'เอกสารขาย (QT / BL / TIV / RC / CN / DN)',
                subtitle: 'แบ่งจ่ายมัดจำ • VAT 7% • WHT 3% • PDF A4 ต้นฉบับ/สำเนา ($_salesCount ฉบับ)',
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
  final VoidCallback onTap;

  const _ErpMenuTile({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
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
                  Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5)),
                  const SizedBox(height: 2),
                  Text(subtitle, style: const TextStyle(fontSize: 12, color: ToolkitColors.slateMuted)),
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

class ErpSalesDocsScreen extends StatefulWidget {
  final bool poOnly;
  const ErpSalesDocsScreen({super.key, this.poOnly = false});

  @override
  State<ErpSalesDocsScreen> createState() => _ErpSalesDocsScreenState();
}

class _ErpSalesDocsScreenState extends State<ErpSalesDocsScreen> {
  List<ErpDocumentModel> _docs = [];
  String _typeFilter = 'ALL';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final list = await AppDatabase.instance.listErpDocuments(
      docType: widget.poOnly ? 'PO' : (_typeFilter == 'ALL' ? null : _typeFilter),
      poOnly: widget.poOnly,
      salesOnly: !widget.poOnly,
    );
    if (!mounted) return;
    setState(() => _docs = list);
  }

  Future<void> _openCreateDialog() async {
    final customerCtrl = TextEditingController();
    final taxCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    final qtyCtrl = TextEditingController(text: '1');
    final priceCtrl = TextEditingController();
    String docType = widget.poOnly ? 'PO' : (_typeFilter == 'ALL' ? 'QT' : _typeFilter);
    String vatMode = 'EXCLUDE_VAT';
    bool whtEnabled = false;

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) => Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            16,
            16,
            MediaQuery.of(ctx).viewInsets.bottom + 20,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  widget.poOnly ? 'สร้างใบสั่งซื้อ (PO)' : 'สร้างเอกสารขายใหม่',
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 12),
                if (!widget.poOnly)
                  DropdownButtonFormField<String>(
                    initialValue: docType,
                    decoration: const InputDecoration(labelText: 'ประเภทเอกสาร', border: OutlineInputBorder()),
                    items: const [
                      DropdownMenuItem(value: 'QT', child: Text('QT — ใบเสนอราคา')),
                      DropdownMenuItem(value: 'BL', child: Text('BL — ใบวางบิล / แจ้งหนี้')),
                      DropdownMenuItem(value: 'TIV', child: Text('TIV — ใบกำกับภาษี')),
                      DropdownMenuItem(value: 'RC', child: Text('RC — ใบเสร็จรับเงิน')),
                      DropdownMenuItem(value: 'CN', child: Text('CN — ใบลดหนี้')),
                      DropdownMenuItem(value: 'DN', child: Text('DN — ใบเพิ่มหนี้')),
                    ],
                    onChanged: (v) => setModal(() => docType = v ?? 'QT'),
                  ),
                const SizedBox(height: 10),
                TextField(
                  controller: customerCtrl,
                  decoration: InputDecoration(
                    labelText: widget.poOnly ? 'ชื่อผู้ขาย / ผู้รับเหมา *' : 'ชื่อลูกค้า / บริษัท *',
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: taxCtrl,
                  decoration: const InputDecoration(
                    labelText: 'เลขประจำตัวผู้เสียภาษี (13 หลัก)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: descCtrl,
                  decoration: const InputDecoration(
                    labelText: 'รายละเอียดรายการงาน *',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: qtyCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(labelText: 'จำนวน', border: OutlineInputBorder()),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: TextField(
                        controller: priceCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(labelText: 'ราคา/หน่วย (บาท)', border: OutlineInputBorder()),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: vatMode,
                  decoration: const InputDecoration(labelText: 'ภาษีมูลค่าเพิ่ม (VAT 7%)', border: OutlineInputBorder()),
                  items: const [
                    DropdownMenuItem(value: 'EXCLUDE_VAT', child: Text('ไม่รวมภาษี (Exclude VAT 7%)')),
                    DropdownMenuItem(value: 'INCLUDE_VAT', child: Text('รวมภาษีแล้ว (Include VAT 7%)')),
                    DropdownMenuItem(value: 'NO_VAT', child: Text('ไม่มี VAT (0%)')),
                  ],
                  onChanged: (v) => setModal(() => vatMode = v ?? 'EXCLUDE_VAT'),
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: whtEnabled,
                  onChanged: (v) => setModal(() => whtEnabled = v ?? false),
                  title: const Text('หักภาษี ณ ที่จ่าย 3% (WHT)', style: TextStyle(fontSize: 13.5)),
                ),
                const SizedBox(height: 12),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: ToolkitColors.royalBlue,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                  ),
                  onPressed: () async {
                    if (customerCtrl.text.trim().isEmpty || descCtrl.text.trim().isEmpty) return;
                    final qty = double.tryParse(qtyCtrl.text) ?? 1;
                    final price = double.tryParse(priceCtrl.text) ?? 0;
                    final totals = ErpCalc.calculateDocumentTotals(
                      items: [(quantity: qty, unitPrice: price, discount: 0)],
                      vatMode: vatMode,
                      whtEnabled: whtEnabled,
                    );
                    final now = DateTime.now();
                    final isoDate = DateFormat('yyyy-MM-dd').format(now);
                    final ym = DateFormat('yyyyMM').format(now);
                    final seq = (_docs.length + 1).toString().padLeft(4, '0');
                    final doc = ErpDocumentModel(
                      id: AppDatabase.instance.generateLocalId('doc'),
                      docType: docType,
                      docNumber: '$docType$ym$seq',
                      status: 'PENDING',
                      issueDate: isoDate,
                      customerName: customerCtrl.text.trim(),
                      customerTaxId: taxCtrl.text.trim(),
                      vatMode: vatMode,
                      vatRate: 7,
                      subtotal: totals.subtotal,
                      priceBeforeVat: totals.priceBeforeVat,
                      vatAmount: totals.vatAmount,
                      grandTotal: totals.grandTotal,
                      whtEnabled: whtEnabled,
                      whtRate: 3,
                      whtAmount: totals.whtAmount,
                      netPayable: totals.netPayable,
                      bahtText: totals.bahtText,
                      items: [
                        ErpDocLineModel(
                          itemCode: '01',
                          description: descCtrl.text.trim(),
                          quantity: qty,
                          unit: 'ชุด',
                          unitPrice: price,
                          lineTotal: totals.itemTotals.first,
                        ),
                      ],
                      updatedAt: now.toUtc().toIso8601String(),
                      syncStatus: 'pending',
                    );
                    await AppDatabase.instance.upsertErpDocument(doc);
                    CloudSyncService.instance.syncNow();
                    if (ctx.mounted) Navigator.pop(ctx, true);
                  },
                  child: const Text('บันทึกเอกสาร (ออฟไลน์ + ซิงค์คลาวด์)', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (saved == true) await _load();
  }

  Future<void> _shareDocPdf(ErpDocumentModel doc, String copyMode) async {
    final shop = await AppDatabase.instance.getShopInfo();
    final bytes = await ErpDocumentPdfGenerator.build(
      doc: doc,
      shop: shop,
      copyMode: copyMode,
    );
    await Printing.sharePdf(bytes: bytes, filename: '${doc.docNumber}.pdf');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.poOnly ? 'ใบสั่งซื้อ (PO)' : 'เอกสารขาย (QT/BL/TIV/RC)')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openCreateDialog,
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
                children: ['ALL', 'QT', 'BL', 'TIV', 'RC', 'CN', 'DN'].map((t) {
                  final active = _typeFilter == t;
                  return Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(t == 'ALL' ? 'ทั้งหมด' : t),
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
                                Text(
                                  d.docNumber,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: ToolkitColors.royalBlue,
                                    fontSize: 14,
                                  ),
                                ),
                                Text(
                                  '฿${_moneyFmt.format(d.grandTotal)}',
                                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                                ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(d.customerName, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
                            Text(
                              '${ErpCalc.formatThaiDate(d.issueDate)} • สถานะ: ${d.status}${d.installmentLabel.isNotEmpty ? ' • ${d.installmentLabel}' : ''}',
                              style: const TextStyle(fontSize: 12, color: ToolkitColors.slateMuted),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                OutlinedButton.icon(
                                  onPressed: () => _shareDocPdf(d, 'ORIGINAL'),
                                  icon: const Icon(Icons.picture_as_pdf_outlined, size: 16),
                                  label: const Text('PDF ต้นฉบับ', style: TextStyle(fontSize: 12)),
                                ),
                                const SizedBox(width: 8),
                                ElevatedButton.icon(
                                  onPressed: () => _shareDocPdf(d, 'BOTH'),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: ToolkitColors.royalBlue,
                                    foregroundColor: Colors.white,
                                  ),
                                  icon: const Icon(Icons.print_outlined, size: 16),
                                  label: const Text('ต้นฉบับ+สำเนา', style: TextStyle(fontSize: 12)),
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

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final list = await AppDatabase.instance.listErpContacts();
    if (mounted) setState(() => _contacts = list);
  }

  Future<void> _addContact() async {
    final nameCtrl = TextEditingController();
    final taxCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final addrCtrl = TextEditingController();
    String type = 'CUSTOMER';

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('เพิ่มลูกค้า / คู่ค้า'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: type,
                  items: const [
                    DropdownMenuItem(value: 'CUSTOMER', child: Text('ลูกค้า')),
                    DropdownMenuItem(value: 'VENDOR', child: Text('คู่ค้า / ผู้รับเหมา')),
                    DropdownMenuItem(value: 'BOTH', child: Text('ทั้งสองอย่าง')),
                  ],
                  onChanged: (v) => setDlg(() => type = v ?? 'CUSTOMER'),
                ),
                TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'ชื่อ-นามสกุล / บริษัท *')),
                TextField(controller: taxCtrl, decoration: const InputDecoration(labelText: 'เลขผู้เสียภาษี')),
                TextField(controller: phoneCtrl, decoration: const InputDecoration(labelText: 'เบอร์โทร')),
                TextField(controller: addrCtrl, decoration: const InputDecoration(labelText: 'ที่อยู่')),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('ยกเลิก')),
            ElevatedButton(
              onPressed: () async {
                if (nameCtrl.text.trim().isEmpty) return;
                await AppDatabase.instance.upsertErpContact(ErpContactModel(
                  id: AppDatabase.instance.generateLocalId('cnt'),
                  contactType: type,
                  name: nameCtrl.text.trim(),
                  taxId: taxCtrl.text.trim(),
                  phone: phoneCtrl.text.trim(),
                  address: addrCtrl.text.trim(),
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

  @override
  Widget build(BuildContext context) {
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
              padding: const EdgeInsets.all(14),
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
