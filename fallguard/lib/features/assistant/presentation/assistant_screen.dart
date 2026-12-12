import 'package:flutter/material.dart';
import '../../../app/theme.dart';
import '../../iot/data/mock_iot_repository.dart';
import '../../iot/domain/models/iot_state_model.dart';

/// Tab Trợ lý hỏi đáp AI & Giọng nói
class AssistantScreen extends StatefulWidget {
  const AssistantScreen({super.key});

  @override
  State<AssistantScreen> createState() => _AssistantScreenState();
}

class _AssistantScreenState extends State<AssistantScreen> {
  final _inputController = TextEditingController();
  final _scrollController = ScrollController();
  final List<_ChatMessage> _messages = [];

  bool _isListening = false;
  bool _ttsEnabled = true;

  final _quickChips = [
    'Thời tiết hôm nay',
    'Tình trạng hiện tại',
    'Cảnh báo gần đây',
    'Bật đèn nhà vệ sinh',
  ];

  @override
  void initState() {
    super.initState();
    _messages.add(
      _ChatMessage(
        text: 'Xin chào! Tôi là Trợ lý Cảnh báo té ngã. Bạn có thể hỏi tôi về thời tiết, tình trạng an toàn của người thân, xem cảnh báo hoặc ra lệnh điều khiển thiết bị.',
        isUser: false,
        time: DateTime.now(),
      ),
    );
  }

  @override
  void dispose() {
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _sendMessage(String query) {
    if (query.trim().isEmpty) return;
    final text = query.trim();
    _inputController.clear();

    setState(() {
      _messages.add(_ChatMessage(text: text, isUser: true, time: DateTime.now()));
    });
    _scrollToBottom();

    // Phản hồi thông minh mẫu cho Giai đoạn 1 (trước khi nối Open-Meteo & Wiki ở Giai đoạn 4)
    Future.delayed(const Duration(milliseconds: 600), () {
      String reply;
      final lower = text.toLowerCase();
      if (lower.contains('thời tiết') || lower.contains('mưa') || lower.contains('nắng')) {
        reply = 'Thời tiết TP. Hồ Chí Minh hiện tại: 29°C, nhiều mây, độ ẩm 75%, khả năng mưa 20%. Bạn có muốn xem dự báo 3 ngày tới không?';
      } else if (lower.contains('tình trạng') || lower.contains('có ai ngã') || lower.contains('an toàn')) {
        reply = 'Hiện tại hệ thống đang ở trạng thái [AN TOÀN]. Có 1 người trong phòng, tư thế đứng/ngồi bình thường, không ghi nhận dấu hiệu té ngã.';
      } else if (lower.contains('cảnh báo')) {
        reply = 'Lần ghi nhận cảnh báo gần nhất là 42 phút trước: Phát hiện té ngã tại phòng khách. Đã được gửi thông báo tới người chăm sóc.';
      } else if (lower.contains('bật đèn') || (lower.contains('bật') && lower.contains('đèn'))) {
        MockIotRepository().send(IotTarget.bathroomLight, 'on');
        reply = '💡 Đã gửi lệnh [Bật đèn phòng tắm] thành công!';
      } else if (lower.contains('tắt đèn') || (lower.contains('tắt') && lower.contains('đèn'))) {
        MockIotRepository().send(IotTarget.bathroomLight, 'off');
        reply = '💡 Đã gửi lệnh [Tắt đèn phòng tắm] thành công!';
      } else if (lower.contains('bật còi') || lower.contains('hú còi') || lower.contains('báo động')) {
        MockIotRepository().send(IotTarget.alarm, 'on');
        reply = '🚨 Đã kích hoạt [Còi báo động khẩn cấp]!';
      } else if (lower.contains('tắt còi')) {
        MockIotRepository().send(IotTarget.alarm, 'off');
        reply = '🔕 Đã gửi lệnh [Tắt còi báo động] thành công!';
      } else {
        reply = 'Tôi đã nhận được câu hỏi: "$text". Tôi có thể hỗ trợ bạn tra cứu thời tiết, tình trạng an toàn, lịch sử cảnh báo và điều khiển IoT.';
      }

      if (mounted) {
        setState(() {
          _messages.add(_ChatMessage(text: reply, isUser: false, time: DateTime.now()));
        });
        _scrollToBottom();
      }
    });
  }

  void _scrollToBottom() {
    Future.delayed(const Duration(milliseconds: 100), () {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Trợ lý Cảnh báo té ngã'),
        actions: [
          IconButton(
            icon: Icon(_ttsEnabled ? Icons.volume_up_rounded : Icons.volume_off_rounded),
            tooltip: 'Đọc to câu trả lời',
            onPressed: () {
              setState(() => _ttsEnabled = !_ttsEnabled);
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(_ttsEnabled ? 'Đã bật phát âm thanh TTS' : 'Đã tắt âm thanh TTS'),
                  duration: const Duration(seconds: 1),
                ),
              );
            },
          ),
          IconButton(
            icon: const Icon(Icons.delete_sweep_rounded),
            tooltip: 'Xóa hội thoại',
            onPressed: () => setState(() => _messages.clear()),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView.builder(
              controller: _scrollController,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              itemCount: _messages.length,
              itemBuilder: (context, index) {
                final msg = _messages[index];
                return _buildChatBubble(msg);
              },
            ),
          ),
          _buildQuickChips(),
          _buildInputBar(),
        ],
      ),
    );
  }

  Widget _buildQuickChips() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      child: Row(
        children: _quickChips.map((chip) {
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ActionChip(
              avatar: const Icon(Icons.flash_on_rounded, size: 14, color: AppColors.teal),
              label: Text(chip, style: const TextStyle(fontSize: 12)),
              onPressed: () => _sendMessage(chip),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildChatBubble(_ChatMessage msg) {
    final isUser = msg.isUser;
    final align = isUser ? CrossAxisAlignment.end : CrossAxisAlignment.start;
    final bubbleColor = isUser ? AppColors.teal : Theme.of(context).cardTheme.color;
    final textColor = isUser ? Colors.white : Theme.of(context).textTheme.bodyMedium?.color;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Column(
        crossAxisAlignment: align,
        children: [
          Container(
            constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.78),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: bubbleColor,
              borderRadius: BorderRadius.only(
                topLeft: const Radius.circular(16),
                topRight: const Radius.circular(16),
                bottomLeft: Radius.circular(isUser ? 16 : 4),
                bottomRight: Radius.circular(isUser ? 4 : 16),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.05),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Text(msg.text, style: TextStyle(color: textColor, fontSize: 14, height: 1.35)),
          ),
        ],
      ),
    );
  }

  Widget _buildInputBar() {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      decoration: BoxDecoration(
        color: Theme.of(context).scaffoldBackgroundColor,
        border: Border(top: BorderSide(color: Colors.grey.withValues(alpha: 0.15))),
      ),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _inputController,
              decoration: InputDecoration(
                hintText: 'Hỏi tình trạng, thời tiết, lệnh...',
                hintStyle: const TextStyle(fontSize: 13),
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(24)),
              ),
              onSubmitted: _sendMessage,
            ),
          ),
          const SizedBox(width: 8),
          CircleAvatar(
            backgroundColor: _isListening ? AppColors.danger : AppColors.teal,
            radius: 22,
            child: IconButton(
              icon: Icon(_isListening ? Icons.stop : Icons.mic_rounded, color: Colors.white, size: 20),
              onPressed: () {
                setState(() => _isListening = !_isListening);
                if (_isListening) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Đang lắng nghe giọng nói tiếng Việt...'), duration: Duration(seconds: 2)),
                  );
                }
              },
            ),
          ),
          const SizedBox(width: 6),
          CircleAvatar(
            backgroundColor: AppColors.navy,
            radius: 22,
            child: IconButton(
              icon: const Icon(Icons.send_rounded, color: Colors.white, size: 18),
              onPressed: () => _sendMessage(_inputController.text),
            ),
          ),
        ],
      ),
    );
  }
}

class _ChatMessage {
  final String text;
  final bool isUser;
  final DateTime time;

  const _ChatMessage({required this.text, required this.isUser, required this.time});
}
