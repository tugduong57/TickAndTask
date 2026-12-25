import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:tick_and_task/data/db/database.dart';

/// In-memory database for tests.
AppDatabase memoryDb() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  return AppDatabase(NativeDatabase.memory());
}

/// Clock that tests move by hand.
class FakeClock {
  FakeClock(this.now);

  DateTime now;

  DateTime call() => now;

  void advance(Duration d) => now = now.add(d);
}
