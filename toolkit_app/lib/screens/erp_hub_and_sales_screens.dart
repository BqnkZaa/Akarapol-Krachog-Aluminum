import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:printing/printing.dart';
import '../data/app_database.dart';
import '../data/seed_repository.dart';
import '../engine/erp_calc.dart';
import '../engine/pricing_engine.dart';
import '../models/app_models.dart';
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

class _EditableDocLine {
  final TextEditingController descCtrl;
  final TextEditingController qtyCtrl;
  final TextEditingController unitCtrl;
  final TextEditingController priceCtrl;

  _EditableDocLine({
    String desc = '',
    double qty = 1,
    String unit = 'ชุด',
    double price = 0,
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

  Future<void> _openDocFormSheet({ErpDocumentModel? existing}) async {
    final db = AppDatabase.instance;
    final projects = await db.listProjects();
    final contacts = await db.listErpContacts();
    if (!mounted) return;

    final customerCtrl = TextEditingController(text: existing?.customerName ?? '');
    final taxCtrl = TextEditingController(text: existing?.customerTaxId ?? '');
    final addrCtrl = TextEditingController(text: existing?.customerAddress ?? '');
    final phoneCtrl = TextEditingController(text: existing?.customerPhone ?? '');
    final projectNameCtrl = TextEditingController(text: existing?.projectName ?? '');
    final notesCtrl = TextEditingController(text: existing?.notes ?? '');

    String docType = existing?.docType ??
        (widget.poOnly ? 'PO' : (_typeFilter == 'ALL' ? 'QT' : _typeFilter));
    String vatMode = existing?.vatMode ?? 'EXCLUDE_VAT';
    bool whtEnabled = existing?.whtEnabled ?? false;
    bool autoSaveContact = existing == null;
    int? selectedProjectId;

    final lines = existing != null && existing.items.isNotEmpty
        ? existing.items
            .map((it) => _EditableDocLine(
                  desc: it.description,
                  qty: it.quantity,
                  unit: it.unit.isNotEmpty ? it.unit : 'ชุด',
                  price: it.unitPrice,
                ))
            .toList()
        : [_EditableDocLine()];

    Future<void> importFromProject(SavedProject proj, StateSetter setModal) async {
      projectNameCtrl.text = proj.name;
      double totalSelling = 0;
      try {
        if (proj.id != null &&
            proj.items.isNotEmpty &&
            SeedRepository.instance.allCatalogPrices.isNotEmpty) {
          final cfg = await db.getProjectPricingConfig(proj.id!);
          final defaults = await db.getPricingMarkupDefaults();
          final customPrices = await db.getAllCustomPrices();
          final matRates = await db.getAllCustomMaterialRates();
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
            fallbackGlassKey: cfg?.selectedGlassKey ?? 'GLASS|กระจกใส 6 มม.',
            fallbackGlassRatePerSqM: 0.0,
            includeHardware: cfg?.includeHardware ?? true,
            glassCatalog: SeedRepository.instance.glassRates,
            hardwareCatalog: SeedRepository.instance.hardwareRates,
            materialOverrides: matRates,
            useItemOwnMaterialSpecs: cfg?.useItemOwnMaterialSpecs ?? true,
            laborMode: cfg?.laborMode ?? defaults.laborMode,
            laborRate: cfg?.laborRate ?? defaults.laborRate,
            profitPercent: cfg?.profitPercent ?? defaults.profitPercent,
            profitBaseMode: cfg?.profitBaseMode ?? defaults.profitBaseMode,
          );
          totalSelling = summary.suggestedSellingPrice;
        }
      } catch (_) {}

      final totalUnits = proj.items.fold<int>(0, (s, it) => s + it.totalUnits);
      setModal(() {
        for (final l in lines) {
          l.dispose();
        }
        lines.clear();
        if (proj.items.isEmpty) {
          lines.add(_EditableDocLine(
            desc: 'งานติดตั้งกระจกอลูมิเนียม — ${proj.name}',
            qty: 1,
            unit: 'งาน',
            price: totalSelling,
          ));
        } else {
          final perUnit = totalUnits > 0 ? ErpCalc.round2(totalSelling / totalUnits) : 0.0;
          for (int i = 0; i < proj.items.length; i++) {
            final it = proj.items[i];
            final tag = it.displayOrderTag(i + 1);
            final loc = it.installLocation.isNotEmpty ? ' (${it.installLocation})' : '';
            lines.add(_EditableDocLine(
              desc: '[$tag] ${it.brandTitle} ${it.systemTitle} — ${it.patternTitle}$loc [${it.sizeSummaryText}]',
              qty: it.totalUnits.toDouble(),
              unit: 'ชุด',
              price: perUnit,
            ));
          }
        }
      });
    }

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) {
          final previewTotals = ErpCalc.calculateDocumentTotals(
            items: lines
                .map((l) => (
                      quantity: double.tryParse(l.qtyCtrl.text) ?? 0,
                      unitPrice: double.tryParse(l.priceCtrl.text) ?? 0,
                      discount: 0.0,
                    ))
                .toList(),
            vatMode: vatMode,
            whtEnabled: whtEnabled,
          );

          return Padding(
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
                    existing != null
                        ? 'แก้ไขเอกสาร ${existing.docNumber}'
                        : (widget.poOnly ? 'สร้างใบสั่งซื้อ (PO)' : 'สร้างเอกสารขายใหม่'),
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 12),
                  if (!widget.poOnly && existing == null) ...[
                    DropdownButtonFormField<String>(
                      initialValue: docType,
                      decoration: const InputDecoration(
                        labelText: 'ประเภทเอกสาร',
                        border: OutlineInputBorder(),
                      ),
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
                  ],

                  // Import from field project!
                  if (!widget.poOnly && projects.isNotEmpty) ...[
                    DropdownButtonFormField<int?>(
                      initialValue: selectedProjectId,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'ดึงรายการจากโปรเจกต์ถอดแบบ (ไม่บังคับ)',
                        border: OutlineInputBorder(),
                        prefixIcon: Icon(Icons.architecture_outlined, size: 18),
                      ),
                      items: [
                        const DropdownMenuItem<int?>(
                          value: null,
                          child: Text('-- กรอกรายการเอง --'),
                        ),
                        ...projects.map(
                          (p) => DropdownMenuItem<int?>(
                            value: p.id,
                            child: Text(
                              '${p.name} (${p.items.length} รายการ)',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ],
                      onChanged: (pid) async {
                        setModal(() => selectedProjectId = pid);
                        if (pid != null) {
                          final found = projects.firstWhere((p) => p.id == pid);
                          await importFromProject(found, setModal);
                        }
                      },
                    ),
                    const SizedBox(height: 10),
                  ],

                  // Pick from saved Contacts
                  if (contacts.isNotEmpty) ...[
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
                          child: Text('-- พิมพ์ชื่อลูกค้าใหม่ด้านล่าง --'),
                        ),
                        ...contacts.map(
                          (c) => DropdownMenuItem<String?>(
                            value: c.id,
                            child: Text(c.name, overflow: TextOverflow.ellipsis),
                          ),
                        ),
                      ],
                      onChanged: (cid) {
                        if (cid == null) return;
                        final c = contacts.firstWhere((e) => e.id == cid);
                        setModal(() {
                          customerCtrl.text = c.name;
                          taxCtrl.text = c.taxId;
                          addrCtrl.text = c.address;
                          phoneCtrl.text = c.phone;
                          autoSaveContact = false;
                        });
                      },
                    ),
                    const SizedBox(height: 10),
                  ],

                  TextField(
                    controller: customerCtrl,
                    decoration: InputDecoration(
                      labelText: widget.poOnly ? 'ชื่อผู้ขาย / ผู้รับเหมา *' : 'ชื่อลูกค้า / บริษัท *',
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: taxCtrl,
                          decoration: const InputDecoration(
                            labelText: 'เลขผู้เสียภาษี (13 หลัก)',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: phoneCtrl,
                          decoration: const InputDecoration(
                            labelText: 'เบอร์โทร',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: addrCtrl,
                    decoration: const InputDecoration(
                      labelText: 'ที่อยู่ลูกค้า / หน่วยงาน',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: projectNameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'ชื่อโครงการ / หน้างาน',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  if (existing == null)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      value: autoSaveContact,
                      onChanged: (v) => setModal(() => autoSaveContact = v ?? false),
                      title: const Text(
                        'บันทึกชื่อลูกค้านี้ลงสมุดรายชื่ออัตโนมัติ (แบบ FlowAccount)',
                        style: TextStyle(fontSize: 12.5),
                      ),
                    ),
                  const Divider(height: 18),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'รายการสินค้า/งาน (${lines.length} รายการ)',
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                      ),
                      TextButton.icon(
                        onPressed: () => setModal(() => lines.add(_EditableDocLine())),
                        icon: const Icon(Icons.add_circle_outline, size: 16),
                        label: const Text('เพิ่มรายการ'),
                      ),
                    ],
                  ),
                  ...List.generate(lines.length, (i) {
                    final l = lines[i];
                    return Container(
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
                              if (lines.length > 1)
                                IconButton(
                                  icon: const Icon(Icons.delete_outline, color: Colors.redAccent, size: 20),
                                  onPressed: () => setModal(() {
                                    lines[i].dispose();
                                    lines.removeAt(i);
                                  }),
                                ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: l.qtyCtrl,
                                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                  onChanged: (_) => setModal(() {}),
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
                              const SizedBox(width: 6),
                              Expanded(
                                flex: 2,
                                child: TextField(
                                  controller: l.priceCtrl,
                                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                  onChanged: (_) => setModal(() {}),
                                  decoration: const InputDecoration(
                                    labelText: 'ราคา/หน่วย (฿)',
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
                  }),
                  const SizedBox(height: 6),
                  DropdownButtonFormField<String>(
                    initialValue: vatMode,
                    decoration: const InputDecoration(
                      labelText: 'ภาษีมูลค่าเพิ่ม (VAT 7%)',
                      border: OutlineInputBorder(),
                    ),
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
                  TextField(
                    controller: notesCtrl,
                    decoration: const InputDecoration(
                      labelText: 'หมายเหตุ / เงื่อนไขชำระเงิน',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEFF6FF),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Column(
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text('ยอดก่อน VAT', style: TextStyle(fontSize: 12.5)),
                            Text('฿${_moneyFmt.format(previewTotals.priceBeforeVat)}'),
                          ],
                        ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text('VAT 7%', style: TextStyle(fontSize: 12.5)),
                            Text('฿${_moneyFmt.format(previewTotals.vatAmount)}'),
                          ],
                        ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text('ยอดรวมสุทธิ', style: TextStyle(fontWeight: FontWeight.w700)),
                            Text(
                              '฿${_moneyFmt.format(previewTotals.grandTotal)}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                color: ToolkitColors.royalBlue,
                              ),
                            ),
                          ],
                        ),
                        if (whtEnabled)
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text('ยอดรับจริงหลังหัก WHT 3%', style: TextStyle(fontSize: 12, color: Colors.teal)),
                              Text(
                                '฿${_moneyFmt.format(previewTotals.netPayable)}',
                                style: const TextStyle(fontWeight: FontWeight.w700, color: Colors.teal),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: ToolkitColors.royalBlue,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                    ),
                    onPressed: () async {
                      final cleanCustomer = customerCtrl.text.trim();
                      final validLines = lines
                          .where((l) => l.descCtrl.text.trim().isNotEmpty)
                          .toList();
                      if (cleanCustomer.isEmpty || validLines.isEmpty) return;

                      final calcInputs = validLines
                          .map((l) => (
                                quantity: double.tryParse(l.qtyCtrl.text) ?? 1,
                                unitPrice: double.tryParse(l.priceCtrl.text) ?? 0,
                                discount: 0.0,
                              ))
                          .toList();
                      final totals = ErpCalc.calculateDocumentTotals(
                        items: calcInputs,
                        vatMode: vatMode,
                        whtEnabled: whtEnabled,
                      );
                      final now = DateTime.now();
                      final isoDate = existing?.issueDate ?? DateFormat('yyyy-MM-dd').format(now);
                      final docNumber =
                          existing?.docNumber ?? await _nextLocalDocNumber(docType);

                      if (autoSaveContact && existing == null) {
                        final dup = contacts.any(
                          (c) => c.name.trim().toLowerCase() == cleanCustomer.toLowerCase(),
                        );
                        if (!dup) {
                          await db.upsertErpContact(ErpContactModel(
                            id: db.generateLocalId('cnt'),
                            contactType: widget.poOnly ? 'VENDOR' : 'CUSTOMER',
                            name: cleanCustomer,
                            taxId: taxCtrl.text.trim(),
                            address: addrCtrl.text.trim(),
                            phone: phoneCtrl.text.trim(),
                            updatedAt: now.toUtc().toIso8601String(),
                            syncStatus: 'pending',
                          ));
                        }
                      }

                      final doc = ErpDocumentModel(
                        id: existing?.id ?? db.generateLocalId('doc'),
                        docType: docType,
                        docNumber: docNumber,
                        status: existing?.status ?? 'PENDING',
                        issueDate: isoDate,
                        dueDate: existing?.dueDate ?? '',
                        referenceNo: existing?.referenceNo ?? '',
                        parentDocId: existing?.parentDocId,
                        rootQtId: existing?.rootQtId,
                        projectId: existing?.projectId,
                        customerName: cleanCustomer,
                        customerTaxId: taxCtrl.text.trim(),
                        customerBranch: existing?.customerBranch ?? 'สำนักงานใหญ่',
                        customerAddress: addrCtrl.text.trim(),
                        customerPhone: phoneCtrl.text.trim(),
                        projectName: projectNameCtrl.text.trim(),
                        installmentLabel: existing?.installmentLabel ?? '',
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
                        paidAmount: existing?.paidAmount ?? 0,
                        bahtText: totals.bahtText,
                        notes: notesCtrl.text.trim(),
                        paymentTerms: existing?.paymentTerms ?? '',
                        items: List.generate(
                          validLines.length,
                          (i) => ErpDocLineModel(
                            itemCode: (i + 1).toString().padLeft(2, '0'),
                            description: validLines[i].descCtrl.text.trim(),
                            quantity: calcInputs[i].quantity,
                            unit: validLines[i].unitCtrl.text.trim().isNotEmpty
                                ? validLines[i].unitCtrl.text.trim()
                                : 'ชุด',
                            unitPrice: calcInputs[i].unitPrice,
                            lineTotal: totals.itemTotals[i],
                          ),
                        ),
                        updatedAt: now.toUtc().toIso8601String(),
                        syncStatus: 'pending',
                      );
                      await db.upsertErpDocument(doc);
                      CloudSyncService.instance.syncNow();
                      if (ctx.mounted) Navigator.pop(ctx, true);
                    },
                    child: Text(
                      existing != null
                          ? 'บันทึกการแก้ไข (ออฟไลน์ + ซิงค์คลาวด์)'
                          : 'บันทึกเอกสาร (ออฟไลน์ + ซิงค์คลาวด์)',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    for (final l in lines) {
      l.dispose();
    }
    customerCtrl.dispose();
    taxCtrl.dispose();
    addrCtrl.dispose();
    phoneCtrl.dispose();
    projectNameCtrl.dispose();
    notesCtrl.dispose();
    if (saved == true) await _load();
  }

  Future<void> _openSplitInstallmentsSheet(ErpDocumentModel qt) async {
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

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text('แบ่งงวดวางบิล (${qt.docNumber})'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'ยอดตั้งต้นก่อน VAT: ฿${_moneyFmt.format(qt.priceBeforeVat)}',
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
                  onTap: () => setDlg(() => selectedKey = k),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('ยกเลิก')),
            ElevatedButton(
              onPressed: () async {
                final db = AppDatabase.instance;
                final base = qt.priceBeforeVat > 0 ? qt.priceBeforeVat : qt.grandTotal;
                final splits = ErpCalc.calculateInstallmentSplit(base, presets[selectedKey]!);
                final now = DateTime.now();
                final isoDate = DateFormat('yyyy-MM-dd').format(now);

                for (final sp in splits) {
                  final blNum = await _nextLocalDocNumber('BL');
                  final totals = ErpCalc.calculateDocumentTotals(
                    items: [(quantity: 1, unitPrice: sp.baseAmount, discount: 0)],
                    vatMode: qt.vatMode == 'NO_VAT' ? 'NO_VAT' : 'EXCLUDE_VAT',
                    vatRate: qt.vatRate,
                    whtEnabled: qt.whtEnabled,
                    whtRate: qt.whtRate,
                  );
                  await db.upsertErpDocument(ErpDocumentModel(
                    id: db.generateLocalId('doc'),
                    docType: 'BL',
                    docNumber: blNum,
                    status: 'PENDING',
                    issueDate: isoDate,
                    referenceNo: qt.docNumber,
                    parentDocId: qt.id,
                    rootQtId: qt.id,
                    projectId: qt.projectId,
                    customerName: qt.customerName,
                    customerTaxId: qt.customerTaxId,
                    customerBranch: qt.customerBranch,
                    customerAddress: qt.customerAddress,
                    customerPhone: qt.customerPhone,
                    projectName: qt.projectName,
                    installmentLabel: sp.label,
                    vatMode: qt.vatMode == 'NO_VAT' ? 'NO_VAT' : 'EXCLUDE_VAT',
                    vatRate: qt.vatRate,
                    subtotal: totals.subtotal,
                    priceBeforeVat: totals.priceBeforeVat,
                    vatAmount: totals.vatAmount,
                    grandTotal: totals.grandTotal,
                    whtEnabled: qt.whtEnabled,
                    whtRate: qt.whtRate,
                    whtAmount: totals.whtAmount,
                    netPayable: totals.netPayable,
                    bahtText: totals.bahtText,
                    items: [
                      ErpDocLineModel(
                        itemCode: '01',
                        description: '${sp.label} — อ้างอิง ${qt.docNumber}',
                        quantity: 1,
                        unit: 'งวด',
                        unitPrice: sp.baseAmount,
                        lineTotal: sp.baseAmount,
                      ),
                    ],
                    updatedAt: now.toUtc().toIso8601String(),
                    syncStatus: 'pending',
                  ));
                }

                // Mark parent QT as INVOICED
                final qtJson = qt.toCloudJson();
                qtJson['status'] = 'INVOICED';
                qtJson['updatedAt'] = now.toUtc().toIso8601String();
                await db.upsertErpDocument(
                  ErpDocumentModel.fromCloudJson(qtJson, syncStatus: 'pending'),
                );
                CloudSyncService.instance.syncNow();
                if (ctx.mounted) Navigator.pop(ctx, true);
              },
              child: const Text('สร้างใบวางบิลทุกงวด'),
            ),
          ],
        ),
      ),
    );
    if (ok == true) {
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('สร้างใบวางบิลแบ่งงวดเรียบร้อย (ซิงค์คลาวด์อัตโนมัติ)')),
        );
      }
    }
  }

  Future<void> _convertDocument(ErpDocumentModel src, String targetType) async {
    final db = AppDatabase.instance;
    final now = DateTime.now();
    final newNum = await _nextLocalDocNumber(targetType);
    final newDoc = ErpDocumentModel(
      id: db.generateLocalId('doc'),
      docType: targetType,
      docNumber: newNum,
      status: targetType == 'RC' ? 'PAID' : 'PENDING',
      issueDate: DateFormat('yyyy-MM-dd').format(now),
      referenceNo: src.docNumber,
      parentDocId: src.id,
      rootQtId: src.rootQtId ?? (src.docType == 'QT' ? src.id : null),
      projectId: src.projectId,
      customerName: src.customerName,
      customerTaxId: src.customerTaxId,
      customerBranch: src.customerBranch,
      customerAddress: src.customerAddress,
      customerPhone: src.customerPhone,
      projectName: src.projectName,
      installmentLabel: src.installmentLabel,
      vatMode: src.vatMode,
      vatRate: src.vatRate,
      discountType: src.discountType,
      discountValue: src.discountValue,
      discountAmount: src.discountAmount,
      subtotal: src.subtotal,
      priceBeforeVat: src.priceBeforeVat,
      vatAmount: src.vatAmount,
      grandTotal: src.grandTotal,
      whtEnabled: src.whtEnabled,
      whtRate: src.whtRate,
      whtAmount: src.whtAmount,
      netPayable: src.netPayable,
      paidAmount: targetType == 'RC' ? src.netPayable : 0,
      bahtText: src.bahtText,
      notes: src.notes,
      paymentTerms: src.paymentTerms,
      items: src.items,
      updatedAt: now.toUtc().toIso8601String(),
      syncStatus: 'pending',
    );
    await db.upsertErpDocument(newDoc);

    // Update source status cleanly
    final srcJson = src.toCloudJson();
    if (src.docType == 'QT') {
      srcJson['status'] = 'INVOICED';
    } else if (targetType == 'RC') {
      srcJson['status'] = 'PAID';
      srcJson['paidAmount'] = src.netPayable;
    }
    srcJson['updatedAt'] = now.toUtc().toIso8601String();
    await db.upsertErpDocument(
      ErpDocumentModel.fromCloudJson(srcJson, syncStatus: 'pending'),
    );
    CloudSyncService.instance.syncNow();
    await _load();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('แปลงเอกสารเป็น $newNum เรียบร้อย')),
      );
    }
  }

  Future<void> _recordPaymentDialog(ErpDocumentModel doc) async {
    final remaining = (doc.netPayable - doc.paidAmount).clamp(0.0, double.infinity);
    final amtCtrl = TextEditingController(text: remaining.toStringAsFixed(2));
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('บันทึกรับเงิน (${doc.docNumber})'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('ยอดสุทธิ: ฿${_moneyFmt.format(doc.netPayable)} • รับแล้ว: ฿${_moneyFmt.format(doc.paidAmount)}'),
            const SizedBox(height: 10),
            TextField(
              controller: amtCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'ยอดเงินที่รับครั้งนี้ (บาท)',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('ยกเลิก')),
          ElevatedButton(
            onPressed: () async {
              final amt = double.tryParse(amtCtrl.text) ?? 0;
              if (amt <= 0) return;
              final newPaid = ErpCalc.round2(doc.paidAmount + amt);
              final newStatus = newPaid + 0.01 >= doc.netPayable ? 'PAID' : 'PARTIAL';
              final json = doc.toCloudJson();
              json['paidAmount'] = newPaid;
              json['status'] = newStatus;
              json['updatedAt'] = DateTime.now().toUtc().toIso8601String();
              await AppDatabase.instance.upsertErpDocument(
                ErpDocumentModel.fromCloudJson(json, syncStatus: 'pending'),
              );
              CloudSyncService.instance.syncNow();
              if (ctx.mounted) Navigator.pop(ctx, true);
            },
            child: const Text('บันทึกรับเงิน'),
          ),
        ],
      ),
    );
    amtCtrl.dispose();
    if (ok == true) await _load();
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
        onPressed: () => _openDocFormSheet(),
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
                              '${ErpCalc.formatThaiDate(d.issueDate)} • สถานะ: ${d.status}${d.installmentLabel.isNotEmpty ? ' • ${d.installmentLabel}' : ''}${d.paidAmount > 0 ? ' • รับแล้ว ฿${_moneyFmt.format(d.paidAmount)}' : ''}',
                              style: const TextStyle(fontSize: 12, color: ToolkitColors.slateMuted),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              alignment: WrapAlignment.end,
                              children: [
                                OutlinedButton.icon(
                                  onPressed: () => _openDocFormSheet(existing: d),
                                  icon: const Icon(Icons.edit_outlined, size: 15),
                                  label: const Text('แก้ไข', style: TextStyle(fontSize: 11.5)),
                                ),
                                if (d.docType == 'QT')
                                  OutlinedButton.icon(
                                    onPressed: () => _openSplitInstallmentsSheet(d),
                                    icon: const Icon(Icons.call_split_rounded, size: 15),
                                    label: const Text('แบ่งงวด', style: TextStyle(fontSize: 11.5)),
                                  ),
                                if (d.docType == 'QT')
                                  OutlinedButton.icon(
                                    onPressed: () => _convertDocument(d, 'BL'),
                                    icon: const Icon(Icons.arrow_forward_rounded, size: 15),
                                    label: const Text('→ BL', style: TextStyle(fontSize: 11.5)),
                                  ),
                                if (d.docType == 'BL')
                                  OutlinedButton.icon(
                                    onPressed: () => _convertDocument(d, 'TIV'),
                                    icon: const Icon(Icons.arrow_forward_rounded, size: 15),
                                    label: const Text('→ ใบกำกับ', style: TextStyle(fontSize: 11.5)),
                                  ),
                                if (d.docType == 'BL' || d.docType == 'TIV')
                                  OutlinedButton.icon(
                                    onPressed: () => _convertDocument(d, 'RC'),
                                    icon: const Icon(Icons.receipt_outlined, size: 15),
                                    label: const Text('→ ใบเสร็จ', style: TextStyle(fontSize: 11.5)),
                                  ),
                                if ((d.docType == 'BL' || d.docType == 'TIV') && d.status != 'PAID')
                                  OutlinedButton.icon(
                                    onPressed: () => _recordPaymentDialog(d),
                                    icon: const Icon(Icons.payments_outlined, size: 15),
                                    label: const Text('รับเงิน', style: TextStyle(fontSize: 11.5)),
                                  ),
                                OutlinedButton.icon(
                                  onPressed: () => _shareDocPdf(d, 'ORIGINAL'),
                                  icon: const Icon(Icons.picture_as_pdf_outlined, size: 15),
                                  label: const Text('PDF ต้นฉบับ', style: TextStyle(fontSize: 11.5)),
                                ),
                                ElevatedButton.icon(
                                  onPressed: () => _shareDocPdf(d, 'BOTH'),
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
