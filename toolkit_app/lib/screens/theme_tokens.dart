import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class ToolkitColors {
  ToolkitColors._();

  static const Color royalBlue = Color(0xFF1D4ED8);
  static const Color royalBlueDark = Color(0xFF1E40AF);
  static const Color deepNavy = Color(0xFF3E5481);
  static const Color slateDark = Color(0xFF0F172A);
  static const Color slateBody = Color(0xFF334155);
  static const Color slateMuted = Color(0xFF64748B);
  static const Color bgScaffold = Color(0xFFF5F7FA);
  static const Color cardBorder = Color(0xFFE2E8F0);
  static const Color softBlueBg = Color(0xFFEFF6FF);
  static const Color vipGoldBg = Color(0xFFFEF3C7);
  static const Color vipGoldBorder = Color(0xFFF59E0B);
  static const Color vipGoldText = Color(0xFFB45309);
  static const Color disabledBg = Color(0xFFF8FAFC);
  static const Color disabledPillBg = Color(0xFFF1F5F9);
  static const Color successGreen = Color(0xFF15803D);
  static const Color lineGreen = Color(0xFF06C755);
  static const Color lineGreenDark = Color(0xFF059669);
}

void showToolkitSnackBar(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: const TextStyle(fontFamily: 'Sarabun', fontSize: 14),
        ),
        behavior: SnackBarBehavior.floating,
        backgroundColor: ToolkitColors.slateDark,
        duration: const Duration(seconds: 2),
      ),
    );
}

/// Immediately copies [shareUrl] to the device Clipboard and presents a clean,
/// responsive confirmation bottom sheet with 1-tap "คัดลอกเฉพาะลิงก์" and
/// "คัดลอกข้อความสรุป + ลิงก์" for pasting directly into LINE or LINE@ chats.
Future<void> copyAndShowShareLinkSheet(
  BuildContext context, {
  required String docTitle,
  required String shareUrl,
  required String shareText,
}) async {
  await Clipboard.setData(ClipboardData(text: shareUrl));
  if (!context.mounted) return;

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (sheetCtx) {
      return SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: ToolkitColors.cardBorder,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: const Color(0xFFECFDF5),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFA7F3D0)),
                    ),
                    child: const Icon(
                      Icons.check_circle_rounded,
                      color: ToolkitColors.lineGreen,
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'คัดลอกลิงก์เรียบร้อยแล้ว!',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: ToolkitColors.slateDark,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          docTitle,
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: ToolkitColors.royalBlue,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('share_sheet_close_btn'),
                    tooltip: 'ปิดหน้าต่าง',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => Navigator.of(sheetCtx).pop(),
                    icon: const Icon(
                      Icons.close_rounded,
                      color: ToolkitColors.slateMuted,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: const Color(0xFFF0FDF4),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFBBF7D0)),
                ),
                child: const Text(
                  'เปิดแชทลูกค้าใน LINE หรือ LINE@ แล้วกดค้างเพื่อ "วาง" (Paste) ส่งได้เลย ลูกค้ากดลิงก์เปิดดูใบเสนอราคา A4 และดาวน์โหลด PDF ได้ทันทีโดยไม่ต้องล็อกอิน',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF166534),
                    height: 1.35,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'ลิงก์ใบเสนอราคาสำหรับส่งลูกค้า:',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: ToolkitColors.slateBody,
                ),
              ),
              const SizedBox(height: 6),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: ToolkitColors.bgScaffold,
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(color: ToolkitColors.cardBorder),
                ),
                child: SelectableText(
                  shareUrl,
                  key: const ValueKey('share_sheet_url_text'),
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: ToolkitColors.slateDark,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  key: const ValueKey('share_sheet_copy_url_btn'),
                  style: FilledButton.styleFrom(
                    backgroundColor: ToolkitColors.lineGreen,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: shareUrl));
                    if (!sheetCtx.mounted) return;
                    Navigator.of(sheetCtx).pop();
                    if (context.mounted) {
                      showToolkitSnackBar(
                        context,
                        'คัดลอกลิงก์แล้ว! นำไปกดวางในแชท LINE หรือ LINE@ ได้เลย',
                      );
                    }
                  },
                  icon: const Icon(Icons.link_rounded, size: 18),
                  label: const Text(
                    'คัดลอกเฉพาะลิงก์ (วางใน LINE / LINE@)',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  key: const ValueKey('share_sheet_copy_summary_btn'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: ToolkitColors.royalBlue,
                    side: BorderSide(
                      color: ToolkitColors.royalBlue.withValues(alpha: 0.45),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  onPressed: () async {
                    final full = shareText.trim().isNotEmpty ? shareText : shareUrl;
                    await Clipboard.setData(ClipboardData(text: full));
                    if (!sheetCtx.mounted) return;
                    Navigator.of(sheetCtx).pop();
                    if (context.mounted) {
                      showToolkitSnackBar(
                        context,
                        'คัดลอกข้อความสรุปพร้อมลิงก์แล้ว! นำไปวางส่งใน LINE / LINE@ ได้เลย',
                      );
                    }
                  },
                  icon: const Icon(Icons.copy_all_rounded, size: 18),
                  label: const Text(
                    'คัดลอกข้อความสรุปยอด + ลิงก์',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

Widget buildStatusBadge(String text, {bool isWarning = false}) {
  final bg = isWarning ? const Color(0xFFFFFBEB) : ToolkitColors.disabledPillBg;
  final fg = isWarning ? const Color(0xFFB45309) : ToolkitColors.slateMuted;
  final bd = isWarning ? const Color(0xFFFDE68A) : ToolkitColors.cardBorder;
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(999),
      border: Border.all(color: bd),
    ),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 11.5,
        fontWeight: FontWeight.w600,
        color: fg,
      ),
    ),
  );
}
