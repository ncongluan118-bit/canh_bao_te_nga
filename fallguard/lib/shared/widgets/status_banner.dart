import 'package:flutter/material.dart';
import '../../app/theme.dart';

/// Banner cảnh báo khẩn cấp màu đỏ nhấp nháy trên đầu màn hình
class FallAlertBanner extends StatefulWidget {
  final VoidCallback? onTap;

  const FallAlertBanner({super.key, this.onTap});

  @override
  State<FallAlertBanner> createState() => _FallAlertBannerState();
}

class _FallAlertBannerState extends State<FallAlertBanner>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _opacityAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    )..repeat(reverse: true);
    _opacityAnimation = Tween<double>(begin: 0.75, end: 1.0).animate(_controller);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _opacityAnimation,
      builder: (context, child) {
        return Container(
          color: AppColors.danger.withValues(alpha: _opacityAnimation.value),
          child: SafeArea(
            bottom: false,
            child: InkWell(
              onTap: widget.onTap,
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: Row(
                  children: [
                    Icon(Icons.warning_amber_rounded, color: Colors.white, size: 24),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'CẢNH BÁO TÉ NGÃ! Nhấn để kiểm tra ngay',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                      ),
                    ),
                    Icon(Icons.chevron_right, color: Colors.white),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
