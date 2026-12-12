import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:firebase_auth/firebase_auth.dart' as fb;
import '../domain/models/user_model.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/firebase/system_db.dart';
import '../../../core/notifications/notification_service.dart';
import '../../alerts/data/firebase_alert_repository.dart';
import '../../alerts/data/mock_alert_repository.dart';

/// Dịch vụ quản lý xác thực và phân vùng dữ liệu người dùng độc lập
class AuthService {
  static final AuthService _instance = AuthService._internal();
  factory AuthService() => _instance;
  AuthService._internal();

  UserModel? _currentUser;
  final _authStateController = StreamController<UserModel?>.broadcast();

  UserModel? get currentUser => _currentUser;
  Stream<UserModel?> get authStateChanges => _authStateController.stream;
  bool get isAuthenticated => _currentUser != null;

  /// Khởi tạo khi mở lại app hoặc khôi phục tiến trình đa nhiệm.
  /// Giữ nguyên phiên đăng nhập gần nhất để khi chuyển sang ứng dụng khác rồi quay lại
  /// người dùng không phải đăng nhập lại (chỉ thoát khi bấm Đăng xuất).
  Future<UserModel?> init() async {
    final prefs = await SharedPreferences.getInstance();
    final savedJson = prefs.getString(AppConstants.keyCurrentUser);

    if (savedJson != null && savedJson.isNotEmpty) {
      try {
        final user = UserModel.fromJson(savedJson);
        _currentUser = user;
        _notifyUserRepositories(user.id);
        _authStateController.add(_currentUser);
        return _currentUser;
      } catch (e) {
        debugPrint('[AuthService] Lỗi đọc phiên đã lưu: $e');
      }
    }

    try {
      final fbUser = fb.FirebaseAuth.instance.currentUser;
      if (fbUser != null) {
        final providerId = fbUser.providerData.isNotEmpty
            ? fbUser.providerData.first.providerId
            : 'email';
        final provider = providerId.contains('google')
            ? 'google'
            : providerId.contains('facebook')
                ? 'facebook'
                : 'email';
        final email = fbUser.email ?? '${fbUser.uid}@canhbaotenga.local';
        final user = UserModel(
          id: 'fb_${provider}_${fbUser.uid}',
          displayName: fbUser.displayName ?? email.split('@').first,
          email: email,
          photoUrl: fbUser.photoURL,
          provider: provider,
          createdAt: DateTime.now(),
        );
        await _saveSession(user);
        return user;
      }
    } catch (e) {
      debugPrint('[AuthService] Firebase init restore: $e');
    }

    _currentUser = null;
    _notifyUserRepositories(null);
    _authStateController.add(null);
    return null;
  }

  /// Đăng nhập bằng Google qua Firebase Authentication.
  /// Hiện popup gợi ý tài khoản Google đã từng dùng (tự nhiên như các website khác),
  /// người dùng chọn tài khoản mà không bị bắt buộc nhập lại mật khẩu.
  Future<UserModel> signInWithFirebaseGoogle() async {
    final googleProvider = fb.GoogleAuthProvider();
    googleProvider.addScope('email');
    googleProvider.addScope('profile');
    // Gợi ý tài khoản đã lưu sẵn trong Google/trình duyệt (không tự đăng nhập hẳn,
    // người dùng vẫn phải bấm chọn). Xóa prompt: select_account để Google
    // hiển thị danh sách tài khoản gợi ý thay vì ép chọn mỗi lần.
    googleProvider.setCustomParameters({'prompt': 'select_account'});

    final fb.UserCredential cred;
    if (kIsWeb) {
      cred = await fb.FirebaseAuth.instance.signInWithPopup(googleProvider);
    } else {
      cred = await fb.FirebaseAuth.instance.signInWithProvider(googleProvider);
    }

    final fbUser = cred.user;
    if (fbUser != null) {
      final email = fbUser.email ?? 'user@gmail.com';
      final name = fbUser.displayName ?? email.split('@').first;
      final user = UserModel(
        id: 'fb_google_${fbUser.uid}',
        displayName: name,
        email: email,
        photoUrl: fbUser.photoURL,
        provider: 'google',
        createdAt: DateTime.now(),
      );
      await _saveSession(user);
      return user;
    }
    throw Exception('Không nhận được thông tin tài khoản Google.');
  }

  /// Đăng nhập bằng Facebook qua Firebase Authentication
  Future<UserModel> signInWithFirebaseFacebook() async {
    final facebookProvider = fb.FacebookAuthProvider();
    facebookProvider.addScope('email');
    facebookProvider.addScope('public_profile');
    // Luôn hiện lại màn hình xác thực Facebook (cho phép đổi tài khoản)
    facebookProvider.setCustomParameters({'auth_type': 'reauthenticate'});

    final fb.UserCredential cred;
    if (kIsWeb) {
      cred = await fb.FirebaseAuth.instance.signInWithPopup(facebookProvider);
    } else {
      cred = await fb.FirebaseAuth.instance.signInWithProvider(facebookProvider);
    }

    final fbUser = cred.user;
    if (fbUser != null) {
      final email = fbUser.email ?? '${fbUser.uid}@facebook.com';
      final name = fbUser.displayName ?? 'Facebook User';
      final user = UserModel(
        id: 'fb_facebook_${fbUser.uid}',
        displayName: name,
        email: email,
        photoUrl: fbUser.photoURL,
        provider: 'facebook',
        createdAt: DateTime.now(),
      );
      await _saveSession(user);
      return user;
    }
    throw Exception('Không nhận được thông tin tài khoản Facebook.');
  }

  /// Gửi email xác nhận bảo mật đến hòm thư người dùng
  Future<void> sendVerificationEmail() async {
    final fbUser = fb.FirebaseAuth.instance.currentUser;
    if (fbUser != null && !fbUser.emailVerified) {
      await fbUser.sendEmailVerification();
    }
  }

  /// Đăng nhập bằng Email & Mật khẩu qua Firebase Auth (Bắt buộc tài khoản đã đăng ký)
  Future<UserModel> loginWithEmail(String email, String password) async {
    final cleanEmail = email.trim().toLowerCase();

    try {
      final cred = await fb.FirebaseAuth.instance.signInWithEmailAndPassword(
        email: cleanEmail,
        password: password,
      );
      final fbUser = cred.user;
      if (fbUser != null) {
        final user = UserModel(
          id: 'fb_email_${fbUser.uid}',
          displayName: fbUser.displayName ?? cleanEmail.split('@').first,
          email: cleanEmail,
          provider: 'email',
          createdAt: DateTime.now(),
        );
        await _saveSession(user);
        return user;
      }
      throw Exception('Không thể lấy thông tin tài khoản.');
    } on fb.FirebaseAuthException catch (e) {
      throw Exception(_mapFirebaseAuthError(e));
    }
  }

  /// Đăng ký tài khoản Email mới qua Firebase Auth & tự động gửi email xác thực
  Future<UserModel> registerWithEmail(
    String displayName,
    String email,
    String password, {
    String? phone,
    String? relationship,
    String? patientName,
  }) async {
    final cleanEmail = email.trim().toLowerCase();

    try {
      final cred = await fb.FirebaseAuth.instance.createUserWithEmailAndPassword(
        email: cleanEmail,
        password: password,
      );
      final fbUser = cred.user;
      if (fbUser != null) {
        await fbUser.updateDisplayName(displayName.trim());
        try {
          await fbUser.sendEmailVerification();
        } catch (err) {
          debugPrint('[Firebase Auth] Không thể gửi email verify: $err');
        }

        final user = UserModel(
          id: 'fb_email_${fbUser.uid}',
          displayName: displayName.trim(),
          email: cleanEmail,
          phone: phone?.trim(),
          relationship: relationship?.trim(),
          patientName: patientName?.trim(),
          provider: 'email',
          createdAt: DateTime.now(),
        );
        await clearDataForUser(user.id);
        await _saveSession(user);
        return user;
      }
      throw Exception('Không thể tạo tài khoản.');
    } on fb.FirebaseAuthException catch (e) {
      throw Exception(_mapFirebaseAuthError(e));
    }
  }

  /// Chuyển đổi mã lỗi FirebaseAuthException sang thông báo tiếng Việt dễ hiểu
  String _mapFirebaseAuthError(fb.FirebaseAuthException e) {
    switch (e.code) {
      case 'user-not-found':
      case 'invalid-credential':
        return 'Tài khoản chưa được đăng ký hoặc mật khẩu không chính xác.';
      case 'wrong-password':
        return 'Mật khẩu không chính xác.';
      case 'email-already-in-use':
        return 'Email này đã được đăng ký. Vui lòng chuyển sang tab Đăng nhập.';
      case 'invalid-email':
        return 'Định dạng email không hợp lệ.';
      case 'weak-password':
        return 'Mật khẩu quá yếu. Vui lòng chọn mật khẩu từ 6 ký tự trở lên.';
      case 'user-disabled':
        return 'Tài khoản này đã bị vô hiệu hóa.';
      case 'too-many-requests':
        return 'Thử đăng nhập quá nhiều lần. Vui lòng đợi một lát rồi thử lại.';
      case 'network-request-failed':
        return 'Lỗi kết nối mạng. Vui lòng kiểm tra Internet.';
      default:
        return e.message ?? 'Xác thực thất bại (${e.code}).';
    }
  }

  /// Đăng nhập bằng tài khoản Google
  Future<UserModel> loginWithGoogleAccount({
    required String email,
    required String displayName,
    String? photoUrl,
  }) async {
    final cleanEmail = email.trim().toLowerCase();
    final cleanName = displayName.trim().isNotEmpty
        ? displayName.trim()
        : cleanEmail.split('@').first;
    final googleId = 'google_${cleanEmail.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '_')}';

    final user = UserModel(
      id: googleId,
      displayName: cleanName,
      email: cleanEmail,
      photoUrl: photoUrl ?? 'https://lh3.googleusercontent.com/a/default-user=s96-c',
      provider: 'google',
      createdAt: DateTime.now(),
    );

    await _saveSession(user);
    return user;
  }

  /// Đăng nhập bằng tài khoản Facebook
  Future<UserModel> loginWithFacebookAccount({
    required String nameOrEmail,
    required String displayName,
    String? photoUrl,
  }) async {
    final cleanInput = nameOrEmail.trim().toLowerCase();
    final cleanName = displayName.trim().isNotEmpty
        ? displayName.trim()
        : cleanInput.split('@').first;
    final fbId = 'fb_${cleanInput.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '_')}';

    final user = UserModel(
      id: fbId,
      displayName: cleanName,
      email: cleanInput.contains('@') ? cleanInput : '$cleanInput@facebook.com',
      photoUrl: photoUrl ?? 'https://graph.facebook.com/v12.0/default/picture',
      provider: 'facebook',
      createdAt: DateTime.now(),
    );

    await _saveSession(user);
    return user;
  }

  /// Đăng nhập nhanh bằng Google (Mặc định)
  Future<UserModel> loginWithGoogle() async {
    return loginWithGoogleAccount(
      email: 'nguyenvan.google@gmail.com',
      displayName: 'Nguyễn Văn Google',
    );
  }

  /// Đăng nhập nhanh bằng Facebook (Mặc định)
  Future<UserModel> loginWithFacebook() async {
    return loginWithFacebookAccount(
      nameOrEmail: 'tranthi.fb@facebook.com',
      displayName: 'Trần Thị Facebook',
    );
  }

  /// Đăng nhập bằng Tài khoản Khách (Guest) - Hoàn toàn biệt lập
  Future<UserModel> loginAsGuest() async {
    await Future.delayed(const Duration(milliseconds: 400));
    // Mỗi lần khách đăng nhập, tạo một mã khách độc lập để không trùng lặp
    final guestCode = DateTime.now().millisecondsSinceEpoch % 10000;
    final guestId = 'guest_$guestCode';

    final user = UserModel(
      id: guestId,
      displayName: 'Khách vãng lai #$guestCode',
      email: 'guest_$guestCode@canhbaotenga.local',
      provider: 'guest',
      createdAt: DateTime.now(),
    );

    // Đảm bảo không gian dữ liệu của khách mới là hoàn toàn tinh khôi
    await clearDataForUser(guestId);
    await _saveSession(user);
    return user;
  }

  /// Cập nhật phiên đăng nhập hiện tại và lưu vào SharedPreferences để giữ trạng thái đa nhiệm
  Future<void> _saveSession(UserModel user) async {
    _currentUser = user;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(AppConstants.keyCurrentUser, user.toJson());
    _notifyUserRepositories(user.id);
    _authStateController.add(_currentUser);
  }

  /// Thông báo cho các kho dữ liệu chuyển sang phân vùng của người dùng mới
  void _notifyUserRepositories(String? userId) {
    MockAlertRepository().resetForUser(userId);
  }

  /// Đăng xuất hoàn toàn — xóa sạch phiên Firebase, dữ liệu app, bộ nhớ trong.
  /// Mở lại app sẽ luôn vào màn hình đăng nhập (không tự đăng nhập lại).
  Future<void> logout() async {
    final currentId = _currentUser?.id;

    // 1. Đăng xuất khỏi Firebase Auth — sau đó currentUser Firebase = null,
    //    nên khi mở lại app, init() sẽ trả về null → vào màn hình đăng nhập
    try {
      await fb.FirebaseAuth.instance.signOut();
    } catch (e) {
      debugPrint('[AuthService] Firebase signOut: $e');
    }

    // 1b. Ngừng nhận dữ liệu thời gian thực và thông báo của tài khoản này
    await FirebaseAlertRepository().reset();
    await NotificationService().stop();
    await SystemDb().stop();

    // 2. Xóa dữ liệu phiên tạm trong bộ nhớ (giữ lại cấu hình API/Server đã lưu riêng theo userId
    //    để lần đăng nhập lại bằng tài khoản này không phải nhập lại URL máy chủ)
    if (currentId != null) {
      MockAlertRepository().clearForUser(currentId);
    }

    // 3. Xóa toàn bộ SharedPreferences liên quan đến phiên đăng nhập và cấu hình tạm
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(AppConstants.keyCurrentUser);
    await prefs.remove(AppConstants.keyDeviceId);
    await prefs.remove(AppConstants.keyServerUrl);
    await prefs.remove(AppConstants.keyApiKey);
    await prefs.remove(AppConstants.keyDemoMode);

    // 4. Reset trạng thái trong bộ nhớ
    _currentUser = null;
    _notifyUserRepositories(null);
    _authStateController.add(null);
  }

  /// Kiểm tra xem tài khoản hiện tại đã ghép nối thiết bị hay chưa
  Future<bool> isCurrentUserConfigured() async {
    if (_currentUser == null) return false;
    final prefs = await SharedPreferences.getInstance();
    final key = AppConstants.userKey(_currentUser!.id, 'is_configured');
    return prefs.getBool(key) ?? false;
  }

  /// Đánh dấu tài khoản hiện tại đã hoàn tất cấu hình thiết bị
  Future<void> setCurrentUserConfigured(bool value) async {
    if (_currentUser == null) return;
    final prefs = await SharedPreferences.getInstance();
    final key = AppConstants.userKey(_currentUser!.id, 'is_configured');
    await prefs.setBool(key, value);
  }

  /// Xóa sạch dữ liệu phân vùng của một userId bất kỳ
  Future<void> clearDataForUser(String userId) async {
    final prefs = await SharedPreferences.getInstance();
    final prefix = '${userId}_';
    final keysToRemove = prefs.getKeys().where((k) => k.startsWith(prefix)).toList();
    for (final k in keysToRemove) {
      await prefs.remove(k);
    }
  }
}
