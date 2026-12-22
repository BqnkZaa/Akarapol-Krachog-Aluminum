import 'dart:typed_data';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../engine/erp_calc.dart';
import '../engine/thai_baht_text.dart';
import '../models/app_models.dart';
import '../models/erp_models.dart';
import '../services/thai_tax_lookup_service.dart';
import '../widgets/signature_pad_widget.dart';
import 'pdf_fonts.dart';

class ErpDocumentPdfGenerator {
  ErpDocumentPdfGenerator._();

  static final _money = NumberFormat('#,##0.00');
  static String _fmtMoney(double v) => v.isFinite ? _money.format(v) : '0.00';
  static const _defaultCompanyTh = 'บริษัท อัครพลกระจกอลูมิเนียม จำกัด';

  static Future<pw.MemoryImage?> _loadPatternImage(String rawPath) {
    return PdfFonts.loadSafeImage(rawPath);
  }

  static String _fmtNum(double v) {
    if (!v.isFinite) return '0';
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
      case 'HO':
        return (
          th: 'ใบส่งมอบงาน',
          en: 'WORK HANDOVER CERTIFICATE',
          accent: PdfColor.fromHex('#0E7490'),
        );
      case 'WR':
        return (
          th: 'ใบรับประกันผลงาน',
          en: 'WORKMANSHIP WARRANTY CERTIFICATE',
          accent: PdfColor.fromHex('#4338CA'),
        );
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
          maxPages: 200,
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.all(26),
          build: (_) => _buildSheet(doc, shop, isOriginal, lineImages, fonts),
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
    PdfFontBundle fonts,
  ) {
    String cleanText(String s) => fonts.sanitize(s);
    final isHo = doc.docType == 'HO';
    final isWr = doc.docType == 'WR';
    final isNonFinancial = isNonFinancialErpDocType(doc.docType);
    final showImageCol = lineImages.any((img) => img != null);
    final hasLineDiscount = !isNonFinancial && doc.items.any((it) => it.discount > 0);
    final totalUnitQty = doc.items.fold<double>(0.0, (acc, it) => acc + it.quantity);
    final meta = _metaFor(doc.docType);
    final rawShopName = shop.shopName.trim();
    final isDefaultCompany =
        rawShopName.isEmpty || rawShopName == _defaultCompanyTh;
    final shopName = cleanText(
      rawShopName.isNotEmpty ? rawShopName : _defaultCompanyTh,
    );
    final shopAddr = cleanText(
      shop.address.trim().isNotEmpty
          ? shop.address.trim()
          : '43/19 หมู่ 3 ตำบลบึงกาสาม อำเภอหนองเสือ จังหวัดปทุมธานี 12170',
    );
    final shopTax = cleanText(
      shop.taxId.trim().isNotEmpty ? shop.taxId.trim() : '0135565024403',
    );
    final shopPhone = cleanText(shop.phone.trim());
    final bahtText = cleanText(
      doc.bahtText.trim().isNotEmpty
          ? doc.bahtText.trim()
          : ThaiBahtText.convert(doc.grandTotal),
    );
    final afterDiscount = doc.subtotal > 0
        ? ErpCalc.round2((doc.subtotal - doc.discountAmount).clamp(0.0, double.infinity))
        : doc.priceBeforeVat;

    final formattedCust = ThaiCustomerHeaderFormatter.format(
      customerName: doc.customerName,
      customerBranch: doc.customerBranch,
      customerTaxId: doc.customerTaxId,
      customerAddress: doc.customerAddress,
      customerPhoneOrContact: doc.customerPhone,
    );

    final addrLines = PdfFonts.splitLinesForMultiPage(
      formattedCust.cleanAddress,
      supportedRunes: fonts.supportedRunes,
      maxCharsPerChunk: 160,
    );
    const maxInlineAddrLines = 5;
    final inlineAddr = addrLines.take(maxInlineAddrLines).join('\n');
    final overflowAddrLines = addrLines.length > maxInlineAddrLines
        ? addrLines.sublist(maxInlineAddrLines)
        : const <String>[];

    final customerTaxId = cleanText(formattedCust.cleanTaxId);

    final paymentTermLines = PdfFonts.splitLinesForMultiPage(
      doc.paymentTerms.trim(),
      supportedRunes: fonts.supportedRunes,
      maxCharsPerChunk: 420,
    );
    final noteLines = PdfFonts.splitLinesForMultiPage(
      doc.notes.trim(),
      supportedRunes: fonts.supportedRunes,
      maxCharsPerChunk: 420,
    );

    final Map<int, pw.TableColumnWidth> tableColWidths;
    if (isNonFinancial && showImageCol) {
      tableColWidths = const {
        0: pw.FixedColumnWidth(24),
        1: pw.FixedColumnWidth(54),
        2: pw.FlexColumnWidth(4.5),
        3: pw.FixedColumnWidth(58),
        4: pw.FixedColumnWidth(96),
      };
    } else if (isNonFinancial) {
      tableColWidths = const {
        0: pw.FixedColumnWidth(26),
        1: pw.FlexColumnWidth(5.0),
        2: pw.FixedColumnWidth(62),
        3: pw.FixedColumnWidth(104),
      };
    } else if (showImageCol && hasLineDiscount) {
      tableColWidths = const {
        0: pw.FixedColumnWidth(22),
        1: pw.FixedColumnWidth(52),
        2: pw.FlexColumnWidth(3.6),
        3: pw.FixedColumnWidth(50),
        4: pw.FixedColumnWidth(64),
        5: pw.FixedColumnWidth(66),
        6: pw.FixedColumnWidth(74),
      };
    } else if (showImageCol) {
      tableColWidths = const {
        0: pw.FixedColumnWidth(24),
        1: pw.FixedColumnWidth(54),
        2: pw.FlexColumnWidth(4.0),
        3: pw.FixedColumnWidth(54),
        4: pw.FixedColumnWidth(68),
        5: pw.FixedColumnWidth(74),
      };
    } else if (hasLineDiscount) {
      tableColWidths = const {
        0: pw.FixedColumnWidth(24),
        1: pw.FlexColumnWidth(4.0),
        2: pw.FixedColumnWidth(54),
        3: pw.FixedColumnWidth(68),
        4: pw.FixedColumnWidth(68),
        5: pw.FixedColumnWidth(76),
      };
    } else {
      tableColWidths = const {
        0: pw.FixedColumnWidth(26),
        1: pw.FlexColumnWidth(4.5),
        2: pw.FixedColumnWidth(58),
        3: pw.FixedColumnWidth(72),
        4: pw.FixedColumnWidth(78),
      };
    }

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
                    pw.Text(
                      shopName,
                      maxLines: 3,
                      overflow: pw.TextOverflow.clip,
                      style: pw.TextStyle(fontSize: 13.5, fontWeight: pw.FontWeight.bold),
                    ),
                    if (isDefaultCompany)
                      pw.Text(
                        'AKARAPOL KRACHOG ALUMINUM CO., LTD.',
                        style: const pw.TextStyle(fontSize: 9.5, color: PdfColors.grey700),
                      ),
                    pw.SizedBox(height: 2),
                    pw.Text(
                      shopAddr,
                      maxLines: 5,
                      overflow: pw.TextOverflow.clip,
                      style: const pw.TextStyle(fontSize: 9.5),
                    ),
                    pw.Text(
                      'เลขประจำตัวผู้เสียภาษี $shopTax (สำนักงานใหญ่)${shopPhone.isNotEmpty ? ' • โทร. $shopPhone' : ''}',
                      maxLines: 2,
                      overflow: pw.TextOverflow.clip,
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
                      doc.docType == 'PO' ? 'ผู้ขาย' : 'ลูกค้า',
                      style: pw.TextStyle(
                        fontSize: 9,
                        fontWeight: pw.FontWeight.bold,
                        color: meta.accent,
                      ),
                    ),
                    pw.SizedBox(height: 2),
                    pw.Text(
                      cleanText(formattedCust.displayNameWithBranch),
                      maxLines: 3,
                      overflow: pw.TextOverflow.clip,
                      style: pw.TextStyle(
                        fontSize: 10.8,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                    if (inlineAddr.isNotEmpty)
                      pw.Padding(
                        padding: const pw.EdgeInsets.only(top: 1.5),
                        child: pw.Text(
                          inlineAddr,
                          maxLines: maxInlineAddrLines,
                          overflow: pw.TextOverflow.clip,
                          style: const pw.TextStyle(fontSize: 9.5),
                        ),
                      ),
                    if (customerTaxId.isNotEmpty)
                      pw.Padding(
                        padding: const pw.EdgeInsets.only(top: 1.5),
                        child: pw.Text(
                          'เลขประจำตัวผู้เสียภาษี $customerTaxId',
                          maxLines: 2,
                          overflow: pw.TextOverflow.clip,
                          style: const pw.TextStyle(fontSize: 9.5),
                        ),
                      ),
                    if (formattedCust.cleanContactLine.isNotEmpty)
                      pw.Padding(
                        padding: const pw.EdgeInsets.only(top: 1.5),
                        child: pw.Text(
                          cleanText(formattedCust.cleanContactLine),
                          maxLines: 2,
                          overflow: pw.TextOverflow.clip,
                          style: const pw.TextStyle(
                            fontSize: 9,
                            color: PdfColors.grey700,
                          ),
                        ),
                      ),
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
                    _kv('เลขที่ / No.:', cleanText(doc.docNumber), boldVal: true),
                    _kv(
                      isHo
                          ? 'วันที่ส่งมอบ:'
                          : isWr
                              ? 'วันเริ่มรับประกัน:'
                              : 'วันที่ / Date:',
                      cleanText(ErpCalc.formatThaiDate(doc.issueDate)),
                    ),
                    if (doc.dueDate.isNotEmpty)
                      _kv(
                        isHo
                            ? 'วันที่ตรวจรับ:'
                            : isWr
                                ? 'วันหมดรับประกัน:'
                                : 'ครบกำหนด:',
                        cleanText(ErpCalc.formatThaiDate(doc.dueDate)),
                        boldVal: isWr,
                      ),
                    if (doc.referenceNo.isNotEmpty) _kv('อ้างอิง:', cleanText(doc.referenceNo)),
                    if (doc.projectName.isNotEmpty) _kv('โครงการ:', cleanText(doc.projectName), maxLines: 4),
                    if (doc.installmentLabel.isNotEmpty)
                      pw.Padding(
                        padding: const pw.EdgeInsets.only(top: 3),
                        child: pw.Text(
                          cleanText(doc.installmentLabel),
                          textAlign: pw.TextAlign.right,
                          maxLines: 2,
                          overflow: pw.TextOverflow.clip,
                          style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold, color: meta.accent),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
        if (overflowAddrLines.isNotEmpty) ...[
          pw.SizedBox(height: 4),
          for (int ai = 0; ai < overflowAddrLines.length; ai++)
            pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 1.5),
              child: pw.Text(
                ai == 0 ? 'ที่อยู่ (ต่อ): ${overflowAddrLines[ai]}' : overflowAddrLines[ai],
                style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
              ),
            ),
        ],
        pw.SizedBox(height: 10),

        if (isWr) ...[
          pw.Container(
            padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: pw.BoxDecoration(
              color: PdfColor.fromHex('#EEF2FF'),
              border: pw.Border.all(color: PdfColor.fromHex('#A5B4FC'), width: 1),
              borderRadius: pw.BorderRadius.circular(5),
            ),
            child: pw.Row(
              children: [
                pw.Expanded(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        'ระยะเวลารับประกัน',
                        style: pw.TextStyle(
                          fontSize: 8.5,
                          fontWeight: pw.FontWeight.bold,
                          color: PdfColor.fromHex('#4338CA'),
                        ),
                      ),
                      pw.Text(
                        cleanText(
                          doc.installmentLabel.isNotEmpty
                              ? doc.installmentLabel
                              : kDefaultWrLabel,
                        ),
                        style: pw.TextStyle(fontSize: 10.5, fontWeight: pw.FontWeight.bold),
                      ),
                    ],
                  ),
                ),
                pw.Expanded(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        'วันเริ่มคุ้มครอง',
                        style: pw.TextStyle(
                          fontSize: 8.5,
                          fontWeight: pw.FontWeight.bold,
                          color: PdfColor.fromHex('#4338CA'),
                        ),
                      ),
                      pw.Text(
                        cleanText(ErpCalc.formatThaiDate(doc.issueDate)),
                        style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold),
                      ),
                    ],
                  ),
                ),
                pw.Expanded(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        'วันสิ้นสุดความคุ้มครอง',
                        style: pw.TextStyle(
                          fontSize: 8.5,
                          fontWeight: pw.FontWeight.bold,
                          color: PdfColor.fromHex('#4338CA'),
                        ),
                      ),
                      pw.Text(
                        cleanText(
                          doc.dueDate.isNotEmpty
                              ? ErpCalc.formatThaiDate(doc.dueDate)
                              : 'ตามเงื่อนไขในเอกสาร',
                        ),
                        style: pw.TextStyle(
                          fontSize: 10,
                          fontWeight: pw.FontWeight.bold,
                          color: PdfColor.fromHex('#3730A3'),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 8),
        ],
        if (isHo) ...[
          pw.Container(
            padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: pw.BoxDecoration(
              color: PdfColor.fromHex('#ECFEFF'),
              border: pw.Border.all(color: PdfColor.fromHex('#A5F3FC'), width: 0.9),
              borderRadius: pw.BorderRadius.circular(5),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Expanded(
                  child: pw.Text(
                    cleanText(
                      'สถานะการส่งมอบ: ${doc.installmentLabel.isNotEmpty ? doc.installmentLabel : kDefaultHoLabel}',
                    ),
                    style: pw.TextStyle(
                      fontSize: 9.5,
                      fontWeight: pw.FontWeight.bold,
                      color: PdfColor.fromHex('#155E75'),
                    ),
                  ),
                ),
                pw.Text(
                  'รวม ${doc.items.length} รายการ (${_fmtNum(totalUnitQty)} หน่วย)',
                  style: pw.TextStyle(
                    fontSize: 9.5,
                    fontWeight: pw.FontWeight.bold,
                    color: PdfColor.fromHex('#0E7490'),
                  ),
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 8),
        ],

        // Items table
        pw.Table(
          border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.6),
          defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
          columnWidths: tableColWidths,
          children: [
            pw.TableRow(
              repeat: true,
              decoration: pw.BoxDecoration(color: meta.accent),
              children: [
                _th('#', align: pw.TextAlign.center),
                if (showImageCol) _th('รูปแบบ', align: pw.TextAlign.center),
                _th(
                  isHo
                      ? 'รายการงานที่ส่งมอบ / Delivered Scope'
                      : isWr
                          ? 'รายการผลงานและอุปกรณ์ที่รับประกัน'
                          : 'รายละเอียด / Description',
                ),
                _th('จำนวน', align: pw.TextAlign.right),
                if (isNonFinancial)
                  _th(
                    isHo ? 'ผลการตรวจรับ' : 'ความคุ้มครอง',
                    align: pw.TextAlign.center,
                  )
                else ...[
                  _th('ราคา/หน่วย', align: pw.TextAlign.right),
                  if (hasLineDiscount) _th('ส่วนลด', align: pw.TextAlign.right),
                  _th('จำนวนเงิน', align: pw.TextAlign.right),
                ],
              ],
            ),
            ...doc.items.asMap().entries.expand((entry) {
              final idx = entry.key;
              final it = entry.value;
              final img = idx < lineImages.length ? lineImages[idx] : null;
              final descLines = PdfFonts.splitLinesForMultiPage(
                it.description,
                supportedRunes: fonts.supportedRunes,
                maxCharsPerChunk: 90,
              ).map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
              final subLines = PdfFonts.splitLinesForMultiPage(
                it.subText,
                supportedRunes: fonts.supportedRunes,
                maxCharsPerChunk: 100,
              ).map((s) => s.trim()).where((s) => s.isNotEmpty).toList();

              final allBlocks = <({String text, bool bold})>[
                if (descLines.isEmpty)
                  (text: cleanText(it.description), bold: true)
                else
                  ...descLines.map((s) => (text: s, bold: true)),
                ...subLines.map((s) => (text: s, bold: false)),
              ];
              const int maxLinesPerRow = 12;
              final int chunkCount =
                  ((allBlocks.length + maxLinesPerRow - 1) ~/ maxLinesPerRow)
                      .clamp(1, 9999);
              final rowBg = idx.isOdd
                  ? const pw.BoxDecoration(color: PdfColors.grey100)
                  : null;

              return List.generate(chunkCount, (cIdx) {
                final start = cIdx * maxLinesPerRow;
                final end = (start + maxLinesPerRow) < allBlocks.length
                    ? (start + maxLinesPerRow)
                    : allBlocks.length;
                final slice = start < allBlocks.length
                    ? allBlocks.sublist(start, end)
                    : const <({String text, bool bold})>[];
                final isFirst = cIdx == 0;
                return pw.TableRow(
                  decoration: rowBg,
                  children: [
                    _td(isFirst ? '${idx + 1}' : '', align: pw.TextAlign.center),
                    if (showImageCol)
                      isFirst
                          ? pw.Container(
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
                            )
                          : pw.SizedBox(height: 1),
                    pw.Padding(
                      padding: const pw.EdgeInsets.all(5),
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: slice.asMap().entries.map((bEntry) {
                          final b = bEntry.value;
                          return pw.Padding(
                            padding: bEntry.key == 0
                                ? pw.EdgeInsets.zero
                                : const pw.EdgeInsets.only(top: 1.5),
                            child: pw.Text(
                              b.text,
                              style: b.bold
                                  ? pw.TextStyle(
                                      fontSize: 10,
                                      fontWeight: pw.FontWeight.bold,
                                    )
                                  : const pw.TextStyle(
                                      fontSize: 8.5,
                                      color: PdfColors.grey700,
                                    ),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                    _td(
                      isFirst
                          ? '${_fmtNum(it.quantity)} ${cleanText(it.unit)}'
                          : '',
                      align: pw.TextAlign.right,
                    ),
                    if (isNonFinancial)
                      _td(
                        isFirst
                            ? (isHo
                                ? (doc.hasCustomerSignature || doc.status == 'COMPLETED'
                                    ? 'ผ่าน (ตรวจรับแล้ว)'
                                    : '[ ] ผ่าน   [ ] แก้ไข')
                                : 'คุ้มครองตามเงื่อนไข')
                            : '',
                        align: pw.TextAlign.center,
                        bold: isFirst &&
                            (isWr || (isHo && (doc.hasCustomerSignature || doc.status == 'COMPLETED'))),
                        color: isWr
                            ? PdfColor.fromHex('#3730A3')
                            : (isHo && (doc.hasCustomerSignature || doc.status == 'COMPLETED')
                                ? PdfColor.fromHex('#047857')
                                : PdfColors.grey800),
                      )
                    else ...[
                      _td(
                        isFirst ? _fmtMoney(it.unitPrice) : '',
                        align: pw.TextAlign.right,
                      ),
                      if (hasLineDiscount)
                        _td(
                          isFirst
                              ? (it.discount > 0 ? '-${_fmtMoney(it.discount)}' : '-')
                              : '',
                          align: pw.TextAlign.right,
                          color: it.discount > 0 ? PdfColors.red800 : PdfColors.grey600,
                        ),
                      _td(
                        isFirst ? _fmtMoney(it.lineTotal) : '',
                        align: pw.TextAlign.right,
                        bold: isFirst,
                      ),
                    ],
                  ],
                );
              });
            }),
          ],
        ),
        pw.SizedBox(height: 10),

        // Totals Row (financial documents only; HO & WR render certificate terms below)
        if (!isNonFinancial)
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(
              flex: 6,
              child: pw.Container(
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
                    _totalRow('รวมเป็นเงิน', '฿${_fmtMoney(doc.subtotal)}'),
                    if (doc.discountAmount > 0)
                      _totalRow('ส่วนลด', '-฿${_fmtMoney(doc.discountAmount)}'),
                    _totalRow('จำนวนเงินหลังหักส่วนลด', '฿${_fmtMoney(afterDiscount)}'),
                    if (doc.vatMode == 'INCLUDE_VAT')
                      _totalRow('มูลค่าก่อนภาษีมูลค่าเพิ่ม', '฿${_fmtMoney(doc.priceBeforeVat)}'),
                    _totalRow(
                      'ภาษีมูลค่าเพิ่ม ${doc.vatMode == 'NO_VAT' ? '0' : _fmtNum(doc.vatRate)}%',
                      '฿${_fmtMoney(doc.vatAmount)}',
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
                            '฿${_fmtMoney(doc.grandTotal)}',
                            style: pw.TextStyle(color: PdfColors.white, fontSize: 10.5, fontWeight: pw.FontWeight.bold),
                          ),
                        ],
                      ),
                    ),
                    if (doc.whtEnabled) ...[
                      _totalRow('ภาษีหัก ณ ที่จ่าย ${_fmtNum(doc.whtRate)}%', '-฿${_fmtMoney(doc.whtAmount)}'),
                      _totalRow('ยอดชำระ', '฿${_fmtMoney(doc.netPayable)}', bold: true),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
        if (paymentTermLines.isNotEmpty) ...[
          pw.SizedBox(height: 8),
          if (isNonFinancial)
            pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 3),
              child: pw.Text(
                isHo
                    ? 'คำรับรองการตรวจรับและส่งมอบงาน:'
                    : 'ขอบเขตและเงื่อนไขการรับประกันผลงาน:',
                style: pw.TextStyle(
                  fontSize: 10,
                  fontWeight: pw.FontWeight.bold,
                  color: meta.accent,
                ),
              ),
            ),
          for (int pi = 0; pi < paymentTermLines.length; pi++)
            pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 1.5),
              child: pw.Text(
                isNonFinancial
                    ? paymentTermLines[pi]
                    : (pi == 0 ? 'เงื่อนไขชำระเงิน: ${paymentTermLines[pi]}' : paymentTermLines[pi]),
                style: const pw.TextStyle(fontSize: 9.5),
              ),
            ),
        ],
        if (noteLines.isNotEmpty) ...[
          pw.SizedBox(height: paymentTermLines.isNotEmpty ? 4 : 8),
          for (int ni = 0; ni < noteLines.length; ni++)
            pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 1.5),
              child: pw.Text(
                ni == 0
                    ? (isHo
                        ? 'หมายเหตุ / รายการแก้ไข: ${noteLines[ni]}'
                        : isWr
                            ? 'หมายเหตุ / ช่องทางแจ้งเคลม: ${noteLines[ni]}'
                            : 'หมายเหตุ: ${noteLines[ni]}')
                    : noteLines[ni],
                style: const pw.TextStyle(fontSize: 9.5, color: PdfColors.grey700),
              ),
            ),
        ],
        pw.SizedBox(height: 24),

        // Signature Block
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceAround,
          crossAxisAlignment: pw.CrossAxisAlignment.end,
          children: [
            _sigBox(
              isHo
                  ? 'ผู้รับมอบงาน / ลูกค้าตรวจรับ'
                  : isWr
                      ? 'ผู้รับใบรับประกัน / ลูกค้า'
                      : 'ผู้รับสินค้า / ลูกค้าอนุมัติ',
              signatureImage: _decodeSigImage(doc.customerSignature),
              signerName: cleanText(doc.customerSignedName),
              signedDateText: doc.customerSignedAt.trim().isNotEmpty
                  ? 'วันที่ ${cleanText(ErpCalc.formatThaiDate(doc.customerSignedAt))}'
                  : 'วันที่ ....... / ....... / ............',
            ),
            _sigBox(
              isHo ? 'ผู้ส่งมอบงาน / หัวหน้าช่าง' : 'ผู้จัดทำเอกสาร',
              signatureImage: _decodeSigImage(doc.delivererSignature),
              signerName: cleanText(doc.delivererSignedName),
              signedDateText: (doc.delivererSignedAt.trim().isNotEmpty || isHo)
                  ? 'วันที่ ${cleanText(ErpCalc.formatThaiDate(doc.delivererSignedAt.trim().isNotEmpty ? doc.delivererSignedAt : doc.issueDate))}'
                  : 'วันที่ ....... / ....... / ............',
            ),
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

  static pw.Widget _kv(String k, String v, {bool boldVal = false, int maxLines = 2}) => pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 1),
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(k, style: const pw.TextStyle(fontSize: 9.5, color: PdfColors.grey700)),
            pw.SizedBox(width: 4),
            pw.Flexible(
              child: pw.Text(
                v,
                textAlign: pw.TextAlign.right,
                maxLines: maxLines,
                overflow: pw.TextOverflow.clip,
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

  static pw.Widget _td(
    String text, {
    pw.TextAlign align = pw.TextAlign.left,
    bool bold = false,
    PdfColor? color,
  }) =>
      pw.Padding(
        padding: const pw.EdgeInsets.all(5),
        child: pw.Text(
          text,
          textAlign: align,
          style: pw.TextStyle(
            fontSize: 9.5,
            fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
            color: color,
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

  static pw.MemoryImage? _decodeSigImage(String dataUrl) {
    final bytes = decodeSignatureDataUrl(dataUrl);
    if (bytes == null || bytes.isEmpty) return null;
    try {
      return pw.MemoryImage(bytes);
    } catch (_) {
      return null;
    }
  }

  static pw.Widget _sigBox(
    String title, {
    pw.MemoryImage? signatureImage,
    String signerName = '',
    String signedDateText = 'วันที่ ....... / ....... / ............',
    bool showElectronicStamp = false,
    String stampCompanyName = '',
    PdfColor? stampAccent,
  }) {
    final accent = stampAccent ?? PdfColor.fromHex('#1D4ED8');
    final cleanName = signerName.trim();
    return pw.Column(
      children: [
        pw.Text(title, style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold)),
        pw.SizedBox(
          height: 44,
          width: 135,
          child: pw.Center(
            child: signatureImage != null
                ? pw.Padding(
                    padding: const pw.EdgeInsets.symmetric(vertical: 2),
                    child: pw.Image(
                      signatureImage,
                      width: 120,
                      height: 40,
                      fit: pw.BoxFit.contain,
                    ),
                  )
                : showElectronicStamp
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
        pw.ConstrainedBox(
          constraints: const pw.BoxConstraints(maxWidth: 145),
          child: pw.Text(
            cleanName.isNotEmpty
                ? '( $cleanName )'
                : '( .................................... )',
            maxLines: 1,
            textAlign: pw.TextAlign.center,
            style: const pw.TextStyle(fontSize: 9),
          ),
        ),
        pw.Text(
          signedDateText,
          style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey600),
        ),
      ],
    );
  }
}
