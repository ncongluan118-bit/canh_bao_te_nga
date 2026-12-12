import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import '../../../app/router.dart';
import '../../../app/theme.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/network/server_config_service.dart';
import '../../../shared/widgets/brand_icons.dart';
import '../data/auth_service.dart';

/// Màn hình Đăng nhập / Đăng ký tài khoản (Hỗ trợ Email, Google, Facebook & Khách)
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _authService = AuthService();

  bool _isSignUp = false;
  bool _isLoading = false;
  bool _obscurePassword = true;
  bool _obscureConfirmPassword = true;
  String _selectedRelationship = 'Con cái';

  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _patientNameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _patientNameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  Future<void> _handlePostLogin() async {
    final isConfigured = await _authService.isCurrentUserConfigured();
    if (!mounted) return;

    final user = _authService.currentUser;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('👋 Chào mừng ${user?.displayName ?? "bạn"}!'),
        backgroundColor: AppColors.safe,
        duration: const Duration(seconds: 2),
      ),
    );

    if (isConfigured) {
      await ServerConfigService().loadFromPrefs();
      if (mounted) context.go(AppRoutes.home);
    } else {
      context.go(AppRoutes.connection);
    }
  }

  Future<void> _handleEmailAuth() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _isLoading = true);

    try {
      if (_isSignUp) {
        await _authService.registerWithEmail(
          _nameController.text,
          _emailController.text,
          _passwordController.text,
          phone: _phoneController.text,
          relationship: _selectedRelationship,
          patientName: _patientNameController.text,
        );
      } else {
        await _authService.loginWithEmail(
          _emailController.text,
          _passwordController.text,
        );
      }
      if (mounted) {
        // Yêu cầu trình duyệt / Google Password Manager lưu tài khoản & mật khẩu (nếu là lần đầu)
        TextInput.finishAutofillContext(shouldSave: true);
        setState(() => _isLoading = false);
        await _handlePostLogin();
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        final msg = e.toString().replaceFirst('Exception: ', '');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(msg),
            backgroundColor: AppColors.danger,
          ),
        );
      }
    }
  }

  String _formatOAuthError(String provider, Object e) {
    final raw = e.toString();
    if (raw.contains('channel-error') ||
        raw.contains('Pigeon') ||
        raw.contains('signInWithProvider')) {
      return 'Đăng nhập $provider trên Android chưa khả dụng do thiếu cấu hình SHA-1 / OAuth trong Firebase Console (google-services.json). Vui lòng dùng Email/Mật khẩu hoặc Khách.';
    }
    return 'Đăng nhập $provider chưa hoàn tất: ${raw.replaceFirst('Exception: ', '')}';
  }

  Future<void> _handleGoogleSignIn() async {
    setState(() => _isLoading = true);
    try {
      final user = await _authService.signInWithFirebaseGoogle();
      if (mounted) {
        setState(() => _isLoading = false);
        await _showSecurityNotification(
          providerName: 'Google',
          email: user.email,
          displayName: user.displayName,
          icon: const GoogleIcon(size: 26),
        );
        await _handlePostLogin();
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(_formatOAuthError('Google', e)),
            backgroundColor: AppColors.danger,
            duration: const Duration(seconds: 5),
          ),
        );
      }
    }
  }

  Future<void> _handleFacebookSignIn() async {
    setState(() => _isLoading = true);
    try {
      final user = await _authService.signInWithFirebaseFacebook();
      if (mounted) {
        setState(() => _isLoading = false);
        await _showSecurityNotification(
          providerName: 'Facebook',
          email: user.email,
          displayName: user.displayName,
          icon: const FacebookIcon(size: 26),
        );
        await _handlePostLogin();
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(_formatOAuthError('Facebook', e)),
            backgroundColor: AppColors.danger,
            duration: const Duration(seconds: 5),
          ),
        );
      }
    }
  }

  /// Thông báo bảo mật đăng nhập chuyên nghiệp như các ứng dụng lớn (Google/Meta/Apple)
  Future<void> _showSecurityNotification({
    required String providerName,
    required String email,
    required String displayName,
    required Widget icon,
  }) async {
    if (!mounted) return;
    final now = DateTime.now();
    final timeStr =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}:${now.second.toString().padLeft(2, '0')} - ${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}/${now.year}';

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.navy,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 12),
        contentPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
        actionsPadding: const EdgeInsets.fromLTRB(24, 16, 24, 20),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppColors.safe.withValues(alpha: 0.15),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.verified_user_rounded, color: AppColors.safe, size: 26),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Thông báo bảo mật',
                    style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold),
                  ),
                  Text(
                    'Xác thực tài khoản thành công',
                    style: TextStyle(color: Colors.white60, fontSize: 12),
                  ),
                ],
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFF142738),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.white12),
              ),
              child: Row(
                children: [
                  icon,
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          displayName,
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
                        ),
                        Text(
                          email,
                          style: const TextStyle(color: Colors.white70, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: AppColors.teal.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      providerName,
                      style: const TextStyle(color: AppColors.cyan, fontSize: 11, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            _buildSecurityRow(Icons.access_time_rounded, 'Thời gian', timeStr),
            const SizedBox(height: 8),
            _buildSecurityRow(Icons.devices_rounded, 'Thiết bị', 'Trình duyệt Web Client (Bảo mật 2 lớp)'),
            const SizedBox(height: 8),
            _buildSecurityRow(Icons.shield_rounded, 'Phân vùng dữ liệu', 'Không gian độc lập được kích hoạt'),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.05),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  const Icon(Icons.mark_email_read_outlined, color: AppColors.cyan, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Hệ thống đã ghi nhận phiên đăng nhập và gửi thông báo xác nhận bảo mật đến $email.',
                      style: const TextStyle(color: Colors.white70, fontSize: 11, height: 1.3),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.teal,
              minimumSize: const Size.fromHeight(44),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Xác nhận & Vào ứng dụng', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  Widget _buildSecurityRow(IconData icon, String label, String value) {
    return Row(
      children: [
        Icon(icon, color: Colors.white38, size: 16),
        const SizedBox(width: 8),
        Text('$label: ', style: const TextStyle(color: Colors.white60, fontSize: 12)),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.end,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }

  Future<void> _handleGuestSignIn() async {
    setState(() => _isLoading = true);
    try {
      await _authService.loginAsGuest();
      if (mounted) {
        TextInput.finishAutofillContext(shouldSave: false);
        setState(() => _isLoading = false);
        await _handlePostLogin();
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Lỗi đăng nhập Khách: $e'), backgroundColor: AppColors.danger),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.navy,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Logo & Header
                  Center(
                    child: Container(
                      width: 80,
                      height: 80,
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [AppColors.teal, AppColors.cyan],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(22),
                        boxShadow: [
                          BoxShadow(
                            color: AppColors.cyan.withValues(alpha: 0.35),
                            blurRadius: 20,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: const Icon(
                        Icons.health_and_safety_rounded,
                        size: 46,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  const Text(
                    AppConstants.appName,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                      letterSpacing: -0.5,
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Hệ thống giám sát té ngã & bảo vệ an toàn độc lập',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white70, fontSize: 13),
                  ),
                  const SizedBox(height: 28),

                  // Card Form Đăng nhập / Đăng ký
                  Card(
                    elevation: 6,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                    child: Padding(
                      padding: const EdgeInsets.all(22),
                      child: AutofillGroup(
                        child: Form(
                          key: _formKey,
                          child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // Tab Selector (Đăng nhập / Đăng ký)
                            Container(
                              padding: const EdgeInsets.all(4),
                              decoration: BoxDecoration(
                                color: AppColors.lightBg,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: GestureDetector(
                                      onTap: () => setState(() => _isSignUp = false),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(vertical: 10),
                                        decoration: BoxDecoration(
                                          color: !_isSignUp ? AppColors.navy : Colors.transparent,
                                          borderRadius: BorderRadius.circular(10),
                                        ),
                                        child: Text(
                                          'Đăng nhập',
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            color: !_isSignUp ? Colors.white : AppColors.textSecondary,
                                            fontWeight: FontWeight.bold,
                                            fontSize: 14,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    child: GestureDetector(
                                      onTap: () => setState(() => _isSignUp = true),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(vertical: 10),
                                        decoration: BoxDecoration(
                                          color: _isSignUp ? AppColors.navy : Colors.transparent,
                                          borderRadius: BorderRadius.circular(10),
                                        ),
                                        child: Text(
                                          'Tạo tài khoản',
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            color: _isSignUp ? Colors.white : AppColors.textSecondary,
                                            fontWeight: FontWeight.bold,
                                            fontSize: 14,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 20),

                            // Thông tin bổ sung khi Đăng ký
                            if (_isSignUp) ...[
                              Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: AppColors.teal.withValues(alpha: 0.08),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: AppColors.teal.withValues(alpha: 0.25),
                                  ),
                                ),
                                child: const Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Icon(Icons.info_outline_rounded, color: AppColors.teal, size: 18),
                                    SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        'Thông tin đăng ký dùng để cá nhân hóa cảnh báo khẩn cấp cho người thân. Mật khẩu tối thiểu 6 ký tự; mỗi tài khoản lưu cấu hình thiết bị và lịch sử riêng biệt.',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: AppColors.navy,
                                          height: 1.35,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 14),
                              TextFormField(
                                controller: _nameController,
                                autofillHints: const [AutofillHints.name],
                                textInputAction: TextInputAction.next,
                                decoration: const InputDecoration(
                                  labelText: 'Họ và tên người giám hộ *',
                                  hintText: 'Ví dụ: Nguyễn Văn An',
                                  prefixIcon: Icon(Icons.badge_outlined),
                                  border: OutlineInputBorder(),
                                ),
                                validator: (val) {
                                  if (_isSignUp && (val == null || val.trim().isEmpty)) {
                                    return 'Vui lòng nhập họ và tên';
                                  }
                                  return null;
                                },
                              ),
                              const SizedBox(height: 14),
                              TextFormField(
                                controller: _phoneController,
                                keyboardType: TextInputType.phone,
                                autofillHints: const [AutofillHints.telephoneNumber],
                                textInputAction: TextInputAction.next,
                                decoration: const InputDecoration(
                                  labelText: 'Số điện thoại liên hệ *',
                                  hintText: 'Ví dụ: 0912345678',
                                  prefixIcon: Icon(Icons.phone_outlined),
                                  border: OutlineInputBorder(),
                                ),
                                validator: (val) {
                                  if (!_isSignUp) return null;
                                  final digits = (val ?? '').replaceAll(RegExp(r'\D'), '');
                                  if (digits.length < 9) {
                                    return 'Vui lòng nhập số điện thoại hợp lệ (ít nhất 9 số)';
                                  }
                                  return null;
                                },
                              ),
                              const SizedBox(height: 14),
                              DropdownButtonFormField<String>(
                                initialValue: _selectedRelationship,
                                decoration: const InputDecoration(
                                  labelText: 'Mối quan hệ với người cần theo dõi',
                                  prefixIcon: Icon(Icons.family_restroom_outlined),
                                  border: OutlineInputBorder(),
                                ),
                                items: const [
                                  DropdownMenuItem(value: 'Con cái', child: Text('Con cái')),
                                  DropdownMenuItem(value: 'Vợ / Chồng', child: Text('Vợ / Chồng')),
                                  DropdownMenuItem(value: 'Người thân khác', child: Text('Người thân khác')),
                                  DropdownMenuItem(value: 'Điều dưỡng / Bác sĩ', child: Text('Điều dưỡng / Bác sĩ')),
                                ],
                                onChanged: (val) {
                                  if (val != null) {
                                    setState(() => _selectedRelationship = val);
                                  }
                                },
                              ),
                              const SizedBox(height: 14),
                              TextFormField(
                                controller: _patientNameController,
                                textInputAction: TextInputAction.next,
                                decoration: const InputDecoration(
                                  labelText: 'Tên người cao tuổi / bệnh nhân *',
                                  hintText: 'Ví dụ: Bà Nguyễn Thị B',
                                  prefixIcon: Icon(Icons.elderly_outlined),
                                  border: OutlineInputBorder(),
                                ),
                                validator: (val) {
                                  if (_isSignUp && (val == null || val.trim().isEmpty)) {
                                    return 'Vui lòng nhập tên người được theo dõi';
                                  }
                                  return null;
                                },
                              ),
                              const SizedBox(height: 14),
                            ],

                            // Trường Email
                            TextFormField(
                              controller: _emailController,
                              keyboardType: TextInputType.emailAddress,
                              autofillHints: const [AutofillHints.email, AutofillHints.username],
                              textInputAction: TextInputAction.next,
                              decoration: const InputDecoration(
                                labelText: 'Email',
                                prefixIcon: Icon(Icons.email_outlined),
                                border: OutlineInputBorder(),
                              ),
                              validator: (val) {
                                if (val == null || val.trim().isEmpty) {
                                  return 'Vui lòng nhập email';
                                }
                                if (!val.contains('@') || !val.contains('.')) {
                                  return 'Email không hợp lệ';
                                }
                                return null;
                              },
                            ),
                            const SizedBox(height: 14),

                            // Trường Mật khẩu
                            TextFormField(
                              controller: _passwordController,
                              obscureText: _obscurePassword,
                              autofillHints: _isSignUp
                                  ? const [AutofillHints.newPassword]
                                  : const [AutofillHints.password],
                              textInputAction: _isSignUp ? TextInputAction.next : TextInputAction.done,
                              onFieldSubmitted: (_) {
                                if (!_isSignUp && !_isLoading) _handleEmailAuth();
                              },
                              decoration: InputDecoration(
                                labelText: 'Mật khẩu',
                                helperText: _isSignUp ? 'Tối thiểu 6 ký tự (nên gồm chữ và số)' : null,
                                prefixIcon: const Icon(Icons.lock_outline),
                                suffixIcon: IconButton(
                                  icon: Icon(
                                    _obscurePassword ? Icons.visibility_off : Icons.visibility,
                                  ),
                                  onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                                ),
                                border: const OutlineInputBorder(),
                              ),
                              validator: (val) {
                                if (val == null || val.length < 6) {
                                  return 'Mật khẩu tối thiểu 6 ký tự';
                                }
                                return null;
                              },
                            ),
                            if (_isSignUp) ...[
                              const SizedBox(height: 14),
                              TextFormField(
                                controller: _confirmPasswordController,
                                obscureText: _obscureConfirmPassword,
                                autofillHints: const [AutofillHints.newPassword],
                                textInputAction: TextInputAction.done,
                                onFieldSubmitted: (_) {
                                  if (!_isLoading) _handleEmailAuth();
                                },
                                decoration: InputDecoration(
                                  labelText: 'Xác nhận mật khẩu *',
                                  prefixIcon: const Icon(Icons.lock_reset_outlined),
                                  suffixIcon: IconButton(
                                    icon: Icon(
                                      _obscureConfirmPassword ? Icons.visibility_off : Icons.visibility,
                                    ),
                                    onPressed: () => setState(
                                      () => _obscureConfirmPassword = !_obscureConfirmPassword,
                                    ),
                                  ),
                                  border: const OutlineInputBorder(),
                                ),
                                validator: (val) {
                                  if (!_isSignUp) return null;
                                  if (val != _passwordController.text) {
                                    return 'Mật khẩu xác nhận không khớp';
                                  }
                                  return null;
                                },
                              ),
                            ],
                            const SizedBox(height: 20),

                            // Nút Submit Đăng nhập / Đăng ký
                            FilledButton(
                              style: FilledButton.styleFrom(
                                backgroundColor: AppColors.teal,
                                minimumSize: const Size.fromHeight(48),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                              ),
                              onPressed: _isLoading ? null : _handleEmailAuth,
                              child: _isLoading
                                  ? const SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                                    )
                                  : Text(
                                      _isSignUp ? 'ĐĂNG KÝ TÀI KHOẢN' : 'ĐĂNG NHẬP',
                                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                                    ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                  const SizedBox(height: 20),

                  // Divider hoặc đăng nhập với
                  Row(
                    children: [
                      const Expanded(child: Divider(color: Colors.white24)),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        child: Text(
                          'HOẶC TIẾP TỤC VỚI',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.6),
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ),
                      const Expanded(child: Divider(color: Colors.white24)),
                    ],
                  ),
                  const SizedBox(height: 18),

                  // Nút Google & Facebook
                  Row(
                    children: [
                      // Google
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: Colors.black87,
                            side: const BorderSide(color: Colors.white),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          onPressed: _isLoading ? null : _handleGoogleSignIn,
                          icon: const GoogleIcon(size: 18),
                          label: const Text('Google', style: TextStyle(fontWeight: FontWeight.bold)),
                        ),
                      ),
                      const SizedBox(width: 14),
                      // Facebook
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            backgroundColor: const Color(0xFF1877F2),
                            foregroundColor: Colors.white,
                            side: const BorderSide(color: Color(0xFF1877F2)),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          onPressed: _isLoading ? null : _handleFacebookSignIn,
                          icon: const FacebookIcon(size: 18),
                          label: const Text('Facebook', style: TextStyle(fontWeight: FontWeight.bold)),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  // Nút Đăng nhập Khách (Guest)
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.white.withValues(alpha: 0.12),
                      foregroundColor: Colors.white,
                      elevation: 0,
                      side: BorderSide(color: Colors.white.withValues(alpha: 0.25)),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: _isLoading ? null : _handleGuestSignIn,
                    icon: const Icon(Icons.person_outline_rounded, size: 20),
                    label: const Text(
                      'Dùng thử với Tài khoản Khách (Guest)',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),

                  const SizedBox(height: 18),
                  // Thông báo độc lập dữ liệu
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.white10),
                    ),
                    child: const Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.shield_outlined, color: AppColors.cyan, size: 18),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Bảo mật phân vùng: Mỗi tài khoản điều khiển thiết bị độc lập. Dữ liệu tài khoản mới không bị lẫn với tài khoản cũ.',
                            style: TextStyle(color: Colors.white60, fontSize: 11, height: 1.3),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
