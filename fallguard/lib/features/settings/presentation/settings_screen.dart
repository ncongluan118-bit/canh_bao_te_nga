import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../app/router.dart';
import '../../../app/theme.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/network/server_config_service.dart';
import '../../../shared/widgets/brand_icons.dart';
import '../../alerts/data/mock_alert_repository.dart';
import '../../auth/data/auth_service.dart';

/// Màn hình Cài đặt toàn diện với thông tin tài khoản độc lập
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _alertRepo = MockAlertRepository();
  final _authService = AuthService();

  String _serverUrl = '';
  String _deviceId = '';
  bool _isDemoMode = false;
  bool _invertJoystickY = false;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    final userId = _authService.currentUser?.id ?? 'default';
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _serverUrl = prefs.getString(AppConstants.userKey(userId, AppConstants.keyServerUrl)) ??
          prefs.getString(AppConstants.keyServerUrl) ??
          'https://demo.trycloudflare.com';
      _deviceId = prefs.getString(AppConstants.userKey(userId, AppConstants.keyDeviceId)) ??
          prefs.getString(AppConstants.keyDeviceId) ??
          'demo_device';
      _isDemoMode = prefs.getBool(AppConstants.userKey(userId, AppConstants.keyDemoMode)) ??
          prefs.getBool(AppConstants.keyDemoMode) ??
          true;
      _invertJoystickY = prefs.getBool(AppConstants.userKey(userId, AppConstants.keyInvertJoystickY)) ??
          prefs.getBool(AppConstants.keyInvertJoystickY) ??
          false;
    });
  }

  Future<void> _handleSignOutAccount() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Đăng xuất tài khoản?'),
        content: const Text(
          'Dữ liệu và cấu hình của tài khoản này được lưu riêng biệt. Tài khoản khác khi đăng nhập sẽ không thấy dữ liệu của tài khoản này.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Hủy')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            child: const Text('Đăng xuất'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      await _authService.logout();
      if (mounted) context.go(AppRoutes.login);
    }
  }

  Future<void> _unpairDevice() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hủy ghép nối thiết bị?'),
        content: const Text('Tài khoản này sẽ quay về màn hình kết nối để ghép nối với thiết bị mới.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Hủy')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            child: const Text('Hủy ghép nối'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      await _authService.setCurrentUserConfigured(false);
      if (mounted) context.go(AppRoutes.connection);
    }
  }

  Future<void> _editServerUrlDialog() async {
    final ctrl = TextEditingController(text: _serverUrl);
    final newUrl = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cập nhật Máy chủ AI'),
        content: TextField(
          controller: ctrl,
          decoration: const InputDecoration(
            labelText: 'Server URL',
            hintText: 'http://127.0.0.1:5000',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Hủy')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Kết nối & Lưu'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (newUrl == null || newUrl.isEmpty || !mounted) return;

    try {
      final cams = await ServerConfigService().connectAndSave(
        serverUrl: newUrl,
        deviceId: _deviceId,
      );
      if (mounted) {
        setState(() {
          _serverUrl = newUrl;
          _isDemoMode = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('✅ Đã kết nối máy chủ AI (${cams.length} camera).'),
            backgroundColor: AppColors.safe,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Không kết nối được máy chủ: $e'),
            backgroundColor: AppColors.danger,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = _authService.currentUser;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Cài đặt hệ thống'),
        actions: [
          IconButton(
            icon: const Icon(Icons.logout_rounded),
            tooltip: 'Đăng xuất tài khoản',
            onPressed: _handleSignOutAccount,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 12),
        children: [
          // Thẻ tài khoản đang đăng nhập
          _buildSectionTitle('TÀI KHOẢN ĐANG HOẠT ĐỘNG'),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  Row(
                    children: [
                      _buildUserAvatar(user?.provider),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              user?.displayName ?? 'Chưa đăng nhập',
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              user?.email ?? '',
                              style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                            ),
                            if (user != null &&
                                ((user.phone?.isNotEmpty ?? false) ||
                                    (user.relationship?.isNotEmpty ?? false))) ...[
                              const SizedBox(height: 4),
                              Text(
                                [
                                  if (user.phone != null && user.phone!.isNotEmpty) 'SĐT: ${user.phone}',
                                  if (user.relationship != null && user.relationship!.isNotEmpty) user.relationship!,
                                ].join(' • '),
                                style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                              ),
                            ],
                            if (user != null &&
                                user.patientName != null &&
                                user.patientName!.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                'Người cần theo dõi: ${user.patientName}',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: AppColors.navy,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                            const SizedBox(height: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: AppColors.teal.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                user?.providerTitle ?? 'Chưa xác định',
                                style: const TextStyle(color: AppColors.teal, fontSize: 11, fontWeight: FontWeight.bold),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.danger,
                      side: const BorderSide(color: AppColors.dangerLight),
                      minimumSize: const Size.fromHeight(40),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    onPressed: _handleSignOutAccount,
                    icon: const Icon(Icons.exit_to_app_rounded, size: 18),
                    label: const Text('Đăng xuất / Chuyển tài khoản khác', style: TextStyle(fontWeight: FontWeight.w600)),
                  ),
                ],
              ),
            ),
          ),

          _buildSectionTitle('KẾT NỐI HỆ THỐNG CỦA TÀI KHOẢN NÀY'),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.cloud_outlined, color: AppColors.teal),
                  title: const Text('Máy chủ AI (Server URL)'),
                  subtitle: Text(_serverUrl, style: const TextStyle(fontSize: 12)),
                  trailing: const Icon(Icons.edit_outlined, size: 18),
                  onTap: _editServerUrlDialog,
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.devices_outlined, color: AppColors.cyan),
                  title: const Text('Device ID độc lập'),
                  subtitle: Text(_deviceId, style: const TextStyle(fontSize: 12)),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.link_off_rounded, color: AppColors.yellow),
                  title: const Text('Ghép nối thiết bị khác cho tài khoản này'),
                  onTap: _unpairDevice,
                ),
              ],
            ),
          ),

          _buildSectionTitle('CHẾ ĐỘ DEMO & THỬ NGHIỆM'),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  secondary: const Icon(Icons.play_circle_fill_rounded, color: AppColors.yellow),
                  title: const Text('Chế độ Demo / Mock', style: TextStyle(fontWeight: FontWeight.bold)),
                  subtitle: const Text('Dữ liệu mô phỏng độc lập cho tài khoản này', style: TextStyle(fontSize: 12)),
                  value: _isDemoMode,
                  activeThumbColor: AppColors.yellow,
                  onChanged: (val) async {
                    final messenger = ScaffoldMessenger.of(context);
                    if (val) {
                      await ServerConfigService().enableDemoMode();
                      if (mounted) setState(() => _isDemoMode = true);
                    } else {
                      try {
                        await ServerConfigService().connectAndSave(
                          serverUrl: _serverUrl,
                          deviceId: _deviceId,
                        );
                        if (mounted) setState(() => _isDemoMode = false);
                      } catch (e) {
                        messenger.showSnackBar(
                          SnackBar(
                            content: Text('Chưa kết nối được máy chủ ($_serverUrl): $e'),
                            backgroundColor: AppColors.danger,
                          ),
                        );
                      }
                    }
                  },
                ),
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.danger,
                      minimumSize: const Size.fromHeight(46),
                    ),
                    onPressed: () {
                      _alertRepo.simulateFall();
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('🚨 ĐÃ KÍCH HOẠT GIẢ LẬP TÉ NGÃ! Kiểm tra Banner hoặc mở tab Cảnh báo.'),
                          backgroundColor: AppColors.danger,
                        ),
                      );
                    },
                    icon: const Icon(Icons.warning_amber_rounded),
                    label: const Text('KÍCH HOẠT GIẢ LẬP TÉ NGÃ', style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ),
              ],
            ),
          ),

          _buildSectionTitle('ĐIỀU KHIỂN & CAMERA'),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  secondary: const Icon(Icons.swap_vert_rounded, color: AppColors.teal),
                  title: const Text('Đảo chiều trục Y (Joystick)'),
                  subtitle: const Text('Sử dụng nếu camera lắp đảo ngược trần nhà', style: TextStyle(fontSize: 12)),
                  value: _invertJoystickY,
                  activeThumbColor: AppColors.teal,
                  onChanged: (val) async {
                    final userId = _authService.currentUser?.id ?? 'default';
                    final prefs = await SharedPreferences.getInstance();
                    await prefs.setBool(AppConstants.userKey(userId, AppConstants.keyInvertJoystickY), val);
                    await prefs.setBool(AppConstants.keyInvertJoystickY, val);
                    setState(() => _invertJoystickY = val);
                  },
                ),
              ],
            ),
          ),

          _buildSectionTitle('DANH BẠ KHẨN CẤP (TỐI ĐA 3 NGƯỜI)'),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const CircleAvatar(child: Text('1')),
                  title: const Text('Nguyễn Văn A (Con trai)'),
                  subtitle: const Text('0901234567'),
                  trailing: const Icon(Icons.phone_rounded, color: AppColors.safe),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const CircleAvatar(child: Text('2')),
                  title: const Text('Trần Thị B (Bác sĩ gia đình)'),
                  subtitle: const Text('0912345678'),
                  trailing: const Icon(Icons.phone_rounded, color: AppColors.safe),
                ),
              ],
            ),
          ),

          _buildSectionTitle('THÔNG TIN DỰ ÁN'),
          Card(
            child: Column(
              children: [
                const ListTile(
                  leading: Icon(Icons.school_rounded, color: AppColors.teal),
                  title: Text('Đề tài Khóa luận tốt nghiệp (KLTN)'),
                  subtitle: Text('Trường Đại học Công nghiệp TP.HCM (IUH)\nKhoa Công nghệ Điện tử - Viễn thông', style: TextStyle(fontSize: 12)),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.info_outline_rounded, color: AppColors.textSecondary),
                  title: const Text('Phiên bản ứng dụng'),
                  trailing: Text(AppConstants.appVersion, style: const TextStyle(fontWeight: FontWeight.bold)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildUserAvatar(String? provider) {
    switch (provider) {
      case 'google':
        return const GoogleIcon(size: 46);
      case 'facebook':
        return const FacebookIcon(size: 46);
      case 'guest':
        return Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: AppColors.yellow.withValues(alpha: 0.2),
            shape: BoxShape.circle,
          ),
          child: const Center(child: Icon(Icons.person_outline_rounded, color: AppColors.yellow, size: 26)),
        );
      default:
        return Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: AppColors.teal.withValues(alpha: 0.15),
            shape: BoxShape.circle,
          ),
          child: const Center(child: Icon(Icons.person_rounded, color: AppColors.teal, size: 26)),
        );
    }
  }

  Widget _buildSectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 6),
      child: Text(
        title,
        style: TextStyle(
          color: Theme.of(context).colorScheme.primary,
          fontSize: 12,
          fontWeight: FontWeight.bold,
          letterSpacing: 0.8,
        ),
      ),
    );
  }
}
