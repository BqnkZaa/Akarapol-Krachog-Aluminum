import 'dart:typed_data';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../engine/erp_calc.dart';
import '../engine/thai_baht_text.dart';
import '../models/app_models.dart';
import '../models/erp_models.dart';
import 'pdf_fonts.dart';

/// Generates Official Thai 50 Tawi (หนังสือรับรองการหักภาษี ณ ที่จ่าย ตามมาตรา 50 ทวิ) A4 PDF.
class ErpWht50TawiPdfGenerator {
  ErpWht50TawiPdfGenerator._();

  static final _money = NumberFormat('#,##0.00');
  static String _fmtMoney(double v) => v.isFinite ? _money.format(v) : '0.00';

  static String _fmtRate(double v) {
    if (!v.isFinite) return '0';
    if ((v - v.roundToDouble()).abs() < 1e-6) return v.round().toString();
    final s = v.toStringAsFixed(2);
    if (s.endsWith('00')) return s.substring(0, s.length - 3);
    if (s.endsWith('0')) return s.substring(0, s.length - 1);
    return s;
  }

  static const _incomeRows = <({String code, String label, List<String> matches})>[
    (
      code: '40_1_SALARY',
      label: '1. เงินเดือน ค่าจ้าง เบี้ยเลี้ยง โบนัส ฯลฯ ตามมาตรา 40(1)',
      matches: ['40_1_SALARY'],
    ),
    (
      code: '40_2_COMMISSION',
      label: '2. ค่าธรรมเนียม ค่านายหน้า ฯลฯ ตามมาตรา 40(2)',
      matches: ['40_2_COMMISSION'],
    ),
    (
      code: '40_3_ROYALTY',
      label: '3. ค่าแห่งลิขสิทธิ์ ฯลฯ ตามมาตรา 40(3)',
      matches: ['40_3_ROYALTY'],
    ),
    (
      code: '40_6_PROFESSION',
      label: '4. ค่าวิชาชีพอิสระ ตามมาตรา 40(6)',
      matches: ['40_6_PROFESSION'],
    ),
    (
      code: '40_8_SERVICE',
      label: '5. เงินได้อื่น ๆ (ระบุ: ค่าจ้างทำของ / ค่าบริการ / ค่าเช่า / ค่าขนส่ง)',
      matches: ['40_8_SERVICE', '40_8_RENT', '40_8_TRANSPORT', '40_8_OTHER'],
    ),
  ];

  /// Generates Official Thai 50 Tawi A4 PDF.
  /// [copyMode]: `'BOTH'` (default — Copy 1 + Copy 2 on 2 separate A4 sheets),
  /// `'ONE'` / `'COPY1'` (Copy 1 only), or `'COPY2'` (Copy 2 only).
  static Future<Uint8List> build({
    required ErpWhtCertModel cert,
    required ShopInfo shop,
    String copyMode = 'BOTH',
    String? testFontsDir,
  }) async {
    final fonts = await PdfFonts.load(testFontsDir: testFontsDir);
    final pdf = pw.Document(theme: fonts.theme);

    final modeUpper = copyMode.trim().toUpperCase();
    final copies = (modeUpper == 'ONE' || modeUpper == 'COPY1' || modeUpper == '1')
        ? const [1]
        : (modeUpper == 'COPY2' || modeUpper == '2')
            ? const [2]
            : const [1, 2];

    for (final copyNo in copies) {
      pdf.addPage(
        pw.MultiPage(
          maxPages: 20,
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.all(24),
          build: (_) => _buildSheet(cert, shop, copyNo, fonts),
        ),
      );
    }

    return pdf.save();
  }

  static List<pw.Widget> _buildSheet(
    ErpWhtCertModel cert,
    ShopInfo shop,
    int copyNo,
    PdfFontBundle fonts,
  ) {
    String cleanText(String s) => fonts.sanitize(s);

    final companyName = cleanText(
      shop.shopName.trim().isNotEmpty
          ? shop.shopName.trim()
          : 'บริษัท อัครพลกระจกอลูมิเนียม จำกัด',
    );
    final companyTax = cleanText(
      shop.taxId.trim().isNotEmpty ? shop.taxId.trim() : '0135565024403',
    );
    final companyAddrLines = PdfFonts.splitLinesForMultiPage(
      shop.address.trim().isNotEmpty
          ? shop.address.trim()
          : '43/19 หมู่ 3 ตำบลบึงกาสาม อำเภอหนองเสือ จังหวัดปทุมธานี 12170',
      supportedRunes: fonts.supportedRunes,
      maxCharsPerChunk: 220,
    );
    const maxInlineAddrLines = 5;
    final inlineCompanyAddrLines =
        companyAddrLines.take(maxInlineAddrLines).toList();
    final overflowCompanyAddrLines =
        companyAddrLines.length > maxInlineAddrLines
            ? companyAddrLines.sublist(maxInlineAddrLines)
            : const <String>[];

    final payeeName = cleanText(cert.payeeName.trim());
    final payeeTax = cleanText(cert.payeeTaxId.trim());
    final payeeAddrLines = PdfFonts.splitLinesForMultiPage(
      cert.payeeAddress.trim(),
      supportedRunes: fonts.supportedRunes,
      maxCharsPerChunk: 220,
    );
    final inlinePayeeAddrLines =
        payeeAddrLines.take(maxInlineAddrLines).toList();
    final overflowPayeeAddrLines = payeeAddrLines.length > maxInlineAddrLines
        ? payeeAddrLines.sublist(maxInlineAddrLines)
        : const <String>[];

    final bookNo = cleanText(cert.bookNo.trim());
    final seqNo = cleanText(cert.seqNo.trim());
    final certNumber = cleanText(cert.certNumber.trim());

    final bahtWords = cleanText(
      cert.bahtText.trim().isNotEmpty
          ? cert.bahtText.trim()
          : ThaiBahtText.convert(cert.whtAmount),
    );

    final codeKey = cert.incomeTypeCode.trim();
    var matchedIdx = _incomeRows.indexWhere((r) => r.matches.contains(codeKey));
    if (matchedIdx < 0) {
      matchedIdx = _incomeRows.length - 1; // fallback to row 5 (Section 40(8)/other)
    }

    final descLines = PdfFonts.splitLinesForMultiPage(
      cert.incomeDescription.trim(),
      supportedRunes: fonts.supportedRunes,
      maxCharsPerChunk: 180,
    );
    const maxInlineDescLines = 16;
    final inlineDescLines = descLines.take(maxInlineDescLines).toList();
    final overflowDescLines = descLines.length > maxInlineDescLines
        ? descLines.sublist(maxInlineDescLines)
        : const <String>[];

    final copyTitle = copyNo == 1
        ? 'ฉบับที่ 1 (สำหรับผู้ถูกหักภาษี ณ ที่จ่าย ใช้แนบพร้อมกับแบบแสดงรายการภาษี)'
        : 'ฉบับที่ 2 (สำหรับผู้ถูกหักภาษี ณ ที่จ่าย เก็บไว้เป็นหลักฐาน)';
    final copySub = copyNo == 1
        ? 'COPY 1 — For Payee (Attach to Tax Return)'
        : 'COPY 2 — For Payee (Keep as Reference)';

    return [
      pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Expanded(
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  copyTitle,
                  style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold),
                ),
                pw.Text(
                  copySub,
                  style: const pw.TextStyle(fontSize: 7.5, color: PdfColors.grey600),
                ),
              ],
            ),
          ),
          pw.SizedBox(width: 8),
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              pw.Text(
                'เล่มที่ ${bookNo.isNotEmpty ? bookNo : '.......'}   เลขที่ $certNumber',
                style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold),
              ),
            ],
          ),
        ],
      ),
      pw.Divider(color: PdfColors.black, thickness: 1.2),
      pw.SizedBox(height: 3),
      pw.Center(
        child: pw.Text(
          'หนังสือรับรองการหักภาษี ณ ที่จ่าย',
          style: pw.TextStyle(fontSize: 14.5, fontWeight: pw.FontWeight.bold),
        ),
      ),
      pw.Center(
        child: pw.Text(
          'ตามมาตรา 50 ทวิ แห่งประมวลรัษฎากร',
          style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold),
        ),
      ),
      pw.SizedBox(height: 8),

      // Payer Box (capped inline lines so pw.Container never exceeds single A4 page)
      pw.Container(
        padding: const pw.EdgeInsets.all(8),
        decoration: pw.BoxDecoration(
          border: pw.Border.all(color: PdfColors.black),
          borderRadius: pw.BorderRadius.circular(4),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Expanded(
                  child: pw.Text(
                    'ผู้มีหน้าที่หักภาษี ณ ที่จ่าย :',
                    style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold),
                  ),
                ),
                pw.SizedBox(width: 8),
                pw.Flexible(
                  child: pw.Text(
                    'เลขประจำตัวผู้เสียภาษีอากร: $companyTax',
                    maxLines: 2,
                    overflow: pw.TextOverflow.clip,
                    textAlign: pw.TextAlign.right,
                    style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold),
                  ),
                ),
              ],
            ),
            pw.SizedBox(height: 2.5),
            pw.Text(
              'ชื่อ: $companyName',
              maxLines: 3,
              overflow: pw.TextOverflow.clip,
              style: const pw.TextStyle(fontSize: 9.5),
            ),
            if (inlineCompanyAddrLines.isEmpty)
              pw.Text('ที่อยู่: -', style: const pw.TextStyle(fontSize: 9))
            else
              for (int i = 0; i < inlineCompanyAddrLines.length; i++)
                pw.Text(
                  i == 0
                      ? 'ที่อยู่: ${inlineCompanyAddrLines[i]}'
                      : inlineCompanyAddrLines[i],
                  style: const pw.TextStyle(fontSize: 9),
                ),
            if (overflowCompanyAddrLines.isNotEmpty)
              pw.Text(
                '(ที่อยู่เพิ่มเติมดูด้านล่าง)',
                style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600),
              ),
          ],
        ),
      ),
      if (overflowCompanyAddrLines.isNotEmpty)
        for (final line in overflowCompanyAddrLines)
          pw.Padding(
            padding: const pw.EdgeInsets.only(top: 1, left: 10),
            child: pw.Text(line, style: const pw.TextStyle(fontSize: 8.5)),
          ),
      pw.SizedBox(height: 7),

      // Payee Box (capped inline lines so pw.Container never exceeds single A4 page)
      pw.Container(
        padding: const pw.EdgeInsets.all(8),
        decoration: pw.BoxDecoration(
          border: pw.Border.all(color: PdfColors.black),
          borderRadius: pw.BorderRadius.circular(4),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Expanded(
                  child: pw.Text(
                    'ผู้ถูกหักภาษี ณ ที่จ่าย :',
                    style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold),
                  ),
                ),
                pw.SizedBox(width: 8),
                pw.Flexible(
                  child: pw.Text(
                    'เลขผู้เสียภาษี / บัตร ปชช.: ${payeeTax.isEmpty ? '-' : payeeTax}',
                    maxLines: 2,
                    overflow: pw.TextOverflow.clip,
                    textAlign: pw.TextAlign.right,
                    style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold),
                  ),
                ),
              ],
            ),
            pw.SizedBox(height: 2.5),
            pw.Text(
              'ชื่อ: $payeeName',
              maxLines: 3,
              overflow: pw.TextOverflow.clip,
              style: const pw.TextStyle(fontSize: 9.5),
            ),
            if (inlinePayeeAddrLines.isEmpty)
              pw.Text('ที่อยู่: -', style: const pw.TextStyle(fontSize: 9))
            else
              for (int i = 0; i < inlinePayeeAddrLines.length; i++)
                pw.Text(
                  i == 0
                      ? 'ที่อยู่: ${inlinePayeeAddrLines[i]}'
                      : inlinePayeeAddrLines[i],
                  style: const pw.TextStyle(fontSize: 9),
                ),
            if (overflowPayeeAddrLines.isNotEmpty)
              pw.Text(
                '(ที่อยู่เพิ่มเติมดูด้านล่าง)',
                style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600),
              ),
            pw.Divider(color: PdfColors.grey400, height: 9),
            pw.Wrap(
              spacing: 10,
              runSpacing: 4,
              children: [
                pw.Text(
                  'ลำดับที่ ${seqNo.isNotEmpty ? seqNo : '1'} ในแบบ:',
                  style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold),
                ),
                _chk(cert.formType == 'PND1A', '(1) ภ.ง.ด.1ก'),
                _chk(cert.formType == 'PND1A_SPECIAL', '(2) ภ.ง.ด.1ก พิเศษ'),
                _chk(cert.formType == 'PND2', '(3) ภ.ง.ด.2'),
                _chk(cert.formType == 'PND3', '(4) ภ.ง.ด.3'),
                _chk(cert.formType == 'PND2A', '(5) ภ.ง.ด.2ก'),
                _chk(cert.formType == 'PND3A', '(6) ภ.ง.ด.3ก'),
                _chk(cert.formType == 'PND53', '(7) ภ.ง.ด.53'),
              ],
            ),
          ],
        ),
      ),
      if (overflowPayeeAddrLines.isNotEmpty)
        for (final line in overflowPayeeAddrLines)
          pw.Padding(
            padding: const pw.EdgeInsets.only(top: 1, left: 10),
            child: pw.Text(line, style: const pw.TextStyle(fontSize: 8.5)),
          ),
      pw.SizedBox(height: 8),

      // Statutory Section 40 Income Table
      pw.Table(
        border: pw.TableBorder.all(color: PdfColors.black, width: 0.8),
        columnWidths: const {
          0: pw.FlexColumnWidth(4.5),
          1: pw.FixedColumnWidth(82),
          2: pw.FixedColumnWidth(86),
          3: pw.FixedColumnWidth(86),
        },
        children: [
          pw.TableRow(
            repeat: true,
            decoration: const pw.BoxDecoration(color: PdfColors.grey200),
            children: [
              _cell('ประเภทเงินได้พึงประเมินที่จ่าย', bold: true),
              _cell('วัน เดือน ปี ที่จ่าย', bold: true, align: pw.TextAlign.center),
              _cell('จำนวนเงินที่จ่าย', bold: true, align: pw.TextAlign.right),
              _cell('ภาษีที่หักและนำส่งไว้', bold: true, align: pw.TextAlign.right),
            ],
          ),
          for (int ri = 0; ri < _incomeRows.length; ri++)
            pw.TableRow(
              children: [
                pw.Padding(
                  padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4.5),
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        _incomeRows[ri].label,
                        style: pw.TextStyle(
                          fontSize: 9,
                          fontWeight: ri == matchedIdx
                              ? pw.FontWeight.bold
                              : pw.FontWeight.normal,
                        ),
                      ),
                      if (ri == matchedIdx) ...[
                        if (inlineDescLines.isEmpty)
                          pw.Padding(
                            padding: const pw.EdgeInsets.only(top: 1.5, left: 8),
                            child: pw.Text(
                              '- อัตราภาษีหัก ณ ที่จ่าย ${_fmtRate(cert.whtRate)}%',
                              style: const pw.TextStyle(
                                fontSize: 8.5,
                                color: PdfColors.blue900,
                              ),
                            ),
                          )
                        else ...[
                          for (int di = 0; di < inlineDescLines.length; di++)
                            pw.Padding(
                              padding: const pw.EdgeInsets.only(top: 1.5, left: 8),
                              child: pw.Text(
                                di == 0
                                    ? '- ${inlineDescLines[di]}'
                                    : inlineDescLines[di],
                                style: pw.TextStyle(
                                  fontSize: 8.5,
                                  fontWeight: di == 0
                                      ? pw.FontWeight.bold
                                      : pw.FontWeight.normal,
                                  color: PdfColors.blue900,
                                ),
                              ),
                            ),
                          pw.Padding(
                            padding: const pw.EdgeInsets.only(top: 1, left: 8),
                            child: pw.Text(
                              'อัตราภาษีหัก ณ ที่จ่าย ${_fmtRate(cert.whtRate)}%'
                              '${overflowDescLines.isNotEmpty ? ' (มีรายละเอียดเพิ่มเติมด้านล่าง)' : ''}',
                              style: const pw.TextStyle(
                                fontSize: 8,
                                color: PdfColors.grey700,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ],
                  ),
                ),
                _cell(
                  ri == matchedIdx ? cleanText(ErpCalc.formatThaiDate(cert.paymentDate)) : '',
                  align: pw.TextAlign.center,
                ),
                _cell(
                  ri == matchedIdx ? _fmtMoney(cert.amountPaid) : '',
                  align: pw.TextAlign.right,
                ),
                _cell(
                  ri == matchedIdx ? _fmtMoney(cert.whtAmount) : '',
                  align: pw.TextAlign.right,
                  bold: ri == matchedIdx,
                ),
              ],
            ),
          pw.TableRow(
            decoration: const pw.BoxDecoration(color: PdfColors.grey200),
            children: [
              _cell('รวมเงินที่จ่ายและภาษีที่หักนำส่ง', bold: true, align: pw.TextAlign.right),
              _cell(''),
              _cell(_fmtMoney(cert.amountPaid), bold: true, align: pw.TextAlign.right),
              _cell(_fmtMoney(cert.whtAmount), bold: true, align: pw.TextAlign.right),
            ],
          ),
        ],
      ),
      pw.Container(
        padding: const pw.EdgeInsets.all(6),
        decoration: const pw.BoxDecoration(
          border: pw.Border(
            left: pw.BorderSide(color: PdfColors.black, width: 0.8),
            right: pw.BorderSide(color: PdfColors.black, width: 0.8),
            bottom: pw.BorderSide(color: PdfColors.black, width: 0.8),
          ),
        ),
        child: pw.Text(
          'รวมเงินภาษีที่หักนำส่ง (ตัวอักษร):  ( $bahtWords )',
          style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold),
        ),
      ),
      if (overflowDescLines.isNotEmpty) ...[
        pw.SizedBox(height: 6),
        pw.Text(
          'รายละเอียดประเภทเงินได้ (ต่อ):',
          style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold),
        ),
        for (final line in overflowDescLines)
          pw.Padding(
            padding: const pw.EdgeInsets.only(top: 1, left: 8),
            child: pw.Text(line, style: const pw.TextStyle(fontSize: 8.5)),
          ),
      ],
      pw.SizedBox(height: 7),

      pw.Container(
        padding: const pw.EdgeInsets.all(7),
        decoration: pw.BoxDecoration(border: pw.Border.all(color: PdfColors.black)),
        child: pw.Wrap(
          spacing: 12,
          runSpacing: 4,
          children: [
            pw.Text('ผู้จ่ายเงิน:', style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold)),
            _chk(cert.payerCondition == 'WITHHOLD', '(1) หัก ณ ที่จ่าย'),
            _chk(cert.payerCondition == 'PAY_ALWAYS', '(2) ออกให้ตลอดไป'),
            _chk(cert.payerCondition == 'PAY_ONCE', '(3) ออกให้ครั้งเดียว'),
            _chk(cert.payerCondition == 'OTHER', '(4) อื่น ๆ'),
          ],
        ),
      ),
      pw.SizedBox(height: 10),

      // Certification & signature
      pw.Container(
        padding: const pw.EdgeInsets.all(10),
        decoration: pw.BoxDecoration(border: pw.Border.all(color: PdfColors.black)),
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.end,
          children: [
            pw.Expanded(
              child: pw.Text(
                'คำเตือน: ผู้มีหน้าที่ออกหนังสือรับรองการหักภาษี ณ ที่จ่าย ฝ่าฝืนไม่ปฏิบัติตามมาตรา 50 ทวิ แห่งประมวลรัษฎากร ต้องรับโทษทางอาญาตามมาตรา 35 แห่งประมวลรัษฎากร',
                style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey700),
              ),
            ),
            pw.SizedBox(width: 14),
            pw.Expanded(
              child: pw.Column(
                children: [
                  pw.Text(
                    'ขอรับรองว่าข้อความและตัวเลขดังกล่าวถูกต้องตรงกับความจริงทุกประการ',
                    style: const pw.TextStyle(fontSize: 8.5),
                    textAlign: pw.TextAlign.center,
                  ),
                  pw.SizedBox(height: 22),
                  pw.Text(
                    'ลงชื่อ .................................................... ผู้จ่ายเงิน',
                    style: const pw.TextStyle(fontSize: 9),
                  ),
                  pw.Text('( $companyName )', style: const pw.TextStyle(fontSize: 9)),
                  pw.Text(
                    'วันที่ออกหนังสือรับรอง: ${cleanText(ErpCalc.formatThaiDate(cert.paymentDate))}',
                    style: const pw.TextStyle(fontSize: 8.5),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ];
  }

  static pw.Widget _chk(bool checked, String label) => pw.Row(
        mainAxisSize: pw.MainAxisSize.min,
        children: [
          pw.Container(
            width: 10,
            height: 10,
            alignment: pw.Alignment.center,
            decoration: pw.BoxDecoration(border: pw.Border.all(color: PdfColors.black, width: 0.8)),
            child: checked
                ? pw.CustomPaint(
                    size: const PdfPoint(8, 8),
                    painter: (PdfGraphics canvas, PdfPoint size) {
                      canvas
                        ..setStrokeColor(PdfColors.black)
                        ..setLineWidth(1.3)
                        ..setLineCap(PdfLineCap.round)
                        ..setLineJoin(PdfLineJoin.round)
                        ..moveTo(size.x * 0.14, size.y * 0.48)
                        ..lineTo(size.x * 0.40, size.y * 0.20)
                        ..lineTo(size.x * 0.86, size.y * 0.82)
                        ..strokePath();
                    },
                  )
                : null,
          ),
          pw.SizedBox(width: 4),
          pw.Text(label, style: const pw.TextStyle(fontSize: 9.5)),
        ],
      );

  static pw.Widget _cell(String text, {bool bold = false, pw.TextAlign align = pw.TextAlign.left}) =>
      pw.Padding(
        padding: const pw.EdgeInsets.all(6),
        child: pw.Text(
          text,
          textAlign: align,
          style: pw.TextStyle(fontSize: 9.5, fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal),
        ),
      );
}
