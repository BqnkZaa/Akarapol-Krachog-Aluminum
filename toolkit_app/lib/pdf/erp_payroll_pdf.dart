import 'dart:typed_data';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../engine/erp_calc.dart';
import '../models/erp_models.dart';
import 'pdf_fonts.dart';

class ErpPayrollPdfGenerator {
  ErpPayrollPdfGenerator._();

  static final _money = NumberFormat('#,##0.00');

  static Future<Uint8List> buildPayslips({
    required ErpPayrollRunModel run,
    String companyName = 'บริษัท อัครพลกระจกอลูมิเนียม จำกัด',
    String? testFontsDir,
  }) async {
    final fonts = await PdfFonts.load(testFontsDir: testFontsDir);
    final pdf = pw.Document(theme: fonts.theme);

    // 2 payslips per A4 page
    for (int i = 0; i < run.items.length; i += 2) {
      final slice = run.items.sublist(i, i + 2 > run.items.length ? run.items.length : i + 2);
      pdf.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.all(24),
          build: (_) => pw.Column(
            children: [
              for (int j = 0; j < slice.length; j++) ...[
                _slipCard(run, slice[j], companyName),
                if (j == 0 && slice.length > 1) ...[
                  pw.SizedBox(height: 16),
                  pw.Divider(color: PdfColors.grey400, borderStyle: pw.BorderStyle.dashed),
                  pw.SizedBox(height: 16),
                ],
              ],
            ],
          ),
        ),
      );
    }

    if (run.items.isEmpty) {
      pdf.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          build: (_) => pw.Center(child: pw.Text('ยังไม่มีรายการพนักงานในงวดนี้')),
        ),
      );
    }

    return pdf.save();
  }

  static pw.Widget _slipCard(ErpPayrollRunModel run, ErpPayrollItemModel it, String companyName) {
    final accent = PdfColor.fromHex('#1E3A8A');
    final totalDeduct = ErpCalc.round2(
      it.advanceDeduct + it.absenceDeduct + it.otherDeduct + it.ssoEmployee,
    );

    return pw.Container(
      padding: const pw.EdgeInsets.all(14),
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: PdfColors.grey400, width: 1),
        borderRadius: pw.BorderRadius.circular(6),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(companyName, style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
                  pw.Text(
                    'ใบแจ้งยอดจ่ายค่าจ้าง / PAYSLIP • ${ErpCalc.formatThaiDate(run.periodStart)} – ${ErpCalc.formatThaiDate(run.periodEnd)}',
                    style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
                  ),
                ],
              ),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  pw.Text(run.runCode, style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: accent)),
                  pw.Text('วันจ่าย: ${ErpCalc.formatThaiDate(run.payDate)}', style: const pw.TextStyle(fontSize: 9)),
                ],
              ),
            ],
          ),
          pw.SizedBox(height: 8),
          pw.Container(
            padding: const pw.EdgeInsets.all(7),
            color: PdfColors.grey100,
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  '${it.empCode}  ${it.employeeName}${it.nickname.isNotEmpty ? ' (${it.nickname})' : ''}',
                  style: pw.TextStyle(fontSize: 10.5, fontWeight: pw.FontWeight.bold),
                ),
                pw.Text(
                  it.paymentMethod == 'TRANSFER'
                      ? 'โอน: ${it.bankName} ${it.bankAccountNo}'
                      : 'รับเงินสด',
                  style: const pw.TextStyle(fontSize: 9.5),
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 8),
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Expanded(
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                  children: [
                    pw.Text('รายการรับ (Earnings)', style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold, color: PdfColors.green800)),
                    _line('ค่าจ้าง (${it.workDays} × ${_money.format(it.wageRate)})', _money.format(it.basePay)),
                    if (it.otAmount > 0) _line('ค่าล่วงเวลา (OT)', _money.format(it.otAmount)),
                    if (it.allowanceAmount > 0) _line('เบี้ยเลี้ยง', _money.format(it.allowanceAmount)),
                    if (it.otherAddAmount > 0) _line('เงินเพิ่มอื่นๆ', _money.format(it.otherAddAmount)),
                    pw.Divider(height: 8, color: PdfColors.grey300),
                    _line('รวมรายได้', _money.format(it.grossPay), bold: true),
                  ],
                ),
              ),
              pw.SizedBox(width: 14),
              pw.Expanded(
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                  children: [
                    pw.Text('รายการหัก (Deductions)', style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold, color: PdfColors.red800)),
                    if (it.advanceDeduct > 0) _line('เบิกล่วงหน้า', _money.format(it.advanceDeduct)),
                    if (it.absenceDeduct > 0) _line('หักขาด/สาย', _money.format(it.absenceDeduct)),
                    if (it.otherDeduct > 0) _line('หักอื่นๆ', _money.format(it.otherDeduct)),
                    _line('ประกันสังคม (5%)', _money.format(it.ssoEmployee)),
                    pw.Divider(height: 8, color: PdfColors.grey300),
                    _line('รวมรายการหัก', _money.format(totalDeduct), bold: true),
                  ],
                ),
              ),
            ],
          ),
          pw.SizedBox(height: 10),
          pw.Container(
            padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            color: accent,
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text('ยอดรับสุทธิ (Net Pay)', style: pw.TextStyle(color: PdfColors.white, fontSize: 10.5, fontWeight: pw.FontWeight.bold)),
                pw.Text('฿${_money.format(it.netPay)}', style: pw.TextStyle(color: PdfColors.white, fontSize: 12, fontWeight: pw.FontWeight.bold)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static pw.Widget _line(String k, String v, {bool bold = false}) => pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 1.5),
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(k, style: pw.TextStyle(fontSize: 9.5, fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal)),
            pw.Text(v, style: pw.TextStyle(fontSize: 9.5, fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal)),
          ],
        ),
      );
}
