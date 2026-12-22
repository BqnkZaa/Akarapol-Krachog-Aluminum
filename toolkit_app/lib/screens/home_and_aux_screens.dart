import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../data/alupro_image_registry.dart';
import '../data/app_database.dart';
import '../data/seed_repository.dart';
import '../engine/pricing_engine.dart';
import '../models/app_models.dart';
import '../services/cloud_sync_service.dart';
import 'alupro_thumbnail_widgets.dart';
import 'catalog_and_input_screens.dart';
import 'cloud_auth_and_sync_screen.dart';
import 'custom_system_studio_screens.dart';
import 'erp_hub_and_sales_screens.dart';
import 'erp_handover_screen.dart';
import 'erp_tools_screen.dart';
import 'projects_and_quotation_screens.dart';
import 'result_and_pricing_screens.dart';
import 'theme_tokens.dart';

bool _isStaffLoggedIn([CloudSyncState? st]) {
  final s = st ?? CloudSyncService.instance.state.value;
  return s.isRestrictedStaff;
}

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: ToolkitColors.bgScaffold,
      body: SafeArea(
        child: Column(
          children: [
            // Top Header
            Container(
              padding: const EdgeInsets.fromLTRB(18, 14, 14, 12),
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(
                  bottom: BorderSide(color: ToolkitColors.cardBorder),
                ),
              ),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(11),
                    child: Image.asset(
                      'assets/images/app_logo_3d.png',
                      width: 42,
                      height: 42,
                      fit: BoxFit.cover,
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              'AP app aluminum profile',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                                height: 1.15,
                                color: ToolkitColors.slateDark,
                              ),
                            ),
                            _VipChip(),
                          ],
                        ),
                        SizedBox(height: 2),
                        Text(
                          'เครื่องมือช่างกระจกและอลูมิเนียม',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: ToolkitColors.slateMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  ValueListenableBuilder<CloudSyncState>(
                    valueListenable: CloudSyncService.instance.state,
                    builder: (context, syncSt, _) => InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const CloudAuthAndSyncScreen(),
                          ),
                        );
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                        decoration: BoxDecoration(
                          color: syncSt.loggedIn
                              ? const Color(0xFFECFDF5)
                              : const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: syncSt.loggedIn
                                ? const Color(0xFF6EE7B7)
                                : ToolkitColors.cardBorder,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              syncSt.syncing
                                  ? Icons.sync_rounded
                                  : syncSt.loggedIn
                                      ? Icons.cloud_done_rounded
                                      : Icons.cloud_off_rounded,
                              size: 15,
                              color: syncSt.loggedIn
                                  ? const Color(0xFF059669)
                                  : ToolkitColors.slateMuted,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              syncSt.syncing
                                  ? 'ซิงค์...'
                                  : syncSt.loggedIn
                                      ? 'ออนไลน์'
                                      : 'คลาวด์',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: syncSt.loggedIn
                                    ? const Color(0xFF065F46)
                                    : ToolkitColors.slateDark,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'การแจ้งเตือน',
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const NotificationsScreen(),
                        ),
                      );
                    },
                    icon: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        const Icon(
                          Icons.notifications_none_rounded,
                          color: ToolkitColors.slateDark,
                          size: 26,
                        ),
                        Positioned(
                          right: 1,
                          top: 1,
                          child: Container(
                            width: 9,
                            height: 9,
                            decoration: BoxDecoration(
                              color: const Color(0xFFEF4444),
                              shape: BoxShape.circle,
                              border: Border.all(color: Colors.white, width: 1.5),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // Scrollable Main Cards
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
                children: [
                  // Hero Blue Card: ระบบคำนวณ
                  InkWell(
                    borderRadius: BorderRadius.circular(18),
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const CategorySelectScreen(),
                        ),
                      );
                    },
                    child: Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [
                            ToolkitColors.royalBlue,
                            ToolkitColors.royalBlueDark,
                          ],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(18),
                        boxShadow: [
                          BoxShadow(
                            color: ToolkitColors.royalBlue.withValues(alpha: 0.22),
                            blurRadius: 14,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(9),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: const Icon(
                                  Icons.straighten_rounded,
                                  color: Colors.white,
                                  size: 24,
                                ),
                              ),
                              const SizedBox(width: 12),
                              const Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'ระบบคำนวณ',
                                      style: TextStyle(
                                        fontSize: 19,
                                        fontWeight: FontWeight.w700,
                                        color: Colors.white,
                                      ),
                                    ),
                                    SizedBox(height: 2),
                                    Text(
                                      'คำนวณสูตรตัดประกอบและถอดของ',
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        color: Color(0xFFDBEAFE),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 16, vertical: 9),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'เริ่มคำนวณ',
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: ToolkitColors.royalBlue,
                                  ),
                                ),
                                SizedBox(width: 6),
                                Icon(
                                  Icons.arrow_forward_rounded,
                                  size: 17,
                                  color: ToolkitColors.royalBlue,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),

                  // 2-Column Row: โปรเจกต์ของฉัน | ความรู้ ทริค & ฮาร์ดแวร์
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: _HomeSquareCard(
                            icon: Icons.folder_copy_outlined,
                            iconColor: ToolkitColors.royalBlue,
                            title: 'โปรเจกต์ของฉัน',
                            subtitle: 'งานที่บันทึกไว้',
                            onTap: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => const MyProjectsScreen(),
                                ),
                              );
                            },
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _HomeSquareCard(
                            icon: Icons.menu_book_rounded,
                            iconColor: const Color(0xFF0D9488),
                            title: 'ความรู้ ทริค & ฮาร์ดแวร์',
                            subtitle: 'เทคนิคสำหรับช่าง',
                            onTap: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => const KnowledgeHubScreen(),
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Phase 2 Online ERP Hub Card (role-aware copy)
                  ValueListenableBuilder<CloudSyncState>(
                    valueListenable: CloudSyncService.instance.state,
                    builder: (context, syncSt, _) {
                      final isStaff = _isStaffLoggedIn(syncSt);
                      return _HomeWideCard(
                        icon: Icons.business_center_rounded,
                        iconColor: const Color(0xFF0F766E),
                        title: isStaff
                            ? 'ซิงค์งานโปรเจกต์ & คลังสต็อกอุปกรณ์'
                            : 'ศูนย์ธุรกิจออนไลน์ ERP (เอกสารขาย • ค่าแรง • 50 ทวิ)',
                        subtitle: isStaff
                            ? 'ส่งงานวัดขนาดเข้าออฟฟิศ • เบิก/คืนอุปกรณ์หน้างานตามโปรเจกต์'
                            : 'QT/BL/TIV/RC แบ่งจ่าย • ค่าแรงช่าง • ใบสั่งซื้อ • ซิงค์กับคอมพิวเตอร์',
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => const ErpHubScreen(),
                            ),
                          );
                        },
                      );
                    },
                  ),
                  const SizedBox(height: 12),

                  // Phase 4 Shop Tool Stock & Tool Checkout Card (1-tap from HomeScreen for both Owner/Office & Technicians)
                  ValueListenableBuilder<CloudSyncState>(
                    valueListenable: CloudSyncService.instance.state,
                    builder: (context, syncSt, _) {
                      final isStaff = _isStaffLoggedIn(syncSt);
                      return _HomeWideCard(
                        key: const ValueKey('home_tools_stock_card'),
                        icon: Icons.handyman_rounded,
                        iconColor: const Color(0xFF4F46E5),
                        title: 'สต๊อกเครื่องมือช่าง & เบิกเครื่องมือใช้',
                        subtitle: isStaff
                            ? 'เช็คเครื่องมือพร้อมเบิก • บันทึกเบิกเครื่องมือไปหน้างาน • คืนเครื่องมือ'
                            : 'ลงทะเบียนเครื่องมือประจำร้าน • บันทึกช่างเบิกใช้หน้างาน • รับคืน/แจ้งซ่อม',
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => const ErpToolsScreen(),
                            ),
                          );
                        },
                      );
                    },
                  ),
                  const SizedBox(height: 12),

                  // Work Handover (HO) Mobile Signing Card (1-tap from HomeScreen for Technicians & Owner/Office)
                  ValueListenableBuilder<CloudSyncState>(
                    valueListenable: CloudSyncService.instance.state,
                    builder: (context, syncSt, _) {
                      final isStaff = _isStaffLoggedIn(syncSt);
                      return _HomeWideCard(
                        key: const ValueKey('home_handover_sign_card'),
                        icon: Icons.assignment_turned_in_rounded,
                        iconColor: const Color(0xFF0E7490),
                        title: 'ใบส่งมอบงาน (เซ็นรับมอบบนมือถือ)',
                        subtitle: isStaff
                            ? 'เปิดดูรายการส่งมอบ • ยื่นให้ลูกค้าและช่างเซ็นบนหน้าจอได้เลย (ไม่แสดงราคา)'
                            : 'ตรวจดูใบส่งมอบงาน (HO) • เซ็นรับมอบงานบนหน้าจอ • พิมพ์ PDF / แชร์ LINE',
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => const ErpHandoverScreen(),
                            ),
                          );
                        },
                      );
                    },
                  ),
                  const SizedBox(height: 12),

                  // Full-width Video Card
                  _HomeWideCard(
                    icon: Icons.play_circle_outline_rounded,
                    iconColor: const Color(0xFFEA580C),
                    title: 'เรียนรู้จากงานจริง (คลิปวิดีโอ)',
                    subtitle: 'วิดีโอสอนเทคนิคประกอบและติดตั้งหน้างาน',
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const VideoEmptyScreen(),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 12),

                  // Full-width VIP Package Card (Hidden in Technician Mode)
                  ValueListenableBuilder<CloudSyncState>(
                    valueListenable: CloudSyncService.instance.state,
                    builder: (context, syncSt, _) {
                      if (_isStaffLoggedIn(syncSt)) {
                        return const SizedBox.shrink();
                      }
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: _HomeWideCard(
                          icon: Icons.workspace_premium_rounded,
                          iconColor: ToolkitColors.vipGoldText,
                          title: 'เติมเงิน / ต่ออายุ VIP',
                          subtitle: 'ตรวจสอบสถานะแพ็กเกจและสิทธิ์การใช้งาน VIP',
                          onTap: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => const MemberPackageScreen(),
                              ),
                            );
                          },
                        ),
                      );
                    },
                  ),

                  // VIP Tools Quick Shortcuts Card (Hidden for logged-in STAFF)
                  ValueListenableBuilder<CloudSyncState>(
                    valueListenable: CloudSyncService.instance.state,
                    builder: (context, syncSt, _) {
                      if (_isStaffLoggedIn(syncSt)) {
                        return const SizedBox.shrink();
                      }
                      return Container(
                        padding: const EdgeInsets.all(15),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: ToolkitColors.cardBorder),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Row(
                              children: [
                                Icon(
                                  Icons.verified_rounded,
                                  size: 18,
                                  color: ToolkitColors.vipGoldText,
                                ),
                                SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    'ตั้งค่าระบบทำราคาและใบเสนอราคา (VIP)',
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w700,
                                      color: ToolkitColors.slateDark,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                _ShortcutChip(
                                  icon: Icons.storefront_outlined,
                                  label: 'ข้อมูลร้านของฉัน',
                                  onTap: () {
                                    Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) => const ShopInfoScreen(),
                                      ),
                                    );
                                  },
                                ),
                                _ShortcutChip(
                                  icon: Icons.price_change_outlined,
                                  label: 'จัดการ/อัปเดตราคา',
                                  onTap: () {
                                    Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) =>
                                            const CustomPriceScreen(),
                                      ),
                                    );
                                  },
                                ),
                                _ShortcutChip(
                                  icon: Icons.handyman_outlined,
                                  label: 'คลังอุปกรณ์ (ชุดท้องตลาด · ALUMET · VVP · RP)',
                                  onTap: () {
                                    Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) =>
                                            const HardwareCatalogScreen(),
                                      ),
                                    );
                                  },
                                ),
                                _ShortcutChip(
                                  icon: Icons.architecture_rounded,
                                  label: 'เพิ่มชุดโปรไฟล์ใหม่',
                                  onTap: () {
                                    Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) =>
                                            const CustomSystemListScreen(),
                                      ),
                                    );
                                  },
                                ),
                                _ShortcutChip(
                                  icon: Icons.handshake_outlined,
                                  label: 'ตัวแทนจำหน่าย ORM',
                                  onTap: () {
                                    Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) =>
                                            const OrmDealersScreen(),
                                      ),
                                    );
                                  },
                                ),
                                _ShortcutChip(
                                  key: const ValueKey(
                                      'home_quick_switch_tech_chip'),
                                  icon: Icons.visibility_off_outlined,
                                  label: 'สลับเป็นโหมดช่าง (ซ่อนราคา)',
                                  onTap: () => _showRoleModeSwitchDialog(
                                    context,
                                    isStaff: false,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),

            // Sticky Bottom Bar: ติดต่อเรา | บัญชีของฉัน
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(top: BorderSide(color: ToolkitColors.cardBorder)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: ToolkitColors.slateBody,
                        side: const BorderSide(color: ToolkitColors.cardBorder),
                        padding: const EdgeInsets.symmetric(vertical: 11),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      onPressed: () => _showContactBottomSheet(context),
                      icon: const Icon(Icons.support_agent_rounded, size: 19),
                      label: const Text(
                        'ติดต่อเรา',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: ToolkitColors.deepNavy,
                        padding: const EdgeInsets.symmetric(vertical: 11),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      onPressed: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const MemberPackageScreen(),
                          ),
                        );
                      },
                      icon: const Icon(Icons.person_outline_rounded, size: 19),
                      label: const Text(
                        'บัญชีของฉัน',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static void _showContactBottomSheet(BuildContext context) {
    final email = SeedRepository.instance.staticContent['supportEmail']
            as String? ??
        'toolkitalutechsupport@gmail.com';
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'ติดต่อทีมงาน Toolkit',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: ToolkitColors.slateDark,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'แจ้งปัญหาการใช้งาน เสนอแนะระบบโปรไฟล์ หรือสอบถามข้อมูลเพิ่มเติม',
              style: TextStyle(fontSize: 13.5, color: ToolkitColors.slateMuted),
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: ToolkitColors.bgScaffold,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: ToolkitColors.cardBorder),
              ),
              child: Row(
                children: [
                  const Icon(Icons.email_outlined,
                      color: ToolkitColors.royalBlue, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      email,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: email));
                      Navigator.pop(ctx);
                      showToolkitSnackBar(context, 'คัดลอกอีเมลแล้ว');
                    },
                    icon: const Icon(Icons.copy_rounded, size: 16),
                    label: const Text('คัดลอก'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> _showRoleModeSwitchDialog(
  BuildContext context, {
  required bool isStaff,
}) async {
  final remembered =
      await AppDatabase.instance.getRememberedCloudCredentials();
  if (!context.mounted) return;
  final hasRemembered = isStaff && remembered != null;

  showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Row(
        children: [
          Icon(
            isStaff
                ? Icons.engineering_outlined
                : Icons.verified_user_outlined,
            color: isStaff
                ? const Color(0xFF047857)
                : ToolkitColors.vipGoldText,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              isStaff
                  ? 'โหมดช่างหน้างาน (ซ่อนราคา)'
                  : 'โหมดเจ้าของร้าน / ออฟฟิศ',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
      content: Text(
        isStaff
            ? (hasRemembered
                ? 'ขณะนี้แอปซ่อนต้นทุน ราคาขาย และใบเสนอราคาทั้งหมด 100% ช่างดูรายการเครื่องมือ ใบเบิกค้าง และลายเซ็นได้ (แต่ไม่สามารถเซ็นในโหมดช่างได้)\n\nเครื่องนี้จดจำบัญชี ${remembered.email} ไว้แล้ว กดปุ่มด้านล่างเพื่อสลับกลับโหมดเจ้าของ/ออฟฟิศได้ทันทีโดยไม่ต้องใส่รหัสใหม่ครับ'
                : 'ขณะนี้แอปซ่อนต้นทุน ราคาขาย และใบเสนอราคาทั้งหมด 100% ช่างสามารถเลือกแบบ กรอกขนาด คำนวณระยะตัด ถอดรายการ จัดเส้น และดูประวัติเบิกเครื่องมือได้ทันทีโดยไม่ต้องล็อกอิน\n\nหากเป็นเจ้าของร้านหรือฝ่ายออฟฟิศ กดปุ่มด้านล่างเพื่อเข้าสู่ระบบเปิดหน้าทำราคาและใบเสนอราคาครับ')
            : 'เครื่องนี้ล็อกอินบัญชีเจ้าของร้าน/ออฟฟิศไว้อยู่ จึงมองเห็นต้นทุน ราคาขาย และใบเสนอราคาครบทั้งหมด\n\n• มือถือช่างที่ติดตั้งแอปใหม่ จะเปิดเป็น "โหมดช่าง (ซ่อนราคา)" อัตโนมัติโดยไม่ต้องล็อกอิน\n• หากต้องการสลับเครื่องนี้เป็นโหมดช่างเพื่อซ่อนราคาทันที กดปุ่มด้านล่างได้เลยครับ (หากเปิดจดจำรหัสผ่านไว้ จะกดสลับกลับมาได้ทันทีไม่ต้องพิมพ์รหัสใหม่)',
        style: const TextStyle(
          fontSize: 13.5,
          height: 1.45,
          color: ToolkitColors.slateBody,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('ปิด'),
        ),
        if (!isStaff || hasRemembered)
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const CloudAuthAndSyncScreen(),
                ),
              );
            },
            child: Text(hasRemembered ? 'เปลี่ยนบัญชี / ลืมรหัส' : 'จัดการบัญชีคลาวด์'),
          ),
        if (hasRemembered)
          FilledButton.icon(
            key: const ValueKey('mode_dialog_quick_relogin_btn'),
            style: FilledButton.styleFrom(
              backgroundColor: ToolkitColors.royalBlue,
            ),
            onPressed: () async {
              Navigator.pop(ctx);
              showToolkitSnackBar(
                context,
                'กำลังสลับกลับโหมดเจ้าของ / ออฟฟิศ...',
              );
              final res =
                  await CloudSyncService.instance.quickReloginRemembered();
              if (context.mounted) {
                showToolkitSnackBar(
                  context,
                  res.ok
                      ? 'สลับกลับโหมดเจ้าของ / ออฟฟิศเรียบร้อยแล้ว'
                      : res.message,
                );
              }
            },
            icon: const Icon(Icons.flash_on_rounded, size: 18),
            label: const Text('สลับกลับโหมดเจ้าของทันที'),
          )
        else
          FilledButton.icon(
            key: ValueKey(
              isStaff
                  ? 'mode_dialog_login_office_btn'
                  : 'mode_dialog_switch_tech_btn',
            ),
            style: FilledButton.styleFrom(
              backgroundColor:
                  isStaff ? ToolkitColors.royalBlue : const Color(0xFF047857),
            ),
            onPressed: () async {
              Navigator.pop(ctx);
              if (isStaff) {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const CloudAuthAndSyncScreen(),
                  ),
                );
              } else {
                await CloudSyncService.instance.logout(
                  forgetRememberedPassword: false,
                );
                if (context.mounted) {
                  showToolkitSnackBar(
                    context,
                    'สลับเป็นโหมดช่างหน้างาน (ซ่อนราคาทั้งหมด) เรียบร้อยแล้ว',
                  );
                }
              }
            },
            icon: Icon(
              isStaff ? Icons.login_rounded : Icons.visibility_off_outlined,
              size: 18,
            ),
            label: Text(
              isStaff
                  ? 'เข้าสู่ระบบเจ้าของ / ออฟฟิศ'
                  : 'สลับเป็นโหมดช่าง (ซ่อนราคาทันที)',
            ),
          ),
      ],
    ),
  );
}

class _VipChip extends StatelessWidget {
  const _VipChip();

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<CloudSyncState>(
      valueListenable: CloudSyncService.instance.state,
      builder: (context, syncSt, _) {
        final isStaff = _isStaffLoggedIn(syncSt);
        return InkWell(
          key: const ValueKey('home_mode_switch_chip'),
          borderRadius: BorderRadius.circular(999),
          onTap: () => _showRoleModeSwitchDialog(context, isStaff: isStaff),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
            decoration: BoxDecoration(
              color: isStaff
                  ? const Color(0xFFECFDF5)
                  : ToolkitColors.vipGoldBg,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: isStaff
                    ? const Color(0xFF6EE7B7)
                    : ToolkitColors.vipGoldBorder,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    isStaff ? 'โหมดช่าง' : 'เจ้าของ/ออฟฟิศ',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: isStaff
                          ? const Color(0xFF047857)
                          : ToolkitColors.vipGoldText,
                    ),
                  ),
                ),
                const SizedBox(width: 3),
                Icon(
                  Icons.swap_horiz_rounded,
                  size: 12.5,
                  color: isStaff
                      ? const Color(0xFF047857)
                      : ToolkitColors.vipGoldText,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _HomeSquareCard extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _HomeSquareCard({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(15),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(15),
          border: Border.all(color: ToolkitColors.cardBorder),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: iconColor.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: iconColor, size: 22),
            ),
            const SizedBox(height: 12),
            Text(
              title,
              style: const TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w700,
                color: ToolkitColors.slateDark,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              subtitle,
              style: const TextStyle(
                fontSize: 12.5,
                color: ToolkitColors.slateMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HomeWideCard extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _HomeWideCard({
    super.key,
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(15),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(15),
          border: Border.all(color: ToolkitColors.cardBorder),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: iconColor.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(icon, color: iconColor, size: 22),
            ),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: ToolkitColors.slateDark,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: ToolkitColors.slateMuted,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(
              Icons.chevron_right_rounded,
              color: ToolkitColors.slateMuted,
            ),
          ],
        ),
      ),
    );
  }
}

class _ShortcutChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _ShortcutChip({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return ActionChip(
      backgroundColor: ToolkitColors.bgScaffold,
      side: const BorderSide(color: ToolkitColors.cardBorder),
      avatar: Icon(icon, size: 16, color: ToolkitColors.royalBlue),
      label: Text(
        label,
        style: const TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          color: ToolkitColors.slateBody,
        ),
      ),
      onPressed: onTap,
    );
  }
}

// =============================================================================
// Notifications Screen (การแจ้งเตือน — Exact 2 Items)
// =============================================================================
class NotificationsScreen extends StatelessWidget {
  const NotificationsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final rawList = (SeedRepository.instance.staticContent['notifications']
            as List<dynamic>? ??
        []);
    return Scaffold(
      appBar: AppBar(title: const Text('การแจ้งเตือน')),
      body: ListView.separated(
        padding: const EdgeInsets.all(16),
        itemCount: rawList.length,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (ctx, idx) {
          final item = rawList[idx] as Map<String, dynamic>;
          final title = item['title'] as String? ?? '';
          final lines = (item['lines'] as List<dynamic>? ?? []).cast<String>();
          final date = item['date'] as String? ?? '';
          return Container(
            padding: const EdgeInsets.all(15),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: ToolkitColors.cardBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: ToolkitColors.slateDark,
                  ),
                ),
                const SizedBox(height: 6),
                ...lines.map(
                  (l) => Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Text(
                      l,
                      style: const TextStyle(
                        fontSize: 13.5,
                        color: ToolkitColors.slateBody,
                      ),
                    ),
                  ),
                ),
                if (date.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    date,
                    style: const TextStyle(
                      fontSize: 12,
                      color: ToolkitColors.slateMuted,
                    ),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

// =============================================================================
// Knowledge Hub -> Trick List & Hardware Empty Screen
// =============================================================================
class KnowledgeHubScreen extends StatelessWidget {
  const KnowledgeHubScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('เลือกหมวดความรู้')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _HomeWideCard(
            icon: Icons.lightbulb_outline_rounded,
            iconColor: ToolkitColors.royalBlue,
            title: 'ทริคสำหรับช่าง',
            subtitle: 'เทคนิคการวัดช่องเปิด เผื่อระยะ และการประกอบติดตั้ง',
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const TrickListScreen()),
              );
            },
          ),
          const SizedBox(height: 12),
          _HomeWideCard(
            icon: Icons.handyman_outlined,
            iconColor: const Color(0xFF0D9488),
            title: 'รู้จักฮาร์ดแวร์ & แคตตาล็อก',
            subtitle: 'คลังอุปกรณ์ ชุดท้องตลาด · ALUMET · VVP · RP (284 รายการ พร้อมรูป)',
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const HardwareCatalogScreen()),
              );
            },
          ),
        ],
      ),
    );
  }
}

class TrickListScreen extends StatelessWidget {
  const TrickListScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final articles = (SeedRepository.instance.staticContent['trickArticles']
            as List<dynamic>? ??
        []);
    return Scaffold(
      appBar: AppBar(title: const Text('คลังความรู้ช่าง')),
      body: ListView.builder(
        padding: const EdgeInsets.all(16),
        itemCount: articles.length,
        itemBuilder: (ctx, i) {
          final a = articles[i] as Map<String, dynamic>;
          return Container(
            margin: const EdgeInsets.only(bottom: 12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: ToolkitColors.cardBorder),
            ),
            child: ExpansionTile(
              initiallyExpanded: true,
              tilePadding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              childrenPadding:
                  const EdgeInsets.fromLTRB(16, 0, 16, 18),
              title: Text(
                a['title'] as String? ?? '',
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: ToolkitColors.slateDark,
                ),
              ),
              subtitle: Text(
                a['subtitle'] as String? ?? '',
                style: const TextStyle(
                  fontSize: 13,
                  color: ToolkitColors.slateMuted,
                ),
              ),
              children: [
                const Divider(),
                const SizedBox(height: 6),
                Text(
                  a['body'] as String? ?? '',
                  style: const TextStyle(
                    fontSize: 13.8,
                    height: 1.55,
                    color: ToolkitColors.slateBody,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class HardwareEmptyScreen extends HardwareCatalogScreen {
  const HardwareEmptyScreen({super.key});
}

class HardwareCatalogScreen extends StatefulWidget {
  final String initialBrand;

  const HardwareCatalogScreen({super.key, this.initialBrand = 'ALUMET'});

  @override
  State<HardwareCatalogScreen> createState() => _HardwareCatalogScreenState();
}

class _HardwareCatalogScreenState extends State<HardwareCatalogScreen> {
  static final NumberFormat _bahtFmt = NumberFormat('#,##0.##', 'en_US');

  final TextEditingController _searchCtrl = TextEditingController();
  late String _selectedBrand; // 'ทั้งหมด' | 'ALUMET' | 'VVP' | 'RP'
  String _selectedSubCat = 'ทั้งหมด';
  Map<String, CustomMaterialRateOverride> _overrides = {};
  bool _loading = true;
  late CloudSyncState _lastSyncState;

  @override
  void initState() {
    super.initState();
    _selectedBrand = widget.initialBrand;
    _lastSyncState = CloudSyncService.instance.state.value;
    CloudSyncService.instance.state.addListener(_onSyncStateChanged);
    _loadOverrides();
  }

  void _onSyncStateChanged() {
    if (!mounted) return;
    final next = CloudSyncService.instance.state.value;
    final prev = _lastSyncState;
    _lastSyncState = next;
    final authOrRoleChanged = prev.loggedIn != next.loggedIn ||
        prev.userRole != next.userRole ||
        prev.sessionExpired != next.sessionExpired ||
        prev.sessionError != next.sessionError ||
        (prev.syncing && !next.syncing);
    if (authOrRoleChanged) {
      _loadOverrides();
    }
  }

  Future<void> _loadOverrides() async {
    final map = _isStaffLoggedIn()
        ? <String, CustomMaterialRateOverride>{}
        : await AppDatabase.instance.getAllCustomMaterialRates();
    if (!mounted) return;
    setState(() {
      _overrides = map;
      _loading = false;
    });
  }

  @override
  void dispose() {
    CloudSyncService.instance.state.removeListener(_onSyncStateChanged);
    _searchCtrl.dispose();
    super.dispose();
  }

  List<MaterialRateItem> _mergedVisibleHardware() {
    return PricingEngine.mergeMaterialRates(
      SeedRepository.instance.visibleHardwareRates,
      _overrides,
      category: 'HARDWARE',
    );
  }

  List<String> _subCategoriesFor(List<MaterialRateItem> all) {
    final set = <String>{};
    for (final h in all) {
      if (_selectedBrand != 'ทั้งหมด' && h.brand != _selectedBrand) continue;
      if (h.subCategory.trim().isNotEmpty) set.add(h.subCategory.trim());
    }
    const preferredOrder = [
      'บานเลื่อน',
      'ประตูบานสวิง',
      'บานเลื่อนรางแขวน',
      'บานกระทุ้ง / บานเปิด',
      'ยางอัดกระจก / ยางขอบบาน',
      'บานเปิด',
      'บานกระทุ้ง',
      'บานเฟี้ยม',
      'สกรู / ทั่วไป',
      'โช้คประตู (บานเปลือย)',
      'ตัวหนีบกระจก (บานเปลือย)',
      'บานพับชาวเวอร์',
      'ตัวหนีบกระจกชาวเวอร์',
      'มือจับ & ตัวยึดกันแกว่ง',
      'ตัวยึดกันแกว่ง & แป๊ป',
      'มือจับประตูห้องน้ำ',
      'กุญแจล็อค & ยางกันน้ำ',
    ];
    final out = <String>['ทั้งหมด'];
    for (final p in preferredOrder) {
      if (set.contains(p)) out.add(p);
    }
    for (final c in set) {
      if (!out.contains(c)) out.add(c);
    }
    return out;
  }

  Future<void> _editPriceDialog(MaterialRateItem item) async {
    if (_isStaffLoggedIn()) {
      showToolkitSnackBar(context, 'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น');
      return;
    }
    final changed = await showDialog<bool>(
      context: context,
      builder: (_) => _HardwarePriceEditDialog(item: item),
    );
    if (changed == true && mounted) {
      await _loadOverrides();
    }
  }

  @override
  Widget build(BuildContext context) {
    final all = _mergedVisibleHardware();
    final mktCount = all.where((e) => e.brand == 'MARKET').length;
    final aluCount = all.where((e) => e.brand == 'ALUMET').length;
    final vvpCount = all.where((e) => e.brand == 'VVP').length;
    final rpCount = all.where((e) => e.brand == 'RP').length;

    final subCats = _subCategoriesFor(all);
    if (!subCats.contains(_selectedSubCat)) {
      _selectedSubCat = 'ทั้งหมด';
    }

    final q = _searchCtrl.text.trim().toLowerCase();
    final filtered = all.where((h) {
      if (_selectedBrand != 'ทั้งหมด' && h.brand != _selectedBrand) {
        return false;
      }
      if (_selectedSubCat != 'ทั้งหมด' && h.subCategory != _selectedSubCat) {
        return false;
      }
      if (q.isEmpty) return true;
      final mktAlias =
          h.brand == 'MARKET' ? 'ชุดท้องตลาด ชุดตลาด market' : '';
      return h.code.toLowerCase().contains(q) ||
          h.name.toLowerCase().contains(q) ||
          h.subCategory.toLowerCase().contains(q) ||
          mktAlias.contains(q) ||
          (h.colorNote?.toLowerCase().contains(q) ?? false);
    }).toList();

    return Scaffold(
      backgroundColor: ToolkitColors.bgScaffold,
      appBar: AppBar(
        title: const Text('คลังอุปกรณ์ & แคตตาล็อก'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: ToolkitColors.softBlueBg,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '${filtered.length} รายการ',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: ToolkitColors.royalBlue,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      body: CustomScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          SliverToBoxAdapter(
            child: Column(
              children: [
                Container(
                  color: Colors.white,
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Brand Selector Strip with official logos
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            _BrandCatalogTab(
                              label: 'ชุดท้องตลาด ($mktCount)',
                              logoAsset: 'assets/brands/cat1_market.png',
                              selected: _selectedBrand == 'MARKET',
                              onTap: () => setState(() {
                                _selectedBrand = 'MARKET';
                                _selectedSubCat = 'ทั้งหมด';
                              }),
                            ),
                            const SizedBox(width: 8),
                            _BrandCatalogTab(
                              label: 'ALUMET ($aluCount)',
                              logoAsset: 'assets/brands/brand_alumet.png',
                              selected: _selectedBrand == 'ALUMET',
                              onTap: () => setState(() {
                                _selectedBrand = 'ALUMET';
                                _selectedSubCat = 'ทั้งหมด';
                              }),
                            ),
                            const SizedBox(width: 8),
                            _BrandCatalogTab(
                              label: 'VVP ($vvpCount)',
                              logoAsset: 'assets/brands/brand_vvp.png',
                              selected: _selectedBrand == 'VVP',
                              onTap: () => setState(() {
                                _selectedBrand = 'VVP';
                                _selectedSubCat = 'ทั้งหมด';
                              }),
                            ),
                            const SizedBox(width: 8),
                            _BrandCatalogTab(
                              label: 'RP Steel Glass ($rpCount)',
                              logoAsset: 'assets/brands/brand_rp_steelglass.png',
                              selected: _selectedBrand == 'RP',
                              onTap: () => setState(() {
                                _selectedBrand = 'RP';
                                _selectedSubCat = 'ทั้งหมด';
                              }),
                            ),
                            const SizedBox(width: 8),
                            _BrandCatalogTab(
                              label: 'ทั้งหมด (${all.length})',
                              selected: _selectedBrand == 'ทั้งหมด',
                              onTap: () => setState(() {
                                _selectedBrand = 'ทั้งหมด';
                                _selectedSubCat = 'ทั้งหมด';
                              }),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        key: const ValueKey('hw_catalog_search'),
                        controller: _searchCtrl,
                        decoration: InputDecoration(
                          hintText: 'ค้นหารหัสหรือชื่ออุปกรณ์ เช่น ชุดท้องตลาด, ยาง #01, ล้อ, มือจับ, AKL, FC 34...',
                          prefixIcon: const Icon(Icons.search_rounded, size: 20),
                          suffixIcon: _searchCtrl.text.isNotEmpty
                              ? IconButton(
                                  onPressed: () {
                                    _searchCtrl.clear();
                                    setState(() {});
                                  },
                                  icon: const Icon(Icons.clear_rounded, size: 18),
                                )
                              : null,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          isDense: true,
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        height: 34,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: subCats.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 6),
                          itemBuilder: (_, idx) {
                            final cat = subCats[idx];
                            final isSel = _selectedSubCat == cat;
                            return ChoiceChip(
                              visualDensity: VisualDensity.compact,
                              label: Text(cat, style: const TextStyle(fontSize: 12)),
                              selected: isSel,
                              selectedColor: ToolkitColors.softBlueBg,
                              onSelected: (_) =>
                                  setState(() => _selectedSubCat = cat),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
              ],
            ),
          ),
          if (_loading)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: Center(child: CircularProgressIndicator()),
            )
          else if (filtered.isEmpty)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Text(
                    'ไม่พบอุปกรณ์ในหมวดที่ค้นหา',
                    style: TextStyle(
                      fontSize: 14,
                      color: ToolkitColors.slateMuted,
                    ),
                  ),
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.all(14),
              sliver: SliverList.separated(
                itemCount: filtered.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (_, i) {
                          final item = filtered[i];
                          final imgPath = AluproImageRegistry.instance
                                  .resolveUserHardwareOverride(
                                code: item.code,
                                name: item.name,
                              ) ??
                              item.imageAssetPath ??
                              AluproImageRegistry.instance.resolveHardwareAsset(
                                code: item.code,
                                name: item.name,
                              );
                          final isStaff = _isStaffLoggedIn();
                          return InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: isStaff
                                ? null
                                : () => _editPriceDialog(item),
                            child: Container(
                              padding: const EdgeInsets.all(11),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(14),
                                border:
                                    Border.all(color: ToolkitColors.cardBorder),
                              ),
                              child: Row(
                                children: [
                                  if (imgPath != null)
                                    AluproThumbnail(
                                      assetPath: imgPath,
                                      width: 64,
                                      height: 56,
                                      zoomTitle:
                                          '${item.code} · ${item.name}',
                                    )
                                  else
                                    Container(
                                      width: 64,
                                      height: 56,
                                      decoration: BoxDecoration(
                                        color: ToolkitColors.softBlueBg,
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: const Icon(
                                        Icons.handyman_outlined,
                                        color: ToolkitColors.royalBlue,
                                      ),
                                    ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Wrap(
                                          spacing: 6,
                                          runSpacing: 3,
                                          crossAxisAlignment:
                                              WrapCrossAlignment.center,
                                          children: [
                                            Text(
                                              item.code,
                                              style: const TextStyle(
                                                fontSize: 13,
                                                fontWeight: FontWeight.w800,
                                                color: ToolkitColors.royalBlue,
                                              ),
                                            ),
                                            if (item.subCategory.isNotEmpty)
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 7,
                                                  vertical: 2,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: item.brand == 'MARKET'
                                                      ? const Color(0xFFFEF3C7)
                                                      : (item.brand == 'VVP'
                                                          ? const Color(
                                                              0xFFE0F2FE)
                                                          : (item.brand == 'RP'
                                                              ? const Color(
                                                                  0xFFF1F5F9)
                                                              : ToolkitColors
                                                                  .softBlueBg)),
                                                  borderRadius:
                                                      BorderRadius.circular(6),
                                                ),
                                                child: Text(
                                                  item.subCategory,
                                                  style: const TextStyle(
                                                    fontSize: 10.5,
                                                    fontWeight: FontWeight.w700,
                                                    color:
                                                        ToolkitColors.slateDark,
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          item.name,
                                          style: const TextStyle(
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w600,
                                            color: ToolkitColors.slateDark,
                                          ),
                                        ),
                                        if (item.colorNote != null &&
                                            item.colorNote!.trim().isNotEmpty)
                                          Text(
                                            'สี/รุ่น: ${item.colorNote}',
                                            style: const TextStyle(
                                              fontSize: 11.5,
                                              color: ToolkitColors.slateMuted,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  if (!isStaff) ...[
                                    const SizedBox(width: 8),
                                    ConstrainedBox(
                                      constraints: const BoxConstraints(maxWidth: 132),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.end,
                                        children: [
                                          Text(
                                            '฿${_bahtFmt.format(item.effectivePrice)}',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 14.5,
                                              fontWeight: FontWeight.w800,
                                              color: ToolkitColors.slateDark,
                                            ),
                                          ),
                                          Text(
                                            'ต่อ ${item.unit}',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 11,
                                              color: ToolkitColors.slateMuted,
                                            ),
                                          ),
                                          if (item.customPrice != null)
                                            const Text(
                                              'ราคาแก้เอง',
                                              style: TextStyle(
                                                fontSize: 10,
                                                fontWeight: FontWeight.w700,
                                                color: ToolkitColors.vipGoldText,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}

class _HardwarePriceEditDialog extends StatefulWidget {
  final MaterialRateItem item;

  const _HardwarePriceEditDialog({required this.item});

  @override
  State<_HardwarePriceEditDialog> createState() =>
      _HardwarePriceEditDialogState();
}

class _HardwarePriceEditDialogState extends State<_HardwarePriceEditDialog> {
  late final TextEditingController _ctrl;
  bool _saving = false;
  String? _errorText;

  String? _customImageUri;
  bool _photoTouched = false;

  @override
  void initState() {
    super.initState();
    _customImageUri = AluproImageRegistry.instance.resolveUserHardwareOverride(
      code: widget.item.code,
      name: widget.item.name,
    );
    _ctrl = TextEditingController(
      text: widget.item.effectivePrice.toStringAsFixed(2),
    );
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<CloudSyncState>(
      valueListenable: CloudSyncService.instance.state,
      builder: (ctx, syncState, _) {
        if (_isStaffLoggedIn(syncState)) {
          return AlertDialog(
            title: const Text('จำกัดสิทธิ์การใช้งาน'),
            content: const Text('เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('ปิด'),
              ),
            ],
          );
        }
        return _buildDialog(ctx);
      },
    );
  }

  Widget _buildDialog(BuildContext context) {
    final item = widget.item;
    final defaultImg = item.imageAssetPath ??
        AluproImageRegistry.instance.resolveDefaultHardwareAsset(
          code: item.code,
          name: item.name,
        );
    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        title: Text(
            item.code.isNotEmpty ? '${item.code} · ${item.brand}' : item.name),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              HardwarePhotoEditorSection(
                currentImagePath: _customImageUri ?? defaultImg,
                defaultImagePath: defaultImg,
                hasCustomPhoto:
                    _customImageUri != null && _customImageUri!.isNotEmpty,
                zoomTitle: item.code.isNotEmpty
                    ? '${item.code} · ${item.name}'
                    : item.name,
                enabled: !_saving,
                onPhotoChanged: (nextUri) {
                  setState(() {
                    _customImageUri = nextUri;
                    _photoTouched = true;
                  });
                },
              ),
              const SizedBox(height: 10),
              Text(
                '${item.name}\nหมวด: ${item.subCategory.isNotEmpty ? item.subCategory : 'อุปกรณ์ทั่วไป'} · หน่วย: ${item.unit}',
                style: const TextStyle(
                    fontSize: 12.5, color: ToolkitColors.slateMuted),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _ctrl,
                enabled: !_saving,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) {
                  if (_errorText != null) {
                    setState(() => _errorText = null);
                  }
                },
                decoration: InputDecoration(
                  labelText: 'ราคาต่อ ${item.unit} (บาท)',
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              if (_errorText != null) ...[
                const SizedBox(height: 8),
                Text(
                  _errorText!,
                  style: const TextStyle(
                    color: Color(0xFFB91C1C),
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: [
          if (item.customPrice != null)
            TextButton(
              onPressed: _saving
                  ? null
                  : () async {
                      if (_isStaffLoggedIn()) {
                        setState(() => _errorText = 'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น');
                        return;
                      }
                      setState(() {
                        _saving = true;
                        _errorText = null;
                      });
                      bool popped = false;
                      try {
                        await AppDatabase.instance
                            .deleteCustomMaterialRate(item.rateKey);
                        if (context.mounted &&
                            ModalRoute.of(context)?.isCurrent == true) {
                          popped = true;
                          Navigator.pop(context, true);
                        }
                      } catch (e) {
                        if (context.mounted) {
                          final msg = 'คืนค่าราคาตั้งต้นไม่สำเร็จ: $e';
                          setState(() => _errorText = msg);
                          if (ScaffoldMessenger.maybeOf(context) != null) {
                            showToolkitSnackBar(context, msg);
                          }
                        }
                      } finally {
                        if (mounted && !popped) {
                          setState(() => _saving = false);
                        }
                      }
                    },
              child: const Text('คืนค่าราคาตั้งต้น'),
            ),
          TextButton(
            onPressed: _saving ? null : () => Navigator.pop(context, false),
            child: const Text('ยกเลิก'),
          ),
          FilledButton(
            onPressed: _saving
                ? null
                : () async {
                    if (_isStaffLoggedIn()) {
                      setState(() => _errorText = 'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น');
                      return;
                    }
                    final val = double.tryParse(
                      _ctrl.text.replaceAll(',', '').trim(),
                    );
                    if (val == null || !val.isFinite || val <= 0 || val > 1e12) {
                      setState(() {
                        _errorText = 'กรุณากรอกราคาเป็นตัวเลขที่มากกว่า 0 และไม่เกินขอบเขต';
                      });
                      return;
                    }
                    setState(() {
                      _saving = true;
                      _errorText = null;
                    });
                    bool popped = false;
                    try {
                      if (_photoTouched) {
                        await AppDatabase.instance.saveCustomHardwarePhoto(
                          code: item.code,
                          name: item.name,
                          imageDataUri: _customImageUri,
                        );
                      }
                      final priceChanged =
                          (val - item.effectivePrice).abs() > 1e-6;
                      if (!_photoTouched ||
                          priceChanged ||
                          item.customPrice != null) {
                        await AppDatabase.instance.upsertCustomMaterialRate(
                          CustomMaterialRateOverride(
                            rateKey: item.rateKey,
                            category: 'HARDWARE',
                            code: item.code,
                            name: item.name,
                            unit: item.unit,
                            price: val,
                          ),
                        );
                      }
                      if (CloudSyncService.instance.state.value.loggedIn) {
                        CloudSyncService.instance.syncNow();
                      }
                      if (context.mounted &&
                          ModalRoute.of(context)?.isCurrent == true) {
                        popped = true;
                        Navigator.pop(context, true);
                      }
                    } catch (e) {
                      if (context.mounted) {
                        final msg = 'บันทึกข้อมูลไม่สำเร็จ: $e';
                        setState(() => _errorText = msg);
                        if (ScaffoldMessenger.maybeOf(context) != null) {
                          showToolkitSnackBar(context, msg);
                        }
                      }
                    } finally {
                      if (mounted && !popped) {
                        setState(() => _saving = false);
                      }
                    }
                  },
            child: Text(_saving ? 'กำลังบันทึก...' : 'บันทึก'),
          ),
        ],
      ),
    );
  }
}

class _BrandCatalogTab extends StatelessWidget {
  final String label;
  final String? logoAsset;
  final bool selected;
  final VoidCallback onTap;

  const _BrandCatalogTab({
    required this.label,
    this.logoAsset,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? ToolkitColors.softBlueBg : Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected
                ? ToolkitColors.royalBlue
                : ToolkitColors.cardBorder,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (logoAsset != null) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(5),
                child: Image.asset(
                  logoAsset!,
                  width: 24,
                  height: 20,
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              ),
              const SizedBox(width: 6),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: selected
                    ? ToolkitColors.royalBlue
                    : ToolkitColors.slateDark,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class VideoEmptyScreen extends StatelessWidget {
  const VideoEmptyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('วิดีโอเทคนิคช่าง')),
      body: const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.ondemand_video_rounded,
                size: 52, color: ToolkitColors.slateMuted),
            SizedBox(height: 12),
            Text(
              'ยังไม่มีวิดีโอที่เผยแพร่',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: ToolkitColors.slateMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// =============================================================================
// Member & VIP Package Screen (สมาชิกและแพ็กเกจ — Active Offline VIP)
// =============================================================================
class MemberPackageScreen extends StatelessWidget {
  const MemberPackageScreen({super.key});

  @override
  Widget build(BuildContext context) {
    const vipFeatures = [
      'ปลดล็อกระบบคำนวณครบทุกหมวดหมู่ (ชุดตลาด / ชุดพัฒนา / ชุดยูโร / บานเฟี้ยม / บานเปลือย)',
      'กรอกขนาดหลายชุดพร้อมกันในครั้งเดียว (+ เพิ่มขนาดอื่น และช่องแสงซ้าย/ขวา/บน)',
      'ระบบจัดเส้นอัตโนมัติ (1D Bin-Packing) คำนวณเศษคงเหลือและใบเลื่อย 4 มม.',
      'ระบบทำราคาอลูมิเนียมพร้อมฐานข้อมูลราคาวัสดุคลาวด์ และตั้งราคาเองได้',
      'บันทึกแฟ้มงานในโปรเจกต์ของฉัน จัดเส้นรวมทั้งโครงการ และส่งออก PDF 4 หมวด',
      'เชื่อมระบบ Online ERP (QT / BL / TIV / RC / PO / คลังสต็อก / ค่าแรง / 50 ทวิ)',
      'ทำงานแบบ Offline 100% บนอุปกรณ์ และซิงค์ข้อมูลหลายเครื่องกับคอมพิวเตอร์',
    ];
    const staffFeatures = [
      'ใช้งานหน้างานได้ทันทีโดยไม่ต้อง Login และทำงานแบบ Offline 100%',
      'เลือกแบบบานครบทั้ง 700 แบบ ทุกหมวดหมู่ (ชุดตลาด / พัฒนา / ยูโร / เฟี้ยม / เปลือย)',
      'กรอกขนาดหน้างาน (มม.) พร้อมช่องแสง คำนวณระยะตัด ถอดรายการวัสดุ และจัดเส้น 6.4 ม.',
      'บันทึกแฟ้มงานในโปรเจกต์ของฉัน และส่งออกใบตัด PDF สำหรับช่าง (ซ่อนราคาทั้งหมด 100%)',
      'ล็อกอินบัญชีช่าง (STAFF) เพื่อซิงค์ส่งงานเข้าออฟฟิศ หรือเบิก/คืนอุปกรณ์คลังสต็อก',
      'สำหรับเจ้าของกิจการ (OWNER) หรือออฟฟิศ (OFFICE): เข้าสู่ระบบเพื่อเปิดหน้าทำราคาและ ERP',
    ];

    return ValueListenableBuilder<CloudSyncState>(
      valueListenable: CloudSyncService.instance.state,
      builder: (context, syncSt, _) {
        final isStaff = _isStaffLoggedIn(syncSt);
        final features = isStaff ? staffFeatures : vipFeatures;
        return Scaffold(
          appBar: AppBar(title: const Text('บัญชีและสิทธิ์การใช้งาน')),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: isStaff
                        ? const [Color(0xFF065F46), Color(0xFF047857)]
                        : const [Color(0xFF1E293B), Color(0xFF334155)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          isStaff
                              ? Icons.engineering_rounded
                              : Icons.workspace_premium_rounded,
                          color: isStaff
                              ? const Color(0xFFA7F3D0)
                              : const Color(0xFFFBBF24),
                          size: 28,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            isStaff
                                ? (syncSt.loggedIn
                                    ? 'โหมดช่างหน้างาน (${syncSt.userDisplayName ?? 'STAFF'})'
                                    : 'โหมดปัจจุบัน: โหมดช่างหน้างาน (ซ่อนราคา)')
                                : 'สิทธิ์ปัจจุบัน: ${syncSt.userRole ?? 'VIP'} (${syncSt.userDisplayName ?? 'เต็มสิทธิ์'})',
                            style: const TextStyle(
                              fontSize: 17.5,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      isStaff
                          ? 'คำนวณระยะตัด ถอดรายการ และจัดเส้นหน้างานได้ครบ 100% โดยไม่แสดงราคาต้นทุน'
                          : 'อัครพลกระจกอลูมิเนียม · เปิดใช้งานสิทธิ์ทำราคา ใบเสนอราคา และ Online ERP ครบทุกฟีเจอร์',
                      style: const TextStyle(
                        fontSize: 13.5,
                        color: Color(0xFFE2E8F0),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: ToolkitColors.royalBlue,
                  minimumSize: const Size.fromHeight(48),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const CloudAuthAndSyncScreen(),
                    ),
                  );
                },
                icon: Icon(
                  syncSt.loggedIn ? Icons.cloud_sync_rounded : Icons.login_rounded,
                ),
                label: Text(
                  syncSt.loggedIn
                      ? 'จัดการบัญชีคลาวด์ / ซิงค์ข้อมูล / สลับบัญชี'
                      : 'เข้าสู่ระบบ (สำหรับเจ้าของร้าน / ออฟฟิศ หรือซิงค์งาน)',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: ToolkitColors.cardBorder),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isStaff
                          ? 'ขอบเขตการใช้งานโหมดช่างหน้างาน'
                          : 'ขอบเขตสิทธิ์การใช้งานเจ้าของกิจการ / ออฟฟิศ',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: ToolkitColors.slateDark,
                      ),
                    ),
                    const SizedBox(height: 12),
                    ...features.map(
                      (f) => Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(Icons.check_circle_rounded,
                                size: 18, color: ToolkitColors.successGreen),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                f,
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  color: ToolkitColors.slateBody,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
