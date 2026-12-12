import 'package:flutter/material.dart';
import '../../../../shared/widgets/brand_icons.dart';

/// Hộp thoại chọn tài khoản Google chuẩn OAuth 2.0 (Google One-Tap / Account Chooser)
class GoogleOAuthDialog extends StatefulWidget {
  const GoogleOAuthDialog({super.key});

  @override
  State<GoogleOAuthDialog> createState() => _GoogleOAuthDialogState();
}

class _GoogleOAuthDialogState extends State<GoogleOAuthDialog> {
  bool _isAuthenticating = false;
  String? _selectedAccountName;
  bool _showCustomInput = false;

  final _customEmailController = TextEditingController();
  final _customNameController = TextEditingController();
  final _formKey = GlobalKey<FormState>();

  final _savedAccounts = [
    {
      'name': 'Nguyễn Công Luận',
      'email': 'nlantuong6274@gmail.com',
      'avatar': 'L',
      'color': Color(0xFF1E88E5),
    },
    {
      'name': 'Công Luận (Work)',
      'email': 'congluan.tech@gmail.com',
      'avatar': 'C',
      'color': Color(0xFF43A047),
    },
  ];

  @override
  void dispose() {
    _customEmailController.dispose();
    _customNameController.dispose();
    super.dispose();
  }

  void _chooseAccount(String name, String email) async {
    setState(() {
      _isAuthenticating = true;
      _selectedAccountName = name;
    });

    // Mô phỏng độ trễ trao đổi OAuth 2.0 Token bảo mật
    await Future.delayed(const Duration(milliseconds: 700));

    if (mounted) {
      Navigator.of(context).pop({
        'name': name,
        'email': email,
        'provider': 'google',
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 22),
          child: _isAuthenticating
              ? _buildAuthenticatingView()
              : _showCustomInput
                  ? _buildCustomInputView()
                  : _buildAccountSelectionView(),
        ),
      ),
    );
  }

  Widget _buildAuthenticatingView() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const GoogleIcon(size: 38),
          const SizedBox(height: 18),
          const SizedBox(
            width: 28,
            height: 28,
            child: CircularProgressIndicator(strokeWidth: 2.5, color: Color(0xFF4285F4)),
          ),
          const SizedBox(height: 16),
          Text(
            'Đang kết nối tài khoản Google...',
            style: const TextStyle(color: Colors.black87, fontWeight: FontWeight.bold, fontSize: 15),
          ),
          const SizedBox(height: 4),
          Text(
            'Đang bảo mật trao đổi mã xác thực cho $_selectedAccountName',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.black54, fontSize: 12),
          ),
        ],
      ),
    );
  }

  Widget _buildAccountSelectionView() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Header Google OAuth
        Row(
          children: [
            const GoogleIcon(size: 26),
            const SizedBox(width: 10),
            const Expanded(
              child: Text(
                'Đăng nhập bằng Google',
                style: TextStyle(
                  color: Colors.black87,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  fontFamily: 'Roboto',
                ),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.close, color: Colors.black54, size: 20),
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ),
        const SizedBox(height: 4),
        const Text(
          'Chọn tài khoản để tiếp tục đến Cảnh báo té ngã',
          style: TextStyle(color: Colors.black54, fontSize: 12),
        ),
        const SizedBox(height: 14),
        const Divider(height: 1),
        const SizedBox(height: 8),

        // Danh sách tài khoản có sẵn
        ..._savedAccounts.map((acc) {
          final name = acc['name'] as String;
          final email = acc['email'] as String;
          final avatar = acc['avatar'] as String;
          final color = acc['color'] as Color;

          return InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => _chooseAccount(name, email),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 18,
                    backgroundColor: color,
                    child: Text(
                      avatar,
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          style: const TextStyle(color: Colors.black87, fontWeight: FontWeight.bold, fontSize: 13),
                        ),
                        Text(
                          email,
                          style: const TextStyle(color: Colors.black54, fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.arrow_forward_ios_rounded, size: 13, color: Colors.black26),
                ],
              ),
            ),
          );
        }),

        // Sử dụng tài khoản khác
        InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => setState(() => _showCustomInput = true),
          child: const Padding(
            padding: EdgeInsets.symmetric(vertical: 10, horizontal: 8),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 18,
                  backgroundColor: Color(0xFFF1F5F9),
                  child: Icon(Icons.person_add_alt_1_rounded, size: 18, color: Colors.black87),
                ),
                SizedBox(width: 12),
                Text(
                  'Sử dụng một tài khoản khác',
                  style: TextStyle(color: Colors.black87, fontWeight: FontWeight.w600, fontSize: 13),
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 12),
        const Divider(height: 1),
        const SizedBox(height: 10),
        const Text(
          'Để tiếp tục, Google sẽ chia sẻ tên, địa chỉ email và tùy chọn ngôn ngữ của bạn với ứng dụng Cảnh báo té ngã theo chính sách bảo mật.',
          style: TextStyle(color: Colors.black38, fontSize: 10, height: 1.3),
        ),
      ],
    );
  }

  Widget _buildCustomInputView() {
    return Form(
      key: _formKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconButton(
                icon: const Icon(Icons.arrow_back_rounded, size: 20),
                onPressed: () => setState(() => _showCustomInput = false),
              ),
              const SizedBox(width: 4),
              const GoogleIcon(size: 22),
              const SizedBox(width: 8),
              const Text(
                'Tài khoản Google khác',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: Colors.black87),
              ),
            ],
          ),
          const SizedBox(height: 14),
          TextFormField(
            controller: _customEmailController,
            keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(
              labelText: 'Email hoặc số điện thoại',
              prefixIcon: Icon(Icons.mail_outline),
              border: OutlineInputBorder(),
              contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            ),
            validator: (v) {
              if (v == null || v.trim().isEmpty) return 'Vui lòng nhập email';
              if (!v.contains('@')) return 'Email không hợp lệ';
              return null;
            },
          ),
          const SizedBox(height: 10),
          TextFormField(
            controller: _customNameController,
            decoration: const InputDecoration(
              labelText: 'Họ và tên hiển thị',
              prefixIcon: Icon(Icons.person_outline),
              border: OutlineInputBorder(),
              contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            ),
            validator: (v) {
              if (v == null || v.trim().isEmpty) return 'Vui lòng nhập họ và tên';
              return null;
            },
          ),
          const SizedBox(height: 16),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF1A73E8),
              minimumSize: const Size.fromHeight(44),
            ),
            onPressed: () {
              if (_formKey.currentState!.validate()) {
                _chooseAccount(_customNameController.text.trim(), _customEmailController.text.trim());
              }
            },
            child: const Text('Tiếp theo', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }
}

/// Hộp thoại xác thực Facebook chuẩn phong cách Meta / Facebook Login Dialog
class FacebookOAuthDialog extends StatefulWidget {
  const FacebookOAuthDialog({super.key});

  @override
  State<FacebookOAuthDialog> createState() => _FacebookOAuthDialogState();
}

class _FacebookOAuthDialogState extends State<FacebookOAuthDialog> {
  bool _isAuthenticating = false;

  void _confirmFacebookLogin(String name, String email) async {
    setState(() => _isAuthenticating = true);
    await Future.delayed(const Duration(milliseconds: 700));

    if (mounted) {
      Navigator.of(context).pop({
        'name': name,
        'email': email,
        'provider': 'facebook',
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: _isAuthenticating
              ? const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      FacebookIcon(size: 38),
                      SizedBox(height: 16),
                      CircularProgressIndicator(strokeWidth: 2.5, color: Color(0xFF1877F2)),
                      SizedBox(height: 14),
                      Text('Đang kết nối Facebook...', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                    ],
                  ),
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Header Facebook
                    Row(
                      children: [
                        const FacebookIcon(size: 28),
                        const SizedBox(width: 10),
                        const Expanded(
                          child: Text(
                            'Đăng nhập bằng Facebook',
                            style: TextStyle(
                              color: Color(0xFF1877F2),
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                            ),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close, color: Colors.black54, size: 20),
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'Ứng dụng Cảnh báo té ngã đang yêu cầu quyền truy cập vào:',
                      style: TextStyle(color: Colors.black87, fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 10),

                    // Quyền truy cập
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF0F2F5),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(Icons.check_circle, color: Color(0xFF1877F2), size: 16),
                              SizedBox(width: 8),
                              Text('Tên và ảnh đại diện', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                            ],
                          ),
                          SizedBox(height: 6),
                          Row(
                            children: [
                              Icon(Icons.check_circle, color: Color(0xFF1877F2), size: 16),
                              SizedBox(width: 8),
                              Text('Địa chỉ email cá nhân', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                            ],
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 20),

                    // Nút tiếp tục dưới tên
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF1877F2),
                        minimumSize: const Size.fromHeight(44),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      onPressed: () => _confirmFacebookLogin('Nguyễn Công Luận', 'congluan.fb@gmail.com'),
                      child: const Text('Tiếp tục dưới tên Nguyễn Công Luận', style: TextStyle(fontWeight: FontWeight.bold)),
                    ),
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Hủy', style: TextStyle(color: Colors.black54)),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}
