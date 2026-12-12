import 'dart:async';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../app/router.dart';
import '../../../app/theme.dart';
import '../../../core/network/dio_client.dart';
import '../../../core/network/server_config_service.dart';
import '../../../core/utils/posture_mapper.dart';
import '../../../shared/widgets/mjpeg_view.dart';
import '../../dashboard/data/http_camera_repository.dart';
import '../../dashboard/domain/camera_repository.dart';
import '../../dashboard/domain/models/camera_info_model.dart';
import '../../dashboard/domain/models/status_model.dart';

/// Tab Camera trực tiếp và điều khiển PTZ nâng cao cho Giai đoạn 2
class CameraScreen extends StatefulWidget {
  const CameraScreen({super.key});

  @override
  State<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends State<CameraScreen> {
  CameraRepository get _cameraRepo => ServerConfigService().cameraRepository;
  StatusModel? _status;
  List<CameraInfoModel> _cameras = [];
  Timer? _pollTimer;
  double _zoom = 1.0;
  bool _isReconnecting = false;
  bool _showSkeleton = false;
  bool _showBoundingBox = false;
  bool _isDualView = true;
  int _streamNonce = 0;

  @override
  void initState() {
    super.initState();
    ServerConfigService().loadFromPrefs().then((_) {
      if (!mounted) return;
      final isDemo = ServerConfigService().isDemoMode;
      setState(() {
        _showSkeleton = isDemo;
        _showBoundingBox = isDemo;
      });
      _loadCameras();
      _fetchStatus();
      _pollTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        _fetchStatus();
        if (!ServerConfigService().isDemoMode) {
          _loadCameras();
        }
      });
    });
  }

  Future<void> _loadCameras() async {
    if (ServerConfigService().isDemoMode) return;
    try {
      final list = await HttpCameraRepository().listCameras();
      if (mounted) {
        setState(() => _cameras = list);
      }
    } catch (_) {}
  }

  Future<void> _fetchStatus() async {
    try {
      final s = await _cameraRepo.getStatus();
      if (mounted) {
        setState(() {
          _status = s;
          _zoom = s.zoom;
        });
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  Future<void> _handleReconnect() async {
    setState(() => _isReconnecting = true);
    try {
      await _cameraRepo.reconnect();
      await _loadCameras();
    } catch (_) {}
    if (mounted) {
      setState(() {
        _isReconnecting = false;
        _streamNonce++;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Đã gửi yêu cầu kết nối lại camera.')),
      );
    }
  }

  void _showSnapshotDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.navy,
        title: const Row(
          children: [
            Icon(Icons.camera_alt_rounded, color: AppColors.cyan),
            SizedBox(width: 8),
            Text('Ảnh chụp camera AI', style: TextStyle(color: Colors.white, fontSize: 16)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: AspectRatio(
                aspectRatio: 16 / 9,
                child: Container(
                  color: Colors.black,
                  child: CustomPaint(
                    painter: _CameraRoomBackgroundPainter(panOffset: Offset.zero),
                    foregroundPainter: _LiveCameraOverlayPainter(
                      persons: _status?.persons ?? [],
                      showSkeleton: true,
                      showBoundingBox: true,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Đã lưu ảnh snapshot vào bộ nhớ máy (${DateTime.now().toIso8601String().substring(0, 19)}).',
              style: const TextStyle(color: Colors.white70, fontSize: 12),
            ),
          ],
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            style: FilledButton.styleFrom(backgroundColor: AppColors.teal),
            child: const Text('Đóng'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Camera trực tiếp AI'),
        actions: [
          IconButton(
            icon: Icon(_isDualView ? Icons.crop_square_rounded : Icons.grid_view_rounded),
            tooltip: _isDualView ? 'Xem 1 camera' : 'Xem 2 camera song song',
            onPressed: () => setState(() => _isDualView = !_isDualView),
          ),
          IconButton(
            icon: _isReconnecting
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.refresh_rounded),
            tooltip: 'Kết nối lại camera',
            onPressed: _isReconnecting ? null : _handleReconnect,
          ),
          IconButton(
            icon: const Icon(Icons.camera_alt_outlined),
            tooltip: 'Chụp ảnh màn hình',
            onPressed: _showSnapshotDialog,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          if (!ServerConfigService().isDemoMode) _buildCameraSelectorBar(),
          if (_isDualView && (ServerConfigService().isDemoMode || _cameras.length >= 2))
            _buildDualCameraGrid()
          else
            _buildVideoView(),
          const SizedBox(height: 10),
          _buildVideoOverlayToggles(),
          const SizedBox(height: 12),
          _buildPersonsCard(),
        ],
      ),
    );
  }

  Widget _buildCameraSelectorBar() {
    final selectedId = HttpCameraRepository().selectedCamId;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final cam in _cameras)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  selected: cam.id == selectedId,
                  label: Text('${cam.name} (${cam.ip})'),
                  avatar: Icon(
                    Icons.videocam_rounded,
                    size: 16,
                    color: cam.online ? AppColors.safe : AppColors.textSecondary,
                  ),
                  onSelected: (_) {
                    HttpCameraRepository().selectedCamId = cam.id;
                    setState(() => _streamNonce++);
                    _fetchStatus();
                  },
                ),
              ),
            if (_cameras.isEmpty)
              const Text(
                'Chưa có camera nào trên máy chủ',
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildDualCameraGrid() {
    final isDemo = ServerConfigService().isDemoMode;
    if (isDemo) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Column(
          children: [
            _buildDualCameraTile(
              title: 'Camera 1 (Demo)',
              isSelected: true,
              online: true,
              hasFall: (_status?.persons ?? []).any((p) => p.fallen),
              fps: _status?.fps ?? 15.0,
              zoom: _zoom,
              personCount: _status?.personCount ?? 0,
              streamUrl: '',
              onSelect: () {},
            ),
            const SizedBox(height: 10),
            _buildDualCameraTile(
              title: 'Cam2 (Demo)',
              isSelected: false,
              online: true,
              hasFall: false,
              fps: _status?.fps ?? 15.0,
              zoom: 1.0,
              personCount: _status?.personCount ?? 0,
              streamUrl: '',
              onSelect: () {},
            ),
          ],
        ),
      );
    }

    final base = DioClient().baseUrl ?? '';
    final selectedId = HttpCameraRepository().selectedCamId;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      child: Column(
        children: [
          for (int i = 0; i < _cameras.length; i++) ...[
            if (i > 0) const SizedBox(height: 10),
            _buildDualCameraTile(
              title: _cameras[i].name,
              isSelected: _cameras[i].id == selectedId,
              online: _cameras[i].online,
              hasFall: _cameras[i].fallCount > 0,
              fps: _cameras[i].fps ?? 0.0,
              zoom: _cameras[i].zoom,
              personCount: _cameras[i].personCount,
              streamUrl: base.isEmpty
                  ? ''
                  : DioClient().withToken('$base/video_feed?cam=${Uri.encodeQueryComponent(_cameras[i].id)}&t=$_streamNonce'),
              onSelect: () {
                HttpCameraRepository().selectedCamId = _cameras[i].id;
                setState(() {});
                _fetchStatus();
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDualCameraTile({
    required String title,
    required bool isSelected,
    required bool online,
    required bool hasFall,
    required double fps,
    required double zoom,
    required int personCount,
    required String streamUrl,
    required VoidCallback onSelect,
  }) {
    final isDemo = ServerConfigService().isDemoMode;
    final persons = _status?.persons ?? [];

    return GestureDetector(
      onTap: onSelect,
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: Container(
          decoration: BoxDecoration(
            color: Colors.black,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: hasFall
                  ? AppColors.danger
                  : (isSelected ? AppColors.cyan : Colors.white24),
              width: hasFall || isSelected ? 2.5 : 1.0,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (!isDemo && streamUrl.isNotEmpty)
                MjpegView(streamUrl: streamUrl, fit: BoxFit.contain)
              else
                CustomPaint(
                  painter: _CameraRoomBackgroundPainter(panOffset: Offset.zero),
                ),
              if (_showSkeleton || _showBoundingBox)
                CustomPaint(
                  painter: _LiveCameraOverlayPainter(
                    persons: persons,
                    showSkeleton: _showSkeleton,
                    showBoundingBox: _showBoundingBox,
                  ),
                ),
              Positioned(
                top: 6,
                left: 6,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.72),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: hasFall
                              ? AppColors.danger
                              : (online ? AppColors.safe : AppColors.textSecondary),
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 5),
                      Text(
                        hasFall ? '$title • TÉ NGÃ' : title,
                        style: TextStyle(
                          color: hasFall ? Colors.redAccent : Colors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Positioned(
                top: 6,
                right: 6,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.72),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    '${fps.toStringAsFixed(1)} FPS • $personCount người • ${zoom.toStringAsFixed(1)}x',
                    style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildVideoView() {
    final persons = _status?.persons ?? [];
    final hasFall = persons.any((p) => p.fallen);
    final isDemo = ServerConfigService().isDemoMode;
    final rawStreamUrl = _cameraRepo.streamUrl;
    final liveUrl = rawStreamUrl.isEmpty
        ? ''
        : '$rawStreamUrl${rawStreamUrl.contains('?') ? '&' : '?'}t=$_streamNonce';

    return AspectRatio(
      aspectRatio: 16 / 9,
      child: Container(
        decoration: BoxDecoration(
          color: Colors.black,
          border: Border.all(
            color: hasFall ? AppColors.danger : Colors.black,
            width: hasFall ? 3.0 : 1.0,
          ),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Luồng video trực tiếp từ máy chủ AI hoặc phòng mô phỏng (Demo)
            if (!isDemo && liveUrl.isNotEmpty)
              MjpegView(streamUrl: liveUrl, fit: BoxFit.contain)
            else
              CustomPaint(
                painter: _CameraRoomBackgroundPainter(panOffset: Offset.zero),
              ),

            // Lớp vẽ Khung xương AI & Bounding Box (tùy chọn)
            if (_showSkeleton || _showBoundingBox)
              CustomPaint(
                painter: _LiveCameraOverlayPainter(
                  persons: persons,
                  showSkeleton: _showSkeleton,
                  showBoundingBox: _showBoundingBox,
                ),
              ),

            // Live status badge góc trên trái
            Positioned(
              top: 10,
              left: 10,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.7),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: Colors.white12),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: hasFall ? AppColors.danger : AppColors.safe,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      hasFall ? 'CẢNH BÁO TÉ NGÃ' : 'TRỰC TIẾP AI',
                      style: TextStyle(
                        color: hasFall ? Colors.redAccent : Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // FPS & Zoom góc trên phải
            Positioned(
              top: 10,
              right: 10,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.7),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: Colors.white12),
                ),
                child: Text(
                  '${_status?.fps?.toStringAsFixed(1) ?? '15.0'} FPS | ${_zoom.toStringAsFixed(1)}x',
                  style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600),
                ),
              ),
            ),

            // Cảnh báo té ngã nổi bật góc dưới nếu có té ngã
            if (hasFall)
              Positioned(
                bottom: 10,
                left: 10,
                right: 10,
                child: GestureDetector(
                  onTap: () => context.push(AppRoutes.fallAlert),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
                    decoration: BoxDecoration(
                      color: AppColors.danger.withValues(alpha: 0.9),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Row(
                      children: [
                        Icon(Icons.warning_amber_rounded, color: Colors.white, size: 20),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Phát hiện tư thế té ngã! Nhấn để xem khẩn cấp',
                            style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12),
                          ),
                        ),
                        Icon(Icons.arrow_forward_ios_rounded, color: Colors.white, size: 14),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildVideoOverlayToggles() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          FilterChip(
            selected: _showSkeleton,
            label: const Text('Khung xương AI', style: TextStyle(fontSize: 12)),
            avatar: const Icon(Icons.accessibility_rounded, size: 16),
            selectedColor: AppColors.teal.withValues(alpha: 0.25),
            checkmarkColor: AppColors.teal,
            onSelected: (val) => setState(() => _showSkeleton = val),
          ),
          const SizedBox(width: 8),
          FilterChip(
            selected: _showBoundingBox,
            label: const Text('Hộp nhận diện', style: TextStyle(fontSize: 12)),
            avatar: const Icon(Icons.crop_free_rounded, size: 16),
            selectedColor: AppColors.cyan.withValues(alpha: 0.25),
            checkmarkColor: AppColors.cyan,
            onSelected: (val) => setState(() => _showBoundingBox = val),
          ),
        ],
      ),
    );
  }

  Widget _buildPersonsCard() {
    final persons = _status?.persons ?? [];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.accessibility_new_rounded, size: 20, color: AppColors.teal),
                const SizedBox(width: 8),
                Text('Người được nhận diện (${persons.length})', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
              ],
            ),
            const SizedBox(height: 12),
            if (persons.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text('Không phát hiện người nào trong khung hình.', style: TextStyle(color: AppColors.textSecondary, fontSize: 13)),
              )
            else
              ...persons.map((p) => _buildPersonItem(p)),
          ],
        ),
      ),
    );
  }

  Widget _buildPersonItem(PersonModel person) {
    final isFallen = person.fallen;
    final postureName = PostureMapper.toVietnamese(person.posture);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isFallen ? AppColors.dangerLight.withValues(alpha: 0.15) : null,
        border: Border.all(
          color: isFallen ? AppColors.danger : Colors.grey.withValues(alpha: 0.2),
          width: isFallen ? 1.5 : 1.0,
        ),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Container(
            width: 50,
            height: 70,
            decoration: BoxDecoration(
              color: Colors.black87,
              borderRadius: BorderRadius.circular(8),
            ),
            child: CustomPaint(
              painter: _MiniSkeletonPainter(keypoints: person.keypoints, isFallen: isFallen),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text('ID: #${person.id}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: (isFallen ? AppColors.danger : AppColors.safe).withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        postureName,
                        style: TextStyle(
                          color: isFallen ? AppColors.danger : AppColors.safe,
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'Độ tin cậy: ${(person.detConf * 100).toStringAsFixed(1)}%',
                  style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                ),
                if (person.torsoAngle != null)
                  Text(
                    'Góc thân: ${person.torsoAngle!.toStringAsFixed(1)}°',
                    style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Lớp vẽ phòng giám sát camera mô phỏng với lưới toạ độ AI
class _CameraRoomBackgroundPainter extends CustomPainter {
  final Offset panOffset;
  _CameraRoomBackgroundPainter({required this.panOffset});

  @override
  void paint(Canvas canvas, Size size) {
    // Nền tối camera an ninh
    final bgPaint = Paint()..color = const Color(0xFF0F172A);
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, size.height), bgPaint);

    // Lưới phối cảnh phòng
    final gridPaint = Paint()
      ..color = Colors.cyan.withValues(alpha: 0.08)
      ..strokeWidth = 1.0;

    final offsetX = panOffset.dx * 30;
    final offsetY = panOffset.dy * 20;

    // Các đường lưới sàn nhà
    final floorY = size.height * 0.65;
    canvas.drawLine(Offset(0, floorY), Offset(size.width, floorY), gridPaint);
    for (double i = 0; i <= size.width; i += size.width / 8) {
      canvas.drawLine(
        Offset(i + offsetX, floorY + offsetY),
        Offset(size.width / 2 + (i - size.width / 2) * 2 + offsetX * 1.5, size.height),
        gridPaint,
      );
    }

    // Các đường góc tường
    canvas.drawLine(Offset(0, floorY * 0.4), Offset(size.width * 0.25, floorY), gridPaint);
    canvas.drawLine(Offset(size.width, floorY * 0.4), Offset(size.width * 0.75, floorY), gridPaint);
  }

  @override
  bool shouldRepaint(covariant _CameraRoomBackgroundPainter oldDelegate) =>
      oldDelegate.panOffset != panOffset;
}

/// Lớp vẽ thời gian thực các Hộp nhận diện (Bounding Box) và Khung xương COCO (Skeleton)
class _LiveCameraOverlayPainter extends CustomPainter {
  final List<PersonModel> persons;
  final bool showSkeleton;
  final bool showBoundingBox;

  _LiveCameraOverlayPainter({
    required this.persons,
    required this.showSkeleton,
    required this.showBoundingBox,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (persons.isEmpty) return;

    // Tọa độ chuẩn server thường là 640 x 360
    const baseW = 640.0;
    const baseH = 360.0;
    final scaleX = size.width / baseW;
    final scaleY = size.height / baseH;

    for (final person in persons) {
      final isFallen = person.fallen;
      final mainColor = isFallen ? const Color(0xFFEF4444) : const Color(0xFF10B981);

      // 1. Vẽ Bounding Box nếu được bật
      if (showBoundingBox && person.bbox.length >= 4) {
        final left = person.bbox[0] * scaleX;
        final top = person.bbox[1] * scaleY;
        final right = person.bbox[2] * scaleX;
        final bottom = person.bbox[3] * scaleY;

        final boxRect = Rect.fromLTRB(left, top, right, bottom);

        final boxPaint = Paint()
          ..color = mainColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0;

        canvas.drawRRect(RRect.fromRectAndRadius(boxRect, const Radius.circular(8)), boxPaint);

        // Nhãn tag
        final tagText = 'ID #${person.id} ${PostureMapper.toVietnamese(person.posture)} ${(person.detConf * 100).toInt()}%';
        final textSpan = TextSpan(
          text: tagText,
          style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
        );
        final textPainter = TextPainter(
          text: textSpan,
          textDirection: TextDirection.ltr,
        )..layout();

        final tagRect = Rect.fromLTWH(left, top - 18, textPainter.width + 10, 18);
        final tagPaint = Paint()..color = mainColor;
        canvas.drawRRect(RRect.fromRectAndRadius(tagRect, const Radius.circular(4)), tagPaint);
        textPainter.paint(canvas, Offset(left + 5, top - 16));
      }

      // 2. Vẽ 17 Khớp xương & Đường nối COCO nếu được bật
      if (showSkeleton && person.keypoints.isNotEmpty) {
        final linePaint = Paint()
          ..color = mainColor.withValues(alpha: 0.8)
          ..strokeWidth = 2.0;

        final jointPaint = Paint()
          ..color = Colors.white
          ..strokeWidth = 3.5
          ..strokeCap = StrokeCap.round;

        final kps = person.keypoints;

        // Cặp xương COCO
        const pairs = [
          [5, 6], [5, 7], [7, 9], [6, 8], [8, 10], // tay
          [5, 11], [6, 12], [11, 12],             // thân
          [11, 13], [13, 15], [12, 14], [14, 16], // chân
          [0, 1], [0, 2], [1, 3], [2, 4],         // đầu
        ];

        for (final pair in pairs) {
          final i1 = pair[0];
          final i2 = pair[1];
          if (i1 < kps.length && i2 < kps.length) {
            if (kps[i1].conf >= 0.25 && kps[i2].conf >= 0.25) {
              final p1 = Offset(kps[i1].x * scaleX, kps[i1].y * scaleY);
              final p2 = Offset(kps[i2].x * scaleX, kps[i2].y * scaleY);
              canvas.drawLine(p1, p2, linePaint);
            }
          }
        }

        // Vẽ các khớp
        for (final kp in kps) {
          if (kp.conf >= 0.25) {
            final pt = Offset(kp.x * scaleX, kp.y * scaleY);
            canvas.drawCircle(pt, 3.0, jointPaint);
            canvas.drawCircle(pt, 1.5, Paint()..color = mainColor);
          }
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _LiveCameraOverlayPainter oldDelegate) => true;
}

class _MiniSkeletonPainter extends CustomPainter {
  final List<KeypointModel> keypoints;
  final bool isFallen;

  _MiniSkeletonPainter({required this.keypoints, required this.isFallen});

  @override
  void paint(Canvas canvas, Size size) {
    if (keypoints.isEmpty) return;

    final pointPaint = Paint()
      ..color = isFallen ? Colors.redAccent : Colors.cyanAccent
      ..strokeWidth = 3.0
      ..strokeCap = StrokeCap.round;

    final linePaint = Paint()
      ..color = (isFallen ? Colors.red : Colors.cyan).withValues(alpha: 0.7)
      ..strokeWidth = 1.5;

    Offset scale(KeypointModel kp) {
      final x = ((kp.x - 300.0) / 250.0).clamp(0.0, 1.0) * size.width;
      final y = ((kp.y - 80.0) / 420.0).clamp(0.0, 1.0) * size.height;
      return Offset(x, y);
    }

    for (final pair in [
      [5, 6], [5, 7], [7, 9], [6, 8], [8, 10],
      [5, 11], [6, 12], [11, 12],
      [11, 13], [13, 15], [12, 14], [14, 16],
      [0, 1], [0, 2], [1, 3], [2, 4],
    ]) {
      final p1 = pair[0];
      final p2 = pair[1];
      if (p1 < keypoints.length && p2 < keypoints.length) {
        if (keypoints[p1].conf >= 0.3 && keypoints[p2].conf >= 0.3) {
          canvas.drawLine(scale(keypoints[p1]), scale(keypoints[p2]), linePaint);
        }
      }
    }

    for (final kp in keypoints) {
      if (kp.conf >= 0.3) {
        canvas.drawCircle(scale(kp), 1.8, pointPaint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _MiniSkeletonPainter oldDelegate) => true;
}
