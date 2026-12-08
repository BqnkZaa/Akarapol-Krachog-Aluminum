import 'dart:typed_data';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../engine/thai_baht_text.dart';
import '../models/app_models.dart';
import 'pdf_fonts.dart';

class QuotationPdfGenerator {
  QuotationPdfGenerator._();

  static final NumberFormat _moneyFmt = NumberFormat('#,##0.00', 'en_US');

  static String formatMoney(double v) =>
      v.isFinite ? _moneyFmt.format(v) : '0.00';

  static Future<pw.MemoryImage?> _loadPatternImage(String rawPath) {
    return PdfFonts.loadSafeImage(rawPath);
  }

  static Future<Uint8List> generate({
    required SavedQuotation quotation,
    required ShopInfo shopInfo,
    String? testFontsDir,
  }) async {
    final fonts = await PdfFonts.load(testFontsDir: testFontsDir);
    final doc = pw.Document(theme: fonts.theme);
    String cleanText(String s) => fonts.sanitize(s);

    const navy = PdfColor.fromInt(0xFF1E293B);
    const slateBg = PdfColor.fromInt(0xFFF1F5F9);
    const borderGray = PdfColor.fromInt(0xFFCBD5E1);
    const muted = PdfColor.fromInt(0xFF475569);

    pw.MemoryImage? logoImage;
    if (shopInfo.logoPath != null && shopInfo.logoPath!.trim().isNotEmpty) {
      logoImage = await PdfFonts.loadSafeImage(shopInfo.logoPath!);
    }

    // Preload unique pattern diagram images for quotation line rows
    final imageCache = <String, pw.MemoryImage?>{};
    final lineImages = <pw.MemoryImage?>[];
    for (final ln in quotation.lines) {
      final imgPath = ln.imageAssetPath?.trim() ?? '';
      if (imgPath.isEmpty) {
        lineImages.add(null);
        continue;
      }
      if (!imageCache.containsKey(imgPath)) {
        imageCache[imgPath] = await _loadPatternImage(imgPath);
      }
      lineImages.add(imageCache[imgPath]);
    }
    final showImageCol = lineImages.any((img) => img != null);

    final isItemized = quotation.mode == 'ITEMIZED';
    final bahtWords = ThaiBahtText.convert(quotation.netTotal);

    doc.addPage(
      pw.MultiPage(
        maxPages: 200,
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(30, 28, 30, 32),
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
                  cleanText('${quotation.qtNumber} · ${quotation.revisionTag}'),
                  maxLines: 1,
                  overflow: pw.TextOverflow.clip,
                  style: const pw.TextStyle(fontSize: 8.5, color: muted),
                ),
              ),
              pw.SizedBox(width: 8),
              pw.Text(
                'หน้า ${ctx.pageNumber} / ${ctx.pagesCount}',
                style: const pw.TextStyle(fontSize: 8.5, color: muted),
              ),
            ],
          ),
        ),
        build: (ctx) {
          final w = <pw.Widget>[];

          // 1. Top Header: Shop Info (Left) + Document Title Box (Right)
          w.add(
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Expanded(
                  flex: 6,
                  child: pw.Row(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      if (logoImage != null)
                        pw.Padding(
                          padding: const pw.EdgeInsets.only(right: 10),
                          child: pw.Container(
                            width: 48,
                            height: 48,
                            child: pw.Image(logoImage, fit: pw.BoxFit.contain),
                          ),
                        ),
                      pw.Expanded(
                        child: pw.Column(
                          crossAxisAlignment: pw.CrossAxisAlignment.start,
                          children: [
                            pw.Text(
                              cleanText(shopInfo.shopName.isEmpty
                                  ? 'ชื่อร้าน / บริษัท'
                                  : shopInfo.shopName),
                              maxLines: 3,
                              overflow: pw.TextOverflow.clip,
                              style: pw.TextStyle(
                                fontSize: 13.5,
                                fontWeight: pw.FontWeight.bold,
                                color: navy,
                              ),
                            ),
                            if (shopInfo.address.trim().isNotEmpty)
                              pw.Padding(
                                padding: const pw.EdgeInsets.only(top: 2),
                                child: pw.Text(
                                  cleanText(shopInfo.address.trim()),
                                  maxLines: 5,
                                  overflow: pw.TextOverflow.clip,
                                  style: const pw.TextStyle(
                                      fontSize: 9, color: muted),
                                ),
                              ),
                            if (shopInfo.phone.trim().isNotEmpty ||
                                shopInfo.email.trim().isNotEmpty)
                              pw.Padding(
                                padding: const pw.EdgeInsets.only(top: 2),
                                child: pw.Text(
                                  cleanText([
                                    if (shopInfo.phone.trim().isNotEmpty)
                                      'โทร: ${shopInfo.phone.trim()}',
                                    if (shopInfo.email.trim().isNotEmpty)
                                      'อีเมล: ${shopInfo.email.trim()}',
                                  ].join('   ')),
                                  maxLines: 3,
                                  overflow: pw.TextOverflow.clip,
                                  style: const pw.TextStyle(
                                      fontSize: 9, color: muted),
                                ),
                              ),
                            if (shopInfo.taxId.trim().isNotEmpty)
                              pw.Padding(
                                padding: const pw.EdgeInsets.only(top: 2),
                                child: pw.Text(
                                  cleanText('เลขประจำตัวผู้เสียภาษี: ${shopInfo.taxId.trim()}'),
                                  maxLines: 2,
                                  overflow: pw.TextOverflow.clip,
                                  style: const pw.TextStyle(
                                      fontSize: 9, color: muted),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                pw.SizedBox(width: 12),
                pw.Expanded(
                  flex: 4,
                  child: pw.Container(
                    padding: const pw.EdgeInsets.all(10),
                    decoration: pw.BoxDecoration(
                      color: slateBg,
                      borderRadius: pw.BorderRadius.circular(6),
                      border: pw.Border.all(color: borderGray, width: 0.8),
                    ),
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(
                          cleanText(quotation.docTitle.isEmpty
                              ? 'ใบเสนอราคา'
                              : quotation.docTitle),
                          maxLines: 2,
                          overflow: pw.TextOverflow.clip,
                          style: pw.TextStyle(
                            fontSize: 14,
                            fontWeight: pw.FontWeight.bold,
                            color: navy,
                          ),
                        ),
                        pw.SizedBox(height: 4),
                        _kvRow('เลขที่เอกสาร:', cleanText(quotation.qtNumber)),
                        _kvRow('วันที่ออก:', cleanText(quotation.issueDate)),
                        _kvRow('ยืนราคาถึง:', cleanText(quotation.validUntil)),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          );
          w.add(pw.SizedBox(height: 12));

          // 2. Customer & Project Cards (2 Columns)
          w.add(
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Expanded(
                  child: pw.Container(
                    padding: const pw.EdgeInsets.all(9),
                    decoration: pw.BoxDecoration(
                      border: pw.Border.all(color: borderGray, width: 0.7),
                      borderRadius: pw.BorderRadius.circular(5),
                    ),
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(
                          'ข้อมูลลูกค้า',
                          style: pw.TextStyle(
                            fontSize: 9.5,
                            fontWeight: pw.FontWeight.bold,
                            color: navy,
                          ),
                        ),
                        pw.SizedBox(height: 3),
                        pw.Text(
                          cleanText('ชื่อลูกค้า: ${quotation.customerName.isEmpty ? "-" : quotation.customerName}'),
                          maxLines: 3,
                          overflow: pw.TextOverflow.clip,
                          style: const pw.TextStyle(fontSize: 9),
                        ),
                        pw.Text(
                          cleanText('ที่อยู่: ${quotation.customerAddress.isEmpty ? "-" : quotation.customerAddress}'),
                          maxLines: 5,
                          overflow: pw.TextOverflow.clip,
                          style: const pw.TextStyle(fontSize: 9),
                        ),
                        pw.Text(
                          cleanText('ข้อมูลติดต่อ: ${quotation.customerContact.isEmpty ? "-" : quotation.customerContact}'),
                          maxLines: 3,
                          overflow: pw.TextOverflow.clip,
                          style: const pw.TextStyle(fontSize: 9),
                        ),
                      ],
                    ),
                  ),
                ),
                pw.SizedBox(width: 10),
                pw.Expanded(
                  child: pw.Container(
                    padding: const pw.EdgeInsets.all(9),
                    decoration: pw.BoxDecoration(
                      border: pw.Border.all(color: borderGray, width: 0.7),
                      borderRadius: pw.BorderRadius.circular(5),
                    ),
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(
                          'ข้อมูลโครงการ',
                          style: pw.TextStyle(
                            fontSize: 9.5,
                            fontWeight: pw.FontWeight.bold,
                            color: navy,
                          ),
                        ),
                        pw.SizedBox(height: 3),
                        pw.Text(
                          cleanText('โครงการ: ${quotation.projectName.isEmpty ? "-" : quotation.projectName}'),
                          maxLines: 3,
                          overflow: pw.TextOverflow.clip,
                          style: const pw.TextStyle(fontSize: 9),
                        ),
                        pw.Text(
                          cleanText('สถานที่ติดตั้ง: ${quotation.projectLocation.isEmpty ? "-" : quotation.projectLocation}'),
                          maxLines: 5,
                          overflow: pw.TextOverflow.clip,
                          style: const pw.TextStyle(fontSize: 9),
                        ),
                        pw.Text(
                          cleanText('ผู้เสนอราคา: ${shopInfo.proposerName.isEmpty ? "-" : shopInfo.proposerName}'),
                          maxLines: 3,
                          overflow: pw.TextOverflow.clip,
                          style: const pw.TextStyle(fontSize: 9),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          );
          w.add(pw.SizedBox(height: 12));

          // 3. Line Items Table (Mode A: 6 Columns vs Mode B: Heading + 4 Columns + Lump Sum Bar)
          pw.Widget cellBox(
            pw.Widget child, {
            pw.Alignment alignment = pw.Alignment.center,
          }) {
            return pw.Container(
              padding:
                  const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 6),
              alignment: alignment,
              child: child,
            );
          }

          pw.Widget headerText(String t, {pw.TextAlign align = pw.TextAlign.center}) {
            return pw.Text(
              t,
              textAlign: align,
              style: pw.TextStyle(
                fontSize: 8.8,
                fontWeight: pw.FontWeight.bold,
                color: navy,
              ),
            );
          }

          pw.Widget descriptionCell(QuotationLineEntry ln) {
            final subLines = PdfFonts.splitLinesForMultiPage(
              ln.subtitle,
              supportedRunes: fonts.supportedRunes,
              maxCharsPerChunk: 220,
            ).map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
            return pw.Container(
              padding:
                  const pw.EdgeInsets.symmetric(horizontal: 7, vertical: 6),
              alignment: pw.Alignment.centerLeft,
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    cleanText(ln.label),
                    style: pw.TextStyle(
                      fontSize: 9.2,
                      fontWeight: pw.FontWeight.bold,
                      color: navy,
                    ),
                  ),
                  ...subLines.map(
                    (s) => pw.Padding(
                      padding: const pw.EdgeInsets.only(top: 1.8),
                      child: pw.Text(
                        s,
                        style: const pw.TextStyle(
                          fontSize: 8.4,
                          color: PdfColor.fromInt(0xFF334155),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          }

          pw.Widget patternImageCell(pw.MemoryImage? img) {
            return pw.Container(
              padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 5),
              alignment: pw.Alignment.center,
              child: img != null
                  ? pw.Container(
                      width: 44,
                      height: 44,
                      padding: const pw.EdgeInsets.all(2),
                      decoration: pw.BoxDecoration(
                        color: PdfColors.white,
                        borderRadius: pw.BorderRadius.circular(3),
                        border: pw.Border.all(color: borderGray, width: 0.4),
                      ),
                      child: pw.Image(img, fit: pw.BoxFit.contain),
                    )
                  : pw.Text(
                      '-',
                      style: const pw.TextStyle(fontSize: 8.2, color: muted),
                    ),
            );
          }

          if (isItemized) {
            w.add(
              pw.Table(
                border: pw.TableBorder.all(color: borderGray, width: 0.6),
                defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
                columnWidths: showImageCol
                    ? const {
                        0: pw.FlexColumnWidth(0.58),
                        1: pw.FlexColumnWidth(0.92),
                        2: pw.FlexColumnWidth(2.76),
                        3: pw.FlexColumnWidth(1.10),
                        4: pw.FlexColumnWidth(0.64),
                        5: pw.FlexColumnWidth(1.02),
                        6: pw.FlexColumnWidth(1.10),
                      }
                    : const {
                        0: pw.FlexColumnWidth(0.52),
                        1: pw.FlexColumnWidth(3.42),
                        2: pw.FlexColumnWidth(1.20),
                        3: pw.FlexColumnWidth(0.68),
                        4: pw.FlexColumnWidth(1.10),
                        5: pw.FlexColumnWidth(1.18),
                      },
                children: [
                  pw.TableRow(
                    repeat: true,
                    decoration: const pw.BoxDecoration(color: slateBg),
                    children: [
                      cellBox(headerText('ลำดับ')),
                      if (showImageCol) cellBox(headerText('รูปแบบ')),
                      cellBox(headerText('รายการ', align: pw.TextAlign.left),
                          alignment: pw.Alignment.centerLeft),
                      cellBox(headerText('ขนาด')),
                      cellBox(headerText('จำนวน')),
                      cellBox(headerText('ราคา/หน่วย', align: pw.TextAlign.right),
                          alignment: pw.Alignment.centerRight),
                      cellBox(headerText('ราคารวม', align: pw.TextAlign.right),
                          alignment: pw.Alignment.centerRight),
                    ],
                  ),
                  ...List.generate(quotation.lines.length, (i) {
                    final ln = quotation.lines[i];
                    final img = i < lineImages.length ? lineImages[i] : null;
                    return pw.TableRow(
                      children: [
                        cellBox(
                          pw.Text('${i + 1}',
                              style: const pw.TextStyle(fontSize: 8.8)),
                        ),
                        if (showImageCol) patternImageCell(img),
                        descriptionCell(ln),
                        cellBox(
                          pw.Text(
                            cleanText(ln.sizeText),
                            textAlign: pw.TextAlign.center,
                            style: const pw.TextStyle(fontSize: 8.4),
                          ),
                        ),
                        cellBox(
                          pw.Text('${ln.qty} ชุด',
                              style: const pw.TextStyle(fontSize: 8.6)),
                        ),
                        cellBox(
                          pw.Text(formatMoney(ln.unitPrice),
                              style: const pw.TextStyle(fontSize: 8.6)),
                          alignment: pw.Alignment.centerRight,
                        ),
                        cellBox(
                          pw.Text(
                            formatMoney(ln.lineTotal),
                            style: pw.TextStyle(
                              fontSize: 8.6,
                              fontWeight: pw.FontWeight.bold,
                              color: navy,
                            ),
                          ),
                          alignment: pw.Alignment.centerRight,
                        ),
                      ],
                    );
                  }),
                ],
              ),
            );
          } else {
            w.add(
              pw.Padding(
                padding: const pw.EdgeInsets.only(bottom: 4),
                child: pw.Text(
                  'รายการประกอบใบเสนอราคาเหมาทั้งโครงการ',
                  style: pw.TextStyle(
                    fontSize: 10,
                    fontWeight: pw.FontWeight.bold,
                    color: navy,
                  ),
                ),
              ),
            );
            w.add(
              pw.Table(
                border: pw.TableBorder.all(color: borderGray, width: 0.6),
                defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
                columnWidths: showImageCol
                    ? const {
                        0: pw.FlexColumnWidth(0.62),
                        1: pw.FlexColumnWidth(1.02),
                        2: pw.FlexColumnWidth(3.30),
                        3: pw.FlexColumnWidth(1.40),
                        4: pw.FlexColumnWidth(0.82),
                      }
                    : const {
                        0: pw.FlexColumnWidth(0.65),
                        1: pw.FlexColumnWidth(3.85),
                        2: pw.FlexColumnWidth(1.65),
                        3: pw.FlexColumnWidth(0.95),
                      },
                children: [
                  pw.TableRow(
                    repeat: true,
                    decoration: const pw.BoxDecoration(color: slateBg),
                    children: [
                      cellBox(headerText('ลำดับ')),
                      if (showImageCol) cellBox(headerText('รูปแบบ')),
                      cellBox(headerText('รายการ', align: pw.TextAlign.left),
                          alignment: pw.Alignment.centerLeft),
                      cellBox(headerText('ขนาด')),
                      cellBox(headerText('จำนวน')),
                    ],
                  ),
                  ...List.generate(quotation.lines.length, (i) {
                    final ln = quotation.lines[i];
                    final img = i < lineImages.length ? lineImages[i] : null;
                    return pw.TableRow(
                      children: [
                        cellBox(
                          pw.Text('${i + 1}',
                              style: const pw.TextStyle(fontSize: 8.8)),
                        ),
                        if (showImageCol) patternImageCell(img),
                        descriptionCell(ln),
                        cellBox(
                          pw.Text(
                            cleanText(ln.sizeText),
                            textAlign: pw.TextAlign.center,
                            style: const pw.TextStyle(fontSize: 8.6),
                          ),
                        ),
                        cellBox(
                          pw.Text('${ln.qty} ชุด',
                              style: const pw.TextStyle(fontSize: 8.8)),
                        ),
                      ],
                    );
                  }),
                ],
              ),
            );
            w.add(
              pw.Container(
                padding:
                    const pw.EdgeInsets.symmetric(vertical: 7, horizontal: 10),
                decoration: const pw.BoxDecoration(
                  color: slateBg,
                  border: pw.Border(
                    left: pw.BorderSide(color: borderGray, width: 0.6),
                    right: pw.BorderSide(color: borderGray, width: 0.6),
                    bottom: pw.BorderSide(color: borderGray, width: 0.6),
                  ),
                ),
                child: pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text(
                      'ราคาเหมารวมทั้งโครงการ',
                      style: pw.TextStyle(
                          fontSize: 9.5,
                          fontWeight: pw.FontWeight.bold,
                          color: navy),
                    ),
                    pw.Text(
                      '${formatMoney(quotation.lumpSumPrice)} บาท',
                      style: pw.TextStyle(
                          fontSize: 9.5,
                          fontWeight: pw.FontWeight.bold,
                          color: navy),
                    ),
                  ],
                ),
              ),
            );
          }
          w.add(pw.SizedBox(height: 10));

          // 4. Thai Baht Text Pill (Left) + Totals Summary (Right)
          w.add(
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Expanded(
                  flex: 6,
                  child: pw.Container(
                    padding: const pw.EdgeInsets.symmetric(
                        vertical: 8, horizontal: 10),
                    decoration: pw.BoxDecoration(
                      color: slateBg,
                      borderRadius: pw.BorderRadius.circular(5),
                      border: pw.Border.all(color: borderGray, width: 0.6),
                    ),
                    child: pw.Text(
                      cleanText('จำนวนเงินรวมทั้งสิ้น ($bahtWords)'),
                      style: pw.TextStyle(
                        fontSize: 9,
                        fontWeight: pw.FontWeight.bold,
                        color: navy,
                      ),
                    ),
                  ),
                ),
                pw.SizedBox(width: 12),
                pw.Expanded(
                  flex: 5,
                  child: pw.Container(
                    decoration: pw.BoxDecoration(
                      border: pw.Border.all(color: borderGray, width: 0.6),
                      borderRadius: pw.BorderRadius.circular(5),
                    ),
                    child: pw.Column(
                      children: [
                        _summaryRow(
                            'รวมเป็นเงิน', '${formatMoney(quotation.subtotal)} บาท'),
                        if (quotation.discount > 0)
                          _summaryRow('ส่วนลด',
                              '-${formatMoney(quotation.discount)} บาท'),
                        if (quotation.vatEnabled)
                          _summaryRow('ภาษีมูลค่าเพิ่ม 7%',
                              '${formatMoney(quotation.vatAmount)} บาท'),
                        pw.Container(
                          padding: const pw.EdgeInsets.symmetric(
                              vertical: 6, horizontal: 8),
                          decoration: const pw.BoxDecoration(
                            color: navy,
                            borderRadius: pw.BorderRadius.only(
                              bottomLeft: pw.Radius.circular(4),
                              bottomRight: pw.Radius.circular(4),
                            ),
                          ),
                          child: pw.Row(
                            mainAxisAlignment:
                                pw.MainAxisAlignment.spaceBetween,
                            children: [
                              pw.Text(
                                'ยอดสุทธิ',
                                style: pw.TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: pw.FontWeight.bold,
                                  color: PdfColors.white,
                                ),
                              ),
                              pw.Text(
                                '${formatMoney(quotation.netTotal)} บาท',
                                style: pw.TextStyle(
                                  fontSize: 10,
                                  fontWeight: pw.FontWeight.bold,
                                  color: PdfColors.white,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          );
          w.add(pw.SizedBox(height: 12));

          // 5. เงื่อนไขและหมายเหตุ (top-level per-line widgets so MultiPage
          // cleanly spans arbitrarily long multi-line remarks without hanging)
          final condLineItems = <String>[];
          void addConditionField(String prefix, String raw) {
            final trimmed = raw.trim();
            if (trimmed.isEmpty) return;
            final split = PdfFonts.splitLinesForMultiPage(
              trimmed,
              supportedRunes: fonts.supportedRunes,
              maxCharsPerChunk: 420,
            );
            if (split.isEmpty) return;
            condLineItems.add('$prefix${split.first}');
            for (int i = 1; i < split.length; i++) {
              condLineItems.add(split[i]);
            }
          }

          addConditionField('เงื่อนไขการชำระเงิน: ', quotation.paymentTerms);
          addConditionField('ระยะเวลาดำเนินงาน: ', quotation.leadTime);
          addConditionField('การรับประกัน: ', quotation.warranty);
          addConditionField('หมายเหตุเพิ่มเติม: ', quotation.remarks);

          w.add(
            pw.Container(
              width: double.infinity,
              padding: const pw.EdgeInsets.fromLTRB(9, 7, 9, 5),
              decoration: const pw.BoxDecoration(
                color: slateBg,
                border: pw.Border(
                  top: pw.BorderSide(color: borderGray, width: 0.6),
                  left: pw.BorderSide(color: borderGray, width: 0.6),
                  right: pw.BorderSide(color: borderGray, width: 0.6),
                ),
              ),
              child: pw.Text(
                'เงื่อนไขและหมายเหตุ',
                style: pw.TextStyle(
                  fontSize: 9.5,
                  fontWeight: pw.FontWeight.bold,
                  color: navy,
                ),
              ),
            ),
          );
          if (condLineItems.isEmpty) {
            w.add(
              pw.Container(
                width: double.infinity,
                padding: const pw.EdgeInsets.fromLTRB(9, 4, 9, 7),
                decoration: const pw.BoxDecoration(
                  border: pw.Border(
                    left: pw.BorderSide(color: borderGray, width: 0.6),
                    right: pw.BorderSide(color: borderGray, width: 0.6),
                    bottom: pw.BorderSide(color: borderGray, width: 0.6),
                  ),
                ),
                child: pw.Text(
                  '-',
                  style: const pw.TextStyle(fontSize: 8.5, color: muted),
                ),
              ),
            );
          } else {
            for (int ci = 0; ci < condLineItems.length; ci++) {
              final isLast = ci == condLineItems.length - 1;
              w.add(
                pw.Container(
                  width: double.infinity,
                  padding: pw.EdgeInsets.fromLTRB(
                    9,
                    ci == 0 ? 4 : 1.5,
                    9,
                    isLast ? 7 : 1.5,
                  ),
                  decoration: pw.BoxDecoration(
                    border: pw.Border(
                      left: const pw.BorderSide(color: borderGray, width: 0.6),
                      right: const pw.BorderSide(color: borderGray, width: 0.6),
                      bottom: isLast
                          ? const pw.BorderSide(color: borderGray, width: 0.6)
                          : pw.BorderSide.none,
                    ),
                  ),
                  child: pw.Text(
                    condLineItems[ci],
                    style: const pw.TextStyle(fontSize: 8.5),
                  ),
                ),
              );
            }
          }
          w.add(pw.SizedBox(height: 28));

          // 6. Dual Signature Block
          final proposerLabel = cleanText(
            shopInfo.proposerName.trim().isNotEmpty
                ? shopInfo.proposerName.trim()
                : shopInfo.shopName.trim(),
          );
          final customerSigLabel = cleanText(quotation.customerName.trim());
          w.add(
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceAround,
              children: [
                _signatureBox(
                  roleTitle: 'ผู้เสนอราคา',
                  personName: proposerLabel.isEmpty ? '........................' : proposerLabel,
                ),
                _signatureBox(
                  roleTitle: 'ผู้อนุมัติ / ผู้ว่าจ้าง',
                  personName: customerSigLabel.isEmpty
                      ? '........................'
                      : customerSigLabel,
                ),
              ],
            ),
          );

          return w;
        },
      ),
    );

    return doc.save();
  }

  static pw.Widget _kvRow(String k, String v) {
    return pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 1.5),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(k, style: const pw.TextStyle(fontSize: 8.5)),
          pw.Text(
            v,
            style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold),
          ),
        ],
      ),
    );
  }

  static pw.Widget _summaryRow(String label, String val) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 4, horizontal: 8),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(label, style: const pw.TextStyle(fontSize: 8.8)),
          pw.Text(
            val,
            style: pw.TextStyle(fontSize: 8.8, fontWeight: pw.FontWeight.bold),
          ),
        ],
      ),
    );
  }

  static pw.Widget _signatureBox({
    required String roleTitle,
    required String personName,
  }) {
    return pw.SizedBox(
      width: 190,
      child: pw.Column(
        children: [
          pw.SizedBox(height: 22),
          pw.Container(
            width: 155,
            height: 0.7,
            color: const PdfColor.fromInt(0xFF64748B),
          ),
          pw.SizedBox(height: 4),
          pw.Text(
            roleTitle,
            style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold),
          ),
          pw.Text(
            '($personName)',
            style: const pw.TextStyle(fontSize: 8.5),
          ),
          pw.SizedBox(height: 2),
          pw.Text(
            'วันที่ ____ / ____ / ________',
            style: const pw.TextStyle(
              fontSize: 8,
              color: PdfColor.fromInt(0xFF64748B),
            ),
          ),
        ],
      ),
    );
  }
}
