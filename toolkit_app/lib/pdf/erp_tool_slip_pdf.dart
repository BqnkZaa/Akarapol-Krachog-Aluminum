import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../engine/erp_calc.dart';
import '../models/app_models.dart';
import '../models/erp_models.dart';
import '../widgets/signature_pad_widget.dart';
import 'pdf_fonts.dart';

final NumberFormat _slipIntFmt = NumberFormat('#,##0', 'en_US');

String _fmtSlipQty(double v) {
  if (!v.isFinite) return '0';
  if ((v - v.roundToDouble()).abs() < 1e-6) {
    return _slipIntFmt.format(v.round());
  }
  final s = v.toStringAsFixed(2);
  if (s.endsWith('00')) return s.substring(0, s.length - 3);
  if (s.endsWith('0')) return s.substring(0, s.length - 1);
  return s;
}

String _pickFirstNonEmpty(Iterable<String> vals) {
  for (final v in vals) {
    final t = v.trim();
    if (t.isNotEmpty) return t;
  }
  return '';
}

String _condTh(String cond, String returnedDate) {
  if (returnedDate.trim().isEmpty) return '-';
  final c = cond.trim().toUpperCase();
  if (c == 'DAMAGED') return 'ชำรุด/ส่งซ่อม';
  if (c == 'LOST') return 'สูญหาย';
  return 'ปกติ';
}

Future<pw.MemoryImage?> _loadBrandLogo() async {
  for (final asset in const [
    'assets/images/logo_company.png',
    'assets/images/app_logo_3d.png',
  ]) {
    try {
      final bd = await rootBundle.load(asset);
      return pw.MemoryImage(bd.buffer.asUint8List());
    } catch (_) {}
  }
  return null;
}

pw.MemoryImage? _sigImage(String dataUrl) {
  final bytes = decodeSignatureDataUrl(dataUrl);
  if (bytes == null || bytes.isEmpty) return null;
  try {
    return pw.MemoryImage(bytes);
  } catch (_) {
    return null;
  }
}

Future<pw.MemoryImage?> _loadToolThumbImage(String rawUrl) async {
  final raw = rawUrl.trim();
  if (raw.isEmpty) return null;
  try {
    if (raw.startsWith('data:image/')) {
      final commaIdx = raw.indexOf(',');
      if (commaIdx < 0) return null;
      final bytes = base64Decode(raw.substring(commaIdx + 1).trim());
      if (bytes.isEmpty) return null;
      return pw.MemoryImage(bytes);
    }
    if (raw.startsWith('assets/') || raw.startsWith('/assets/')) {
      final assetPath = raw.startsWith('/') ? raw.substring(1) : raw;
      final bd = await rootBundle.load(assetPath);
      final bytes = bd.buffer.asUint8List();
      if (bytes.isEmpty) return null;
      return pw.MemoryImage(bytes);
    }
  } catch (_) {
    return null;
  }
  return null;
}

/// Builds a corporate A4 Tool Checkout & Return Slip PDF combining multiple
/// tools under one `slipNo` with 4 signature blocks (Receive, Issuer, Returner,
/// and Return Receiver).
Future<Uint8List> buildToolCheckoutSlipPdf({
  required String slipNo,
  required List<ErpToolCheckoutModel> lines,
  required Map<String, ErpToolItemModel> toolById,
  required ShopInfo shop,
  bool isCopy = false,
}) async {
  final fonts = await PdfFonts.load();
  final logoImg = await _loadBrandLogo();
  final doc = pw.Document();

  final sorted = [...lines]..sort((a, b) => a.checkoutNo.compareTo(b.checkoutNo));
  final toolThumbs = <String, pw.MemoryImage?>{};
  for (final l in sorted) {
    if (!toolThumbs.containsKey(l.toolId)) {
      toolThumbs[l.toolId] = await _loadToolThumbImage(toolById[l.toolId]?.imageUrl ?? '');
    }
  }
  final borrowerName = _pickFirstNonEmpty(sorted.map((l) => l.borrowerName));
  final projectName = _pickFirstNonEmpty(sorted.map((l) => l.projectName));
  final checkoutDate = _pickFirstNonEmpty(sorted.map((l) => l.checkoutDate));
  final dueDate = _pickFirstNonEmpty(sorted.map((l) => l.dueDate));
  final checkedOutBy = _pickFirstNonEmpty(sorted.map((l) => l.checkedOutBy));
  final returnedDate = _pickFirstNonEmpty(sorted.reversed.map((l) => l.returnedDate));
  final returnerName = _pickFirstNonEmpty(sorted.map((l) => l.returnerName)).isNotEmpty
      ? _pickFirstNonEmpty(sorted.map((l) => l.returnerName))
      : (returnedDate.isNotEmpty ? borrowerName : '');
  final returnedBy = _pickFirstNonEmpty(sorted.map((l) => l.returnedBy));

  final receiverSigImg = _sigImage(_pickFirstNonEmpty(sorted.map((l) => l.receiverSignature)));
  final issuerSigImg = _sigImage(_pickFirstNonEmpty(sorted.map((l) => l.issuerSignature)));
  final returnerSigImg = _sigImage(_pickFirstNonEmpty(sorted.map((l) => l.returnerSignature)));
  final returnReceiverSigImg = _sigImage(_pickFirstNonEmpty(sorted.map((l) => l.returnReceiverSignature)));

  final checkoutNotes = sorted
      .map((l) => l.note.trim())
      .where((s) => s.isNotEmpty)
      .toSet()
      .join(' / ');
  final returnNotes = sorted
      .map((l) => l.returnNote.trim())
      .where((s) => s.isNotEmpty)
      .toSet()
      .join(' / ');

  double totalOut = 0;
  double totalReturned = 0;
  double totalRem = 0;
  for (final l in sorted) {
    totalOut = ErpCalc.round2(totalOut + l.qtyOut);
    totalReturned = ErpCalc.round2(totalReturned + l.qtyReturned);
    totalRem = ErpCalc.round2(totalRem + l.openRemainingQty);
  }
  final allReturned = sorted.isNotEmpty && totalRem <= 1e-6;
  final statusText = allReturned
      ? 'คืนครบเรียบร้อยแล้ว'
      : (totalReturned > 1e-6 ? 'คืนบางส่วน (ยังมีค้างคืน)' : 'กำลังเบิกใช้งาน');

  const amberBrand = PdfColor.fromInt(0xFFB45309);
  const slateDark = PdfColor.fromInt(0xFF0F172A);
  const slateMuted = PdfColor.fromInt(0xFF475569);
  const borderColor = PdfColor.fromInt(0xFFCBD5E1);
  const softAmber = PdfColor.fromInt(0xFFFFFBEB);
  const softEmerald = PdfColor.fromInt(0xFFECFDF5);
  const softGray = PdfColor.fromInt(0xFFF8FAFC);
  const emeraldDark = PdfColor.fromInt(0xFF047857);

  pw.Widget sigBox({
    required String title,
    required pw.MemoryImage? sigImg,
    required String personName,
    required String dateIso,
  }) {
    final dateText = dateIso.trim().isNotEmpty
        ? ErpCalc.formatThaiDate(dateIso)
        : '..... / ..... / .......';
    return pw.Expanded(
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.center,
        children: [
          pw.Text(
            title,
            style: pw.TextStyle(
              font: fonts.bold,
              fontSize: 8.5,
              color: slateDark,
            ),
            textAlign: pw.TextAlign.center,
          ),
          pw.SizedBox(height: 3),
          pw.Container(
            height: 44,
            alignment: pw.Alignment.bottomCenter,
            padding: const pw.EdgeInsets.only(bottom: 3),
            child: sigImg != null
                ? pw.Image(sigImg, height: 40, fit: pw.BoxFit.contain)
                : pw.SizedBox(height: 40),
          ),
          pw.Container(
            width: double.infinity,
            decoration: const pw.BoxDecoration(
              border: pw.Border(
                top: pw.BorderSide(color: slateMuted, width: 0.6),
              ),
            ),
            padding: const pw.EdgeInsets.only(top: 3),
            child: pw.Column(
              children: [
                pw.Text(
                  '( ${personName.trim().isNotEmpty ? personName.trim() : '....................................'} )',
                  style: pw.TextStyle(
                    font: fonts.regular,
                    fontSize: 8,
                    color: slateDark,
                  ),
                  textAlign: pw.TextAlign.center,
                ),
                pw.Text(
                  'วันที่ $dateText',
                  style: pw.TextStyle(
                    font: fonts.regular,
                    fontSize: 7.5,
                    color: slateMuted,
                  ),
                  textAlign: pw.TextAlign.center,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(24),
      theme: pw.ThemeData.withFont(base: fonts.regular, bold: fonts.bold),
      build: (ctx) => [
        // Header
        pw.Container(
          padding: const pw.EdgeInsets.only(bottom: 10),
          decoration: const pw.BoxDecoration(
            border: pw.Border(bottom: pw.BorderSide(color: amberBrand, width: 2)),
          ),
          child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Expanded(
                child: pw.Row(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    if (logoImg != null) ...[
                      pw.Container(
                        width: 48,
                        height: 48,
                        padding: const pw.EdgeInsets.all(3),
                        decoration: pw.BoxDecoration(
                          border: pw.Border.all(color: borderColor, width: 0.7),
                          borderRadius: pw.BorderRadius.circular(8),
                        ),
                        child: pw.Image(logoImg, fit: pw.BoxFit.contain),
                      ),
                      pw.SizedBox(width: 10),
                    ],
                    pw.Expanded(
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          pw.Text(
                            shop.shopName.trim().isNotEmpty
                                ? shop.shopName.trim()
                                : 'บริษัท อัครพลกระจกอลูมิเนียม จำกัด',
                            style: pw.TextStyle(
                              font: fonts.bold,
                              fontSize: 13.5,
                              color: slateDark,
                            ),
                          ),
                          pw.Text(
                            'AKARAPOL KRACHOG ALUMINUM CO., LTD.',
                            style: pw.TextStyle(
                              font: fonts.bold,
                              fontSize: 8.5,
                              color: slateMuted,
                            ),
                          ),
                          if (shop.address.trim().isNotEmpty)
                            pw.Text(
                              shop.address.trim(),
                              style: pw.TextStyle(
                                font: fonts.regular,
                                fontSize: 8.5,
                                color: slateMuted,
                              ),
                            ),
                          pw.Text(
                            [
                              if (shop.taxId.trim().isNotEmpty)
                                'เลขประจำตัวผู้เสียภาษี ${shop.taxId.trim()}',
                              if (shop.phone.trim().isNotEmpty)
                                'โทร. ${shop.phone.trim()}',
                            ].join(' · '),
                            style: pw.TextStyle(
                              font: fonts.regular,
                              fontSize: 8.5,
                              color: slateDark,
                            ),
                          ),
                        ],
                      ),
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
                      color: isCopy ? slateMuted : amberBrand,
                      borderRadius: pw.BorderRadius.circular(4),
                    ),
                    child: pw.Text(
                      isCopy ? 'สำเนา / COPY' : 'ต้นฉบับ / ORIGINAL',
                      style: pw.TextStyle(
                        font: fonts.bold,
                        fontSize: 8.5,
                        color: PdfColors.white,
                      ),
                    ),
                  ),
                  pw.SizedBox(height: 5),
                  pw.Text(
                    'ใบเบิก-คืนเครื่องมือช่าง',
                    style: pw.TextStyle(
                      font: fonts.bold,
                      fontSize: 15,
                      color: amberBrand,
                    ),
                  ),
                  pw.Text(
                    'TOOL CHECKOUT & RETURN SLIP',
                    style: pw.TextStyle(
                      font: fonts.bold,
                      fontSize: 8,
                      color: slateMuted,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        pw.SizedBox(height: 10),

        // Info cards
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(
              flex: 7,
              child: pw.Container(
                padding: const pw.EdgeInsets.all(9),
                decoration: pw.BoxDecoration(
                  color: softGray,
                  border: pw.Border.all(color: borderColor, width: 0.7),
                  borderRadius: pw.BorderRadius.circular(8),
                ),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      'ข้อมูลผู้เบิกและหน้างาน / Borrower & Site',
                      style: pw.TextStyle(
                        font: fonts.bold,
                        fontSize: 8.5,
                        color: amberBrand,
                      ),
                    ),
                    pw.SizedBox(height: 3),
                    pw.Text(
                      'ผู้เบิก (ช่าง): ${borrowerName.isNotEmpty ? borrowerName : '-'}',
                      style: pw.TextStyle(
                        font: fonts.bold,
                        fontSize: 10.5,
                        color: slateDark,
                      ),
                    ),
                    pw.Text(
                      'หน้างาน / โปรเจกต์: ${projectName.isNotEmpty ? projectName : 'งานทั่วไป / หน้าร้าน'}',
                      style: pw.TextStyle(
                        font: fonts.regular,
                        fontSize: 9,
                        color: slateDark,
                      ),
                    ),
                    pw.SizedBox(height: 3),
                    pw.Text(
                      'ผู้จ่ายเครื่องมือ: ${checkedOutBy.isNotEmpty ? checkedOutBy : '-'}   |   ผู้คืนของ: ${returnerName.isNotEmpty ? returnerName : '-'}',
                      style: pw.TextStyle(
                        font: fonts.regular,
                        fontSize: 8.5,
                        color: slateMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            pw.SizedBox(width: 8),
            pw.Expanded(
              flex: 5,
              child: pw.Container(
                padding: const pw.EdgeInsets.all(9),
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: borderColor, width: 0.7),
                  borderRadius: pw.BorderRadius.circular(8),
                ),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    _metaRow(fonts, 'เลขที่ใบเบิก:', slipNo, boldVal: true),
                    _metaRow(
                      fonts,
                      'วันที่เบิก:',
                      checkoutDate.isNotEmpty ? ErpCalc.formatThaiDate(checkoutDate) : '-',
                    ),
                    if (dueDate.isNotEmpty)
                      _metaRow(fonts, 'กำหนดคืน:', ErpCalc.formatThaiDate(dueDate)),
                    if (returnedDate.isNotEmpty)
                      _metaRow(
                        fonts,
                        'วันที่คืน:',
                        ErpCalc.formatThaiDate(returnedDate),
                        valColor: emeraldDark,
                      ),
                    _metaRow(
                      fonts,
                      'สถานะ:',
                      statusText,
                      boldVal: true,
                      valColor: allReturned ? emeraldDark : amberBrand,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        pw.SizedBox(height: 8),

        // Summary bar
        pw.Container(
          padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: pw.BoxDecoration(
            color: softAmber,
            border: pw.Border.all(color: const PdfColor.fromInt(0xFFFCD34D), width: 0.7),
            borderRadius: pw.BorderRadius.circular(6),
          ),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(
                'รวมรายการเครื่องมือ: ${sorted.length} รายการ (เบิกรวม ${_fmtSlipQty(totalOut)} ชิ้น)',
                style: pw.TextStyle(font: fonts.bold, fontSize: 9, color: slateDark),
              ),
              pw.Text(
                'คืนแล้ว ${_fmtSlipQty(totalReturned)} · ค้างคืน ${_fmtSlipQty(totalRem)}',
                style: pw.TextStyle(font: fonts.bold, fontSize: 9, color: amberBrand),
              ),
            ],
          ),
        ),
        pw.SizedBox(height: 8),

        // Items Table
        pw.Table(
          border: pw.TableBorder.all(color: borderColor, width: 0.6),
          defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
          columnWidths: const {
            0: pw.FixedColumnWidth(22),
            1: pw.FixedColumnWidth(36),
            2: pw.FlexColumnWidth(3.2),
            3: pw.FixedColumnWidth(48),
            4: pw.FixedColumnWidth(42),
            5: pw.FixedColumnWidth(42),
            6: pw.FixedColumnWidth(58),
            7: pw.FixedColumnWidth(72),
          },
          children: [
            pw.TableRow(
              decoration: const pw.BoxDecoration(color: amberBrand),
              children: [
                _th(fonts, '#', align: pw.TextAlign.center),
                _th(fonts, 'รูป', align: pw.TextAlign.center),
                _th(fonts, 'รหัส / รายการเครื่องมือช่าง'),
                _th(fonts, 'เบิก', align: pw.TextAlign.center),
                _th(fonts, 'คืนแล้ว', align: pw.TextAlign.center),
                _th(fonts, 'ค้างคืน', align: pw.TextAlign.center),
                _th(fonts, 'สภาพคืน', align: pw.TextAlign.center),
                _th(fonts, 'ตรวจรับ / คืน', align: pw.TextAlign.center),
              ],
            ),
            for (int i = 0; i < sorted.length; i++)
              () {
                final l = sorted[i];
                final tool = toolById[l.toolId];
                final thumb = toolThumbs[l.toolId];
                final unit = tool?.unit ?? 'ชิ้น';
                final rem = l.openRemainingQty;
                final done = l.status.toUpperCase() == 'RETURNED' || rem <= 1e-6;
                final metaLine = [
                  if (tool != null && tool.toolCode.isNotEmpty) tool.toolCode,
                  if (tool != null && tool.category.isNotEmpty) tool.category,
                  if (tool != null && tool.brandModel.isNotEmpty) tool.brandModel,
                ].join(' · ');
                return pw.TableRow(
                  children: [
                    _td(fonts, '${i + 1}', align: pw.TextAlign.center),
                    pw.Padding(
                      padding: const pw.EdgeInsets.all(3),
                      child: pw.Center(
                        child: thumb != null
                            ? pw.Container(
                                width: 28,
                                height: 28,
                                decoration: pw.BoxDecoration(
                                  border: pw.Border.all(color: borderColor, width: 0.5),
                                  borderRadius: pw.BorderRadius.circular(4),
                                ),
                                child: pw.ClipRRect(
                                  horizontalRadius: 3.5,
                                  verticalRadius: 3.5,
                                  child: pw.Image(thumb, fit: pw.BoxFit.cover),
                                ),
                              )
                            : pw.Text(
                                '-',
                                style: pw.TextStyle(
                                  font: fonts.regular,
                                  fontSize: 8,
                                  color: slateMuted,
                                ),
                              ),
                      ),
                    ),
                    pw.Padding(
                      padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 5),
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          pw.Text(
                            tool?.name ?? l.toolId,
                            style: pw.TextStyle(
                              font: fonts.bold,
                              fontSize: 9,
                              color: slateDark,
                            ),
                          ),
                          if (metaLine.isNotEmpty)
                            pw.Text(
                              metaLine,
                              style: pw.TextStyle(
                                font: fonts.regular,
                                fontSize: 7.5,
                                color: slateMuted,
                              ),
                            ),
                        ],
                      ),
                    ),
                    _td(
                      fonts,
                      '${_fmtSlipQty(l.qtyOut)} $unit',
                      align: pw.TextAlign.center,
                      bold: true,
                    ),
                    _td(
                      fonts,
                      _fmtSlipQty(l.qtyReturned),
                      align: pw.TextAlign.center,
                      color: emeraldDark,
                    ),
                    _td(
                      fonts,
                      _fmtSlipQty(rem),
                      align: pw.TextAlign.center,
                      bold: rem > 0,
                      color: rem > 0 ? amberBrand : slateMuted,
                    ),
                    _td(
                      fonts,
                      _condTh(l.returnCondition, l.returnedDate),
                      align: pw.TextAlign.center,
                    ),
                    _td(
                      fonts,
                      done ? 'รับแล้ว / คืนครบ' : '[  ] รับครบ  [  ] คืนครบ',
                      align: pw.TextAlign.center,
                      bold: done,
                      color: done ? emeraldDark : slateMuted,
                    ),
                  ],
                );
              }(),
          ],
        ),
        pw.SizedBox(height: 10),

        // Notes box
        pw.Container(
          width: double.infinity,
          padding: const pw.EdgeInsets.all(8),
          decoration: pw.BoxDecoration(
            color: softGray,
            border: pw.Border.all(color: borderColor, width: 0.6),
            borderRadius: pw.BorderRadius.circular(6),
          ),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                'ข้อตกลงการเบิก-คืนเครื่องมือช่าง',
                style: pw.TextStyle(font: fonts.bold, fontSize: 8.5, color: slateDark),
              ),
              pw.Text(
                'ผู้เบิกได้ตรวจรับเครื่องมือตามรายการข้างต้นในสภาพพร้อมใช้งาน และรับผิดชอบดูแลพร้อมส่งคืนตามกำหนด หากชำรุดหรือสูญหายให้แจ้งหัวหน้างานทันที',
                style: pw.TextStyle(font: fonts.regular, fontSize: 8, color: slateMuted),
              ),
              if (checkoutNotes.isNotEmpty)
                pw.Padding(
                  padding: const pw.EdgeInsets.only(top: 3),
                  child: pw.Text(
                    'หมายเหตุตอนเบิก: $checkoutNotes',
                    style: pw.TextStyle(font: fonts.regular, fontSize: 8, color: slateDark),
                  ),
                ),
              if (returnNotes.isNotEmpty)
                pw.Padding(
                  padding: const pw.EdgeInsets.only(top: 2),
                  child: pw.Text(
                    'หมายเหตุตอนคืน: $returnNotes',
                    style: pw.TextStyle(font: fonts.regular, fontSize: 8, color: slateDark),
                  ),
                ),
            ],
          ),
        ),
        pw.SizedBox(height: 14),

        // 4 Signature boxes (Checkout 2 + Return 2)
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(
              child: pw.Container(
                padding: const pw.EdgeInsets.all(8),
                decoration: pw.BoxDecoration(
                  color: softAmber,
                  border: pw.Border.all(color: const PdfColor.fromInt(0xFFFCD34D), width: 0.7),
                  borderRadius: pw.BorderRadius.circular(8),
                ),
                child: pw.Column(
                  children: [
                    pw.Text(
                      'ส่วนที่ 1 : ตอนเบิกเครื่องมือ (รับของ)',
                      style: pw.TextStyle(
                        font: fonts.bold,
                        fontSize: 8.5,
                        color: amberBrand,
                      ),
                    ),
                    pw.SizedBox(height: 6),
                    pw.Row(
                      children: [
                        sigBox(
                          title: 'ผู้เบิก / ผู้รับของ',
                          sigImg: receiverSigImg,
                          personName: borrowerName,
                          dateIso: checkoutDate,
                        ),
                        pw.SizedBox(width: 8),
                        sigBox(
                          title: 'ผู้จ่ายเครื่องมือ',
                          sigImg: issuerSigImg,
                          personName: checkedOutBy,
                          dateIso: checkoutDate,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            pw.SizedBox(width: 8),
            pw.Expanded(
              child: pw.Container(
                padding: const pw.EdgeInsets.all(8),
                decoration: pw.BoxDecoration(
                  color: softEmerald,
                  border: pw.Border.all(color: const PdfColor.fromInt(0xFF6EE7B7), width: 0.7),
                  borderRadius: pw.BorderRadius.circular(8),
                ),
                child: pw.Column(
                  children: [
                    pw.Text(
                      'ส่วนที่ 2 : ตอนคืนเครื่องมือ (คืนของ / ผู้รับคืน)',
                      style: pw.TextStyle(
                        font: fonts.bold,
                        fontSize: 8.5,
                        color: emeraldDark,
                      ),
                    ),
                    pw.SizedBox(height: 6),
                    pw.Row(
                      children: [
                        sigBox(
                          title: 'ผู้คืนของ',
                          sigImg: returnerSigImg,
                          personName: returnerName,
                          dateIso: returnedDate,
                        ),
                        pw.SizedBox(width: 8),
                        sigBox(
                          title: 'ผู้รับคืน / ผู้ตรวจรับ',
                          sigImg: returnReceiverSigImg,
                          personName: returnedBy,
                          dateIso: returnedDate,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ],
    ),
  );

  return doc.save();
}

pw.Widget _metaRow(
  PdfFontBundle fonts,
  String label,
  String val, {
  bool boldVal = false,
  PdfColor? valColor,
}) {
  return pw.Padding(
    padding: const pw.EdgeInsets.only(bottom: 2),
    child: pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: [
        pw.Text(
          label,
          style: pw.TextStyle(
            font: fonts.regular,
            fontSize: 8.5,
            color: const PdfColor.fromInt(0xFF64748B),
          ),
        ),
        pw.Text(
          val,
          style: pw.TextStyle(
            font: boldVal ? fonts.bold : fonts.regular,
            fontSize: 8.5,
            color: valColor ?? const PdfColor.fromInt(0xFF0F172A),
          ),
        ),
      ],
    ),
  );
}

pw.Widget _th(PdfFontBundle fonts, String text, {pw.TextAlign align = pw.TextAlign.left}) {
  return pw.Padding(
    padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 6),
    child: pw.Text(
      text,
      style: pw.TextStyle(font: fonts.bold, fontSize: 8.5, color: PdfColors.white),
      textAlign: align,
    ),
  );
}

pw.Widget _td(
  PdfFontBundle fonts,
  String text, {
  pw.TextAlign align = pw.TextAlign.left,
  bool bold = false,
  PdfColor? color,
}) {
  return pw.Padding(
    padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 5),
    child: pw.Text(
      text,
      style: pw.TextStyle(
        font: bold ? fonts.bold : fonts.regular,
        fontSize: 8.5,
        color: color ?? const PdfColor.fromInt(0xFF0F172A),
      ),
      textAlign: align,
    ),
  );
}
