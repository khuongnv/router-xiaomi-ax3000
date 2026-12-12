/// Định dạng số liệu hiển thị (tốc độ, dung lượng, thời gian). Giữ đồng bộ với web-app.
String formatSpeed(dynamic bytesPerSec) {
  final v = double.tryParse('$bytesPerSec') ?? 0;
  if (v > 1048576) return '${(v / 1048576).toStringAsFixed(1)} MB/s';
  if (v > 1024) return '${(v / 1024).toStringAsFixed(0)} KB/s';
  return '${v.toInt()} B/s';
}

String formatBytes(dynamic bytes) {
  final v = double.tryParse('$bytes') ?? 0;
  return v > 1073741824 ? '${(v / 1073741824).toStringAsFixed(2)} GB' : '${(v / 1048576).toStringAsFixed(1)} MB';
}

String formatDuration(dynamic seconds) {
  final v = int.tryParse('$seconds') ?? double.tryParse('$seconds')?.toInt() ?? 0;
  final d = v ~/ 86400, h = v % 86400 ~/ 3600, m = v % 3600 ~/ 60;
  return '${d > 0 ? '${d}d ' : ''}${h}h ${m}m';
}

String formatLastSeen(DateTime? lastSeen, {DateTime? now}) {
  if (lastSeen == null) return '';
  final ref = now ?? DateTime.now();
  final diffSec = ref.difference(lastSeen).inSeconds;
  final hh = lastSeen.hour.toString().padLeft(2, '0');
  final mm = lastSeen.minute.toString().padLeft(2, '0');
  if (diffSec < 60) return 'Vừa dùng xong';
  if (diffSec < 3600) return '${diffSec ~/ 60} phút trước ($hh:$mm)';
  final refDay = DateTime(ref.year, ref.month, ref.day);
  final seenDay = DateTime(lastSeen.year, lastSeen.month, lastSeen.day);
  final dayDiff = refDay.difference(seenDay).inDays;
  if (dayDiff == 0) return 'Hôm nay, $hh:$mm';
  if (dayDiff == 1) return 'Hôm qua, $hh:$mm';
  final dd = lastSeen.day.toString().padLeft(2, '0');
  final mo = lastSeen.month.toString().padLeft(2, '0');
  return '$dd/$mo $hh:$mm';
}

int asInt(dynamic v) => int.tryParse('$v') ?? double.tryParse('$v')?.toInt() ?? 0;
