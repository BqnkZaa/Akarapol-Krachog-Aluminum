import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/services.dart' show rootBundle;
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../engine/erp_calc.dart';
import '../engine/thai_baht_text.dart';
import '../models/app_models.dart';
import '../models/erp_models.dart';
import 'pdf_fonts.dart';

class ErpDocumentPdfGenerator {
  ErpDocumentPdfGenerator._();

  static final _money = NumberFormat('#,##0.00');

  static Future<pw.MemoryImage?> _loadPatternImage(String rawPath) async {
    var clean = rawPath.trim();
    if (clean.isEmpty) return null;
    if (clean.startsWith('/assets/')) {
      clean = clean.substring(1);
    }
    try {
      // 1. Direct filesystem file (custom user upload or headless test CWD)
      final file = File(clean);
      if (file.existsSync()) {
        return pw.MemoryImage(file.readAsBytesSync());
      }
      // 2. Flutter bundled asset (Android / iOS / widget tests)
      if (clean.startsWith('assets/')) {
        final bd = await rootBundle.load(clean);
        return pw.MemoryImage(bd.buffer.asUint8List());
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  static String _fmtNum(double v) {
    if ((v - v.roundToDouble()).abs() < 1e-6) {
      return v.round().toString();
    }
    final s = v.toStringAsFixed(2);
    if (s.endsWith('00')) return s.substring(0, s.length - 3);
    if (s.endsWith('0')) return s.substring(0, s.length - 1);
    return s;
  }

  static ({String th, String en, PdfColor accent}) _metaFor(String docType) {
    switch (docType) {
      case 'BL':
        return (th: 'ใบวางบิล / ใบแจ้งหนี้', en: 'BILLING NOTE / INVOICE', accent: PdfColor.fromHex('#0369A1'));
      case 'TIV':
        return (th: 'ใบกำกับภาษี / ใบส่งของ', en: 'TAX INVOICE / DELIVERY ORDER', accent: PdfColor.fromHex('#0F766E'));
      case 'RC':
        return (th: 'ใบเสร็จรับเงิน', en: 'RECEIPT', accent: PdfColor.fromHex('#15803D'));
      case 'CN':
        return (th: 'ใบลดหนี้', en: 'CREDIT NOTE', accent: PdfColor.fromHex('#B45309'));
      case 'DN':
        return (th: 'ใบเพิ่มหนี้', en: 'DEBIT NOTE', accent: PdfColor.fromHex('#7C3AED'));
      case 'PO':
        return (th: 'ใบสั่งซื้อ', en: 'PURCHASE ORDER', accent: PdfColor.fromHex('#334155'));
      default:
        return (th: 'ใบเสนอราคา', en: 'QUOTATION', accent: PdfColor.fromHex('#1D4ED8'));
    }
  }

  /// Generates crisp A4 Color Standard PDF matching FlowAccount Pro Business format.
  /// [copyMode]: `'ORIGINAL'`, `'COPY'`, or `'BOTH'` (2 pages: Original + Copy).
  static Future<Uint8List> build({
    required ErpDocumentModel doc,
    required ShopInfo shop,
    String copyMode = 'BOTH',
    String? testFontsDir,
  }) async {
    final fonts = await PdfFonts.load(testFontsDir: testFontsDir);
    final pdf = pw.Document(theme: fonts.theme);

    // Preload unique pattern diagram images for document line items
    final imageCache = <String, pw.MemoryImage?>{};
    final lineImages = <pw.MemoryImage?>[];
    for (final it in doc.items) {
      final rawUrl = it.imageUrl.trim();
      if (rawUrl.isEmpty) {
        lineImages.add(null);
        continue;
      }
      if (!imageCache.containsKey(rawUrl)) {
        imageCache[rawUrl] = await _loadPatternImage(rawUrl);
      }
      lineImages.add(imageCache[rawUrl]);
    }

    final pagesToBuild = copyMode == 'ORIGINAL'
        ? [true]
        : copyMode == 'COPY'
            ? [false]
            : [true, false];

    for (final isOriginal in pagesToBuild) {
      pdf.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.all(26),
          build: (_) => _buildSheet(doc, shop, isOriginal, lineImages),
        ),
      );
    }

    return pdf.save();
  }

  static List<pw.Widget> _buildSheet(
    ErpDocumentModel doc,
    ShopInfo shop,
    bool isOriginal,
    List<pw.MemoryImage?> lineImages,
  ) {
    final showImageCol = lineImages.any((img) => img != null);
    final meta = _metaFor(doc.docType);
    final shopName = shop.shopName.trim().isNotEmpty
        ? shop.shopName.trim()
        : 'บริษัท อัครพลกระจกอลูมิเนียม จำกัด';
    final shopAddr = shop.address.trim().isNotEmpty
        ? shop.address.trim()
        : '43/19 หมู่ 3 ตำบลบึงกาสาม อำเภอหนองเสือ จังหวัดปทุมธานี 12170';
    final shopTax = shop.taxId.trim().isNotEmpty ? shop.taxId.trim() : '0135565024403';
    final bahtText = doc.bahtText.trim().isNotEmpty
        ? doc.bahtText.trim()
        : ThaiBahtText.convert(doc.grandTotal);
    final afterDiscount = doc.subtotal > 0
        ? ErpCalc.round2((doc.subtotal - doc.discountAmount).clamp(0.0, double.infinity))
        : doc.priceBeforeVat;

    return [
        // Header row
        pw.Container(
          padding: const pw.EdgeInsets.only(bottom: 10),
          decoration: pw.BoxDecoration(
            border: pw.Border(bottom: pw.BorderSide(color: meta.accent, width: 2)),
          ),
          child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Expanded(
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(shopName, style: pw.TextStyle(fontSize: 13.5, fontWeight: pw.FontWeight.bold)),
                    pw.Text(
                      'AKARAPOL KRACHOG ALUMINUM CO., LTD.',
                      style: const pw.TextStyle(fontSize: 9.5, color: PdfColors.grey700),
                    ),
                    pw.SizedBox(height: 2),
                    pw.Text(shopAddr, style: const pw.TextStyle(fontSize: 9.5)),
                    pw.Text(
                      'เลขประจำตัวผู้เสียภาษี $shopTax (สำนักงานใหญ่)${shop.phone.isNotEmpty ? ' • โทร. ${shop.phone}' : ''}',
                      style: const pw.TextStyle(fontSize: 9.5),
                    ),
                  ],
                ),
              ),
              pw.SizedBox(width: 12),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  pw.Container(
                    padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                    decoration: pw.BoxDecoration(
                      color: isOriginal ? meta.accent : PdfColors.grey600,
                      borderRadius: pw.BorderRadius.circular(4),
                    ),
                    child: pw.Text(
                      isOriginal ? 'ต้นฉบับ / ORIGINAL' : 'สำเนา / COPY',
                      style: pw.TextStyle(
                        color: PdfColors.white,
                        fontSize: 9.5,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                  ),
                  pw.SizedBox(height: 4),
                  pw.Text(
                    meta.th,
                    style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold, color: meta.accent),
                  ),
                  pw.Text(
                    meta.en,
                    style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey600),
                  ),
                ],
              ),
            ],
          ),
        ),
        pw.SizedBox(height: 10),

        // Customer & Meta Grid
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(
              flex: 6,
              child: pw.Container(
                padding: const pw.EdgeInsets.all(8),
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: PdfColors.grey300),
                  borderRadius: pw.BorderRadius.circular(5),
                ),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      doc.docType == 'PO' ? 'ผู้ขาย / Vendor' : 'ลูกค้า / Customer',
                      style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: PdfColors.grey600),
                    ),
                    pw.Text(doc.customerName, style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold)),
                    if (doc.customerAddress.isNotEmpty)
                      pw.Text(doc.customerAddress, style: const pw.TextStyle(fontSize: 9.5)),
                    pw.Text(
                      'เลขผู้เสียภาษี: ${doc.customerTaxId.isEmpty ? '-' : doc.customerTaxId} (${doc.customerBranch})',
                      style: const pw.TextStyle(fontSize: 9.5),
                    ),
                    if (doc.customerPhone.isNotEmpty)
                      pw.Text('โทร: ${doc.customerPhone}', style: const pw.TextStyle(fontSize: 9.5)),
                  ],
                ),
              ),
            ),
            pw.SizedBox(width: 8),
            pw.Expanded(
              flex: 4,
              child: pw.Container(
                padding: const pw.EdgeInsets.all(8),
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: PdfColors.grey300),
                  borderRadius: pw.BorderRadius.circular(5),
                ),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                  children: [
                    _kv('เลขที่ / No.:', doc.docNumber, boldVal: true),
                    _kv('วันที่ / Date:', ErpCalc.formatThaiDate(doc.issueDate)),
                    if (doc.dueDate.isNotEmpty) _kv('ครบกำหนด:', ErpCalc.formatThaiDate(doc.dueDate)),
                    if (doc.referenceNo.isNotEmpty) _kv('อ้างอิง:', doc.referenceNo),
                    if (doc.projectName.isNotEmpty) _kv('โครงการ:', doc.projectName),
                    if (doc.installmentLabel.isNotEmpty)
                      pw.Padding(
                        padding: const pw.EdgeInsets.only(top: 3),
                        child: pw.Text(
                          doc.installmentLabel,
                          textAlign: pw.TextAlign.right,
                          style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold, color: meta.accent),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
        pw.SizedBox(height: 10),

        // Items table
        pw.Table(
          border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.6),
          defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
          columnWidths: showImageCol
              ? const {
                  0: pw.FixedColumnWidth(24),
                  1: pw.FixedColumnWidth(54),
                  2: pw.FlexColumnWidth(4.0),
                  3: pw.FixedColumnWidth(54),
                  4: pw.FixedColumnWidth(68),
                  5: pw.FixedColumnWidth(74),
                }
              : const {
                  0: pw.FixedColumnWidth(26),
                  1: pw.FlexColumnWidth(4.5),
                  2: pw.FixedColumnWidth(58),
                  3: pw.FixedColumnWidth(72),
                  4: pw.FixedColumnWidth(78),
                },
          children: [
            pw.TableRow(
              repeat: true,
              decoration: pw.BoxDecoration(color: meta.accent),
              children: [
                _th('#', align: pw.TextAlign.center),
                if (showImageCol) _th('รูปแบบ', align: pw.TextAlign.center),
                _th('รายละเอียด / Description'),
                _th('จำนวน', align: pw.TextAlign.right),
                _th('ราคา/หน่วย', align: pw.TextAlign.right),
                _th('จำนวนเงิน', align: pw.TextAlign.right),
              ],
            ),
            ...doc.items.asMap().entries.map((entry) {
              final idx = entry.key;
              final it = entry.value;
              final img = idx < lineImages.length ? lineImages[idx] : null;
              final subLines = it.subText
                  .split('\n')
                  .map((s) => s.trim())
                  .where((s) => s.isNotEmpty)
                  .toList();
              return pw.TableRow(
                decoration: idx.isOdd ? const pw.BoxDecoration(color: PdfColors.grey100) : null,
                children: [
                  _td('${idx + 1}', align: pw.TextAlign.center),
                  if (showImageCol)
                    pw.Container(
                      padding: const pw.EdgeInsets.all(4),
                      alignment: pw.Alignment.center,
                      child: img != null
                          ? pw.Container(
                              width: 46,
                              height: 46,
                              padding: const pw.EdgeInsets.all(2),
                              decoration: pw.BoxDecoration(
                                color: PdfColors.white,
                                borderRadius: pw.BorderRadius.circular(3),
                                border: pw.Border.all(
                                  color: PdfColors.grey300,
                                  width: 0.5,
                                ),
                              ),
                              child: pw.Image(img, fit: pw.BoxFit.contain),
                            )
                          : pw.Text(
                              '-',
                              style: const pw.TextStyle(
                                fontSize: 8.5,
                                color: PdfColors.grey500,
                              ),
                            ),
                    ),
                  pw.Padding(
                    padding: const pw.EdgeInsets.all(5),
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(
                          it.description,
                          style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold),
                        ),
                        ...subLines.map(
                          (s) => pw.Padding(
                            padding: const pw.EdgeInsets.only(top: 1.5),
                            child: pw.Text(
                              s,
                              style: const pw.TextStyle(
                                fontSize: 8.5,
                                color: PdfColors.grey700,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  _td('${_fmtNum(it.quantity)} ${it.unit}', align: pw.TextAlign.right),
                  _td(_money.format(it.unitPrice), align: pw.TextAlign.right),
                  _td(_money.format(it.lineTotal), align: pw.TextAlign.right, bold: true),
                ],
              );
            }),
          ],
        ),
        pw.SizedBox(height: 10),

        // Totals Row
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(
              flex: 6,
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                children: [
                  pw.Container(
                    padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                    decoration: pw.BoxDecoration(
                      color: PdfColors.grey200,
                      borderRadius: pw.BorderRadius.circular(4),
                    ),
                    child: pw.Text(
                      '( $bahtText )',
                      textAlign: pw.TextAlign.center,
                      style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold),
                    ),
                  ),
                  if (doc.paymentTerms.isNotEmpty) ...[
                    pw.SizedBox(height: 6),
                    pw.Text('เงื่อนไขชำระเงิน: ${doc.paymentTerms}', style: const pw.TextStyle(fontSize: 9.5)),
                  ],
                  if (doc.notes.isNotEmpty) ...[
                    pw.SizedBox(height: 3),
                    pw.Text('หมายเหตุ: ${doc.notes}', style: const pw.TextStyle(fontSize: 9.5, color: PdfColors.grey700)),
                  ],
                ],
              ),
            ),
            pw.SizedBox(width: 10),
            pw.Expanded(
              flex: 4,
              child: pw.Container(
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: PdfColors.grey300),
                  borderRadius: pw.BorderRadius.circular(4),
                ),
                child: pw.Column(
                  children: [
                    _totalRow('รวมเป็นเงิน', '฿${_money.format(doc.subtotal)}'),
                    if (doc.discountAmount > 0)
                      _totalRow('ส่วนลด', '-฿${_money.format(doc.discountAmount)}'),
                    _totalRow('จำนวนเงินหลังหักส่วนลด', '฿${_money.format(afterDiscount)}'),
                    if (doc.vatMode == 'INCLUDE_VAT')
                      _totalRow('มูลค่าก่อนภาษีมูลค่าเพิ่ม', '฿${_money.format(doc.priceBeforeVat)}'),
                    _totalRow(
                      'ภาษีมูลค่าเพิ่ม ${doc.vatMode == 'NO_VAT' ? '0' : _fmtNum(doc.vatRate)}%',
                      '฿${_money.format(doc.vatAmount)}',
                    ),
                    pw.Container(
                      color: meta.accent,
                      padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                      child: pw.Row(
                        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                        children: [
                          pw.Text(
                            'รวมทั้งสิ้น',
                            style: pw.TextStyle(color: PdfColors.white, fontSize: 10, fontWeight: pw.FontWeight.bold),
                          ),
                          pw.Text(
                            '฿${_money.format(doc.grandTotal)}',
                            style: pw.TextStyle(color: PdfColors.white, fontSize: 10.5, fontWeight: pw.FontWeight.bold),
                          ),
                        ],
                      ),
                    ),
                    if (doc.whtEnabled) ...[
                      _totalRow('ภาษีหัก ณ ที่จ่าย ${_fmtNum(doc.whtRate)}%', '-฿${_money.format(doc.whtAmount)}'),
                      _totalRow('ยอดชำระ', '฿${_money.format(doc.netPayable)}', bold: true),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
        pw.SizedBox(height: 24),

        // Signature Block
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceAround,
          crossAxisAlignment: pw.CrossAxisAlignment.end,
          children: [
            _sigBox('ผู้รับสินค้า / ลูกค้าอนุมัติ'),
            _sigBox('ผู้จัดทำเอกสาร'),
            _sigBox(
              'ผู้มีอำนาจลงนาม',
              showElectronicStamp: doc.showStamp,
              stampCompanyName: shopName,
              stampAccent: meta.accent,
            ),
          ],
        ),
    ];
  }

  static pw.Widget _kv(String k, String v, {bool boldVal = false}) => pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 1),
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(k, style: const pw.TextStyle(fontSize: 9.5, color: PdfColors.grey700)),
            pw.Flexible(
              child: pw.Text(
                v,
                textAlign: pw.TextAlign.right,
                style: pw.TextStyle(
                  fontSize: 9.5,
                  fontWeight: boldVal ? pw.FontWeight.bold : pw.FontWeight.normal,
                ),
              ),
            ),
          ],
        ),
      );

  static pw.Widget _th(String text, {pw.TextAlign align = pw.TextAlign.left}) => pw.Padding(
        padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 5),
        child: pw.Text(
          text,
          textAlign: align,
          style: pw.TextStyle(color: PdfColors.white, fontSize: 9.5, fontWeight: pw.FontWeight.bold),
        ),
      );

  static pw.Widget _td(String text, {pw.TextAlign align = pw.TextAlign.left, bool bold = false}) =>
      pw.Padding(
        padding: const pw.EdgeInsets.all(5),
        child: pw.Text(
          text,
          textAlign: align,
          style: pw.TextStyle(
            fontSize: 9.5,
            fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
          ),
        ),
      );

  static pw.Widget _totalRow(String label, String val, {bool bold = false}) => pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: const pw.BoxDecoration(
          border: pw.Border(bottom: pw.BorderSide(color: PdfColors.grey300, width: 0.5)),
        ),
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(
              label,
              style: pw.TextStyle(
                fontSize: 9.5,
                fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
              ),
            ),
            pw.Text(
              val,
              style: pw.TextStyle(
                fontSize: 9.5,
                fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
              ),
            ),
          ],
        ),
      );

  static pw.Widget _sigBox(
    String title, {
    bool showElectronicStamp = false,
    String stampCompanyName = '',
    PdfColor? stampAccent,
  }) {
    final accent = stampAccent ?? PdfColor.fromHex('#1D4ED8');
    return pw.Column(
      children: [
        pw.Text(title, style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold)),
        pw.SizedBox(
          height: 40,
          child: pw.Center(
            child: showElectronicStamp
                ? pw.ConstrainedBox(
                    constraints: const pw.BoxConstraints(maxWidth: 140),
                    child: pw.Container(
                      padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                      decoration: pw.BoxDecoration(
                        color: PdfColor.fromHex('#F8FAFC'),
                        border: pw.Border.all(color: accent, width: 0.9),
                        borderRadius: pw.BorderRadius.circular(4),
                      ),
                      child: pw.Column(
                        mainAxisSize: pw.MainAxisSize.min,
                        children: [
                          pw.Text(
                            stampCompanyName,
                            maxLines: 2,
                            textAlign: pw.TextAlign.center,
                            style: pw.TextStyle(
                              fontSize: 7.2,
                              fontWeight: pw.FontWeight.bold,
                              color: accent,
                            ),
                          ),
                          pw.Text(
                            'ตราประทับและลายเซ็นอิเล็กทรอนิกส์',
                            textAlign: pw.TextAlign.center,
                            style: pw.TextStyle(
                              fontSize: 6.4,
                              color: accent,
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                : pw.SizedBox.shrink(),
          ),
        ),
        pw.Container(width: 130, height: 0.6, color: PdfColors.grey600),
        pw.SizedBox(height: 3),
        pw.Text('( .................................... )', style: const pw.TextStyle(fontSize: 9)),
        pw.Text('วันที่ ....... / ....... / ............', style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey600)),
      ],
    );
  }
}
