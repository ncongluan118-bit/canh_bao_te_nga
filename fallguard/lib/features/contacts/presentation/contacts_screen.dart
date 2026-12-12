import 'package:flutter/material.dart';
import '../../../app/theme.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/firebase/system_db.dart';
import '../../../core/network/dio_client.dart';
import '../../../core/network/server_config_service.dart';

/// Danh bạ khẩn cấp dùng chung cho node, app và web (tối đa 3 số, mỗi số từ 9 chữ số).
/// Node gọi số đầu tiên và nhắn SMS cho tất cả các số khi phát hiện té ngã.
class ContactsScreen extends StatefulWidget {
  const ContactsScreen({super.key});

  @override
  State<ContactsScreen> createState() => _ContactsScreenState();
}

class _ContactsScreenState extends State<ContactsScreen> {
  final _formKey = GlobalKey<FormState>();
  final _ctrls = List.generate(AppConstants.maxEmergencyContacts, (_) => TextEditingController());
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in _ctrls) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    var nums = SystemDb().lastContacts;
    if (nums.isEmpty && !ServerConfigService().isDemoMode) {
      try {
        final res = await DioClient().dio.get('/api/contacts');
        nums = ((res.data as Map)['numbers'] as List? ?? []).map((e) => e.toString()).toList();
      } catch (_) {}
    }
    for (var i = 0; i < _ctrls.length; i++) {
      _ctrls[i].text = i < nums.length ? nums[i] : '';
    }
    if (mounted) setState(() => _loading = false);
  }

  String? _validate(String? v) {
    final s = (v ?? '').replaceAll(RegExp(r'[\s.\-()]'), '');
    if (s.isEmpty) return null;
    if (!RegExp(r'^\+?\d{9,15}$').hasMatch(s)) return 'Số điện thoại phải có từ 9 chữ số';
    return null;
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final numbers = _ctrls
        .map((c) => c.text.replaceAll(RegExp(r'[\s.\-()]'), ''))
        .where((s) => s.isNotEmpty)
        .toList();
    if (numbers.toSet().length != numbers.length) {
      _snack('Các số không được trùng nhau', error: true);
      return;
    }
    if (ServerConfigService().isDemoMode) {
      _snack('Chế độ Demo: kết nối Server thật để lưu danh bạ.', error: true);
      return;
    }
    setState(() => _saving = true);
    try {
      // Server ghi lên Firebase -> node, web và các máy khác nhận ngay
      await DioClient().dio.post('/api/contacts', data: {'numbers': numbers, 'by': 'app'});
      _snack('Đã lưu. Node sẽ nhận danh bạ mới trong vài giây.');
    } catch (e) {
      _snack('Không lưu được: $e', error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _snack(String msg, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: error ? AppColors.danger : AppColors.safe),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Danh bạ khẩn cấp')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Form(
              key: _formKey,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  const Text(
                    'Khi phát hiện té ngã, node gọi điện tới số đầu tiên (gọi lại tối đa 2 lần nếu chưa có người nghe) '
                    'và nhắn SMS cho tất cả các số qua 4G.',
                    style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
                  ),
                  const SizedBox(height: 16),
                  for (var i = 0; i < _ctrls.length; i++) ...[
                    TextFormField(
                      controller: _ctrls[i],
                      keyboardType: TextInputType.phone,
                      validator: _validate,
                      decoration: InputDecoration(
                        labelText: i == 0 ? 'Số 1 — được gọi điện' : 'Số ${i + 1} — nhận SMS',
                        prefixIcon: Icon(i == 0 ? Icons.phone_in_talk_rounded : Icons.sms_rounded),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  FilledButton.icon(
                    onPressed: _saving ? null : _save,
                    icon: _saving
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.save_rounded),
                    label: const Text('Lưu danh bạ'),
                  ),
                ],
              ),
            ),
    );
  }
}
