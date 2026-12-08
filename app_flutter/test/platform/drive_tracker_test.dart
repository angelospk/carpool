import 'package:carpool/platform/drive_tracker.dart';
import 'package:flutter_test/flutter_test.dart';

import '../ui/harness.dart';

void main() {
  late MemoryDriveMemory memory;

  setUp(() {
    memory = MemoryDriveMemory();
    DriveTracker.memory = memory;
  });

  test('a drive the app was killed during starts sharing again on the next launch', () async {
    await memory.write('occ1');
    final f = fakeApi({});
    final started = <String>[];
    await DriveTracker.resume(f.api, start: (api, id) async => started.add(id));
    expect(started, ['occ1']);
  });

  test('with no drive remembered, a launch starts nothing', () async {
    final f = fakeApi({});
    final started = <String>[];
    await DriveTracker.resume(f.api, start: (api, id) async => started.add(id));
    expect(started, isEmpty);
  });

  test('«Τέλος» forgets the drive and tells the server', () async {
    await memory.write('occ1');
    final f = fakeApi({'DELETE /v1/trips/occ1/position': const NoContent()});
    await DriveTracker.stop(f.api, 'occ1');
    expect(await memory.read(), isNull);
    expect(f.calls, contains('DELETE /v1/trips/occ1/position'));
  });

  test('after a sign-out, the next account does not pick up the last one\'s drive', () async {
    await memory.write('occ1');
    final f = fakeApi({'DELETE /v1/trips/occ1/position': const NoContent()});
    // What sign-out does before it forgets the tokens.
    await DriveTracker.stop(f.api, null);
    final started = <String>[];
    await DriveTracker.resume(f.api, start: (api, id) async => started.add(id));
    expect(started, isEmpty);
  });

  test('a stop that cannot reach the server still forgets the drive', () async {
    await memory.write('occ1');
    final f = fakeApi({'DELETE /v1/trips/occ1/position': const Fail(500, 'internal')});
    await DriveTracker.stop(f.api, 'occ1');
    expect(await memory.read(), isNull);
  });
}
