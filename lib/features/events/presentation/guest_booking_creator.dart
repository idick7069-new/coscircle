import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../core/models/event.dart';
import '../../../core/models/participant.dart';
import 'event_booking_share_page.dart';

class GuestBookingCreatorPage extends StatefulWidget {
  const GuestBookingCreatorPage({super.key, this.events = const []});
  final List<CosEvent> events;
  @override
  State<GuestBookingCreatorPage> createState() =>
      _GuestBookingCreatorPageState();
}

class _GuestBookingCreatorPageState extends State<GuestBookingCreatorPage> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController(),
      _cn = TextEditingController(),
      _character = TextEditingController(),
      _message = TextEditingController();
  DateTimeRange _dates = DateTimeRange(
    start: DateUtils.dateOnly(DateTime.now()),
    end: DateUtils.dateOnly(DateTime.now()),
  );
  String _selected = 'custom';
  @override
  void dispose() {
    for (final c in [_name, _cn, _character, _message]) {
      c.dispose();
    }
    super.dispose();
  }

  void _select(String? id) {
    if (id == null) return;
    setState(() {
      _selected = id;
      if (id == 'custom') return;
      final event = widget.events.firstWhere((e) => e.id == id);
      _name.text = event.name;
      final end = event.endDate.difference(event.startDate).inDays > 2
          ? event.startDate.add(const Duration(days: 2))
          : event.endDate;
      _dates = DateTimeRange(start: event.startDate, end: end);
    });
  }

  Future<void> _pickDates() async {
    final range = await showDateRangePicker(
      context: context,
      initialDateRange: _dates,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
      helpText: '選擇預定日期（最多 3 天）',
    );
    if (range == null || !mounted) return;
    if (range.duration.inDays > 2) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('一張預定圖最多放 3 天，請縮短日期範圍。')));
      return;
    }
    setState(() => _dates = range);
  }

  void _create() {
    if (!(_form.currentState?.validate() ?? false)) return;
    final event = CosEvent(
      id: 'guest',
      name: _name.text.trim(),
      category: '自訂活動',
      startDate: _dates.start,
      endDate: _dates.end,
      venue: '',
      detailedAddress: '',
      fee: '',
      organizer: '',
      description: '',
    );
    final bookings = [
      for (var day = 1; day <= _dates.duration.inDays + 1; day++)
        EventParticipant(
          userId: 'guest',
          nickname: _cn.text.trim(),
          role: 'coser',
          dayIndex: day,
          characterName: _character.text.trim(),
          message: _message.text.trim(),
        ),
    ];
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => EventBookingSharePage(event: event, bookings: bookings),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('免登入製作預定圖')),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Form(
            key: _form,
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Text(
                  '你的下一場，做成一張圖。',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 8),
                const Text(
                  '填好場次與角色，接著上傳照片、調整文字和配色，再匯出圖片。照片只在這個頁面處理；關閉或重新整理會清除未匯出的內容。',
                ),
                const SizedBox(height: 24),
                DropdownButtonFormField<String>(
                  initialValue: _selected,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: '帶入近期場次'),
                  items: [
                    const DropdownMenuItem(
                      value: 'custom',
                      child: Text('自行填寫活動'),
                    ),
                    ...widget.events.map(
                      (e) => DropdownMenuItem(
                        value: e.id,
                        child: Text(e.name, overflow: TextOverflow.ellipsis),
                      ),
                    ),
                  ],
                  onChanged: _select,
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _name,
                  decoration: const InputDecoration(labelText: '活動名稱'),
                  maxLength: 80,
                  validator: (v) =>
                      (v?.trim().isEmpty ?? true) ? '請填寫活動名稱' : null,
                ),
                OutlinedButton.icon(
                  onPressed: _pickDates,
                  icon: const Icon(Icons.calendar_month_outlined),
                  label: Text(
                    '${DateFormat('yyyy/MM/dd').format(_dates.start)} — ${DateFormat('MM/dd').format(_dates.end)}',
                  ),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _cn,
                  decoration: const InputDecoration(labelText: '你的 CN'),
                  maxLength: 30,
                ),
                TextFormField(
                  controller: _character,
                  decoration: const InputDecoration(
                    labelText: '角色名稱（可在編輯器逐日修改）',
                  ),
                  maxLength: 80,
                ),
                TextFormField(
                  controller: _message,
                  decoration: const InputDecoration(labelText: '備註'),
                  maxLength: 200,
                  maxLines: 2,
                ),
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: _create,
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('開始編輯預定圖'),
                ),
                const SizedBox(height: 12),
                const Text('這裡只製作圖片，不會替你發布活動預定或貼文。'),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
