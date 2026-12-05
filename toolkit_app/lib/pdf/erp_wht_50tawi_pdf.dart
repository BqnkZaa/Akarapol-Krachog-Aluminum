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

  static String _fmtRate(double v) {
    if ((v - v.roundToDouble()).abs() < 1e-6) return v.round().toString();
    final s = v.toStringAsFixed(2);
    if (s.endsWith('00')) return s.substring(0, s.length - 3);
    if (s.endsWith('0')) return s.substring(0, s.length - 1);
    return s;
  }

  static Future<Uint8List> build({
    required ErpWhtCertModel cert,
    required ShopInfo shop,
    String? testFontsDir,
  }) async {
    final fonts = await PdfFonts.load(testFontsDir: testFontsDir);
    final pdf = pw.Document(theme: fonts.theme);

    final companyName = shop.shopName.trim().isNotEmpty
        ? shop.shopName.trim()
        : 'บริษัท อัครพลกระจกอลูมิเนียม จำกัด';
    final companyTax = shop.taxId.trim().isNotEmpty ? shop.taxId.trim() : '0135565024403';
    final companyAddr = shop.address.trim().isNotEmpty
        ? shop.address.trim()
        : '43/19 หมู่ 3 ตำบลบึงกาสาม อำเภอหนองเสือ จังหวัดปทุมธานี 12170';

    final bahtWords = cert.bahtText.isNotEmpty
        ? cert.bahtText
        : ThaiBahtText.convert(cert.whtAmount);

    pdf.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(26),
        build: (_) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text('ฉบับที่ 1 (สำหรับผู้ถูกหักภาษี ณ ที่จ่าย ใช้แนบพร้อมแบบแสดงรายการภาษี)', style: const pw.TextStyle(fontSize: 8.5)),
                    pw.Text('ฉบับที่ 2 (สำหรับผู้ถูกหักภาษี ณ ที่จ่าย เก็บไว้เป็นหลักฐาน)', style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey700)),
                  ],
                ),
                pw.Text('เลขที่ ${cert.certNumber}', style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
              ],
            ),
            pw.Divider(color: PdfColors.black, thickness: 1.2),
            pw.SizedBox(height: 4),
            pw.Center(
              child: pw.Text(
                'หนังสือรับรองการหักภาษี ณ ที่จ่าย',
                style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold),
              ),
            ),
            pw.Center(
              child: pw.Text(
                'ตามมาตรา 50 ทวิ แห่งประมวลรัษฎากร',
                style: pw.TextStyle(fontSize: 10.5, fontWeight: pw.FontWeight.bold),
              ),
            ),
            pw.SizedBox(height: 10),

            // Payer Box
            pw.Container(
              padding: const pw.EdgeInsets.all(9),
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
                      pw.Text('ผู้มีหน้าที่หักภาษี ณ ที่จ่าย :', style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
                      pw.Text('เลขประจำตัวผู้เสียภาษีอากร: $companyTax', style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
                    ],
                  ),
                  pw.SizedBox(height: 3),
                  pw.Text('ชื่อ: $companyName', style: const pw.TextStyle(fontSize: 10)),
                  pw.Text('ที่อยู่: $companyAddr', style: const pw.TextStyle(fontSize: 9.5)),
                ],
              ),
            ),
            pw.SizedBox(height: 8),

            // Payee Box
            pw.Container(
              padding: const pw.EdgeInsets.all(9),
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
                      pw.Text('ผู้ถูกหักภาษี ณ ที่จ่าย :', style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
                      pw.Text(
                        'เลขผู้เสียภาษี / บัตร ปชช.: ${cert.payeeTaxId.isEmpty ? '-' : cert.payeeTaxId}',
                        style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold),
                      ),
                    ],
                  ),
                  pw.SizedBox(height: 3),
                  pw.Text('ชื่อ: ${cert.payeeName}', style: const pw.TextStyle(fontSize: 10)),
                  pw.Text('ที่อยู่: ${cert.payeeAddress.isEmpty ? '-' : cert.payeeAddress}', style: const pw.TextStyle(fontSize: 9.5)),
                  pw.Divider(color: PdfColors.grey400, height: 10),
                  pw.Wrap(
                    spacing: 12,
                    children: [
                      pw.Text('ในแบบ:', style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold)),
                      _chk(cert.formType == 'PND1A', '(1) ภ.ง.ด.1ก'),
                      _chk(cert.formType == 'PND3', '(4) ภ.ง.ด.3'),
                      _chk(cert.formType == 'PND53', '(7) ภ.ง.ด.53'),
                    ],
                  ),
                ],
              ),
            ),
            pw.SizedBox(height: 10),

            // Income Table
            pw.Table(
              border: pw.TableBorder.all(color: PdfColors.black, width: 0.8),
              columnWidths: const {
                0: pw.FlexColumnWidth(4.5),
                1: pw.FixedColumnWidth(84),
                2: pw.FixedColumnWidth(88),
                3: pw.FixedColumnWidth(88),
              },
              children: [
                pw.TableRow(
                  decoration: const pw.BoxDecoration(color: PdfColors.grey200),
                  children: [
                    _cell('ประเภทเงินได้พึงประเมินที่จ่าย', bold: true),
                    _cell('วัน เดือน ปี ที่จ่าย', bold: true, align: pw.TextAlign.center),
                    _cell('จำนวนเงินที่จ่าย', bold: true, align: pw.TextAlign.right),
                    _cell('ภาษีที่หักและนำส่งไว้', bold: true, align: pw.TextAlign.right),
                  ],
                ),
                pw.TableRow(
                  children: [
                    pw.Padding(
                      padding: const pw.EdgeInsets.all(6),
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          pw.Text(cert.incomeDescription, style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
                          pw.Text('อัตราภาษีหัก ณ ที่จ่าย ${_fmtRate(cert.whtRate)}%', style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
                        ],
                      ),
                    ),
                    _cell(ErpCalc.formatThaiDate(cert.paymentDate), align: pw.TextAlign.center),
                    _cell(_money.format(cert.amountPaid), align: pw.TextAlign.right),
                    _cell(_money.format(cert.whtAmount), align: pw.TextAlign.right, bold: true),
                  ],
                ),
                pw.TableRow(
                  decoration: const pw.BoxDecoration(color: PdfColors.grey200),
                  children: [
                    _cell('รวมเงินที่จ่ายและภาษีที่หักนำส่ง', bold: true, align: pw.TextAlign.right),
                    _cell(''),
                    _cell(_money.format(cert.amountPaid), bold: true, align: pw.TextAlign.right),
                    _cell(_money.format(cert.whtAmount), bold: true, align: pw.TextAlign.right),
                  ],
                ),
              ],
            ),
            pw.Container(
              padding: const pw.EdgeInsets.all(7),
              decoration: const pw.BoxDecoration(
                border: pw.Border(
                  left: pw.BorderSide(color: PdfColors.black, width: 0.8),
                  right: pw.BorderSide(color: PdfColors.black, width: 0.8),
                  bottom: pw.BorderSide(color: PdfColors.black, width: 0.8),
                ),
              ),
              child: pw.Text(
                'รวมเงินภาษีที่หักนำส่ง (ตัวอักษร):  ( $bahtWords )',
                style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold),
              ),
            ),
            pw.SizedBox(height: 8),

            pw.Container(
              padding: const pw.EdgeInsets.all(8),
              decoration: pw.BoxDecoration(border: pw.Border.all(color: PdfColors.black)),
              child: pw.Wrap(
                spacing: 14,
                children: [
                  pw.Text('ผู้จ่ายเงิน:', style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold)),
                  _chk(cert.payerCondition == 'WITHHOLD', '(1) หัก ณ ที่จ่าย'),
                  _chk(cert.payerCondition == 'PAY_ALWAYS', '(2) ออกให้ตลอดไป'),
                  _chk(cert.payerCondition == 'PAY_ONCE', '(3) ออกให้ครั้งเดียว'),
                ],
              ),
            ),
            pw.SizedBox(height: 12),

            // Certification & signature
            pw.Container(
              padding: const pw.EdgeInsets.all(12),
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
                  pw.SizedBox(width: 16),
                  pw.Expanded(
                    child: pw.Column(
                      children: [
                        pw.Text('ขอรับรองว่าข้อความและตัวเลขดังกล่าวถูกต้องตรงกับความจริงทุกประการ', style: const pw.TextStyle(fontSize: 9), textAlign: pw.TextAlign.center),
                        pw.SizedBox(height: 24),
                        pw.Text('ลงชื่อ .................................................... ผู้จ่ายเงิน', style: const pw.TextStyle(fontSize: 9.5)),
                        pw.Text('( $companyName )', style: const pw.TextStyle(fontSize: 9.5)),
                        pw.Text('วันที่ ${ErpCalc.formatThaiDate(cert.paymentDate)}', style: const pw.TextStyle(fontSize: 9)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );

    return pdf.save();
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
