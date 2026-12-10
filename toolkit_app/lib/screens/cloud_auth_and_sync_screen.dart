import 'package:flutter/material.dart';
import '../data/app_database.dart';
import '../models/erp_models.dart';
import '../services/cloud_sync_service.dart';
import 'theme_tokens.dart';

class CloudAuthAndSyncScreen extends StatefulWidget {
  const CloudAuthAndSyncScreen({super.key});

  @override
  State<CloudAuthAndSyncScreen> createState() => _CloudAuthAndSyncScreenState();
}

class _CloudAuthAndSyncScreenState extends State<CloudAuthAndSyncScreen> {
  final _serverCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  bool _busy = false;
  String? _statusMsg;
  bool _isError = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      final url = await AppDatabase.instance.getCloudServerUrl();
      CloudSession? session;
      try {
        session = await AppDatabase.instance.getCloudSession();
      } catch (_) {
        session = null;
      }
      if (!mounted) return;
      if (_serverCtrl.text.isEmpty) {
        _serverCtrl.text = url;
      }
      if (session != null && _emailCtrl.text.isEmpty) {
        _emailCtrl.text = session.email;
      }
      // Preserve an active in-flight sync UI state (syncing/progressMessage).
      if (!CloudSyncService.instance.state.value.syncing) {
        await CloudSyncService.instance.refreshStateFromLocal();
      }
      if (mounted) setState(() {});
    } catch (_) {}
  }

  @override
  void dispose() {
    _serverCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _doLogin() async {
    if (_busy || CloudSyncService.instance.state.value.syncing) return;
    if (_emailCtrl.text.trim().isEmpty || _passwordCtrl.text.isEmpty) {
      setState(() {
        _statusMsg = 'กรุณากรอกอีเมลและรหัสผ่าน';
        _isError = true;
      });
      return;
    }
    setState(() {
      _busy = true;
      _statusMsg = null;
    });
    try {
      final res = await CloudSyncService.instance.login(
        serverUrl: _serverCtrl.text,
        email: _emailCtrl.text,
        password: _passwordCtrl.text,
      );
      if (!mounted) return;
      setState(() {
        _busy = false;
        _statusMsg = res.message;
        _isError = !res.ok;
        if (res.ok || CloudSyncService.instance.state.value.loggedIn) {
          _passwordCtrl.clear();
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _statusMsg = 'เข้าสู่ระบบไม่สำเร็จ: $e';
        _isError = true;
      });
    }
  }

  Future<void> _doSync() async {
    if (_busy || CloudSyncService.instance.state.value.syncing) return;
    setState(() {
      _busy = true;
      _statusMsg = null;
    });
    try {
      final res = await CloudSyncService.instance.syncNow();
      if (!mounted) return;
      setState(() {
        _busy = false;
        _statusMsg = res.message;
        _isError = !res.ok;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _statusMsg = 'ซิงค์ไม่สำเร็จ: $e';
        _isError = true;
      });
    }
  }

  Future<void> _doLogout() async {
    if (_busy || CloudSyncService.instance.state.value.syncing) return;
    _passwordCtrl.clear();
    setState(() => _busy = true);
    try {
      await CloudSyncService.instance.logout();
      if (!mounted) return;
      _passwordCtrl.clear();
      setState(() {
        _busy = false;
        _statusMsg = 'ออกจากระบบคลาวด์แล้ว — แอปสลับกลับเป็นโหมดช่างหน้างาน (ซ่อนราคาทั้งหมด)';
        _isError = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _statusMsg = 'ออกจากระบบไม่สำเร็จ: $e';
        _isError = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('ซิงค์คลาวด์ & บัญชีออนไลน์')),
      body: ValueListenableBuilder<CloudSyncState>(
        valueListenable: CloudSyncService.instance.state,
        builder: (context, syncState, _) {
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              // Status Hero Card
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: syncState.loggedIn
                      ? const Color(0xFFECFDF5)
                      : (syncState.sessionExpired || syncState.sessionError)
                          ? const Color(0xFFFEF2F2)
                          : Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: syncState.loggedIn
                        ? const Color(0xFF6EE7B7)
                        : (syncState.sessionExpired || syncState.sessionError)
                            ? const Color(0xFFFCA5A5)
                            : ToolkitColors.cardBorder,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          syncState.loggedIn
                              ? Icons.cloud_done_rounded
                              : (syncState.sessionExpired || syncState.sessionError)
                                  ? Icons.lock_clock_rounded
                                  : Icons.cloud_off_rounded,
                          color: syncState.loggedIn
                              ? const Color(0xFF059669)
                              : (syncState.sessionExpired || syncState.sessionError)
                                  ? const Color(0xFFDC2626)
                                  : ToolkitColors.slateMuted,
                          size: 26,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                syncState.loggedIn
                                    ? 'เชื่อมต่อคลาวด์แล้ว (${syncState.userDisplayName ?? ''})'
                                    : syncState.sessionError
                                        ? 'ข้อมูลเซสชันเสียหาย กรุณาเข้าสู่ระบบใหม่'
                                        : syncState.sessionExpired
                                            ? 'เซสชันหมดอายุหรือถูกยกเลิกสิทธิ์'
                                            : 'โหมดช่างหน้างาน (ใช้งานได้ทันทีโดยไม่ต้อง Login)',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 15,
                                  color: ToolkitColors.slateDark,
                                ),
                              ),
                              Text(
                                syncState.loggedIn
                                    ? 'สิทธิ์: ${syncState.userRole} • รอซิงค์ ${syncState.pendingCount} รายการ'
                                    : (syncState.sessionExpired || syncState.sessionError)
                                        ? 'ฟีเจอร์ต้นทุนและสำนักงานถูกล็อกชั่วคราว กรุณาเข้าสู่ระบบใหม่อีกครั้ง'
                                        : 'คำนวณระยะตัด ถอดรายการ และจัดเส้นออฟไลน์ได้ทันที (ซ่อนราคาต้นทุน) • ล็อกอิน OWNER / OFFICE เพื่อเปิดระบบทำราคาและ ERP',
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  color: ToolkitColors.slateMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (syncState.lastSyncedAt != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        'ซิงค์ล่าสุด: ${syncState.lastSyncedAt}',
                        style: const TextStyle(fontSize: 11.5, color: ToolkitColors.slateMuted),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),

              if (_statusMsg != null ||
                  (syncState.lastError != null &&
                      syncState.lastError!.trim().isNotEmpty)) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: (_statusMsg != null ? _isError : true)
                        ? const Color(0xFFFEF2F2)
                        : const Color(0xFFEFF6FF),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: (_statusMsg != null ? _isError : true)
                          ? const Color(0xFFFCA5A5)
                          : const Color(0xFF93C5FD),
                    ),
                  ),
                  child: Text(
                    _statusMsg ?? syncState.lastError!,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: (_statusMsg != null ? _isError : true)
                          ? const Color(0xFFB91C1C)
                          : ToolkitColors.royalBlue,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
              ],

              if (syncState.loggedIn) ...[
                ElevatedButton.icon(
                  onPressed: _busy || syncState.syncing ? null : _doSync,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: ToolkitColors.royalBlue,
                    foregroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(48),
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  icon: _busy || syncState.syncing
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.sync_rounded),
                  label: Text(
                    _busy || syncState.syncing
                        ? (syncState.syncing && syncState.progressMessage != null
                            ? syncState.progressMessage!
                            : 'กำลังซิงค์ข้อมูล...')
                        : 'ซิงค์ข้อมูลกับคลาวด์ทันที (โปรเจกต์ • สูตร • ERP)',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: (_busy || syncState.syncing) ? null : _doLogout,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFFB91C1C),
                    side: const BorderSide(color: Color(0xFFFCA5A5)),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  icon: const Icon(Icons.logout_rounded),
                  label: Text(syncState.syncing ? 'กำลังซิงค์...' : 'ออกจากระบบคลาวด์'),
                ),
              ] else ...[
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: ToolkitColors.cardBorder),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'เข้าสู่ระบบบัญชีบริษัท',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _emailCtrl,
                        keyboardType: TextInputType.emailAddress,
                        decoration: const InputDecoration(
                          labelText: 'อีเมลบัญชีผู้ใช้',
                          hintText: 'admin@akkaraphon.local',
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _passwordCtrl,
                        obscureText: true,
                        decoration: const InputDecoration(
                          labelText: 'รหัสผ่าน',
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _serverCtrl,
                        decoration: const InputDecoration(
                          labelText: 'ที่อยู่เซิร์ฟเวอร์คลาวด์',
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 16),
                      ElevatedButton.icon(
                        onPressed: (_busy || syncState.syncing) ? null : _doLogin,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: ToolkitColors.royalBlue,
                          foregroundColor: Colors.white,
                          minimumSize: const Size.fromHeight(48),
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        icon: (_busy || syncState.syncing)
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                              )
                            : const Icon(Icons.login_rounded),
                        label: const Text(
                          'เข้าสู่ระบบและซิงค์ข้อมูล',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}
