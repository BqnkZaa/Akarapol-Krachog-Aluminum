import 'thai_baht_text.dart';

/// Pure financial, Thai tax (VAT 7%, WHT), installment splitting,
/// and bi-weekly payroll/SSF calculations — 100% parity with Web `src/lib/erp-calc.ts`.
class ErpCalc {
  ErpCalc._();

  static const double maxSafeBaht = 9e13;

  static double round2(double value) {
    if (!value.isFinite) return 0.0;
    final scaled = value * 100.0;
    if (!scaled.isFinite || value.abs() > maxSafeBaht) return 0.0;
    final rounded = scaled.round() / 100.0;
    return rounded == 0.0 ? 0.0 : rounded;
  }

  static ErpDocTotals calculateDocumentTotals({
    required List<({double quantity, double unitPrice, double discount})> items,
    String vatMode = 'EXCLUDE_VAT',
    double vatRate = 7.0,
    String discountType = 'AMOUNT',
    double discountValue = 0.0,
    bool whtEnabled = false,
    double whtRate = 3.0,
  }) {
    final safeVatRate = !vatRate.isFinite ? 7.0 : (vatRate < 0 ? 0.0 : vatRate);
    final safeWhtRate = !whtRate.isFinite ? 3.0 : (whtRate < 0 ? 0.0 : whtRate);

    final itemTotals = items.map((it) {
      final qty = (!it.quantity.isFinite || it.quantity < 0) ? 0.0 : it.quantity;
      final price = (!it.unitPrice.isFinite || it.unitPrice < 0) ? 0.0 : it.unitPrice;
      final disc = (!it.discount.isFinite || it.discount < 0) ? 0.0 : it.discount;
      final raw = qty * price - disc;
      return round2(raw < 0 ? 0.0 : raw);
    }).toList();

    final subtotal = round2(itemTotals.fold(0.0, (a, b) => a + b));
    final safeDiscVal = (!discountValue.isFinite || discountValue < 0) ? 0.0 : discountValue;
    final rawDisc = discountType == 'PERCENT'
        ? round2(subtotal * ((safeDiscVal > 100 ? 100.0 : safeDiscVal) / 100.0))
        : round2(safeDiscVal > subtotal ? subtotal : safeDiscVal);
    final discountAmount = round2(rawDisc.clamp(0.0, subtotal));
    final afterDiscount = round2((subtotal - discountAmount).clamp(0.0, double.infinity));

    double priceBeforeVat = afterDiscount;
    double vatAmount = 0.0;
    double grandTotal = afterDiscount;

    if (vatMode == 'EXCLUDE_VAT') {
      priceBeforeVat = afterDiscount;
      vatAmount = round2(priceBeforeVat * (safeVatRate / 100.0));
      grandTotal = round2(priceBeforeVat + vatAmount);
    } else if (vatMode == 'INCLUDE_VAT') {
      grandTotal = afterDiscount;
      priceBeforeVat =
          safeVatRate > 0 ? round2(grandTotal / (1.0 + safeVatRate / 100.0)) : grandTotal;
      vatAmount = round2(grandTotal - priceBeforeVat);
    } else {
      priceBeforeVat = afterDiscount;
      vatAmount = 0.0;
      grandTotal = afterDiscount;
    }

    final whtAmount = whtEnabled ? round2(priceBeforeVat * (safeWhtRate / 100.0)) : 0.0;
    final netPayable = round2((grandTotal - whtAmount).clamp(0.0, double.infinity));
    final bahtText = ThaiBahtText.convert(grandTotal);

    return ErpDocTotals(
      itemTotals: itemTotals,
      subtotal: subtotal,
      discountAmount: discountAmount,
      afterDiscount: afterDiscount,
      priceBeforeVat: priceBeforeVat,
      vatAmount: vatAmount,
      grandTotal: grandTotal,
      whtAmount: whtAmount,
      netPayable: netPayable,
      bahtText: bahtText,
    );
  }

  static List<ErpComputedInstallment> calculateInstallmentSplit(
    double totalBaseAmount,
    List<({String label, double percent})> plans,
  ) {
    if (plans.isEmpty) {
      throw ArgumentError('ต้องกำหนดอย่างน้อย 1 งวด');
    }
    for (final p in plans) {
      if (!p.percent.isFinite || p.percent <= 0) {
        throw ArgumentError('เปอร์เซ็นต์ของแต่ละงวดต้องมากกว่า 0%');
      }
    }
    final sumPct = round2(plans.fold(0.0, (a, b) => a + b.percent));
    if ((sumPct - 100.0).abs() > 0.05) {
      throw ArgumentError('ผลรวมเปอร์เซ็นต์ทุกงวดต้องเท่ากับ 100% (ปัจจุบัน $sumPct%)');
    }

    final totalRounded = round2(totalBaseAmount.isFinite ? totalBaseAmount : 0.0);
    double allocated = 0.0;
    final out = <ErpComputedInstallment>[];

    for (int i = 0; i < plans.length; i++) {
      final p = plans[i];
      final isLast = i == plans.length - 1;
      final baseAmount = isLast
          ? round2((totalRounded - allocated).clamp(0.0, double.infinity))
          : round2(totalRounded * (p.percent / 100.0));
      allocated = round2(allocated + baseAmount);
      out.add(ErpComputedInstallment(
        installmentNo: i + 1,
        installmentTotal: plans.length,
        label: p.label.trim().isNotEmpty
            ? p.label.trim()
            : 'งวดที่ ${i + 1}/${plans.length} (${p.percent}%)',
        percent: round2(p.percent),
        baseAmount: baseAmount,
      ));
    }
    return out;
  }

  static ErpPayrollItemTotals calculatePayrollItem({
    required double workDays,
    required double wageRate,
    double otAmount = 0.0,
    double allowanceAmount = 0.0,
    double otherAddAmount = 0.0,
    double advanceDeduct = 0.0,
    double absenceDeduct = 0.0,
    double otherDeduct = 0.0,
    required bool ssoEnabled,
    double ssoRatePercent = 5.0,
    double ssoCapForRun = 375.0,
    bool ssoManualOverride = false,
    double ssoManualAmount = 0.0,
  }) {
    final safeDays = (!workDays.isFinite || workDays < 0) ? 0.0 : workDays;
    final safeRate = (!wageRate.isFinite || wageRate < 0) ? 0.0 : wageRate;
    final basePay = round2(safeDays * safeRate);
    final totalAdditions = round2(
      ((!otAmount.isFinite || otAmount < 0) ? 0.0 : otAmount) +
          ((!allowanceAmount.isFinite || allowanceAmount < 0) ? 0.0 : allowanceAmount) +
          ((!otherAddAmount.isFinite || otherAddAmount < 0) ? 0.0 : otherAddAmount),
    );
    final grossPay = round2(basePay + totalAdditions);
    final totalDeductions = round2(
      ((!advanceDeduct.isFinite || advanceDeduct < 0) ? 0.0 : advanceDeduct) +
          ((!absenceDeduct.isFinite || absenceDeduct < 0) ? 0.0 : absenceDeduct) +
          ((!otherDeduct.isFinite || otherDeduct < 0) ? 0.0 : otherDeduct),
    );

    final safeSsoRate =
        !ssoRatePercent.isFinite ? 5.0 : (ssoRatePercent < 0 ? 0.0 : ssoRatePercent);
    final safeSsoCap =
        !ssoCapForRun.isFinite ? 375.0 : (ssoCapForRun < 0 ? 0.0 : ssoCapForRun);
    final safeSsoManual =
        (!ssoManualAmount.isFinite || ssoManualAmount < 0) ? 0.0 : ssoManualAmount;

    double ssoEmployee = 0.0;
    if (ssoManualOverride) {
      ssoEmployee = round2(safeSsoManual);
    } else if (ssoEnabled && basePay > 0) {
      final raw = round2(basePay * (safeSsoRate / 100.0));
      ssoEmployee = raw > safeSsoCap ? round2(safeSsoCap) : raw;
    }

    final netPay = round2((grossPay - totalDeductions - ssoEmployee).clamp(0.0, double.infinity));

    return ErpPayrollItemTotals(
      basePay: basePay,
      totalAdditions: totalAdditions,
      grossPay: grossPay,
      totalDeductions: totalDeductions,
      ssoEmployee: ssoEmployee,
      ssoEmployer: ssoEmployee,
      netPay: netPay,
    );
  }

  static ErpExpenseTotals calculateExpenseTotals({
    required double amount,
    String vatMode = 'NO_VAT',
    double vatRate = 7.0,
    double whtRate = 0.0,
  }) {
    final safe = (!amount.isFinite || amount < 0) ? 0.0 : amount;
    final safeVatRate = !vatRate.isFinite ? 7.0 : (vatRate < 0 ? 0.0 : vatRate);
    final safeWhtRate = !whtRate.isFinite ? 0.0 : (whtRate < 0 ? 0.0 : whtRate);
    double beforeVat = round2(safe);
    double vatAmount = 0.0;
    double totalAmount = round2(safe);

    if (vatMode == 'EXCLUDE_VAT') {
      beforeVat = round2(safe);
      vatAmount = round2(beforeVat * (safeVatRate / 100.0));
      totalAmount = round2(beforeVat + vatAmount);
    } else if (vatMode == 'INCLUDE_VAT') {
      totalAmount = round2(safe);
      beforeVat =
          safeVatRate > 0 ? round2(totalAmount / (1.0 + safeVatRate / 100.0)) : totalAmount;
      vatAmount = round2(totalAmount - beforeVat);
    }

    final whtAmount = safeWhtRate > 0 ? round2(beforeVat * (safeWhtRate / 100.0)) : 0.0;
    final netPaid = round2((totalAmount - whtAmount).clamp(0.0, double.infinity));

    return ErpExpenseTotals(
      amountBeforeVat: beforeVat,
      vatAmount: vatAmount,
      totalAmount: totalAmount,
      whtAmount: whtAmount,
      netPaid: netPaid,
    );
  }

  static String formatThaiDate(String isoDate) {
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(isoDate);
    if (m == null) return isoDate.isEmpty ? '-' : isoDate;
    final y = int.parse(m.group(1)!) + 543;
    final month = int.parse(m.group(2)!);
    final d = int.parse(m.group(3)!);
    const months = [
      '',
      'ม.ค.',
      'ก.พ.',
      'มี.ค.',
      'เม.ย.',
      'พ.ค.',
      'มิ.ย.',
      'ก.ค.',
      'ส.ค.',
      'ก.ย.',
      'ต.ค.',
      'พ.ย.',
      'ธ.ค.',
    ];
    final mLabel = (month >= 1 && month <= 12) ? months[month] : '$month';
    return '$d $mLabel $y';
  }
}

class ErpDocTotals {
  final List<double> itemTotals;
  final double subtotal;
  final double discountAmount;
  final double afterDiscount;
  final double priceBeforeVat;
  final double vatAmount;
  final double grandTotal;
  final double whtAmount;
  final double netPayable;
  final String bahtText;

  const ErpDocTotals({
    required this.itemTotals,
    required this.subtotal,
    required this.discountAmount,
    required this.afterDiscount,
    required this.priceBeforeVat,
    required this.vatAmount,
    required this.grandTotal,
    required this.whtAmount,
    required this.netPayable,
    required this.bahtText,
  });
}

class ErpComputedInstallment {
  final int installmentNo;
  final int installmentTotal;
  final String label;
  final double percent;
  final double baseAmount;

  const ErpComputedInstallment({
    required this.installmentNo,
    required this.installmentTotal,
    required this.label,
    required this.percent,
    required this.baseAmount,
  });
}

class ErpPayrollItemTotals {
  final double basePay;
  final double totalAdditions;
  final double grossPay;
  final double totalDeductions;
  final double ssoEmployee;
  final double ssoEmployer;
  final double netPay;

  const ErpPayrollItemTotals({
    required this.basePay,
    required this.totalAdditions,
    required this.grossPay,
    required this.totalDeductions,
    required this.ssoEmployee,
    required this.ssoEmployer,
    required this.netPay,
  });
}

class ErpExpenseTotals {
  final double amountBeforeVat;
  final double vatAmount;
  final double totalAmount;
  final double whtAmount;
  final double netPaid;

  const ErpExpenseTotals({
    required this.amountBeforeVat,
    required this.vatAmount,
    required this.totalAmount,
    required this.whtAmount,
    required this.netPaid,
  });
}
