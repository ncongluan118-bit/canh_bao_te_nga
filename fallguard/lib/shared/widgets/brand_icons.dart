import 'package:flutter/material.dart';

/// Biểu tượng Google chuẩn thiết kế
class GoogleIcon extends StatelessWidget {
  final double size;
  const GoogleIcon({super.key, this.size = 20});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.white,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.1),
            blurRadius: 2,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: Center(
        child: Text(
          'G',
          style: TextStyle(
            color: const Color(0xFF4285F4),
            fontSize: size * 0.75,
            fontWeight: FontWeight.w900,
            fontFamily: 'Roboto',
            height: 1.0,
          ),
        ),
      ),
    );
  }
}

/// Biểu tượng Facebook chuẩn thương hiệu
class FacebookIcon extends StatelessWidget {
  final double size;
  final Color iconColor;
  final Color bgColor;

  const FacebookIcon({
    super.key,
    this.size = 20,
    this.iconColor = Colors.white,
    this.bgColor = const Color(0xFF1877F2),
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: bgColor,
      ),
      child: Center(
        child: Text(
          'f',
          style: TextStyle(
            color: iconColor,
            fontSize: size * 0.8,
            fontWeight: FontWeight.w900,
            fontFamily: 'Roboto',
            height: 1.0,
          ),
        ),
      ),
    );
  }
}
