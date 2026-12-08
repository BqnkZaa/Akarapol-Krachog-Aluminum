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
  static String _fmtMoney(double v) => v.isFinite ? _money.format(v) : '0.00';

  static String _fmtQty(double v) {
    if (!v.isFinite) return '0';
    if ((v - v.roundToDouble()).abs() < 1e-6) return v.round().toString();
    final s = v.toStringAsFixed(2);
    if (s.endsWith('00')) return s.substring(0, s.length - 3);
    if (s.endsWith('0')) return s.substring(0, s.length - 1);
    return s;
  }

  static String _ssoLabel(ErpPayrollItemModel it) {
    if (!it.ssoEnabled && it.ssoEmployee <= 0) {
      return 'ประกันสังคม (ไม่หัก)';
    }
    if (it.ssoManualOverride) {
      return 'ประกันสังคม';
    }
    final expected5Pct = ErpCalc.round2(it.basePay * 0.05);
    if (it.basePay > 0 && (it.ssoEmployee - expected5Pct).abs() <= 0.02) {
      return 'ประกันสังคม (5%)';
    }
    return 'ประกันสังคม';
  }

  static Future<Uint8List> buildPayslips({
    required ErpPayrollRunModel run,
    String companyName = 'บริษัท อัครพลกระจกอลูมิเนียม จำกัด',
    String? testFontsDir,
  }) async {
    final fonts = await PdfFonts.load(testFontsDir: testFontsDir);
    final pdf = pw.Document(theme: fonts.theme);
    final safeCompany = fonts.sanitize(companyName);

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
                _slipCard(run, slice[j], safeCompany, fonts),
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

  static pw.Widget _slipCard(
    ErpPayrollRunModel run,
    ErpPayrollItemModel it,
    String companyName,
    PdfFontBundle fonts,
  ) {
    String cleanText(String s) => fonts.sanitize(s);
    final accent = PdfColor.fromHex('#1E3A8A');
    final totalDeduct = ErpCalc.round2(
      it.advanceDeduct + it.absenceDeduct + it.otherDeduct + it.ssoEmployee,
    );
    final workUnit = it.wageType == 'DAILY' ? 'วัน' : 'งวด';
    final empLabel = cleanText(
      '${it.empCode}  ${it.employeeName}${it.nickname.trim().isNotEmpty ? ' (${it.nickname.trim()})' : ''}',
    );
    final payLabel = cleanText(
      it.paymentMethod == 'TRANSFER'
          ? 'โอน: ${it.bankName} ${it.bankAccountNo}'.trim()
          : 'รับเงินสด',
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
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Expanded(
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      companyName,
                      maxLines: 2,
                      overflow: pw.TextOverflow.clip,
                      style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold),
                    ),
                    pw.Text(
                      'ใบแจ้งยอดจ่ายค่าจ้าง / PAYSLIP • ${cleanText(ErpCalc.formatThaiDate(run.periodStart))} – ${cleanText(ErpCalc.formatThaiDate(run.periodEnd))}',
                      style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
                    ),
                  ],
                ),
              ),
              pw.SizedBox(width: 8),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  pw.Text(
                    cleanText(run.runCode),
                    style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: accent),
                  ),
                  pw.Text(
                    'วันจ่าย: ${cleanText(ErpCalc.formatThaiDate(run.payDate))}',
                    style: const pw.TextStyle(fontSize: 9),
                  ),
                ],
              ),
            ],
          ),
          pw.SizedBox(height: 8),
          pw.Container(
            padding: const pw.EdgeInsets.all(7),
            color: PdfColors.grey100,
            child: pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Expanded(
                  flex: 3,
                  child: pw.Text(
                    empLabel,
                    maxLines: 2,
                    overflow: pw.TextOverflow.clip,
                    style: pw.TextStyle(fontSize: 10.5, fontWeight: pw.FontWeight.bold),
                  ),
                ),
                pw.SizedBox(width: 8),
                pw.Flexible(
                  flex: 2,
                  child: pw.Text(
                    payLabel,
                    textAlign: pw.TextAlign.right,
                    maxLines: 2,
                    overflow: pw.TextOverflow.clip,
                    style: const pw.TextStyle(fontSize: 9.5),
                  ),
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
                    _line(
                      'ค่าจ้าง (${_fmtQty(it.workDays)} $workUnit × ${_fmtMoney(it.wageRate)})',
                      _fmtMoney(it.basePay),
                    ),
                    if (it.otAmount > 0) _line('ค่าล่วงเวลา (OT)', _fmtMoney(it.otAmount)),
                    if (it.allowanceAmount > 0) _line('เบี้ยเลี้ยง', _fmtMoney(it.allowanceAmount)),
                    if (it.otherAddAmount > 0) _line('เงินเพิ่มอื่นๆ', _fmtMoney(it.otherAddAmount)),
                    pw.Divider(height: 8, color: PdfColors.grey300),
                    _line('รวมรายได้', _fmtMoney(it.grossPay), bold: true),
                  ],
                ),
              ),
              pw.SizedBox(width: 14),
              pw.Expanded(
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                  children: [
                    pw.Text('รายการหัก (Deductions)', style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold, color: PdfColors.red800)),
                    if (it.advanceDeduct > 0) _line('เบิกล่วงหน้า', _fmtMoney(it.advanceDeduct)),
                    if (it.absenceDeduct > 0) _line('หักขาด/สาย', _fmtMoney(it.absenceDeduct)),
                    if (it.otherDeduct > 0) _line('หักอื่นๆ', _fmtMoney(it.otherDeduct)),
                    _line(_ssoLabel(it), _fmtMoney(it.ssoEmployee)),
                    pw.Divider(height: 8, color: PdfColors.grey300),
                    _line('รวมรายการหัก', _fmtMoney(totalDeduct), bold: true),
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
                pw.Expanded(
                  child: pw.Text(
                    'ยอดรับสุทธิ (Net Pay)',
                    style: pw.TextStyle(color: PdfColors.white, fontSize: 10.5, fontWeight: pw.FontWeight.bold),
                  ),
                ),
                pw.SizedBox(width: 8),
                pw.Text('฿${_fmtMoney(it.netPay)}', style: pw.TextStyle(color: PdfColors.white, fontSize: 12, fontWeight: pw.FontWeight.bold)),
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
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Expanded(
              child: pw.Text(
                k,
                style: pw.TextStyle(fontSize: 9.5, fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal),
              ),
            ),
            pw.SizedBox(width: 6),
            pw.Text(v, style: pw.TextStyle(fontSize: 9.5, fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal)),
          ],
        ),
      );
}
