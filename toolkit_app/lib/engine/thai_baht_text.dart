class ThaiBahtText {
  ThaiBahtText._();

  static const List<String> _digits = [
    'ศูนย์',
    'หนึ่ง',
    'สอง',
    'สาม',
    'สี่',
    'ห้า',
    'หก',
    'เจ็ด',
    'แปด',
    'เก้า',
  ];

  static const List<String> _units = [
    '',
    'สิบ',
    'ร้อย',
    'พัน',
    'หมื่น',
    'แสน',
  ];

  /// Converts a Baht amount into standard Thai accounting words,
  /// matching Web `src/lib/erp-calc.ts` `thaiBahtText()`:
  /// - `13800.00` -> `หนึ่งหมื่นสามพันแปดร้อยบาทถ้วน`
  /// - `13899.30` -> `หนึ่งหมื่นสามพันแปดร้อยเก้าสิบเก้าบาทสามสิบสตางค์`
  /// - `0.50` -> `ห้าสิบสตางค์`
  /// - `-100.00` -> `ลบหนึ่งร้อยบาทถ้วน`
  static const double maxSafeAmount = 9e13;

  static String convert(double amount) {
    if (!amount.isFinite) {
      return 'ศูนย์บาทถ้วน';
    }
    final scaled = amount * 100.0;
    if (!scaled.isFinite || amount.abs() >= maxSafeAmount) {
      return 'ศูนย์บาทถ้วน';
    }

    final totalSatangSigned = scaled.round();
    if (totalSatangSigned == 0) {
      return 'ศูนย์บาทถ้วน';
    }

    final isNegative = totalSatangSigned < 0;
    final totalSatang = totalSatangSigned.abs();
    final baht = totalSatang ~/ 100;
    final satang = totalSatang % 100;

    final buf = StringBuffer();
    if (baht > 0) {
      buf.write('${_readInteger(baht)}บาท');
    }
    if (satang == 0) {
      buf.write('ถ้วน');
    } else {
      buf.write('${_readInteger(satang)}สตางค์');
    }
    final text = buf.toString();
    return isNegative ? 'ลบ$text' : text;
  }

  static String _readInteger(int number) {
    if (number <= 0) return 'ศูนย์';
    final s = number.toString();
    final len = s.length;
    final buf = StringBuffer();

    for (int i = 0; i < len; i++) {
      final d = s.codeUnitAt(i) - 48;
      if (d < 0 || d > 9) continue;
      final posFromRight = len - 1 - i;
      final modPos = posFromRight % 6;

      if (d != 0) {
        if (modPos == 1 && d == 1) {
          // 10 -> สิบ (not หนึ่งสิบ)
        } else if (modPos == 1 && d == 2) {
          buf.write('ยี่');
        } else if (modPos == 0 && d == 1 && i > 0) {
          // Check if any higher digit in the current 6-digit million-group is non-zero
          bool hasHigherInGroup = false;
          for (int k = 1; k <= 5 && (i - k) >= 0; k++) {
            if (s.codeUnitAt(i - k) != 48) {
              hasHigherInGroup = true;
              break;
            }
          }
          buf.write(hasHigherInGroup ? 'เอ็ด' : 'หนึ่ง');
        } else {
          buf.write(_digits[d]);
        }
        buf.write(_units[modPos]);
      }

      if (posFromRight > 0 && modPos == 0) {
        buf.write('ล้าน');
      }
    }

    return buf.toString();
  }
}
