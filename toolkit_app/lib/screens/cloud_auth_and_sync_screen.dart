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
  bool _rememberPassword = true;
  bool _obscurePassword = true;
  ({
    String serverUrl,
    String email,
    String password,
    String displayName,
    String role,
  })? _remembered;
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
      final savedCreds =
          await AppDatabase.instance.getRememberedCloudCredentials();
      if (!mounted) return;
      _remembered = savedCreds;
      if (_serverCtrl.text.isEmpty) {
        _serverCtrl.text = savedCreds?.serverUrl ?? url;
      }
      if (session != null && _emailCtrl.text.isEmpty) {
        _emailCtrl.text = session.email;
      } else if (savedCreds != null) {
        if (_emailCtrl.text.isEmpty) _emailCtrl.text = savedCreds.email;
        if (_passwordCtrl.text.isEmpty) _passwordCtrl.text = savedCreds.password;
        _rememberPassword = true;
      }
      setState(() {});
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
        rememberPassword: _rememberPassword,
      );
      final savedCreds =
          await AppDatabase.instance.getRememberedCloudCredentials();
      if (!mounted) return;
      setState(() {
        _busy = false;
        _remembered = savedCreds;
        _statusMsg = res.message;
        _isError = !res.ok;
        if ((res.ok || CloudSyncService.instance.state.value.loggedIn) &&
            !_rememberPassword) {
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

  Future<void> _doQuickRelogin() async {
    if (_busy || CloudSyncService.instance.state.value.syncing) return;
    setState(() {
      _busy = true;
      _statusMsg = null;
    });
    try {
      final res = await CloudSyncService.instance.quickReloginRemembered();
      final savedCreds =
          await AppDatabase.instance.getRememberedCloudCredentials();
      if (!mounted) return;
      setState(() {
        _busy = false;
        _remembered = savedCreds;
        _statusMsg = res.message;
        _isError = !res.ok;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _statusMsg = 'เข้าสู่ระบบด่วนไม่สำเร็จ: $e';
        _isError = true;
      });
    }
  }

  Future<void> _doForgetSavedCreds() async {
    await AppDatabase.instance.clearRememberedCloudCredentials();
    if (!mounted) return;
    setState(() {
      _remembered = null;
      _passwordCtrl.clear();
      _statusMsg = 'ลบรหัสผ่านที่จดจำไว้ในเครื่องนี้เรียบร้อยแล้ว';
      _isError = false;
    });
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

  Future<void> _doLogout({required bool forgetPassword}) async {
    if (_busy || CloudSyncService.instance.state.value.syncing) return;
    if (forgetPassword) _passwordCtrl.clear();
    setState(() => _busy = true);
    try {
      await CloudSyncService.instance.logout(
        forgetRememberedPassword: forgetPassword,
      );
      final savedCreds =
          await AppDatabase.instance.getRememberedCloudCredentials();
      if (!mounted) return;
      _remembered = savedCreds;
      if (forgetPassword) {
        _passwordCtrl.clear();
      } else if (savedCreds != null) {
        _emailCtrl.text = savedCreds.email;
        _passwordCtrl.text = savedCreds.password;
        _serverCtrl.text = savedCreds.serverUrl;
      }
      setState(() {
        _busy = false;
        _statusMsg = forgetPassword
            ? 'ออกจากระบบและลืมรหัสผ่านแล้ว — แอปสลับเป็นโหมดช่างหน้างาน (ซ่อนราคาทั้งหมด)'
            : 'สลับเป็นโหมดช่างหน้างานแล้ว (ซ่อนราคาทั้งหมด • จดจำรหัสไว้ กดสลับกลับได้ทันที)';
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
                                        : 'คำนวณระยะตัด ถอดรายการ จัดเส้น และดูใบเบิกเครื่องมือได้ทันที (ซ่อนราคาต้นทุน) • ล็อกอิน OWNER / OFFICE เพื่อเปิดระบบทำราคาและ ERP',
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
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: ToolkitColors.slateMuted,
                        ),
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
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: _busy || syncState.syncing
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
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
                  key: const ValueKey('cloud_switch_tech_keep_pw_btn'),
                  onPressed: (_busy || syncState.syncing)
                      ? null
                      : () => _doLogout(forgetPassword: false),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF047857),
                    side: const BorderSide(color: Color(0xFF6EE7B7)),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  icon: const Icon(Icons.engineering_outlined),
                  label: Text(
                    syncState.syncing
                        ? 'กำลังซิงค์...'
                        : (_remembered != null
                            ? 'สลับเป็นโหมดช่างหน้างาน (จำรหัสไว้ ไม่ต้องกรอกใหม่)'
                            : 'สลับเป็นโหมดช่างหน้างาน (ซ่อนราคาทั้งหมด)'),
                  ),
                ),
                const SizedBox(height: 8),
                TextButton.icon(
                  key: const ValueKey('cloud_logout_forget_pw_btn'),
                  onPressed: (_busy || syncState.syncing)
                      ? null
                      : () => _doLogout(forgetPassword: true),
                  style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFFB91C1C),
                  ),
                  icon: const Icon(Icons.logout_rounded, size: 18),
                  label: const Text('ออกจากระบบและลืมรหัสผ่านในเครื่องนี้'),
                ),
              ] else ...[
                if (_remembered != null) ...[
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEFF6FF),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0xFF93C5FD)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            const Icon(
                              Icons.key_rounded,
                              color: ToolkitColors.royalBlue,
                              size: 20,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'บัญชีที่จดจำไว้ในเครื่องนี้',
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w800,
                                      color: ToolkitColors.slateDark,
                                    ),
                                  ),
                                  Text(
                                    _remembered!.displayName.isNotEmpty
                                        ? '${_remembered!.displayName} (${_remembered!.email})'
                                        : _remembered!.email,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: ToolkitColors.slateMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        FilledButton.icon(
                          key: const ValueKey('cloud_quick_relogin_btn'),
                          onPressed: (_busy || syncState.syncing)
                              ? null
                              : _doQuickRelogin,
                          style: FilledButton.styleFrom(
                            backgroundColor: ToolkitColors.royalBlue,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(11),
                            ),
                          ),
                          icon: (_busy || syncState.syncing)
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.flash_on_rounded, size: 19),
                          label: const Text(
                            'สลับกลับโหมดเจ้าของ / ออฟฟิศทันที (ไม่ต้องใส่รหัสใหม่)',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton(
                            key: const ValueKey('cloud_forget_saved_creds_btn'),
                            onPressed: _busy ? null : _doForgetSavedCreds,
                            style: TextButton.styleFrom(
                              foregroundColor: const Color(0xFFB91C1C),
                              visualDensity: VisualDensity.compact,
                            ),
                            child: const Text(
                              'ลืมรหัสผ่านที่จำไว้',
                              style: TextStyle(fontSize: 12),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                ],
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
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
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
                        obscureText: _obscurePassword,
                        decoration: InputDecoration(
                          labelText: 'รหัสผ่าน',
                          border: const OutlineInputBorder(),
                          suffixIcon: IconButton(
                            tooltip: _obscurePassword
                                ? 'แสดงรหัสผ่าน'
                                : 'ซ่อนรหัสผ่าน',
                            onPressed: () => setState(
                              () => _obscurePassword = !_obscurePassword,
                            ),
                            icon: Icon(
                              _obscurePassword
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      CheckboxListTile(
                        key: const ValueKey('cloud_remember_password_checkbox'),
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        dense: true,
                        value: _rememberPassword,
                        title: const Text(
                          'จดจำรหัสผ่านในเครื่องนี้',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: ToolkitColors.slateDark,
                          ),
                        ),
                        subtitle: const Text(
                          'สลับโหมดช่าง ↔ เจ้าของ/ออฟฟิศได้ทันทีโดยไม่ต้องพิมพ์รหัสใหม่',
                          style: TextStyle(fontSize: 11.5),
                        ),
                        onChanged: (v) =>
                            setState(() => _rememberPassword = v ?? true),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: _serverCtrl,
                        decoration: const InputDecoration(
                          labelText: 'ที่อยู่เซิร์ฟเวอร์คลาวด์',
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 16),
                      ElevatedButton.icon(
                        onPressed:
                            (_busy || syncState.syncing) ? null : _doLogin,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: ToolkitColors.royalBlue,
                          foregroundColor: Colors.white,
                          minimumSize: const Size.fromHeight(48),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        icon: (_busy || syncState.syncing)
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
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
