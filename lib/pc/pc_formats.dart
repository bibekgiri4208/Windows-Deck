/// Shared, dependency-free formatting helpers for PC telemetry values.
library;

String formatBytes(int bytes) {
  if (bytes <= 0) return '0 GB';

  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }

  final decimals = value >= 100 || unit <= 1 ? 0 : 1;
  return '${value.toStringAsFixed(decimals)} ${units[unit]}';
}

String formatUptime(int seconds) {
  if (seconds <= 0) return '—';

  final days = seconds ~/ 86400;
  final hours = (seconds % 86400) ~/ 3600;
  final minutes = (seconds % 3600) ~/ 60;

  if (days > 0) return '${days}d ${hours}h';
  if (hours > 0) return '${hours}h ${minutes}m';
  return '${minutes}m';
}

String formatClock(DateTime time) {
  final hour = time.hour % 12 == 0 ? 12 : time.hour % 12;
  final minute = time.minute.toString().padLeft(2, '0');
  return '$hour:$minute ${time.hour < 12 ? 'AM' : 'PM'}';
}

const List<String> _monthNames = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// Approximate time the PC was booted, derived from the snapshot time and the
/// reported uptime. Used as secondary text on the uptime card.
String formatBootTime(DateTime snapshotTime, int uptimeSeconds) {
  if (uptimeSeconds <= 0) return '—';

  final bootedAt = snapshotTime.subtract(Duration(seconds: uptimeSeconds));
  return '${_monthNames[bootedAt.month - 1]} ${bootedAt.day}, '
      '${formatClock(bootedAt)}';
}

/// Formats a byte count as gigabytes. Unlike [formatBytes] this never switches
/// to TB, so every drive in the storage list uses the same unit.
String formatGigabytes(int bytes) {
  const gigabyte = 1024 * 1024 * 1024;
  if (bytes <= 0) return '0 GB';

  final value = bytes / gigabyte;
  final decimals = value >= 100 ? 0 : 1;
  return '${value.toStringAsFixed(decimals)} GB';
}
