import 'dart:typed_data';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../data/alupro_image_registry.dart';
import '../data/seed_repository.dart';
import '../engine/bin_packer.dart';
import '../engine/formula_evaluator.dart';
import '../engine/pricing_engine.dart';
import '../engine/quotation_spec_formatter.dart';
import '../models/app_models.dart';
import 'pdf_fonts.dart';
import 'single_cut_pdf.dart';

class ProjectPdfOptions {
  final bool includeSummary;
  final bool includeCutList;
  final bool includeBarOpt;
  final bool includeBom;
  final bool includePrices;
  final bool includeMaterialImages;

  const ProjectPdfOptions({
    this.includeSummary = true,
    this.includeCutList = true,
    this.includeBarOpt = true,
    this.includeBom = true,
    this.includePrices = false,
    this.includeMaterialImages = true,
  });

  bool get hasAnySelected =>
      includeSummary || includeCutList || includeBarOpt || includeBom;
}

class ProjectPdfGenerator {
  ProjectPdfGenerator._();

  static final NumberFormat _moneyFmt = NumberFormat('#,##0.00');
  static String _fmtBaht(double? v) =>
      (v == null || !v.isFinite) ? '-' : _moneyFmt.format(v);

  static String suggestedFileName([DateTime? now]) {
    final dt = now ?? DateTime.now();
    return 'Toolkit_Project_${DateFormat('yyyyMMdd').format(dt)}.pdf';
  }

  static Future<Uint8List> generate(
    SavedProject project,
    ProjectPdfOptions options, {
    PricingSummary? pricingSummary,
    List<OrmPriceSku>? ormCatalog,
    bool? useItemOwnMaterialSpecs,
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

    final totalUnits = project.items.fold(0, (s, i) => s + i.totalUnits);
    final effectiveCatalog = ormCatalog ?? SeedRepository.instance.allCatalogPrices;
    final packedGroups =
        (pricingSummary != null && pricingSummary.lines.isNotEmpty)
            ? pricingSummary.lines.map((l) => l.group).toList()
            : BinPacker.packProjectItems(
                project.items,
                separateByItemMaterialSpec: useItemOwnMaterialSpecs ?? true,
                catalog: effectiveCatalog,
              );
    final specBanner = pricingSummary != null
        ? PricingEngine.summarizeSpecBanner(pricingSummary)
        : null;
    final rawGroupColors = packedGroups
        .map((g) => (g.specColor ?? '').trim())
        .toSet();
    final showPerGroupColor = specBanner != null
        ? specBanner.hasMultipleColors
        : (rawGroupColors.where((c) => c.isNotEmpty).length > 1 ||
            (rawGroupColors.contains('') &&
                rawGroupColors.any((c) => c.isNotEmpty)));
    String effectiveGroupColor(int index, ProfileBarGroup g) {
      if (pricingSummary != null && index < pricingSummary.lines.length) {
        return PricingEngine.effectiveLineColor(
          pricingSummary.lines[index],
          pricingSummary,
        );
      }
      final gc = (g.specColor ?? '').trim();
      if (gc.isNotEmpty) return gc;
      return pricingSummary?.selectedColor.trim() ?? '';
    }

    String effectiveGroupThickness(int index, ProfileBarGroup g) {
      if (pricingSummary != null && index < pricingSummary.lines.length) {
        final l = pricingSummary.lines[index];
        final mt = (l.matchedSku?.thickness ?? '').trim();
        if (mt.isNotEmpty && mt != 'ไม่ระบุความหนา') return mt;
        final et = (l.effectiveThickness ?? '').trim();
        if (et.isNotEmpty && et != 'ไม่ระบุความหนา') return et;
      }
      final gt = (g.specThickness ?? '').trim();
      if (gt.isNotEmpty && gt != 'ไม่ระบุความหนา') return gt;
      final st = pricingSummary?.selectedThickness.trim() ?? '';
      return st == 'ไม่ระบุความหนา' ? '' : st;
    }

    final thicksByBrandCodeColor = <String, Set<String>>{};
    for (int i = 0; i < packedGroups.length; i++) {
      final g = packedGroups[i];
      final col = effectiveGroupColor(i, g);
      final th = effectiveGroupThickness(i, g);
      if (th.isNotEmpty) {
        thicksByBrandCodeColor
            .putIfAbsent('${g.brand}|${g.code}|$col', () => <String>{})
            .add(th);
      }
    }

    bool groupNeedsThicknessDisambiguation(
      ProfileBarGroup g,
      String effCol,
    ) =>
        (thicksByBrandCodeColor['${g.brand}|${g.code}|$effCol']?.length ?? 0) >
        1;

    String formatGroupPartLabel(
      int index,
      ProfileBarGroup g, {
      String? overrideColor,
      String? overrideThickness,
    }) {
      final col = overrideColor ?? effectiveGroupColor(index, g);
      final th = overrideThickness ?? effectiveGroupThickness(index, g);
      final quals = <String>[];
      if (showPerGroupColor && col.isNotEmpty) quals.add(col);
      if (groupNeedsThicknessDisambiguation(g, col) && th.isNotEmpty) {
        quals.add('ความหนา $th');
      }
      return quals.isEmpty
          ? g.combinedNames
          : '${g.combinedNames} (${quals.join(' · ')})';
    }

    pw.Widget buildFooter(pw.Context ctx) => pw.Container(
          padding: const pw.EdgeInsets.only(top: 6),
          decoration: const pw.BoxDecoration(
            border: pw.Border(top: pw.BorderSide(color: borderGray, width: 0.5)),
          ),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Expanded(
                child: pw.Text(
                  cleanText('เอกสารโครงการ Toolkit · ${project.name}'),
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
        );

    // -------------------------------------------------------------------------
    // Cover TOC + Sections 1 & 2 (Portrait A4)
    // -------------------------------------------------------------------------
    doc.addPage(
      pw.MultiPage(
        maxPages: 200,
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(28, 28, 28, 32),
        footer: buildFooter,
        build: (ctx) {
          final w = <pw.Widget>[];

          // Cover Header & TOC
          w.add(
            pw.Text(
              'เอกสารโครงการ Toolkit',
              style: pw.TextStyle(
                fontSize: 20,
                fontWeight: pw.FontWeight.bold,
                color: navy,
              ),
            ),
          );
          w.add(pw.SizedBox(height: 8));
          final noteLines = PdfFonts.splitLinesForMultiPage(
            project.note.trim(),
            supportedRunes: fonts.supportedRunes,
            maxCharsPerChunk: 420,
          );
          w.add(
            pw.Container(
              width: double.infinity,
              padding: const pw.EdgeInsets.all(12),
              decoration: pw.BoxDecoration(
                color: lightBg,
                borderRadius: pw.BorderRadius.circular(6),
                border: pw.Border.all(color: borderGray, width: 0.8),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    cleanText('ชื่อโครงการ: ${project.name}'),
                    maxLines: 4,
                    overflow: pw.TextOverflow.clip,
                    style: pw.TextStyle(
                        fontSize: 12, fontWeight: pw.FontWeight.bold),
                  ),
                  pw.SizedBox(height: 4),
                  pw.Text(
                    'จำนวนรายการในแฟ้มงาน: ${project.items.length} รายการ (รวม $totalUnits ชุด) · วันที่พิมพ์: ${DateFormat('dd/MM/yyyy HH:mm').format(now)}',
                    style: const pw.TextStyle(fontSize: 9.5, color: mutedText),
                  ),
                ],
              ),
            ),
          );
          if (noteLines.isNotEmpty) {
            w.add(pw.SizedBox(height: 6));
            for (int ni = 0; ni < noteLines.length; ni++) {
              final isFirst = ni == 0;
              final isLast = ni == noteLines.length - 1;
              w.add(
                pw.Container(
                  width: double.infinity,
                  padding: pw.EdgeInsets.fromLTRB(
                    10,
                    isFirst ? 6 : 1.5,
                    10,
                    isLast ? 6 : 1.5,
                  ),
                  decoration: pw.BoxDecoration(
                    color: lightBg,
                    border: pw.Border(
                      top: isFirst
                          ? const pw.BorderSide(color: borderGray, width: 0.6)
                          : pw.BorderSide.none,
                      left: const pw.BorderSide(color: borderGray, width: 0.6),
                      right: const pw.BorderSide(color: borderGray, width: 0.6),
                      bottom: isLast
                          ? const pw.BorderSide(color: borderGray, width: 0.6)
                          : pw.BorderSide.none,
                    ),
                  ),
                  child: pw.Text(
                    isFirst ? 'โน้ตเพิ่มเติม: ${noteLines[ni]}' : noteLines[ni],
                    style: const pw.TextStyle(fontSize: 9.5),
                  ),
                ),
              );
            }
          }
          w.add(pw.SizedBox(height: 10));

          // TOC Box
          final tocLines = <String>[];
          if (options.includeSummary) tocLines.add('• 1. สรุปโครงการ');
          if (options.includeCutList) tocLines.add('• 2. ใบสั่งตัดแยกตามรายการ');
          if (options.includeBarOpt) tocLines.add('• 3. ใบคำนวณบริหารเส้น (A4 แนวนอน)');
          if (options.includeBom) tocLines.add('• 4. รายการวัสดุรวม');

          w.add(
            pw.Container(
              width: double.infinity,
              padding: const pw.EdgeInsets.all(10),
              decoration: pw.BoxDecoration(
                border: pw.Border.all(color: borderGray, width: 0.6),
                borderRadius: pw.BorderRadius.circular(6),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    'สารบัญเอกสารที่เลือกส่งออก',
                    style: pw.TextStyle(
                      fontSize: 10,
                      fontWeight: pw.FontWeight.bold,
                      color: navy,
                    ),
                  ),
                  pw.SizedBox(height: 4),
                  ...tocLines.map(
                    (line) => pw.Padding(
                      padding: const pw.EdgeInsets.only(bottom: 2),
                      child: pw.Text(line,
                          style: const pw.TextStyle(fontSize: 9.5)),
                    ),
                  ),
                ],
              ),
            ),
          );
          w.add(pw.SizedBox(height: 14));

          // Section 1: 1. สรุปโครงการ
          if (options.includeSummary) {
            w.add(_secTitle('1. สรุปโครงการ', navy));
            w.add(pw.SizedBox(height: 6));
            w.add(
              pw.TableHelper.fromTextArray(
                border: pw.TableBorder.all(color: borderGray, width: 0.6),
                headerDecoration: const pw.BoxDecoration(color: lightBg),
                headerStyle: pw.TextStyle(
                    fontSize: 8.5, fontWeight: pw.FontWeight.bold),
                cellStyle: const pw.TextStyle(fontSize: 8.5),
                columnWidths: const {
                  0: pw.FixedColumnWidth(58),
                  1: pw.FixedColumnWidth(76),
                  2: pw.FlexColumnWidth(1),
                  3: pw.FixedColumnWidth(114),
                  4: pw.FixedColumnWidth(46),
                },
                headers: const [
                  'รหัสอ้างอิง',
                  'ตำแหน่งติดตั้ง',
                  'แบรนด์ / รูปแบบบาน',
                  'ขนาด (มม.)',
                  'จำนวน',
                ],
                data: List.generate(project.items.length, (idx) {
                  final it = project.items[idx];
                  final specSub = QuotationSpecFormatter.buildItemSpecSubtitle(
                    item: it,
                    globalAluThickness: 'ตามรายการ',
                    globalAluColor: 'ตามรายการ',
                    globalGlassType: 'ตามรายการ',
                    globalGlassThickness: 'ตามรายการ',
                  ).split('\n').where((l) => !l.startsWith('ตำแหน่งติดตั้ง:')).join('\n');
                  return [
                    cleanText('[${it.displayOrderTag(idx + 1)}]'),
                    cleanText(
                      it.installLocation.isEmpty ? '-' : it.installLocation,
                    ),
                    cleanText('${it.patternTitle}\n$specSub'),
                    cleanText(QuotationSpecFormatter.formatQuotationSize(it)),
                    '${it.totalUnits} ชุด',
                  ];
                }),
              ),
            );
            w.add(pw.SizedBox(height: 14));
          }

          // Section 2: 2. ใบสั่งตัดแยกตามรายการ
          if (options.includeCutList) {
            w.add(_secTitle('2. ใบสั่งตัดแยกตามรายการ', navy));
            w.add(pw.SizedBox(height: 6));
            for (int idx = 0; idx < project.items.length; idx++) {
              final it = project.items[idx];
              final tag = '[${it.displayOrderTag(idx + 1)}]';
              final locTxt = it.installLocation.isNotEmpty
                  ? ' · ตำแหน่ง: ${it.installLocation}'
                  : '';
              final cutSpecSub = QuotationSpecFormatter.buildItemSpecSubtitle(
                item: it,
                globalAluThickness: 'ตามรายการ',
                globalAluColor: 'ตามรายการ',
                globalGlassType: 'ตามรายการ',
                globalGlassThickness: 'ตามรายการ',
              )
                  .split('\n')
                  .where((l) => !l.startsWith('ตำแหน่งติดตั้ง:'))
                  .join(' · ');
              w.add(
                pw.Padding(
                  padding: const pw.EdgeInsets.only(top: 6, bottom: 3),
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        cleanText(
                          '$tag ${it.brandTitle} — ${it.patternTitle}$locTxt (รวม ${it.totalUnits} ชุด)',
                        ),
                        style: pw.TextStyle(
                            fontSize: 9.5, fontWeight: pw.FontWeight.bold),
                      ),
                      if (cutSpecSub.trim().isNotEmpty)
                        pw.Padding(
                          padding: const pw.EdgeInsets.only(top: 1),
                          child: pw.Text(
                            cleanText('สเปก: $cutSpecSub'),
                            style: const pw.TextStyle(
                                fontSize: 7.8, color: mutedText),
                          ),
                        ),
                    ],
                  ),
                ),
              );
              for (final s in it.evaluatedSets) {
                final dualW =
                    SizeRowInput.isAdditiveDualWidthPattern(it.patternId) &&
                        (s.sizeRow.auxMm ?? 0) > 0;
                if (s.sizeRow.hasSupplementalLights ||
                    dualW ||
                    it.evaluatedSets.length > 1) {
                  final wMain = dualW
                      ? '${FormulaEvaluator.formatMm(s.sizeRow.widthMm)}+${FormulaEvaluator.formatMm(s.sizeRow.auxMm!)}'
                      : FormulaEvaluator.formatMm(s.sizeRow.widthMm);
                  final hMain = FormulaEvaluator.formatMm(s.sizeRow.heightMm);
                  final setCaption = s.sizeRow.hasSupplementalLights
                      ? 'ชุดที่ ${s.setIndex}: รวม ${FormulaEvaluator.formatMm(s.sizeRow.effectiveOverallWidthMmForPattern(it.patternId))} × ${FormulaEvaluator.formatMm(s.sizeRow.totalOverallHeightMm)} มม. (บานหลัก $wMain × $hMain + ${s.sizeRow.supplementalLightsSummary}) · ${s.sizeRow.qty} ชุด'
                      : 'ชุดที่ ${s.setIndex}: $wMain × $hMain มม. · ${s.sizeRow.qty} ชุด';
                  w.add(
                    pw.Padding(
                      padding: const pw.EdgeInsets.only(bottom: 2),
                      child: pw.Text(
                        cleanText(setCaption),
                        style: pw.TextStyle(
                          fontSize: 8,
                          fontWeight: pw.FontWeight.bold,
                          color: navy,
                        ),
                      ),
                    ),
                  );
                }
                if (s.cuts.isEmpty) {
                  w.add(
                    pw.Padding(
                      padding: const pw.EdgeInsets.only(bottom: 3),
                      child: pw.Text(
                        '• ไม่มีรายการเส้นอลูมิเนียม (ชุดบานเปลือย / ชาวเวอร์)',
                        style: const pw.TextStyle(
                            fontSize: 8.5, color: mutedText),
                      ),
                    ),
                  );
                } else {
                  w.add(
                    pw.TableHelper.fromTextArray(
                      border: pw.TableBorder.all(color: borderGray, width: 0.5),
                      headerDecoration: const pw.BoxDecoration(color: lightBg),
                      headerStyle: pw.TextStyle(
                          fontSize: 8, fontWeight: pw.FontWeight.bold),
                      cellStyle: const pw.TextStyle(fontSize: 8),
                      headers: const [
                        'หมวด',
                        'รหัส',
                        'ชื่อชิ้นส่วน',
                        'ระยะตัด (มม.)',
                        'จำนวน',
                        'มุมตัด',
                      ],
                      data: s.cuts
                          .map((c) => [
                                cleanText(c.section),
                                cleanText(c.code),
                                cleanText(c.name),
                                c.isSiteMeasured
                                    ? 'วัดตามจริง'
                                    : FormulaEvaluator.formatMm(
                                        c.lengthMm ?? 0),
                                '${c.totalQty} ชิ้น',
                                cleanText(c.angle),
                              ])
                          .toList(),
                    ),
                  );
                }
                w.add(pw.SizedBox(height: 4));
              }
              if (it.hardware.isNotEmpty) {
                w.add(
                  pw.Padding(
                    padding: const pw.EdgeInsets.only(bottom: 4),
                    child: pw.Text(
                      cleanText(
                        'อุปกรณ์ประกอบ: ${it.hardware.map((h) => '${h.code.isNotEmpty ? "${h.code} " : ""}${h.name} (${h.displayQty})').join(' · ')}',
                      ),
                      style:
                          const pw.TextStyle(fontSize: 7.8, color: mutedText),
                    ),
                  ),
                );
              }
            }
          }

          return w;
        },
      ),
    );

    // -------------------------------------------------------------------------
    // Section 3: 3. ใบคำนวณบริหารเส้น (LANDSCAPE A4!)
    // -------------------------------------------------------------------------
    if (options.includeBarOpt) {
      doc.addPage(
        pw.MultiPage(
          maxPages: 200,
          pageFormat: PdfPageFormat.a4.landscape,
          margin: const pw.EdgeInsets.fromLTRB(28, 24, 28, 28),
          footer: buildFooter,
          build: (ctx) {
            final w = <pw.Widget>[];
            final allConfirmedBars =
                packedGroups.expand((g) => g.confirmedBars).toList();
            final trimMm = allConfirmedBars.isNotEmpty
                ? allConfirmedBars.first.endTrimAllowanceMm
                : BinPacker.endTrimAllowanceMm;
            w.add(_secTitle(
                '3. ใบคำนวณบริหารเส้น (จัดท่อนรวมข้ามรายการทั้งโครงการ)', navy));
            w.add(pw.SizedBox(height: 4));
            w.add(
              pw.Text(
                'กันระยะปลายเส้น $trimMm mm ตามระบบจัดท่อน · เศษคงเหลือแสดงจากช่วงใช้งาน · ป้าย [01], [02] อ้างอิงลำดับรายการในโครงการ',
                style: const pw.TextStyle(fontSize: 8.5, color: mutedText),
              ),
            );
            w.add(pw.SizedBox(height: 6));

            if (packedGroups.isEmpty) {
              w.add(pw.Text('ไม่มีรายการจัดเส้น',
                  style: const pw.TextStyle(fontSize: 9.5, color: mutedText)));
            } else {
              w.add(
                pw.TableHelper.fromTextArray(
                  border: pw.TableBorder.all(color: borderGray, width: 0.6),
                  headerDecoration: const pw.BoxDecoration(color: lightBg),
                  headerStyle: pw.TextStyle(
                      fontSize: 8.5, fontWeight: pw.FontWeight.bold),
                  cellStyle: const pw.TextStyle(fontSize: 8.5),
                  columnWidths: const {
                    0: pw.FixedColumnWidth(66),
                    1: pw.FixedColumnWidth(84),
                    2: pw.FlexColumnWidth(1),
                    3: pw.FixedColumnWidth(68),
                    4: pw.FixedColumnWidth(58),
                    5: pw.FixedColumnWidth(64),
                    6: pw.FixedColumnWidth(68),
                    7: pw.FixedColumnWidth(82),
                  },
                  headers: const [
                    'แบรนด์',
                    'รหัสหน้าตัด',
                    'ชื่อชิ้นส่วนรวม',
                    'ความยาวเส้น',
                    'ยืนยัน',
                    'ประมาณการ',
                    'รวมสั่งซื้อ',
                    'เศษคงเหลือรวม',
                  ],
                  data: List.generate(packedGroups.length, (i) {
                    final g = packedGroups[i];
                    final nameLabel = cleanText(formatGroupPartLabel(i, g));
                    final displayRemnantMm = g.confirmedBars.fold<double>(
                      0.0,
                      (sum, b) => sum + (b.remnantMm > 0 ? b.remnantMm : 0.0),
                    );
                    return [
                      cleanText(g.brand),
                      cleanText(g.code),
                      nameLabel,
                      '${g.stockLengthMm} mm',
                      '${g.confirmedBars.length} เส้น',
                      '${g.estimatedBars} เส้น',
                      '${g.totalBars} เส้น',
                      '${FormulaEvaluator.formatMm(displayRemnantMm)} mm',
                    ];
                  }),
                ),
              );
              w.add(pw.SizedBox(height: 10));

              for (int gi = 0; gi < packedGroups.length; gi++) {
                final grp = packedGroups[gi];
                if (grp.confirmedBars.isEmpty) continue;
                final col = effectiveGroupColor(gi, grp);
                final th = effectiveGroupThickness(gi, grp);
                final specParts = <String>[];
                if (showPerGroupColor && col.isNotEmpty) {
                  specParts.add('สี $col');
                }
                if (groupNeedsThicknessDisambiguation(grp, col) &&
                    th.isNotEmpty) {
                  specParts.add('ความหนา $th');
                }
                final specSuffix =
                    specParts.isNotEmpty ? ' · ${specParts.join(' · ')}' : '';
                w.add(
                  pw.Padding(
                    padding: const pw.EdgeInsets.only(top: 4, bottom: 2),
                    child: pw.Text(
                      cleanText(
                        '${grp.brand} · ${grp.code} — ${grp.combinedNames}$specSuffix (เส้น ${grp.stockLengthMm} mm)',
                      ),
                      style: pw.TextStyle(
                          fontSize: 9.5, fontWeight: pw.FontWeight.bold),
                    ),
                  ),
                );
                for (final bar in grp.confirmedBars) {
                  w.add(
                    SingleCutPdfGenerator.buildProportionalBarRow(
                      bar: bar,
                      totalWidthPt: 760,
                      cutColor: blue,
                      remnantColor: remnantBg,
                      borderColor: borderGray,
                    ),
                  );
                }
              }
            }
            return w;
          },
        ),
      );
    }

    // -------------------------------------------------------------------------
    // Section 4: 4. รายการวัสดุรวม (Portrait A4)
    // -------------------------------------------------------------------------
    if (options.includeBom) {
      final showMaterialImages = options.includeMaterialImages;
      final profileThumbByIndex = <int, pw.MemoryImage?>{};
      final hwThumbByKey = <String, pw.MemoryImage?>{};

      if (showMaterialImages) {
        final imageCache = <String, pw.MemoryImage?>{};
        Future<pw.MemoryImage?> loadCached(String? rawPath) async {
          final p = (rawPath ?? '').trim();
          if (p.isEmpty) return null;
          if (imageCache.containsKey(p)) return imageCache[p];
          final loaded = await PdfFonts.loadSafeImage(p);
          imageCache[p] = loaded;
          return loaded;
        }

        for (int i = 0; i < packedGroups.length; i++) {
          final g = packedGroups[i];
          final profPath = AluproImageRegistry.instance.resolveProfileAsset(
            code: g.code,
            name: g.combinedNames,
            brandKey: g.brand,
          );
          profileThumbByIndex[i] = await loadCached(profPath);
        }

        for (final it in project.items) {
          for (final h in it.hardware) {
            final hk = '${h.code}|${h.name}|${h.unitOrNote}';
            if (hwThumbByKey.containsKey(hk)) continue;
            final hwPath = AluproImageRegistry.instance.resolveHardwareAsset(
              code: h.code,
              name: h.name,
            );
            hwThumbByKey[hk] = await loadCached(hwPath);
          }
        }
      }

      pw.Widget thumbCell(
        pw.MemoryImage? img, {
        required double boxW,
        required double boxH,
      }) {
        return pw.Container(
          alignment: pw.Alignment.center,
          padding: const pw.EdgeInsets.symmetric(horizontal: 2, vertical: 2),
          child: img != null
              ? pw.Container(
                  width: boxW,
                  height: boxH,
                  padding: const pw.EdgeInsets.all(1.5),
                  decoration: pw.BoxDecoration(
                    color: PdfColors.white,
                    borderRadius: pw.BorderRadius.circular(2.5),
                    border: pw.Border.all(color: borderGray, width: 0.4),
                  ),
                  child: pw.Image(img, fit: pw.BoxFit.contain),
                )
              : pw.Text(
                  '-',
                  style: const pw.TextStyle(fontSize: 7.5, color: mutedText),
                ),
        );
      }

      pw.Widget textCell(
        String txt, {
        double fontSize = 8,
        bool bold = false,
        pw.Alignment align = pw.Alignment.centerLeft,
        PdfColor? color,
      }) {
        return pw.Container(
          alignment: align,
          padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3.5),
          child: pw.Text(
            txt,
            textAlign: align == pw.Alignment.centerRight
                ? pw.TextAlign.right
                : (align == pw.Alignment.center
                    ? pw.TextAlign.center
                    : pw.TextAlign.left),
            style: pw.TextStyle(
              fontSize: fontSize,
              fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
              color: color,
            ),
          ),
        );
      }

      doc.addPage(
        pw.MultiPage(
          maxPages: 200,
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.fromLTRB(28, 28, 28, 32),
          footer: buildFooter,
          build: (ctx) {
            final w = <pw.Widget>[];
            w.add(_secTitle('4. รายการวัสดุรวม (อลูมิเนียม กระจก และอุปกรณ์)', navy));
            w.add(pw.SizedBox(height: 8));

            // Consolidated Aluminum Bars
            w.add(
              pw.Text(
                'อลูมิเนียมสั่งซื้อรวมทั้งโครงการ',
                style:
                    pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold),
              ),
            );
            w.add(pw.SizedBox(height: 4));
            final showPrices = options.includePrices && pricingSummary != null;
            final aluLineByKey = <String, ProfileCostLine>{};
            final hwLineByKey = <String, HardwareCostLine>{};
            String groupSpecKey(ProfileBarGroup g) =>
                '${g.brand}|${g.code}|${g.stockLengthMm}|${g.specThickness ?? ""}|${g.specColor ?? ""}';
            if (showPrices) {
              for (final l in pricingSummary.lines) {
                aluLineByKey[groupSpecKey(l.group)] = l;
                aluLineByKey.putIfAbsent(
                    '${l.group.brand}|${l.group.code}', () => l);
                aluLineByKey.putIfAbsent(l.group.code.toUpperCase(), () => l);
              }
              for (final hl in pricingSummary.hardwareLines) {
                final hk =
                    '${hl.item.code}|${hl.item.name}|${hl.item.unitOrNote}';
                hwLineByKey[hk] = hl;
                if (hl.item.code.trim().isNotEmpty) {
                  hwLineByKey.putIfAbsent(
                      hl.item.code.trim().toUpperCase(), () => hl);
                }
              }
              final banner = specBanner ??
                  PricingEngine.summarizeSpecBanner(pricingSummary);
              w.add(
                pw.Container(
                  width: double.infinity,
                  margin: const pw.EdgeInsets.only(bottom: 8),
                  padding: const pw.EdgeInsets.symmetric(
                      horizontal: 8, vertical: 5),
                  decoration: pw.BoxDecoration(
                    color: const PdfColor.fromInt(0xFFEFF6FF),
                    borderRadius: pw.BorderRadius.circular(4),
                    border: pw.Border.all(
                        color: const PdfColor.fromInt(0xFFBFDBFE), width: 0.6),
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
                ),
              );
            }

            if (packedGroups.isEmpty) {
              w.add(
                pw.Text(
                  'ไม่มีรายการอลูมิเนียม',
                  style: const pw.TextStyle(fontSize: 9, color: mutedText),
                ),
              );
            } else if (showPrices) {
              final isActualMode =
                  pricingSummary.mode == PricingMode.actualLength;
              if (showMaterialImages) {
                w.add(
                  pw.Table(
                    border: pw.TableBorder.all(color: borderGray, width: 0.6),
                    defaultVerticalAlignment:
                        pw.TableCellVerticalAlignment.middle,
                    columnWidths: const {
                      0: pw.FixedColumnWidth(34),
                      1: pw.FixedColumnWidth(46),
                      2: pw.FixedColumnWidth(58),
                      3: pw.FlexColumnWidth(1),
                      4: pw.FixedColumnWidth(52),
                      5: pw.FixedColumnWidth(58),
                      6: pw.FixedColumnWidth(48),
                      7: pw.FixedColumnWidth(54),
                    },
                    children: [
                      pw.TableRow(
                        repeat: true,
                        decoration: const pw.BoxDecoration(color: lightBg),
                        children: [
                          textCell('รูป', fontSize: 7.5, bold: true, align: pw.Alignment.center),
                          textCell('แบรนด์', fontSize: 7.5, bold: true),
                          textCell('รหัสหน้าตัด', fontSize: 7.5, bold: true),
                          textCell('ชื่อชิ้นส่วน', fontSize: 7.5, bold: true),
                          textCell('เส้นโรงงาน', fontSize: 7.5, bold: true, align: pw.Alignment.center),
                          textCell('จำนวน', fontSize: 7.5, bold: true, align: pw.Alignment.centerRight),
                          textCell('ราคา/เส้น', fontSize: 7.5, bold: true, align: pw.Alignment.centerRight),
                          textCell('รวม (บาท)', fontSize: 7.5, bold: true, align: pw.Alignment.centerRight),
                        ],
                      ),
                      ...List.generate(packedGroups.length, (i) {
                        final g = packedGroups[i];
                        final line = (packedGroups.length ==
                                    pricingSummary.lines.length
                                ? pricingSummary.lines[i]
                                : null) ??
                            aluLineByKey[groupSpecKey(g)] ??
                            aluLineByKey['${g.brand}|${g.code}'] ??
                            aluLineByKey[g.code.toUpperCase()];
                        final effCol = line != null
                            ? PricingEngine.effectiveLineColor(line, pricingSummary)
                            : effectiveGroupColor(i, g);
                        final lineMatchedThick =
                            (line?.matchedSku?.thickness ?? '').trim();
                        final lineEffThick = lineMatchedThick.isNotEmpty &&
                                lineMatchedThick != 'ไม่ระบุความหนา'
                            ? lineMatchedThick
                            : ((line?.effectiveThickness ?? '').trim().isNotEmpty
                                ? line!.effectiveThickness!.trim()
                                : effectiveGroupThickness(i, g));
                        final partLabel = formatGroupPartLabel(
                          i,
                          g,
                          overrideColor: effCol,
                          overrideThickness: lineEffThick,
                        );
                        final qtyLabel = isActualMode && g.exactCutSumMm > 0
                            ? '${g.totalBars} เส้น\n(ใช้ ${(g.exactCutSumMm / 1000.0).toStringAsFixed(2)} ม.)'
                            : '${g.totalBars} เส้น';
                        return pw.TableRow(
                          children: [
                            thumbCell(profileThumbByIndex[i], boxW: 28, boxH: 22),
                            textCell(cleanText(g.brand), fontSize: 7.5),
                            textCell(cleanText(g.code), fontSize: 7.5, bold: true, color: navy),
                            textCell(cleanText(partLabel), fontSize: 7.5),
                            textCell('${g.stockLengthMm} มม.', fontSize: 7.5, align: pw.Alignment.center),
                            textCell(qtyLabel, fontSize: 7.5, align: pw.Alignment.centerRight),
                            textCell(_fmtBaht(line?.unitPricePerBar), fontSize: 7.5, align: pw.Alignment.centerRight),
                            textCell(_fmtBaht(line?.lineCost), fontSize: 7.5, bold: true, align: pw.Alignment.centerRight),
                          ],
                        );
                      }),
                    ],
                  ),
                );
              } else {
                w.add(
                  pw.TableHelper.fromTextArray(
                    border: pw.TableBorder.all(color: borderGray, width: 0.6),
                    headerDecoration: const pw.BoxDecoration(color: lightBg),
                    headerStyle: pw.TextStyle(
                        fontSize: 8, fontWeight: pw.FontWeight.bold),
                    cellStyle: const pw.TextStyle(fontSize: 8),
                    columnWidths: const {
                      0: pw.FixedColumnWidth(50),
                      1: pw.FixedColumnWidth(62),
                      2: pw.FlexColumnWidth(1),
                      3: pw.FixedColumnWidth(56),
                      4: pw.FixedColumnWidth(62),
                      5: pw.FixedColumnWidth(50),
                      6: pw.FixedColumnWidth(54),
                    },
                    cellAlignments: const {
                      4: pw.Alignment.centerRight,
                      5: pw.Alignment.centerRight,
                      6: pw.Alignment.centerRight,
                    },
                    headers: const [
                      'แบรนด์',
                      'รหัสหน้าตัด',
                      'ชื่อชิ้นส่วน',
                      'เส้นโรงงาน',
                      'จำนวน',
                      'ราคา/เส้น',
                      'รวม (บาท)',
                    ],
                    data: List.generate(packedGroups.length, (i) {
                      final g = packedGroups[i];
                      final line = (packedGroups.length ==
                                  pricingSummary.lines.length
                              ? pricingSummary.lines[i]
                              : null) ??
                          aluLineByKey[groupSpecKey(g)] ??
                          aluLineByKey['${g.brand}|${g.code}'] ??
                          aluLineByKey[g.code.toUpperCase()];
                      final effCol = line != null
                          ? PricingEngine.effectiveLineColor(line, pricingSummary)
                          : effectiveGroupColor(i, g);
                      final lineMatchedThick =
                          (line?.matchedSku?.thickness ?? '').trim();
                      final lineEffThick = lineMatchedThick.isNotEmpty &&
                              lineMatchedThick != 'ไม่ระบุความหนา'
                          ? lineMatchedThick
                          : ((line?.effectiveThickness ?? '').trim().isNotEmpty
                              ? line!.effectiveThickness!.trim()
                              : effectiveGroupThickness(i, g));
                      final partLabel = formatGroupPartLabel(
                        i,
                        g,
                        overrideColor: effCol,
                        overrideThickness: lineEffThick,
                      );
                      final qtyLabel = isActualMode && g.exactCutSumMm > 0
                          ? '${g.totalBars} เส้น\n(ใช้ ${(g.exactCutSumMm / 1000.0).toStringAsFixed(2)} ม.)'
                          : '${g.totalBars} เส้น';
                      return [
                        cleanText(g.brand),
                        cleanText(g.code),
                        cleanText(partLabel),
                        '${g.stockLengthMm} มม.',
                        qtyLabel,
                        _fmtBaht(line?.unitPricePerBar),
                        _fmtBaht(line?.lineCost),
                      ];
                    }),
                  ),
                );
              }
              w.add(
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
            } else if (showMaterialImages) {
              w.add(
                pw.Table(
                  border: pw.TableBorder.all(color: borderGray, width: 0.6),
                  defaultVerticalAlignment:
                      pw.TableCellVerticalAlignment.middle,
                  columnWidths: const {
                    0: pw.FixedColumnWidth(40),
                    1: pw.FixedColumnWidth(54),
                    2: pw.FixedColumnWidth(64),
                    3: pw.FlexColumnWidth(1),
                    4: pw.FixedColumnWidth(56),
                    5: pw.FixedColumnWidth(60),
                  },
                  children: [
                    pw.TableRow(
                      repeat: true,
                      decoration: const pw.BoxDecoration(color: lightBg),
                      children: [
                        textCell('รูปหน้าตัด', fontSize: 8, bold: true, align: pw.Alignment.center),
                        textCell('แบรนด์', fontSize: 8, bold: true),
                        textCell('รหัสหน้าตัด', fontSize: 8, bold: true),
                        textCell('ชื่อชิ้นส่วน', fontSize: 8, bold: true),
                        textCell('เส้นโรงงาน', fontSize: 8, bold: true, align: pw.Alignment.center),
                        textCell('จำนวนเส้นรวม', fontSize: 8, bold: true, align: pw.Alignment.centerRight),
                      ],
                    ),
                    ...List.generate(packedGroups.length, (i) {
                      final g = packedGroups[i];
                      final partLabel = formatGroupPartLabel(i, g);
                      return pw.TableRow(
                        children: [
                          thumbCell(profileThumbByIndex[i], boxW: 32, boxH: 24),
                          textCell(cleanText(g.brand), fontSize: 8),
                          textCell(cleanText(g.code), fontSize: 8, bold: true, color: navy),
                          textCell(cleanText(partLabel), fontSize: 8),
                          textCell('${g.stockLengthMm} มม.', fontSize: 8, align: pw.Alignment.center),
                          textCell('${g.totalBars} เส้น', fontSize: 8, bold: true, align: pw.Alignment.centerRight),
                        ],
                      );
                    }),
                  ],
                ),
              );
            } else {
              w.add(
                pw.TableHelper.fromTextArray(
                  border: pw.TableBorder.all(color: borderGray, width: 0.6),
                  headerDecoration: const pw.BoxDecoration(color: lightBg),
                  headerStyle: pw.TextStyle(
                      fontSize: 8.5, fontWeight: pw.FontWeight.bold),
                  cellStyle: const pw.TextStyle(fontSize: 8.5),
                  columnWidths: const {
                    0: pw.FixedColumnWidth(56),
                    1: pw.FixedColumnWidth(68),
                    2: pw.FlexColumnWidth(1),
                    3: pw.FixedColumnWidth(60),
                    4: pw.FixedColumnWidth(64),
                  },
                  headers: const [
                    'แบรนด์',
                    'รหัสหน้าตัด',
                    'ชื่อชิ้นส่วน',
                    'เส้นโรงงาน',
                    'จำนวนเส้นรวม',
                  ],
                  data: List.generate(packedGroups.length, (i) {
                    final g = packedGroups[i];
                    final partLabel = formatGroupPartLabel(i, g);
                    return [
                      cleanText(g.brand),
                      cleanText(g.code),
                      cleanText(partLabel),
                      '${g.stockLengthMm} มม.',
                      '${g.totalBars} เส้น',
                    ];
                  }),
                ),
              );
            }
            w.add(pw.SizedBox(height: 12));

            // Consolidated Glass
            w.add(
              pw.Text(
                'กระจกสั่งตัดรวมทั้งโครงการ',
                style:
                    pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold),
              ),
            );
            w.add(pw.SizedBox(height: 4));
            final glassRows = <List<String>>[];
            final showGlassPrices = showPrices && pricingSummary.includeGlass;
            final consumedGlassLineIdx = <int>{};
            GlassCostLine? matchGlassLine(EvaluatedGlassItem g) {
              if (!showGlassPrices) return null;
              for (int gi = 0; gi < pricingSummary.glassLines.length; gi++) {
                if (consumedGlassLineIdx.contains(gi)) continue;
                if (identical(pricingSummary.glassLines[gi].item, g)) {
                  consumedGlassLineIdx.add(gi);
                  return pricingSummary.glassLines[gi];
                }
              }
              for (int gi = 0; gi < pricingSummary.glassLines.length; gi++) {
                if (consumedGlassLineIdx.contains(gi)) continue;
                final itg = pricingSummary.glassLines[gi].item;
                if (itg.name == g.name &&
                    itg.totalPanels == g.totalPanels &&
                    itg.siteCut == g.siteCut &&
                    itg.widthMm == g.widthMm &&
                    itg.heightMm == g.heightMm) {
                  consumedGlassLineIdx.add(gi);
                  return pricingSummary.glassLines[gi];
                }
              }
              return null;
            }
            final excludedGlassTags = <String>[];
            final nonExcludedGlassCount = project.items
                .where((p) {
                  final gs = QuotationSpecFormatter.detectItemGlassSpec(p);
                  return gs.glassType != 'ไม่รวมกระจก' &&
                      p.selectedOptions['pricing_include_glass'] != 'false';
                })
                .expand((p) => p.evaluatedSets)
                .expand((s) => s.glasses)
                .length;
            var glassOverrodeItemSpec = useItemOwnMaterialSpecs == false;
            bool isItemGlassIncludedInPricing(SavedProjectItem it) {
              if (!showGlassPrices) return false;
              final itemGlasses =
                  it.evaluatedSets.expand((s) => s.glasses).toList();
              if (itemGlasses.isEmpty) return false;
              for (final g in itemGlasses) {
                if (pricingSummary.glassLines
                    .any((gl) => identical(gl.item, g))) {
                  return true;
                }
              }
              return pricingSummary.glassLines.length > nonExcludedGlassCount;
            }
            for (int idx = 0; idx < project.items.length; idx++) {
              final it = project.items[idx];
              final tag = '[${it.displayOrderTag(idx + 1)}]';
              final gSpec = QuotationSpecFormatter.detectItemGlassSpec(it);
              final itemOwnExcludesGlass = gSpec.glassType == 'ไม่รวมกระจก' ||
                  it.selectedOptions['pricing_include_glass'] == 'false';
              final bool excludeGlassForItem;
              if (!itemOwnExcludesGlass) {
                excludeGlassForItem = false;
              } else if (useItemOwnMaterialSpecs == false) {
                excludeGlassForItem = false;
              } else if (useItemOwnMaterialSpecs == true) {
                excludeGlassForItem = true;
              } else if (isItemGlassIncludedInPricing(it)) {
                excludeGlassForItem = false;
                glassOverrodeItemSpec = true;
              } else {
                excludeGlassForItem = true;
              }
              if (excludeGlassForItem) {
                excludedGlassTags.add(tag);
                continue;
              }
              String itemGlassDesc = '';
              final useGlobalGlassLabel =
                  useItemOwnMaterialSpecs == false || itemOwnExcludesGlass;
              if (!useGlobalGlassLabel &&
                  gSpec.glassType != 'ไม่ระบุ' &&
                  gSpec.glassType != 'ไม่รวมกระจก' &&
                  gSpec.glassThickness != 'ไม่ระบุ') {
                itemGlassDesc = '${gSpec.glassType} ${gSpec.glassThickness}';
              } else if (!useGlobalGlassLabel &&
                  gSpec.glassType != 'ไม่ระบุ' &&
                  gSpec.glassType != 'ไม่รวมกระจก') {
                itemGlassDesc = gSpec.glassType;
              } else if (showGlassPrices &&
                  pricingSummary.selectedGlassKey.trim().isNotEmpty) {
                itemGlassDesc = pricingSummary.selectedGlassKey
                    .replaceFirst('GLASS|', '')
                    .trim();
              }
              for (final s in it.evaluatedSets) {
                for (final g in s.glasses) {
                  final gLine = matchGlassLine(g);
                  final glassNameWithSpec = cleanText(
                    (itemGlassDesc.isNotEmpty && !g.name.contains(itemGlassDesc))
                        ? '${g.name} ($itemGlassDesc)'
                        : g.name,
                  );
                  if (showGlassPrices) {
                    glassRows.add([
                      cleanText(tag),
                      glassNameWithSpec,
                      g.siteCut
                          ? 'วัดตัดหน้างาน'
                          : '${FormulaEvaluator.formatMm(g.widthMm ?? 0)} × ${FormulaEvaluator.formatMm(g.heightMm ?? 0)} มม.',
                      '${g.totalPanels} แผ่น',
                      gLine != null && gLine.areaSqM > 0
                          ? gLine.areaSqM.toStringAsFixed(2)
                          : '-',
                      gLine != null && gLine.ratePerSqM > 0
                          ? _fmtBaht(gLine.ratePerSqM)
                          : '-',
                      _fmtBaht(gLine?.lineCost),
                    ]);
                  } else {
                    glassRows.add([
                      cleanText(tag),
                      glassNameWithSpec,
                      g.siteCut
                          ? 'วัดตัดหน้างาน'
                          : '${FormulaEvaluator.formatMm(g.widthMm ?? 0)} × ${FormulaEvaluator.formatMm(g.heightMm ?? 0)} มม.',
                      '${g.totalPanels} แผ่น',
                    ]);
                  }
                }
              }
            }
            if (glassRows.isEmpty) {
              w.add(
                pw.Text(
                  excludedGlassTags.isNotEmpty
                      ? cleanText('ไม่รวมกระจก (${excludedGlassTags.join(', ')})')
                      : 'ไม่มีรายการกระจก',
                  style: const pw.TextStyle(fontSize: 9, color: mutedText),
                ),
              );
            } else {
              w.add(
                pw.TableHelper.fromTextArray(
                  border: pw.TableBorder.all(color: borderGray, width: 0.6),
                  headerDecoration: const pw.BoxDecoration(color: lightBg),
                  headerStyle: pw.TextStyle(
                      fontSize: 8, fontWeight: pw.FontWeight.bold),
                  cellStyle: const pw.TextStyle(fontSize: 8),
                  columnWidths: showGlassPrices
                      ? const {
                          0: pw.FixedColumnWidth(40),
                          1: pw.FlexColumnWidth(1),
                          2: pw.FixedColumnWidth(96),
                          3: pw.FixedColumnWidth(48),
                          4: pw.FixedColumnWidth(44),
                          5: pw.FixedColumnWidth(60),
                          6: pw.FixedColumnWidth(68),
                        }
                      : const {
                          0: pw.FixedColumnWidth(46),
                          1: pw.FlexColumnWidth(1),
                          2: pw.FixedColumnWidth(116),
                          3: pw.FixedColumnWidth(62),
                        },
                  cellAlignments: showGlassPrices
                      ? const {
                          4: pw.Alignment.centerRight,
                          5: pw.Alignment.centerRight,
                          6: pw.Alignment.centerRight,
                        }
                      : null,
                  headers: showGlassPrices
                      ? const [
                          'รายการ',
                          'ชนิดกระจก',
                          'ขนาด',
                          'จำนวน',
                          'ตร.ม.',
                          'ราคา/ตร.ม.',
                          'รวม (บาท)',
                        ]
                      : const ['รายการ', 'ชนิดกระจก', 'ขนาด', 'จำนวน'],
                  data: glassRows,
                ),
              );
              if (excludedGlassTags.isNotEmpty) {
                w.add(
                  pw.Padding(
                    padding: const pw.EdgeInsets.only(top: 3),
                    child: pw.Text(
                      cleanText(
                        'หมายเหตุ: รายการ ${excludedGlassTags.join(', ')} ไม่รวมกระจก (ไม่แสดงในตารางสั่งตัด)',
                      ),
                      style: const pw.TextStyle(fontSize: 8, color: mutedText),
                    ),
                  ),
                );
              }
              if (showGlassPrices) {
                w.add(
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
              }
            }
            w.add(pw.SizedBox(height: 12));

            // Consolidated Hardware
            w.add(
              pw.Text(
                'อุปกรณ์ประกอบรวมทั้งโครงการ',
                style:
                    pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold),
              ),
            );
            w.add(pw.SizedBox(height: 4));
            final showHwPrices = showPrices && pricingSummary.includeHardware;
            void mergeHardwareInto(
              Map<String, AggregatedHardwareItem> target,
              AggregatedHardwareItem h,
            ) {
              final k = '${h.code}|${h.name}|${h.unitOrNote}';
              final prev = target[k];
              if (prev == null) {
                target[k] = h;
              } else if (prev.decimalQty != null || h.decimalQty != null) {
                final prevQty = prev.effectiveQty ?? 0.0;
                final nextQty = h.effectiveQty ?? 0.0;
                final sum = ((prevQty + nextQty) * 100.0).round() / 100.0;
                target[k] = AggregatedHardwareItem(
                  code: h.code,
                  name: h.name,
                  decimalQty: sum,
                  unitOrNote: h.unitOrNote,
                );
              } else if (prev.numericQty != null && h.numericQty != null) {
                target[k] = AggregatedHardwareItem(
                  code: h.code,
                  name: h.name,
                  numericQty: prev.numericQty! + h.numericQty!,
                  unitOrNote: h.unitOrNote,
                );
              } else if (prev.numericQty == null && h.numericQty != null) {
                target[k] = h;
              }
            }

            bool includeItemExcludedHw;
            if (useItemOwnMaterialSpecs == false) {
              includeItemExcludedHw = true;
            } else if (useItemOwnMaterialSpecs == true) {
              includeItemExcludedHw = false;
            } else if (showHwPrices && pricingSummary.hardwareLines.isNotEmpty) {
              final nonExclHw = <String, AggregatedHardwareItem>{};
              for (final it in project.items) {
                if (it.selectedOptions['pricing_include_hw'] == 'false') {
                  continue;
                }
                for (final h in it.hardware) {
                  mergeHardwareInto(nonExclHw, h);
                }
              }
              var pricingIncludesExtraHw = glassOverrodeItemSpec;
              if (!pricingIncludesExtraHw) {
                for (final hl in pricingSummary.hardwareLines) {
                  final hk =
                      '${hl.item.code}|${hl.item.name}|${hl.item.unitOrNote}';
                  final base = nonExclHw[hk];
                  if (base == null) {
                    pricingIncludesExtraHw = true;
                    break;
                  }
                  final pricedQty = hl.item.effectiveQty ?? 0.0;
                  final baseQty = base.effectiveQty ?? 0.0;
                  if (pricedQty > baseQty + 1e-6) {
                    pricingIncludesExtraHw = true;
                    break;
                  }
                }
              }
              includeItemExcludedHw = pricingIncludesExtraHw;
            } else {
              includeItemExcludedHw = false;
            }

            final hwMap = <String, AggregatedHardwareItem>{};
            final excludedHwTags = <String>[];
            for (int idx = 0; idx < project.items.length; idx++) {
              final it = project.items[idx];
              if (!includeItemExcludedHw &&
                  it.selectedOptions['pricing_include_hw'] == 'false') {
                excludedHwTags.add('[${it.displayOrderTag(idx + 1)}]');
                continue;
              }
              for (final h in it.hardware) {
                mergeHardwareInto(hwMap, h);
              }
            }
            if (hwMap.isEmpty) {
              w.add(
                pw.Text(
                  excludedHwTags.isNotEmpty
                      ? cleanText(
                          'ไม่รวมอุปกรณ์ประกอบ (${excludedHwTags.join(', ')})',
                        )
                      : 'ไม่มีรายการอุปกรณ์ประกอบ',
                  style: const pw.TextStyle(fontSize: 9, color: mutedText),
                ),
              );
            } else if (showHwPrices) {
              if (showMaterialImages) {
                w.add(
                  pw.Table(
                    border: pw.TableBorder.all(color: borderGray, width: 0.6),
                    defaultVerticalAlignment:
                        pw.TableCellVerticalAlignment.middle,
                    columnWidths: const {
                      0: pw.FixedColumnWidth(36),
                      1: pw.FixedColumnWidth(68),
                      2: pw.FlexColumnWidth(1),
                      3: pw.FixedColumnWidth(72),
                      4: pw.FixedColumnWidth(64),
                      5: pw.FixedColumnWidth(72),
                    },
                    children: [
                      pw.TableRow(
                        repeat: true,
                        decoration: const pw.BoxDecoration(color: lightBg),
                        children: [
                          textCell('รูป', fontSize: 7.5, bold: true, align: pw.Alignment.center),
                          textCell('รหัส', fontSize: 7.5, bold: true),
                          textCell('รายการอุปกรณ์', fontSize: 7.5, bold: true),
                          textCell('จำนวนรวม', fontSize: 7.5, bold: true, align: pw.Alignment.centerRight),
                          textCell('ราคา/หน่วย', fontSize: 7.5, bold: true, align: pw.Alignment.centerRight),
                          textCell('รวม (บาท)', fontSize: 7.5, bold: true, align: pw.Alignment.centerRight),
                        ],
                      ),
                      ...hwMap.values.map((h) {
                        final k = '${h.code}|${h.name}|${h.unitOrNote}';
                        final hl = hwLineByKey[k] ??
                            hwLineByKey[h.code.trim().toUpperCase()];
                        return pw.TableRow(
                          children: [
                            thumbCell(hwThumbByKey[k], boxW: 28, boxH: 24),
                            textCell(cleanText(h.code.isEmpty ? '-' : h.code), fontSize: 7.5, bold: true, color: navy),
                            textCell(cleanText(h.name), fontSize: 7.5),
                            textCell(cleanText(h.displayQty), fontSize: 7.5, align: pw.Alignment.centerRight),
                            textCell(_fmtBaht(hl?.unitPrice), fontSize: 7.5, align: pw.Alignment.centerRight),
                            textCell(_fmtBaht(hl?.lineCost), fontSize: 7.5, bold: true, align: pw.Alignment.centerRight),
                          ],
                        );
                      }),
                    ],
                  ),
                );
              } else {
                w.add(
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
                      'รายการอุปกรณ์',
                      'จำนวนรวม',
                      'ราคา/หน่วย',
                      'รวม (บาท)',
                    ],
                    data: hwMap.values.map((h) {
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
              }
              if (excludedHwTags.isNotEmpty) {
                w.add(
                  pw.Padding(
                    padding: const pw.EdgeInsets.only(top: 3),
                    child: pw.Text(
                      cleanText(
                        'หมายเหตุ: รายการ ${excludedHwTags.join(', ')} ไม่รวมอุปกรณ์ประกอบ',
                      ),
                      style: const pw.TextStyle(fontSize: 8, color: mutedText),
                    ),
                  ),
                );
              }
              w.add(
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
            } else if (showMaterialImages) {
              w.add(
                pw.Table(
                  border: pw.TableBorder.all(color: borderGray, width: 0.6),
                  defaultVerticalAlignment:
                      pw.TableCellVerticalAlignment.middle,
                  columnWidths: const {
                    0: pw.FixedColumnWidth(40),
                    1: pw.FixedColumnWidth(80),
                    2: pw.FlexColumnWidth(1),
                    3: pw.FixedColumnWidth(88),
                  },
                  children: [
                    pw.TableRow(
                      repeat: true,
                      decoration: const pw.BoxDecoration(color: lightBg),
                      children: [
                        textCell('รูปอุปกรณ์', fontSize: 8, bold: true, align: pw.Alignment.center),
                        textCell('รหัส', fontSize: 8, bold: true),
                        textCell('รายการอุปกรณ์', fontSize: 8, bold: true),
                        textCell('จำนวนรวม', fontSize: 8, bold: true, align: pw.Alignment.centerRight),
                      ],
                    ),
                    ...hwMap.values.map((h) {
                      final k = '${h.code}|${h.name}|${h.unitOrNote}';
                      return pw.TableRow(
                        children: [
                          thumbCell(hwThumbByKey[k], boxW: 32, boxH: 26),
                          textCell(cleanText(h.code.isEmpty ? '-' : h.code), fontSize: 8, bold: true, color: navy),
                          textCell(cleanText(h.name), fontSize: 8),
                          textCell(cleanText(h.displayQty), fontSize: 8, bold: true, align: pw.Alignment.centerRight),
                        ],
                      );
                    }),
                  ],
                ),
              );
              if (excludedHwTags.isNotEmpty) {
                w.add(
                  pw.Padding(
                    padding: const pw.EdgeInsets.only(top: 3),
                    child: pw.Text(
                      cleanText(
                        'หมายเหตุ: รายการ ${excludedHwTags.join(', ')} ไม่รวมอุปกรณ์ประกอบ',
                      ),
                      style: const pw.TextStyle(fontSize: 8, color: mutedText),
                    ),
                  ),
                );
              }
            } else {
              w.add(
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
                  headers: const ['รหัส', 'รายการอุปกรณ์', 'จำนวนรวม'],
                  data: hwMap.values
                      .map((h) => [
                            cleanText(h.code.isEmpty ? '-' : h.code),
                            cleanText(h.name),
                            cleanText(h.displayQty),
                          ])
                      .toList(),
                ),
              );
              if (excludedHwTags.isNotEmpty) {
                w.add(
                  pw.Padding(
                    padding: const pw.EdgeInsets.only(top: 3),
                    child: pw.Text(
                      cleanText(
                        'หมายเหตุ: รายการ ${excludedHwTags.join(', ')} ไม่รวมอุปกรณ์ประกอบ',
                      ),
                      style: const pw.TextStyle(fontSize: 8, color: mutedText),
                    ),
                  ),
                );
              }
            }

            if (showPrices) {
              w.add(pw.SizedBox(height: 12));
              w.add(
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
                        'สรุปต้นทุนวัสดุรวมทั้งโครงการ (ตามราคาในระบบ)',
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
                          pw.Text('ค่าเส้นอลูมิเนียมรวม',
                              style: const pw.TextStyle(fontSize: 9)),
                          pw.Text(
                              '${_fmtBaht(pricingSummary.aluminumCost)} บาท',
                              style: const pw.TextStyle(fontSize: 9)),
                        ],
                      ),
                      if (pricingSummary.includeGlass) ...[
                        pw.SizedBox(height: 2),
                        pw.Row(
                          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                          children: [
                            pw.Text(
                              'ค่ากระจกรวม (${pricingSummary.totalGlassAreaSqM.toStringAsFixed(2)} ตร.ม.)',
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
                            pw.Text('ค่าอุปกรณ์ประกอบรวม',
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
                        'หมายเหตุ: ราคาอ้างอิงจากฐานข้อมูลและราคาที่ตั้งไว้ในแอป (ยังไม่รวมค่าแรง กำไร และ VAT 7%)',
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

            return w;
          },
        ),
      );
    }

    return doc.save();
  }

  /// Builds a web-ready JSON snapshot matching `POST /api/erp/share-link`
  /// (`kind: "project"`) so `/share/project/[id]` mirrors the APK PDF 1:1
  /// (including exact bin-packed bars, colors, thicknesses, glass specs, hardware
  /// BOM, profile/hardware image URLs, and optional pricing).
  static Map<String, dynamic> buildShareSnapshot(
    SavedProject project,
    ProjectPdfOptions options, {
    PricingSummary? pricingSummary,
    List<OrmPriceSku>? ormCatalog,
    bool? useItemOwnMaterialSpecs,
  }) {
    final effectiveCatalog =
        ormCatalog ?? SeedRepository.instance.allCatalogPrices;
    final showPrices = options.includePrices && pricingSummary != null;
    final packedGroups =
        (pricingSummary != null && pricingSummary.lines.isNotEmpty)
            ? pricingSummary.lines.map((l) => l.group).toList()
            : BinPacker.packProjectItems(
                project.items,
                separateByItemMaterialSpec: useItemOwnMaterialSpecs ?? true,
                catalog: effectiveCatalog,
              );
    final specBanner = pricingSummary != null
        ? PricingEngine.summarizeSpecBanner(pricingSummary)
        : null;
    final rawGroupColors = packedGroups
        .map((g) => (g.specColor ?? '').trim())
        .toSet();
    final showPerGroupColor = specBanner != null
        ? specBanner.hasMultipleColors
        : (rawGroupColors.where((c) => c.isNotEmpty).length > 1 ||
            (rawGroupColors.contains('') &&
                rawGroupColors.any((c) => c.isNotEmpty)));

    String effectiveGroupColor(int index, ProfileBarGroup g) {
      if (pricingSummary != null && index < pricingSummary.lines.length) {
        return PricingEngine.effectiveLineColor(
          pricingSummary.lines[index],
          pricingSummary,
        );
      }
      final gc = (g.specColor ?? '').trim();
      if (gc.isNotEmpty) return gc;
      return pricingSummary?.selectedColor.trim() ?? '';
    }

    String effectiveGroupThickness(int index, ProfileBarGroup g) {
      if (pricingSummary != null && index < pricingSummary.lines.length) {
        final l = pricingSummary.lines[index];
        final mt = (l.matchedSku?.thickness ?? '').trim();
        if (mt.isNotEmpty && mt != 'ไม่ระบุความหนา') return mt;
        final et = (l.effectiveThickness ?? '').trim();
        if (et.isNotEmpty && et != 'ไม่ระบุความหนา') return et;
      }
      final gt = (g.specThickness ?? '').trim();
      if (gt.isNotEmpty && gt != 'ไม่ระบุความหนา') return gt;
      final st = pricingSummary?.selectedThickness.trim() ?? '';
      return st == 'ไม่ระบุความหนา' ? '' : st;
    }

    final thicksByBrandCodeColor = <String, Set<String>>{};
    for (int i = 0; i < packedGroups.length; i++) {
      final g = packedGroups[i];
      final col = effectiveGroupColor(i, g);
      final th = effectiveGroupThickness(i, g);
      if (th.isNotEmpty) {
        thicksByBrandCodeColor
            .putIfAbsent('${g.brand}|${g.code}|$col', () => <String>{})
            .add(th);
      }
    }

    String formatGroupPartLabel(
      int index,
      ProfileBarGroup g, {
      String? overrideColor,
      String? overrideThickness,
    }) {
      final col = overrideColor ?? effectiveGroupColor(index, g);
      final th = overrideThickness ?? effectiveGroupThickness(index, g);
      final quals = <String>[];
      if (showPerGroupColor && col.isNotEmpty) quals.add(col);
      if ((thicksByBrandCodeColor['${g.brand}|${g.code}|$col']?.length ?? 0) >
              1 &&
          th.isNotEmpty) {
        quals.add('ความหนา $th');
      }
      return quals.isEmpty
          ? g.combinedNames
          : '${g.combinedNames} (${quals.join(' · ')})';
    }

    String toWebAssetUrl(String? raw) {
      final s = (raw ?? '').trim();
      if (s.isEmpty) return '';
      if (s.startsWith('/assets/')) return s;
      if (s.startsWith('assets/')) return '/$s';
      if (s.startsWith('data:image/')) return s;
      return '';
    }

    final aluLineByKey = <String, ProfileCostLine>{};
    final hwLineByKey = <String, HardwareCostLine>{};
    String groupSpecKey(ProfileBarGroup g) =>
        '${g.brand}|${g.code}|${g.stockLengthMm}|${g.specThickness ?? ""}|${g.specColor ?? ""}';
    if (showPrices) {
      for (final l in pricingSummary.lines) {
        aluLineByKey[groupSpecKey(l.group)] = l;
        aluLineByKey.putIfAbsent('${l.group.brand}|${l.group.code}', () => l);
        aluLineByKey.putIfAbsent(l.group.code.toUpperCase(), () => l);
      }
      for (final hl in pricingSummary.hardwareLines) {
        final hk = '${hl.item.code}|${hl.item.name}|${hl.item.unitOrNote}';
        hwLineByKey[hk] = hl;
        if (hl.item.code.trim().isNotEmpty) {
          hwLineByKey.putIfAbsent(hl.item.code.trim().toUpperCase(), () => hl);
        }
      }
    }

    final aluminumGroups = List.generate(packedGroups.length, (i) {
      final g = packedGroups[i];
      final line = showPrices
          ? ((packedGroups.length == pricingSummary.lines.length
                  ? pricingSummary.lines[i]
                  : null) ??
              aluLineByKey[groupSpecKey(g)] ??
              aluLineByKey['${g.brand}|${g.code}'] ??
              aluLineByKey[g.code.toUpperCase()])
          : null;
      final effCol = (showPrices && line != null)
          ? PricingEngine.effectiveLineColor(line, pricingSummary)
          : effectiveGroupColor(i, g);
      final lineMatchedThick = (line?.matchedSku?.thickness ?? '').trim();
      final lineEffThick = lineMatchedThick.isNotEmpty &&
              lineMatchedThick != 'ไม่ระบุความหนา'
          ? lineMatchedThick
          : ((line?.effectiveThickness ?? '').trim().isNotEmpty
              ? line!.effectiveThickness!.trim()
              : effectiveGroupThickness(i, g));
      final partLabel = formatGroupPartLabel(
        i,
        g,
        overrideColor: effCol,
        overrideThickness: lineEffThick,
      );
      final profImg = toWebAssetUrl(
        AluproImageRegistry.instance.resolveProfileAsset(
          code: g.code,
          name: g.combinedNames,
          brandKey: g.brand,
        ),
      );
      return <String, dynamic>{
        'brand': g.brand,
        'code': g.code,
        'partLabel': partLabel,
        'stockLengthMm': g.stockLengthMm,
        'totalBars': g.totalBars,
        'exactCutSumMm': g.exactCutSumMm,
        if (profImg.isNotEmpty) 'imageUrl': profImg,
        if (showPrices && line?.unitPricePerBar != null)
          'unitPricePerBar': line!.unitPricePerBar,
        if (showPrices && line?.lineCost != null) 'lineCost': line!.lineCost,
        'bars': g.confirmedBars
            .map(
              (b) => <String, dynamic>{
                'barIndex': b.barIndex,
                'usedMm': b.usedLengthMm,
                'remnantMm': b.remnantMm,
                'segments': b.cuts
                    .map(
                      (c) => <String, dynamic>{
                        'lengthMm': c.lengthMm,
                        'label': c.partName,
                        'tag': c.itemTag ?? '',
                      },
                    )
                    .toList(),
              },
            )
            .toList(),
      };
    });

    // Glass rows
    final showGlassPrices = showPrices && pricingSummary.includeGlass;
    final consumedGlassIdx = <int>{};
    GlassCostLine? matchGlassLine(EvaluatedGlassItem g) {
      if (!showGlassPrices) return null;
      for (int gi = 0; gi < pricingSummary.glassLines.length; gi++) {
        if (consumedGlassIdx.contains(gi)) continue;
        if (identical(pricingSummary.glassLines[gi].item, g)) {
          consumedGlassIdx.add(gi);
          return pricingSummary.glassLines[gi];
        }
      }
      for (int gi = 0; gi < pricingSummary.glassLines.length; gi++) {
        if (consumedGlassIdx.contains(gi)) continue;
        final itg = pricingSummary.glassLines[gi].item;
        if (itg.name == g.name &&
            itg.totalPanels == g.totalPanels &&
            itg.siteCut == g.siteCut &&
            itg.widthMm == g.widthMm &&
            itg.heightMm == g.heightMm) {
          consumedGlassIdx.add(gi);
          return pricingSummary.glassLines[gi];
        }
      }
      return null;
    }

    final glassRows = <Map<String, dynamic>>[];
    final excludedGlassTags = <String>[];
    for (int idx = 0; idx < project.items.length; idx++) {
      final it = project.items[idx];
      final tag = '[${it.displayOrderTag(idx + 1)}]';
      final gSpec = QuotationSpecFormatter.detectItemGlassSpec(it);
      final itemOwnExcludesGlass = gSpec.glassType == 'ไม่รวมกระจก' ||
          it.selectedOptions['pricing_include_glass'] == 'false';
      final excludeGlass =
          itemOwnExcludesGlass && useItemOwnMaterialSpecs != false;
      if (excludeGlass) {
        excludedGlassTags.add(tag);
        continue;
      }
      String itemGlassDesc = '';
      if (useItemOwnMaterialSpecs != false &&
          !itemOwnExcludesGlass &&
          gSpec.glassType != 'ไม่ระบุ' &&
          gSpec.glassType != 'ไม่รวมกระจก') {
        itemGlassDesc = gSpec.glassThickness != 'ไม่ระบุ'
            ? '${gSpec.glassType} ${gSpec.glassThickness}'
            : gSpec.glassType;
      } else if (showGlassPrices &&
          pricingSummary.selectedGlassKey.trim().isNotEmpty) {
        itemGlassDesc = pricingSummary.selectedGlassKey
            .replaceFirst('GLASS|', '')
            .trim();
      }
      for (final s in it.evaluatedSets) {
        for (final g in s.glasses) {
          final gl = matchGlassLine(g);
          final name = (itemGlassDesc.isNotEmpty &&
                  !g.name.contains(itemGlassDesc))
              ? '${g.name} ($itemGlassDesc)'
              : g.name;
          final sizeText = g.siteCut
              ? 'วัดตัดหน้างาน'
              : '${FormulaEvaluator.formatMm(g.widthMm ?? 0)} × ${FormulaEvaluator.formatMm(g.heightMm ?? 0)} มม.';
          glassRows.add(<String, dynamic>{
            'tag': tag,
            'name': name,
            'sizeText': sizeText,
            'totalPanels': g.totalPanels,
            if (showGlassPrices && gl != null) 'areaSqM': gl.areaSqM,
            if (showGlassPrices && gl != null) 'ratePerSqM': gl.ratePerSqM,
            if (showGlassPrices && gl != null) 'lineCost': gl.lineCost,
          });
        }
      }
    }

    // Hardware rows
    final showHwPrices = showPrices && pricingSummary.includeHardware;
    final hwMap = <String, AggregatedHardwareItem>{};
    final excludedHwTags = <String>[];
    for (int idx = 0; idx < project.items.length; idx++) {
      final it = project.items[idx];
      if (useItemOwnMaterialSpecs != false &&
          it.selectedOptions['pricing_include_hw'] == 'false') {
        excludedHwTags.add('[${it.displayOrderTag(idx + 1)}]');
        continue;
      }
      for (final h in it.hardware) {
        final k = '${h.code}|${h.name}|${h.unitOrNote}';
        final prev = hwMap[k];
        if (prev == null) {
          hwMap[k] = h;
        } else if (prev.decimalQty != null || h.decimalQty != null) {
          final sum = (((prev.effectiveQty ?? 0.0) + (h.effectiveQty ?? 0.0)) *
                  100.0)
              .round() /
              100.0;
          hwMap[k] = AggregatedHardwareItem(
            code: h.code,
            name: h.name,
            decimalQty: sum,
            unitOrNote: h.unitOrNote,
          );
        } else if (prev.numericQty != null && h.numericQty != null) {
          hwMap[k] = AggregatedHardwareItem(
            code: h.code,
            name: h.name,
            numericQty: prev.numericQty! + h.numericQty!,
            unitOrNote: h.unitOrNote,
          );
        }
      }
    }

    final hardwareRows = hwMap.values.map((h) {
      final k = '${h.code}|${h.name}|${h.unitOrNote}';
      final hl = showHwPrices
          ? (hwLineByKey[k] ?? hwLineByKey[h.code.trim().toUpperCase()])
          : null;
      final hwImg = toWebAssetUrl(
        AluproImageRegistry.instance.resolveHardwareAsset(
          code: h.code,
          name: h.name,
        ),
      );
      return <String, dynamic>{
        'code': h.code,
        'name': h.name,
        'displayQty': h.displayQty,
        if (hwImg.isNotEmpty) 'imageUrl': hwImg,
        if (showHwPrices && hl?.unitPrice != null) 'unitPrice': hl!.unitPrice,
        if (showHwPrices && hl?.lineCost != null) 'lineCost': hl!.lineCost,
      };
    }).toList();

    return <String, dynamic>{
      'version': 1,
      'generatedAt': DateTime.now().toUtc().toIso8601String(),
      'options': <String, dynamic>{
        'includeSummary': options.includeSummary,
        'includeCutList': options.includeCutList,
        'includeBarOpt': options.includeBarOpt,
        'includeBom': options.includeBom,
        'includePrices': showPrices,
        'includeMaterialImages': options.includeMaterialImages,
      },
      'aluminumGroups': aluminumGroups,
      'glassRows': glassRows,
      'hardwareRows': hardwareRows,
      'excludedGlassTags': excludedGlassTags,
      'excludedHwTags': excludedHwTags,
      if (showPrices)
        'pricingTotals': <String, dynamic>{
          'mode': pricingSummary.mode.name,
          'specBanner': specBanner != null
              ? 'สี ${specBanner.colorLabel} · ความหนา ${specBanner.thicknessLabel}'
              : '',
          'aluminumCost': pricingSummary.aluminumCost,
          'glassCost': pricingSummary.glassCost,
          'hardwareCost': pricingSummary.hardwareCost,
          'totalCost': pricingSummary.totalCost,
          'totalGlassAreaSqM': pricingSummary.totalGlassAreaSqM,
          'includeGlass': pricingSummary.includeGlass,
          'includeHardware': pricingSummary.includeHardware,
        },
    };
  }

  static pw.Widget _secTitle(String text, PdfColor color) {
    return pw.Container(
      width: double.infinity,
      padding: const pw.EdgeInsets.symmetric(vertical: 5, horizontal: 8),
      decoration: pw.BoxDecoration(
        color: color,
        borderRadius: pw.BorderRadius.circular(4),
      ),
      child: pw.Text(
        text,
        style: pw.TextStyle(
          fontSize: 10.5,
          fontWeight: pw.FontWeight.bold,
          color: PdfColors.white,
        ),
      ),
    );
  }
}
