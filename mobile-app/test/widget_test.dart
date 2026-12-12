import 'package:flutter_test/flutter_test.dart';
import 'package:mirouter/core/utils/formatters.dart';
import 'package:mirouter/data/router/router_api.dart';
import 'package:mirouter/data/update/update_service.dart';

void main() {
  group('RouterApi.normalizeHost', () {
    test('strips scheme and trailing slash', () {
      expect(RouterApi.normalizeHost('http://192.168.31.1/'), '192.168.31.1');
      expect(RouterApi.normalizeHost('  https://192.168.31.1/// '), '192.168.31.1');
      expect(RouterApi.normalizeHost(''), RouterApi.defaultHost);
    });
  });

  group('UpdateService.isNewer', () {
    test('compares semver correctly', () {
      expect(UpdateService.isNewer('1.0.1', '1.0.0'), isTrue);
      expect(UpdateService.isNewer('1.1.0', '1.0.9'), isTrue);
      expect(UpdateService.isNewer('2.0.0', '1.9.9'), isTrue);
      expect(UpdateService.isNewer('1.0.0', '1.0.0'), isFalse);
      expect(UpdateService.isNewer('1.0.0', '1.0.1'), isFalse);
      expect(UpdateService.isNewer('1.0.1+5', '1.0.0+1'), isTrue);
    });
  });

  group('formatters', () {
    test('formatSpeed, formatBytes, formatDuration', () {
      expect(formatSpeed(512), '512 B/s');
      expect(formatSpeed(2048), '2 KB/s');
      expect(formatSpeed(2 * 1048576), '2.0 MB/s');
      expect(formatBytes(5 * 1048576), '5.0 MB');
      expect(formatBytes(2 * 1073741824), '2.00 GB');
      expect(formatDuration(90061), '1d 1h 1m');
    });
  });
}
