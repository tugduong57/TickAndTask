import 'package:flutter_test/flutter_test.dart';
import 'package:tick_and_task/data/db/database.dart';
import 'package:tick_and_task/domain/messages.dart';

Task _task({String? date, String? time, TaskStatus status = TaskStatus.open}) =>
    Task(
      id: 't',
      title: 'T',
      deadlineDate: date,
      deadlineTime: time,
      status: status,
      note: '',
      noteText: '',
      createdAt: 0,
      updatedAt: 0,
      dirty: false,
    );

TaskMessage _msg(int offset, {MessageMode mode = MessageMode.deadline}) =>
    TaskMessage(
      id: 'm',
      taskId: 't',
      body: 'x',
      mode: mode,
      offsetMinutes: offset,
      updatedAt: 0,
      dirty: false,
    );

void main() {
  final now = DateTime(2026, 11, 12, 9, 41);

  test('Untimed Deadline anchors at the reminder hour', () {
    final t = _task(date: '2026-11-13');
    expect(messageTime(_msg(0), t, 8 * 60), DateTime(2026, 11, 13, 8));
    expect(messageTime(_msg(-60), t, 8 * 60), DateTime(2026, 11, 13, 7));
  });

  test('States', () {
    final t = _task(date: '2026-11-12', time: '17:00');
    expect(messageState(_msg(-60), t, now, 480), MessageState.scheduled);
    expect(messageState(_msg(-600), t, now, 480), MessageState.sent);
    expect(
      messageState(
        _msg(-60),
        _task(date: '2026-11-12', time: '17:00', status: TaskStatus.pass),
        now,
        480,
      ),
      MessageState.skipped,
    );
    expect(messageState(_msg(0), _task(), now, 480), MessageState.noDeadline);
  });

  test('Descriptions', () {
    expect(describeTiming(_msg(0)), 'Lúc Deadline');
    expect(describeTiming(_msg(-90)), 'Trước Deadline 1 giờ 30 phút');
    expect(describeTiming(_msg(1440)), 'Sau Deadline 1 ngày');
  });

  test('Chat and log messages are always sent and support pinning', () {
    final chatPinned = _msg(1, mode: MessageMode.chat);
    final chatNormal = _msg(0, mode: MessageMode.chat);
    final logMsg = _msg(0, mode: MessageMode.log);
    expect(chatPinned.isChat, isTrue);
    expect(chatPinned.isPinned, isTrue);
    expect(chatNormal.isPinned, isFalse);
    expect(chatPinned.isScheduledKind, isFalse);
    expect(logMsg.isLog, isTrue);
    expect(logMsg.isScheduledKind, isFalse);
    expect(messageState(chatPinned, _task(), now, 480), MessageState.sent);
    expect(messageState(logMsg, _task(), now, 480), MessageState.sent);
  });
}
