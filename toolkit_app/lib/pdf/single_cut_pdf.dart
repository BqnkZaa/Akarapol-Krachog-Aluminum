import 'dart:math' as math;
import 'dart:typed_data';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../engine/bin_packer.dart';
import '../engine/formula_evaluator.dart';
import '../engine/pricing_engine.dart';
import '../models/app_models.dart';
import 'pdf_fonts.dart';

class SingleCutPdfGenerator {
  SingleCutPdfGenerator._();

  static final NumberFormat _moneyFmt = NumberFormat('#,##0.00');
  static String _fmtBaht(double? v) =>
      (v == null || !v.isFinite) ? '-' : _moneyFmt.format(v);

  static String suggestedFileName([DateTime? now]) {
    final dt = now ?? DateTime.now();
    return 'Toolkit_CuttingOrder_${DateFormat('yyyyMMdd_HHmm').format(dt)}.pdf';
  }

  static Future<Uint8List> generate(
    CalculationOutput out, {
    PricingSummary? pricingSummary,
    DateTime? printedAt,
    String? testFontsDir,
  }) async {
    final fonts = await PdfFonts.load(testFontsDir: testFontsDir);
    final now = printedAt ?? DateTime.now();
    final doc = pw.Document(theme: fonts.theme);
    String cleanText(String s) => fonts.sanitize(s);

    const navy = PdfColor.fromInt(0xFF1E3A8A);
    const blue = PdfColor.fromInt(0xFF2563EB);
    const lightBg = PdfColor.fromInt(0xFFF8FAFC);
    const borderGray = PdfColor.fromInt(0xFFCBD5E1);
    const mutedText = PdfColor.fromInt(0xFF475569);
    const remnantBg = PdfColor.fromInt(0xFFE2E8F0);

    doc.addPage(
      pw.MultiPage(
        maxPages: 200,
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(28, 28, 28, 32),
        footer: (ctx) => pw.Container(
          padding: const pw.EdgeInsets.only(top: 6),
          decoration: const pw.BoxDecoration(
            border: pw.Border(top: pw.BorderSide(color: borderGray, width: 0.5)),
          ),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Expanded(
                child: pw.Text(
                  cleanText('Toolkit - ใบสั่งตัด · ${out.brandTitle} (${out.patternTitle})'),
                  maxLines: 1,
                  overflow: pw.TextOverflow.clip,
                  style: const pw.TextStyle(fontSize: 8.5, color: mutedText),
                ),
              ),
              pw.SizedBox(width: 8),
              pw.Text(
                'หน้า ${ctx.pageNumber} / ${ctx.pagesCount}',
                style: const pw.TextStyle(fontSize: 8.5, color: mutedText),
              ),
            ],
          ),
        ),
        build: (ctx) {
          final widgets = <pw.Widget>[];

          // Header
          widgets.add(
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: [
                pw.Text(
                  'Toolkit - ใบสั่งตัด',
                  style: pw.TextStyle(
                    fontSize: 18,
                    fontWeight: pw.FontWeight.bold,
                    color: navy,
                  ),
                ),
                pw.Text(
                  'วันที่พิมพ์: ${DateFormat('dd/MM/yyyy HH:mm').format(now)}',
                  style: const pw.TextStyle(fontSize: 9.5, color: mutedText),
                ),
              ],
            ),
          );
          widgets.add(pw.SizedBox(height: 8));

          // Summary Box (สรุปงาน)
          widgets.add(
            pw.Container(
              padding: const pw.EdgeInsets.all(10),
              decoration: pw.BoxDecoration(
                color: lightBg,
                borderRadius: pw.BorderRadius.circular(6),
                border: pw.Border.all(color: borderGray, width: 0.8),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    'สรุปงาน',
                    style: pw.TextStyle(
                      fontSize: 11,
                      fontWeight: pw.FontWeight.bold,
                      color: navy,
                    ),
                  ),
                  pw.SizedBox(height: 4),
                  pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    children: [
                      pw.Expanded(
                        child: pw.Text(
                          cleanText('แบรนด์ / ระบบ: ${out.brandTitle} · ${out.systemTitle}'),
                          style: const pw.TextStyle(fontSize: 9.5),
                        ),
                      ),
                      pw.SizedBox(width: 8),
                      pw.Text(
                        'จำนวนรวม: ${out.totalSetsCount} ชุด',
                        style: pw.TextStyle(
                            fontSize: 9.5, fontWeight: pw.FontWeight.bold),
                      ),
                    ],
                  ),
                  pw.SizedBox(height: 2),
                  pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    children: [
                      pw.Expanded(
                        child: pw.Text(
                          cleanText('รูปแบบบาน: ${out.patternTitle}'),
                          style: const pw.TextStyle(fontSize: 9.5),
                        ),
                      ),
                      pw.SizedBox(width: 8),
                      pw.Text(
                        'รวมเส้นสั่งซื้อ: ${out.totalStockBars} เส้น',
                        style: pw.TextStyle(
                            fontSize: 9.5, fontWeight: pw.FontWeight.bold),
                      ),
                    ],
                  ),
                  if (pricingSummary != null) ...[
                    pw.SizedBox(height: 3),
                    pw.Builder(
                      builder: (_) {
                        final banner =
                            PricingEngine.summarizeSpecBanner(pricingSummary);
                        return pw.Container(
                          width: double.infinity,
                          padding: const pw.EdgeInsets.symmetric(
                              horizontal: 7, vertical: 3.5),
                          decoration: pw.BoxDecoration(
                            color: const PdfColor.fromInt(0xFFEFF6FF),
                            borderRadius: pw.BorderRadius.circular(4),
                            border: pw.Border.all(
                                color: const PdfColor.fromInt(0xFFBFDBFE),
                                width: 0.5),
                          ),
                          child: pw.Text(
                            cleanText(
                              'สเปกคิดราคาตามระบบ: สี ${banner.colorLabel}'
                              ' · ความหนา ${banner.thicknessLabel}'
                              ' · โหมด ${pricingSummary.mode == PricingMode.fullBars ? "ซื้อเต็มเส้น" : "คิดตามระยะใช้จริง (เผื่อเสีย ${pricingSummary.wastePercent.toStringAsFixed(0)}%)"}',
                            ),
                            style: pw.TextStyle(
                              fontSize: 8.5,
                              fontWeight: pw.FontWeight.bold,
                              color: navy,
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ],
              ),
            ),
          );
          widgets.add(pw.SizedBox(height: 12));

          // 1. รายการตัดอลูมิเนียม
          widgets.add(_sectionHeader('รายการตัดอลูมิเนียม', navy));
          for (final s in out.sets) {
            final dualW = SizeRowInput.isAdditiveDualWidthPattern(out.patternId) &&
                (s.sizeRow.auxMm ?? 0) > 0;
            final wStr = dualW
                ? '${FormulaEvaluator.formatMm(s.sizeRow.widthMm)}+${FormulaEvaluator.formatMm(s.sizeRow.auxMm!)}'
                : FormulaEvaluator.formatMm(s.sizeRow.widthMm);
            final hStr = FormulaEvaluator.formatMm(s.sizeRow.heightMm);
            final headerLabel = s.sizeRow.hasSupplementalLights
                ? 'ชุดที่ ${s.setIndex} — รวม ${FormulaEvaluator.formatMm(s.sizeRow.effectiveOverallWidthMmForPattern(out.patternId))} × ${FormulaEvaluator.formatMm(s.sizeRow.totalOverallHeightMm)} มม. (บานหลัก $wStr × $hStr + ${s.sizeRow.supplementalLightsSummary}) | จำนวน ${s.sizeRow.qty} ชุด'
                : 'ชุดที่ ${s.setIndex} — $wStr × $hStr มม. | จำนวน ${s.sizeRow.qty} ชุด';
            widgets.add(
              pw.Padding(
                padding: const pw.EdgeInsets.only(top: 6, bottom: 4),
                child: pw.Text(
                  cleanText(headerLabel),
                  style: pw.TextStyle(
                      fontSize: 10, fontWeight: pw.FontWeight.bold),
                ),
              ),
            );
            if (s.cuts.isEmpty) {
              widgets.add(
                pw.Padding(
                  padding: const pw.EdgeInsets.only(bottom: 4),
                  child: pw.Text(
                    '• ไม่มีรายการเส้นอลูมิเนียม',
                    style: const pw.TextStyle(fontSize: 8.5, color: mutedText),
                  ),
                ),
              );
            } else {
              widgets.add(
                pw.TableHelper.fromTextArray(
                  border: pw.TableBorder.all(color: borderGray, width: 0.6),
                  headerDecoration: const pw.BoxDecoration(color: lightBg),
                  headerStyle: pw.TextStyle(
                      fontSize: 8.5, fontWeight: pw.FontWeight.bold),
                  cellStyle: const pw.TextStyle(fontSize: 8.5),
                  columnWidths: {
                    0: const pw.FlexColumnWidth(1.2),
                    1: const pw.FlexColumnWidth(1.1),
                    2: const pw.FlexColumnWidth(2.4),
                    3: const pw.FlexColumnWidth(1.1),
                    4: const pw.FlexColumnWidth(0.8),
                    5: const pw.FlexColumnWidth(0.9),
                  },
                  headers: const [
                    'หมวด',
                    'รหัส',
                    'ชื่อชิ้นส่วน',
                    'ระยะตัด (มม.)',
                    'จำนวน',
                    'มุมตัด',
                  ],
                  data: s.cuts.map((c) {
                    final lenTxt = c.isSiteMeasured
                        ? 'วัดตามจริง'
                        : FormulaEvaluator.formatMm(c.lengthMm ?? 0);
                    return [
                      cleanText(c.section),
                      cleanText(c.code),
                      cleanText(c.name),
                      lenTxt,
                      '${c.totalQty} ชิ้น',
                      cleanText(c.angle),
                    ];
                  }).toList(),
                ),
              );
            }
          }
          widgets.add(pw.SizedBox(height: 14));

          // 2. การบริหารเส้น: สรุปจำนวนเส้นที่ต้องสั่งซื้อ
          final aluLineByCode = <String, ProfileCostLine>{};
          final hwLineByKey = <String, HardwareCostLine>{};
          String groupSpecKey(ProfileBarGroup g) =>
              '${g.brand}|${g.code}|${g.stockLengthMm}|${g.specThickness ?? ""}|${g.specColor ?? ""}';
          if (pricingSummary != null) {
            for (final l in pricingSummary.lines) {
              aluLineByCode[groupSpecKey(l.group)] = l;
              aluLineByCode.putIfAbsent(
                  '${l.group.brand}|${l.group.code}', () => l);
              aluLineByCode.putIfAbsent(l.group.code.toUpperCase(), () => l);
            }
            for (final hl in pricingSummary.hardwareLines) {
              final hk = '${hl.item.code}|${hl.item.name}|${hl.item.unitOrNote}';
              hwLineByKey[hk] = hl;
              if (hl.item.code.trim().isNotEmpty) {
                hwLineByKey.putIfAbsent(
                    hl.item.code.trim().toUpperCase(), () => hl);
              }
            }
          }
          if (out.barGroups.isNotEmpty) {
            widgets.add(_sectionHeader(
                'การบริหารเส้น: สรุปจำนวนเส้นที่ต้องสั่งซื้อ', navy));
            widgets.add(pw.SizedBox(height: 4));
            if (pricingSummary != null) {
              final isActualMode =
                  pricingSummary.mode == PricingMode.actualLength;
              widgets.add(
                pw.TableHelper.fromTextArray(
                  border: pw.TableBorder.all(color: borderGray, width: 0.6),
                  headerDecoration: const pw.BoxDecoration(color: lightBg),
                  headerStyle: pw.TextStyle(
                      fontSize: 8, fontWeight: pw.FontWeight.bold),
                  cellStyle: const pw.TextStyle(fontSize: 8),
                  columnWidths: const {
                    0: pw.FixedColumnWidth(68),
                    1: pw.FlexColumnWidth(1),
                    2: pw.FixedColumnWidth(58),
                    3: pw.FixedColumnWidth(78),
                    4: pw.FixedColumnWidth(62),
                    5: pw.FixedColumnWidth(66),
                  },
                  cellAlignments: const {
                    3: pw.Alignment.centerRight,
                    4: pw.Alignment.centerRight,
                    5: pw.Alignment.centerRight,
                  },
                  headers: const [
                    'รหัสหน้าตัด',
                    'ชื่อชิ้นส่วนรวม',
                    'เส้นโรงงาน',
                    'จำนวนรวม',
                    'ราคา/เส้น',
                    'รวม (บาท)',
                  ],
                  data: List.generate(out.barGroups.length, (i) {
                    final g = out.barGroups[i];
                    final line = aluLineByCode[groupSpecKey(g)] ??
                        (out.barGroups.length == pricingSummary.lines.length
                            ? pricingSummary.lines[i]
                            : null) ??
                        aluLineByCode['${g.brand}|${g.code}'] ??
                        aluLineByCode[g.code.toUpperCase()];
                    final qtyLabel = isActualMode && g.exactCutSumMm > 0
                        ? '${g.totalBars} เส้น\n(ใช้ ${(g.exactCutSumMm / 1000.0).toStringAsFixed(2)} ม.)'
                        : '${g.totalBars} เส้น';
                    return [
                      cleanText(g.code),
                      cleanText(g.combinedNames),
                      '${g.stockLengthMm} mm',
                      qtyLabel,
                      _fmtBaht(line?.unitPricePerBar),
                      _fmtBaht(line?.lineCost),
                    ];
                  }),
                ),
              );
              widgets.add(
                pw.Align(
                  alignment: pw.Alignment.centerRight,
                  child: pw.Padding(
                    padding: const pw.EdgeInsets.only(top: 3),
                    child: pw.Text(
                      'รวมค่าเส้นอลูมิเนียม: ${_fmtBaht(pricingSummary.aluminumCost)} บาท',
                      style: pw.TextStyle(
                        fontSize: 8.5,
                        fontWeight: pw.FontWeight.bold,
                        color: navy,
                      ),
                    ),
                  ),
                ),
              );
            } else {
              widgets.add(
                pw.TableHelper.fromTextArray(
                  border: pw.TableBorder.all(color: borderGray, width: 0.6),
                  headerDecoration: const pw.BoxDecoration(color: lightBg),
                  headerStyle: pw.TextStyle(
                      fontSize: 8.5, fontWeight: pw.FontWeight.bold),
                  cellStyle: const pw.TextStyle(fontSize: 8.5),
                  columnWidths: const {
                    0: pw.FixedColumnWidth(72),
                    1: pw.FlexColumnWidth(1),
                    2: pw.FixedColumnWidth(60),
                    3: pw.FixedColumnWidth(56),
                    4: pw.FixedColumnWidth(64),
                    5: pw.FixedColumnWidth(60),
                  },
                  cellAlignments: const {
                    3: pw.Alignment.centerRight,
                    4: pw.Alignment.centerRight,
                    5: pw.Alignment.centerRight,
                  },
                  headers: const [
                    'รหัสหน้าตัด',
                    'ชื่อชิ้นส่วนรวม',
                    'เส้นโรงงาน',
                    'ยืนยัน',
                    'ประมาณการ',
                    'รวม',
                  ],
                  data: out.barGroups
                      .map((g) => [
                            cleanText(g.code),
                            cleanText(g.combinedNames),
                            '${g.stockLengthMm} mm',
                            '${g.confirmedBars.length} เส้น',
                            '${g.estimatedBars} เส้น',
                            '${g.totalBars} เส้น',
                          ])
                      .toList(),
                ),
              );
            }
            final allConfirmedBars =
                out.barGroups.expand((g) => g.confirmedBars).toList();
            final trimMm = allConfirmedBars.isNotEmpty
                ? allConfirmedBars.first.endTrimAllowanceMm
                : BinPacker.endTrimAllowanceMm;
            final displayTotalRemnantMm = allConfirmedBars.fold<double>(
              0.0,
              (sum, b) => sum + (b.remnantMm > 0 ? b.remnantMm : 0.0),
            );
            widgets.add(pw.SizedBox(height: 4));
            widgets.add(
              pw.Text(
                'กันระยะปลายเส้น $trimMm mm ตามระบบจัดท่อน · เศษคงเหลือแสดงจากช่วงใช้งาน',
                style: const pw.TextStyle(fontSize: 8, color: mutedText),
              ),
            );
            widgets.add(pw.SizedBox(height: 8));

            // Visual bar diagrams per profile group
            for (final grp in out.barGroups) {
              if (grp.confirmedBars.isEmpty) continue;
              widgets.add(
                pw.Padding(
                  padding: const pw.EdgeInsets.only(top: 4, bottom: 2),
                  child: pw.Text(
                    cleanText('${grp.code} — ${grp.combinedNames} (เส้น ${grp.stockLengthMm} mm)'),
                    style: pw.TextStyle(
                        fontSize: 9, fontWeight: pw.FontWeight.bold),
                  ),
                ),
              );
              for (final bar in grp.confirmedBars) {
                widgets.add(
                  buildProportionalBarRow(
                    bar: bar,
                    totalWidthPt: 495,
                    cutColor: blue,
                    remnantColor: remnantBg,
                    borderColor: borderGray,
                  ),
                );
              }
            }

            // เศษคงเหลือหลังตัด
            widgets.add(pw.SizedBox(height: 8));
            widgets.add(
              pw.Container(
                padding: const pw.EdgeInsets.all(8),
                decoration: pw.BoxDecoration(
                  color: lightBg,
                  border: pw.Border.all(color: borderGray, width: 0.6),
                  borderRadius: pw.BorderRadius.circular(4),
                ),
                child: pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Expanded(
                      child: pw.Text(
                        'เศษคงเหลือหลังตัด (รวมจากช่วงใช้งานหลังหักหัวท้าย $trimMm mm)',
                        style: pw.TextStyle(
                            fontSize: 9, fontWeight: pw.FontWeight.bold),
                      ),
                    ),
                    pw.SizedBox(width: 8),
                    pw.Text(
                      '${FormulaEvaluator.formatMm(displayTotalRemnantMm)} mm',
                      style: pw.TextStyle(
                        fontSize: 9.5,
                        fontWeight: pw.FontWeight.bold,
                        color: navy,
                      ),
                    ),
                  ],
                ),
              ),
            );
            widgets.add(pw.SizedBox(height: 12));
          }

          // 3. กระจก
          final allGlasses = out.sets.expand((s) => s.glasses).toList();
          final showGlassPrices =
              pricingSummary != null && pricingSummary.includeGlass;
          String singleGlassSpecDesc = '';
          final rawGType = (out.selectedOptions['spec_glass_type'] ?? '').trim();
          final rawGThick =
              (out.selectedOptions['spec_glass_thick'] ?? '').trim();
          final hasGType = rawGType.isNotEmpty &&
              rawGType != 'ไม่ระบุ' &&
              rawGType != 'ตามรายการ';
          final hasGThick = rawGThick.isNotEmpty &&
              rawGThick != 'ไม่ระบุ' &&
              rawGThick != 'ตามรายการ';
          if (!showGlassPrices &&
              (rawGType == 'ไม่รวมกระจก' ||
                  out.selectedOptions['pricing_include_glass'] == 'false')) {
            singleGlassSpecDesc = 'ไม่รวมกระจก';
          } else if (hasGType && rawGType != 'ไม่รวมกระจก' && hasGThick) {
            singleGlassSpecDesc = '$rawGType $rawGThick';
          } else if (showGlassPrices &&
              pricingSummary.selectedGlassKey.trim().isNotEmpty) {
            singleGlassSpecDesc = pricingSummary.selectedGlassKey
                .replaceFirst('GLASS|', '')
                .trim();
          } else if (hasGType && rawGType != 'ไม่รวมกระจก') {
            singleGlassSpecDesc = rawGType;
          }
          String formatSingleGlassName(String baseName) => cleanText(
                (singleGlassSpecDesc.isNotEmpty &&
                        !baseName.contains(singleGlassSpecDesc))
                    ? '$baseName ($singleGlassSpecDesc)'
                    : baseName,
              );
          widgets.add(_sectionHeader('กระจก', navy));
          widgets.add(pw.SizedBox(height: 4));
          if (singleGlassSpecDesc == 'ไม่รวมกระจก') {
            widgets.add(pw.Text('ไม่รวมกระจก (ตามสเปกที่เลือก)',
                style: const pw.TextStyle(fontSize: 9, color: mutedText)));
          } else if (allGlasses.isEmpty) {
            widgets.add(pw.Text('ไม่มีรายการกระจก',
                style: const pw.TextStyle(fontSize: 9, color: mutedText)));
          } else if (showGlassPrices) {
            widgets.add(
              pw.TableHelper.fromTextArray(
                border: pw.TableBorder.all(color: borderGray, width: 0.6),
                headerDecoration: const pw.BoxDecoration(color: lightBg),
                headerStyle: pw.TextStyle(
                    fontSize: 8, fontWeight: pw.FontWeight.bold),
                cellStyle: const pw.TextStyle(fontSize: 8),
                columnWidths: const {
                  0: pw.FixedColumnWidth(40),
                  1: pw.FlexColumnWidth(1),
                  2: pw.FixedColumnWidth(96),
                  3: pw.FixedColumnWidth(48),
                  4: pw.FixedColumnWidth(44),
                  5: pw.FixedColumnWidth(58),
                  6: pw.FixedColumnWidth(66),
                },
                cellAlignments: const {
                  4: pw.Alignment.centerRight,
                  5: pw.Alignment.centerRight,
                  6: pw.Alignment.centerRight,
                },
                headers: const [
                  'ชุดที่',
                  'รายการกระจก',
                  'ขนาดสั่งตัด',
                  'จำนวน',
                  'ตร.ม.',
                  'ราคา/ตร.ม.',
                  'รวม (บาท)',
                ],
                data: List.generate(allGlasses.length, (i) {
                  final g = allGlasses[i];
                  final gLine = i < pricingSummary.glassLines.length
                      ? pricingSummary.glassLines[i]
                      : null;
                  final dim = g.siteCut
                      ? 'วัดตัดหน้างาน'
                      : '${FormulaEvaluator.formatMm(g.widthMm ?? 0)} × ${FormulaEvaluator.formatMm(g.heightMm ?? 0)} มม.';
                  return [
                    'ชุดที่ ${g.setIndex}',
                    formatSingleGlassName(g.name),
                    dim,
                    '${g.totalPanels} แผ่น',
                    gLine != null && gLine.areaSqM > 0
                        ? gLine.areaSqM.toStringAsFixed(2)
                        : '-',
                    gLine != null && gLine.ratePerSqM > 0
                        ? _fmtBaht(gLine.ratePerSqM)
                        : '-',
                    _fmtBaht(gLine?.lineCost),
                  ];
                }),
              ),
            );
            widgets.add(
              pw.Align(
                alignment: pw.Alignment.centerRight,
                child: pw.Padding(
                  padding: const pw.EdgeInsets.only(top: 3),
                  child: pw.Text(
                    'รวมค่ากระจก (${pricingSummary.totalGlassAreaSqM.toStringAsFixed(2)} ตร.ม.): ${_fmtBaht(pricingSummary.glassCost)} บาท',
                    style: pw.TextStyle(
                      fontSize: 8.5,
                      fontWeight: pw.FontWeight.bold,
                      color: navy,
                    ),
                  ),
                ),
              ),
            );
          } else {
            widgets.add(
              pw.TableHelper.fromTextArray(
                border: pw.TableBorder.all(color: borderGray, width: 0.6),
                headerDecoration: const pw.BoxDecoration(color: lightBg),
                headerStyle: pw.TextStyle(
                    fontSize: 8.5, fontWeight: pw.FontWeight.bold),
                cellStyle: const pw.TextStyle(fontSize: 8.5),
                columnWidths: const {
                  0: pw.FixedColumnWidth(54),
                  1: pw.FlexColumnWidth(1),
                  2: pw.FixedColumnWidth(116),
                  3: pw.FixedColumnWidth(62),
                },
                headers: const ['ชุดที่', 'รายการกระจก', 'ขนาดสั่งตัด', 'จำนวน'],
                data: allGlasses.map((g) {
                  final dim = g.siteCut
                      ? 'วัดตัดหน้างาน'
                      : '${FormulaEvaluator.formatMm(g.widthMm ?? 0)} × ${FormulaEvaluator.formatMm(g.heightMm ?? 0)} มม.';
                  return [
                    'ชุดที่ ${g.setIndex}',
                    formatSingleGlassName(g.name),
                    dim,
                    '${g.totalPanels} แผ่น',
                  ];
                }).toList(),
              ),
            );
          }
          widgets.add(pw.SizedBox(height: 12));

          // 4. อุปกรณ์
          final showHwPrices =
              pricingSummary != null && pricingSummary.includeHardware;
          final excludeHw = !showHwPrices &&
              out.selectedOptions['pricing_include_hw'] == 'false';
          widgets.add(_sectionHeader('อุปกรณ์', navy));
          widgets.add(pw.SizedBox(height: 4));
          if (excludeHw) {
            widgets.add(pw.Text('ไม่รวมอุปกรณ์ประกอบ (ตามสเปกที่เลือก)',
                style: const pw.TextStyle(fontSize: 9, color: mutedText)));
          } else if (out.hardware.isEmpty) {
            widgets.add(pw.Text('ไม่มีรายการอุปกรณ์ประกอบ',
                style: const pw.TextStyle(fontSize: 9, color: mutedText)));
          } else if (showHwPrices) {
            widgets.add(
              pw.TableHelper.fromTextArray(
                border: pw.TableBorder.all(color: borderGray, width: 0.6),
                headerDecoration: const pw.BoxDecoration(color: lightBg),
                headerStyle: pw.TextStyle(
                    fontSize: 8, fontWeight: pw.FontWeight.bold),
                cellStyle: const pw.TextStyle(fontSize: 8),
                columnWidths: const {
                  0: pw.FixedColumnWidth(72),
                  1: pw.FlexColumnWidth(1),
                  2: pw.FixedColumnWidth(76),
                  3: pw.FixedColumnWidth(68),
                  4: pw.FixedColumnWidth(76),
                },
                cellAlignments: const {
                  2: pw.Alignment.centerRight,
                  3: pw.Alignment.centerRight,
                  4: pw.Alignment.centerRight,
                },
                headers: const [
                  'รหัส',
                  'รายการอุปกรณ์ประกอบ',
                  'จำนวนรวม',
                  'ราคา/หน่วย',
                  'รวม (บาท)',
                ],
                data: out.hardware.map((h) {
                  final k = '${h.code}|${h.name}|${h.unitOrNote}';
                  final hl = hwLineByKey[k] ??
                      hwLineByKey[h.code.trim().toUpperCase()];
                  return [
                    cleanText(h.code.isEmpty ? '-' : h.code),
                    cleanText(h.name),
                    cleanText(h.displayQty),
                    _fmtBaht(hl?.unitPrice),
                    _fmtBaht(hl?.lineCost),
                  ];
                }).toList(),
              ),
            );
            widgets.add(
              pw.Align(
                alignment: pw.Alignment.centerRight,
                child: pw.Padding(
                  padding: const pw.EdgeInsets.only(top: 3),
                  child: pw.Text(
                    'รวมค่าอุปกรณ์ประกอบ: ${_fmtBaht(pricingSummary.hardwareCost)} บาท',
                    style: pw.TextStyle(
                      fontSize: 8.5,
                      fontWeight: pw.FontWeight.bold,
                      color: navy,
                    ),
                  ),
                ),
              ),
            );
          } else {
            widgets.add(
              pw.TableHelper.fromTextArray(
                border: pw.TableBorder.all(color: borderGray, width: 0.6),
                headerDecoration: const pw.BoxDecoration(color: lightBg),
                headerStyle: pw.TextStyle(
                    fontSize: 8.5, fontWeight: pw.FontWeight.bold),
                cellStyle: const pw.TextStyle(fontSize: 8.5),
                columnWidths: const {
                  0: pw.FixedColumnWidth(84),
                  1: pw.FlexColumnWidth(1),
                  2: pw.FixedColumnWidth(92),
                },
                cellAlignments: const {
                  2: pw.Alignment.centerRight,
                },
                headers: const ['รหัส', 'รายการอุปกรณ์ประกอบ', 'จำนวนรวม'],
                data: out.hardware
                    .map((h) => [
                          cleanText(h.code.isEmpty ? '-' : h.code),
                          cleanText(h.name),
                          cleanText(h.displayQty),
                        ])
                    .toList(),
              ),
            );
          }

          if (pricingSummary != null) {
            widgets.add(pw.SizedBox(height: 12));
            widgets.add(
              pw.Container(
                width: double.infinity,
                padding: const pw.EdgeInsets.all(10),
                decoration: pw.BoxDecoration(
                  color: lightBg,
                  borderRadius: pw.BorderRadius.circular(6),
                  border: pw.Border.all(color: navy, width: 1.0),
                ),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                  children: [
                    pw.Text(
                      'สรุปต้นทุนวัสดุตามราคาในระบบ',
                      style: pw.TextStyle(
                        fontSize: 10,
                        fontWeight: pw.FontWeight.bold,
                        color: navy,
                      ),
                    ),
                    pw.SizedBox(height: 5),
                    pw.Row(
                      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                      children: [
                        pw.Text('ค่าเส้นอลูมิเนียม',
                            style: const pw.TextStyle(fontSize: 9)),
                        pw.Text('${_fmtBaht(pricingSummary.aluminumCost)} บาท',
                            style: const pw.TextStyle(fontSize: 9)),
                      ],
                    ),
                    if (pricingSummary.includeGlass) ...[
                      pw.SizedBox(height: 2),
                      pw.Row(
                        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                        children: [
                          pw.Text(
                            'ค่ากระจก (${pricingSummary.totalGlassAreaSqM.toStringAsFixed(2)} ตร.ม.)',
                            style: const pw.TextStyle(fontSize: 9),
                          ),
                          pw.Text('${_fmtBaht(pricingSummary.glassCost)} บาท',
                              style: const pw.TextStyle(fontSize: 9)),
                        ],
                      ),
                    ],
                    if (pricingSummary.includeHardware) ...[
                      pw.SizedBox(height: 2),
                      pw.Row(
                        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                        children: [
                          pw.Text('ค่าอุปกรณ์ประกอบ',
                              style: const pw.TextStyle(fontSize: 9)),
                          pw.Text(
                              '${_fmtBaht(pricingSummary.hardwareCost)} บาท',
                              style: const pw.TextStyle(fontSize: 9)),
                        ],
                      ),
                    ],
                    pw.Divider(color: borderGray, height: 10),
                    pw.Row(
                      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                      children: [
                        pw.Text(
                          'รวมต้นทุนวัสดุทั้งหมด (ก่อนค่าแรง/กำไร/VAT)',
                          style: pw.TextStyle(
                            fontSize: 10,
                            fontWeight: pw.FontWeight.bold,
                            color: navy,
                          ),
                        ),
                        pw.Text(
                          '${_fmtBaht(pricingSummary.totalCost)} บาท',
                          style: pw.TextStyle(
                            fontSize: 11,
                            fontWeight: pw.FontWeight.bold,
                            color: navy,
                          ),
                        ),
                      ],
                    ),
                    pw.SizedBox(height: 3),
                    pw.Text(
                      'หมายเหตุ: ราคาดึงจากฐานข้อมูลและราคาที่ตั้งไว้ในแอป (ยังไม่รวมค่าแรง กำไร และ VAT 7%)',
                      style: const pw.TextStyle(
                        fontSize: 7.5,
                        color: mutedText,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }

          return widgets;
        },
      ),
    );

    return doc.save();
  }

  static pw.Widget _sectionHeader(String title, PdfColor color) {
    return pw.Container(
      width: double.infinity,
      padding: const pw.EdgeInsets.symmetric(vertical: 4, horizontal: 8),
      decoration: pw.BoxDecoration(
        color: color,
        borderRadius: pw.BorderRadius.circular(4),
      ),
      child: pw.Text(
        title,
        style: pw.TextStyle(
          fontSize: 10,
          fontWeight: pw.FontWeight.bold,
          color: PdfColors.white,
        ),
      ),
    );
  }

  static pw.Widget buildProportionalBarRow({
    required BarAssignment bar,
    required double totalWidthPt,
    required PdfColor cutColor,
    required PdfColor remnantColor,
    required PdfColor borderColor,
  }) {
    final safeTotalWidth =
        (totalWidthPt.isFinite && totalWidthPt > 0) ? totalWidthPt : 1.0;
    final innerWidthPt = math.max(1.0, safeTotalWidth - 1.0);
    final safeUsedMm =
        (bar.usedLengthMm.isFinite && bar.usedLengthMm > 0) ? bar.usedLengthMm : 1.0;
    final usable = bar.usableLengthMm > 0
        ? bar.usableLengthMm.toDouble()
        : math.max(safeUsedMm, 1.0);
    final rem = bar.remnantMm.isFinite ? bar.remnantMm : 0.0;
    final positiveRem = rem > 1.0 ? rem : 0.0;
    final rawCutSum = bar.cuts.fold<double>(
      0.0,
      (sum, c) =>
          sum + (c.lengthMm.isFinite ? math.max(0.0, c.lengthMm) : 0.0),
    );
    final weightBase = math.max(
      rawCutSum + positiveRem,
      math.max(usable, 1.0),
    );

    final cutFlexes = <int>[];
    for (final c in bar.cuts) {
      final cutMm = c.lengthMm.isFinite ? math.max(0.0, c.lengthMm) : 0.0;
      final ratio = (cutMm / weightBase) * 10000;
      final flex = ratio.isFinite ? ratio.round().clamp(1, 10000) : 1;
      cutFlexes.add(flex);
    }
    final remRatio = (positiveRem / weightBase) * 10000;
    final remFlex = (positiveRem > 0 && remRatio.isFinite)
        ? remRatio.round().clamp(1, 10000)
        : 0;
    final totalFlex = math.max(
      1,
      cutFlexes.fold<int>(0, (a, b) => a + b) + remFlex,
    );

    final segs = <pw.Widget>[];

    for (int i = 0; i < bar.cuts.length; i++) {
      final c = bar.cuts[i];
      final flex = cutFlexes[i];
      final wPt = (flex / totalFlex) * innerWidthPt;
      final tagPrefix = c.itemTag != null ? '${c.itemTag} ' : '';
      final label = PdfFonts.sanitizeText(
        '$tagPrefix${FormulaEvaluator.formatMm(c.lengthMm)}',
      );
      final minLabelWidth = math.max(22.0, label.length * 4.6 + 4.0);

      segs.add(
        pw.Expanded(
          flex: flex,
          child: pw.Container(
            alignment: pw.Alignment.center,
            decoration: pw.BoxDecoration(
              color: cutColor,
              border: pw.Border.all(color: PdfColors.white, width: 0.6),
            ),
            child: wPt >= minLabelWidth
                ? pw.Text(
                    label,
                    maxLines: 1,
                    softWrap: false,
                    overflow: pw.TextOverflow.clip,
                    style: pw.TextStyle(
                      fontSize: 6.8,
                      fontWeight: pw.FontWeight.bold,
                      color: PdfColors.white,
                    ),
                  )
                : pw.SizedBox.shrink(),
          ),
        ),
      );
    }

    if (remFlex > 0) {
      final remWPt = (remFlex / totalFlex) * innerWidthPt;
      final remLabel = 'เหลือ ${FormulaEvaluator.formatMm(rem)}';
      final minRemWidth = remLabel.length * 4.4 + 4.0;
      segs.add(
        pw.Expanded(
          flex: remFlex,
          child: pw.Container(
            alignment: pw.Alignment.center,
            color: remnantColor,
            child: (rem >= 350 && remWPt >= minRemWidth)
                ? pw.Text(
                    remLabel,
                    maxLines: 1,
                    softWrap: false,
                    overflow: pw.TextOverflow.clip,
                    style: const pw.TextStyle(
                      fontSize: 6.5,
                      color: PdfColor.fromInt(0xFF334155),
                    ),
                  )
                : pw.SizedBox.shrink(),
          ),
        ),
      );
    }

    final usedStr = FormulaEvaluator.formatMm(bar.usedLengthMm);
    final remStr = FormulaEvaluator.formatMm(rem < 0 ? 0 : rem);
    final cutListStr = PdfFonts.sanitizeText(
      bar.cuts
          .map((c) =>
              '${c.itemTag != null ? "${c.itemTag} " : ""}${FormulaEvaluator.formatMm(c.lengthMm)}')
          .join(' + '),
    );

    return pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 5),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Container(
            width: safeTotalWidth,
            height: 16,
            decoration: pw.BoxDecoration(
              color: remnantColor,
              border: pw.Border.all(color: borderColor, width: 0.5),
            ),
            child: pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: segs,
            ),
          ),
          pw.SizedBox(height: 1.5),
          pw.Text(
            'เส้นที่ #${bar.barIndex}: [$cutListStr] · ใช้ $usedStr mm · เหลือ $remStr mm · ใบเลื่อย 4 mm',
            style: const pw.TextStyle(
              fontSize: 7.5,
              color: PdfColor.fromInt(0xFF475569),
            ),
          ),
        ],
      ),
    );
  }
}
