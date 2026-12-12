import 'dart:convert';

/// Mô hình thông tin người dùng trong ứng dụng
class UserModel {
  final String id;
  final String displayName;
  final String email;
  final String? photoUrl;
  final String? phone;
  final String? relationship;
  final String? patientName;
  final String provider; // 'google', 'facebook', 'email', 'guest'
  final DateTime createdAt;

  const UserModel({
    required this.id,
    required this.displayName,
    required this.email,
    this.photoUrl,
    this.phone,
    this.relationship,
    this.patientName,
    required this.provider,
    required this.createdAt,
  });

  bool get isGuest => provider == 'guest';

  String get providerTitle {
    switch (provider) {
      case 'google':
        return 'Tài khoản Google';
      case 'facebook':
        return 'Tài khoản Facebook';
      case 'guest':
        return 'Tài khoản Khách';
      default:
        return 'Tài khoản Email';
    }
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'displayName': displayName,
      'email': email,
      'photoUrl': photoUrl,
      'phone': phone,
      'relationship': relationship,
      'patientName': patientName,
      'provider': provider,
      'createdAt': createdAt.toIso8601String(),
    };
  }

  factory UserModel.fromMap(Map<String, dynamic> map) {
    return UserModel(
      id: map['id'] ?? '',
      displayName: map['displayName'] ?? '',
      email: map['email'] ?? '',
      photoUrl: map['photoUrl'],
      phone: map['phone'],
      relationship: map['relationship'],
      patientName: map['patientName'],
      provider: map['provider'] ?? 'email',
      createdAt: map['createdAt'] != null
          ? DateTime.parse(map['createdAt'])
          : DateTime.now(),
    );
  }

  String toJson() => json.encode(toMap());

  factory UserModel.fromJson(String source) =>
      UserModel.fromMap(json.decode(source));

  UserModel copyWith({
    String? id,
    String? displayName,
    String? email,
    String? photoUrl,
    String? phone,
    String? relationship,
    String? patientName,
    String? provider,
    DateTime? createdAt,
  }) {
    return UserModel(
      id: id ?? this.id,
      displayName: displayName ?? this.displayName,
      email: email ?? this.email,
      photoUrl: photoUrl ?? this.photoUrl,
      phone: phone ?? this.phone,
      relationship: relationship ?? this.relationship,
      patientName: patientName ?? this.patientName,
      provider: provider ?? this.provider,
      createdAt: createdAt ?? this.createdAt,
    );
  }
}
