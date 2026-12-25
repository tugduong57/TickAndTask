import 'package:flutter_test/flutter_test.dart';
import 'package:tick_and_task/services/image_download.dart';

void main() {
  test('Downloaded image names carry the time and the image number', () {
    final now = DateTime(2026, 11, 7, 9, 5);
    expect(downloadName(now), 'tick_and_task_20261107_0905.jpg');
    expect(downloadName(now, 2), 'tick_and_task_20261107_0905_2.jpg');
  });
}
