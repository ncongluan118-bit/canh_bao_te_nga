import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../app/router.dart';
import '../../../app/theme.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/network/server_config_service.dart';
import '../../auth/data/auth_service.dart';
import 'qr_scanner_dialog.dart';

/// Màn hình Kết nối hệ thống bằng Device ID & Server URL
class ConnectionScreen extends StatefulWidget {
  const ConnectionScreen({super.key});

  @override
  State<ConnectionScreen> createState() => _ConnectionScreenState();
}

class _ConnectionScreenState extends State<ConnectionScreen> {
  final _formKey = GlobalKey<FormState>();
  final _authService = AuthService();
  final _deviceIdController = TextEditingController(text: 'home_canh_bao_te_nga_01');
  final _pairingCodeController = TextEditingController(text: '123456');
  final _serverUrlController = TextEditingController(text: 'http://127.0.0.1:5000');
  final _apiKeyController = TextEditingController();

  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    _loadSavedUserConfig();
  }

  Future<void> _loadSavedUserConfig() async {
    final userId = _authService.currentUser?.id;
    if (userId == null) return;
    final prefs = await SharedPreferences.getInstance();
    final savedUrl = prefs.getString(AppConstants.userKey(userId, AppConstants.keyServerUrl));
    final savedDevice = prefs.getString(AppConstants.userKey(userId, AppConstants.keyDeviceId));
    final savedPairing = prefs.getString(AppConstants.userKey(userId, AppConstants.keyPairingCode));
    final savedKey = prefs.getString(AppConstants.userKey(userId, AppConstants.keyApiKey));

    if (!mounted) return;
    setState(() {
      if (savedUrl != null && savedUrl.isNotEmpty) _serverUrlController.text = savedUrl;
      if (savedDevice != null && savedDevice.isNotEmpty) _deviceIdController.text = savedDevice;
      if (savedPairing != null && savedPairing.isNotEmpty) _pairingCodeController.text = savedPairing;
      if (savedKey != null && savedKey.isNotEmpty) _apiKeyController.text = savedKey;
    });
  }

  @override
  void dispose() {
    _deviceIdController.dispose();
    _pairingCodeController.dispose();
    _serverUrlController.dispose();
    _apiKeyController.dispose();
    super.dispose();
  }

  Future<void> _handleConnect() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isLoading = true);

    try {
      final cameras = await ServerConfigService().connectAndSave(
        serverUrl: _serverUrlController.text,
        deviceId: _deviceIdController.text,
        pairingCode: _pairingCodeController.text,
        apiKey: _apiKeyController.text,
      );
      await _authService.setCurrentUserConfigured(true);

      if (mounted) {
        setState(() => _isLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('✅ Đã kết nối máy chủ AI (${cameras.length} camera).'),
            backgroundColor: AppColors.safe,
          ),
        );
        context.go(AppRoutes.home);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Không kết nối được máy chủ AI: $e'),
            backgroundColor: AppColors.danger,
          ),
        );
      }
    }
  }

  Future<void> _handleEnterDemoMode() async {
    final userId = _authService.currentUser?.id ?? 'default';
    final prefs = await SharedPreferences.getInstance();

    await ServerConfigService().enableDemoMode();
    await prefs.setString(AppConstants.userKey(userId, AppConstants.keyDeviceId), 'demo_device');
    await prefs.setString(AppConstants.userKey(userId, AppConstants.keyServerUrl), 'https://demo.trycloudflare.com');

    await prefs.setString(AppConstants.keyDeviceId, 'demo_device');
    await prefs.setString(AppConstants.keyServerUrl, 'https://demo.trycloudflare.com');
    await _authService.setCurrentUserConfigured(true);

    if (mounted) {
      context.go(AppRoutes.home);
    }
  }

  Future<void> _handleSwitchAccount() async {
    await _authService.logout();
    if (mounted) context.go(AppRoutes.login);
  }

  Future<void> _handleScanQr() async {
    final result = await Navigator.of(context).push<QrConfigResult>(
      MaterialPageRoute(
        builder: (ctx) => const QrScannerDialog(),
      ),
    );

    if (result != null && mounted) {
      setState(() {
        _deviceIdController.text = result.deviceId;
        _pairingCodeController.text = result.pairingCode;
        _serverUrlController.text = result.serverUrl;
        if (result.apiKey != null && result.apiKey!.isNotEmpty) {
          _apiKeyController.text = result.apiKey!;
        }
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('✅ Đã nhận diện mã QR thiết bị: ${result.deviceId}'),
          backgroundColor: AppColors.safe,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.navy,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Thanh thông tin tài khoản hiện tại & Nút đổi tài khoản
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.white12),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.account_circle_outlined, color: AppColors.cyan, size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _authService.currentUser?.displayName ?? 'Chưa đăng nhập',
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 13),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      TextButton(
                        onPressed: _handleSwitchAccount,
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          foregroundColor: AppColors.cyan,
                        ),
                        child: const Text('Đổi tài khoản', style: TextStyle(fontSize: 12)),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Center(
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppColors.teal.withValues(alpha: 0.15),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.settings_input_antenna_rounded,
                      size: 42,
                      color: AppColors.cyan,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                const Text(
                  'Kết nối hệ thống',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Nhập thông tin máy chủ AI và camera tại nhà',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white70, fontSize: 13),
                ),
                const SizedBox(height: 24),

                TextFormField(
                  controller: _deviceIdController,
                  style: const TextStyle(color: Colors.white),
                  decoration: const InputDecoration(
                    labelText: 'Device ID',
                    prefixIcon: Icon(Icons.devices_other_rounded, color: AppColors.cyan),
                    fillColor: Color(0xFF142738),
                  ),
                  validator: (v) => (v == null || v.trim().isEmpty) ? 'Vui lòng nhập Device ID' : null,
                ),
                const SizedBox(height: 14),

                TextFormField(
                  controller: _pairingCodeController,
                  style: const TextStyle(color: Colors.white),
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Mã ghép nối (Pairing Code)',
                    prefixIcon: Icon(Icons.pin_rounded, color: AppColors.cyan),
                    fillColor: Color(0xFF142738),
                  ),
                  validator: (v) => (v == null || v.trim().isEmpty) ? 'Vui lòng nhập mã ghép nối' : null,
                ),
                const SizedBox(height: 14),

                TextFormField(
                  controller: _serverUrlController,
                  style: const TextStyle(color: Colors.white),
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(
                    labelText: 'Địa chỉ máy chủ AI (Server URL)',
                    hintText: 'https://xxxx.trycloudflare.com',
                    prefixIcon: Icon(Icons.cloud_sync_rounded, color: AppColors.cyan),
                    fillColor: Color(0xFF142738),
                  ),
                  validator: (v) {
                    if (v == null || v.trim().isEmpty) return 'Vui lòng nhập Server URL';
                    if (!v.startsWith('https://') && !v.startsWith('http://192.168.')) {
                      return 'Chỉ chấp nhận https:// hoặc http:// mạng nội bộ (192.168.x.x)';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 14),

                TextFormField(
                  controller: _apiKeyController,
                  style: const TextStyle(color: Colors.white),
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Mật khẩu Server',
                    prefixIcon: Icon(Icons.key_rounded, color: AppColors.cyan),
                    fillColor: Color(0xFF142738),
                  ),
                  validator: (v) => (v == null || v.isEmpty) ? 'Nhập mật khẩu Server (SERVER_PASSWORD)' : null,
                ),
                const SizedBox(height: 18),

                OutlinedButton.icon(
                  onPressed: _handleScanQr,
                  icon: const Icon(Icons.qr_code_scanner_rounded, color: AppColors.cyan),
                  label: const Text('Quét mã QR cấu hình', style: TextStyle(color: AppColors.cyan)),
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: AppColors.cyan),
                    minimumSize: const Size.fromHeight(48),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(height: 14),

                FilledButton(
                  onPressed: _isLoading ? null : _handleConnect,
                  child: _isLoading
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Text('Kết nối hệ thống', style: TextStyle(fontWeight: FontWeight.bold)),
                ),
                const SizedBox(height: 20),

                Row(
                  children: [
                    Expanded(child: Divider(color: Colors.white.withValues(alpha: 0.2))),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Text('HOẶC', style: TextStyle(color: Colors.white.withValues(alpha: 0.5), fontSize: 12)),
                    ),
                    Expanded(child: Divider(color: Colors.white.withValues(alpha: 0.2))),
                  ],
                ),
                const SizedBox(height: 16),

                OutlinedButton.icon(
                  onPressed: _handleEnterDemoMode,
                  icon: const Icon(Icons.play_circle_fill_rounded, color: AppColors.yellow),
                  label: const Text('Dùng thử (Chế độ Demo / Mock)', style: TextStyle(color: AppColors.yellow, fontWeight: FontWeight.bold)),
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: AppColors.yellow),
                    minimumSize: const Size.fromHeight(48),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Trải nghiệm đầy đủ tính năng với dữ liệu mô phỏng, không cần phần cứng',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white54, fontSize: 11),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
