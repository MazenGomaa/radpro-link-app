class RadProReply {
  const RadProReply(this.ok, this.value);
  final bool ok;
  final String value;
}

RadProReply parseReply(String line) {
  if (line == 'ERROR' || line.startsWith('ERROR')) return const RadProReply(false, '');
  if (line == 'OK') return const RadProReply(true, '');
  if (line.startsWith('OK ')) return RadProReply(true, line.substring(3));
  throw FormatException('Not a reply', line);
}

double parseDecimal(String v) {
  final d = double.tryParse(v.trim());
  if (d == null || d.isNaN || d.isInfinite) throw FormatException('Bad decimal', v);
  return d;
}

int parseUInt32(String v) {
  final s = v.trim();
  if (!RegExp(r'^\d+$').hasMatch(s)) throw FormatException('Bad uint32', v);
  final n = int.parse(s);
  if (n > 0xFFFFFFFF) throw FormatException('uint32 out of range', v);
  return n;
}

class DeviceInfo {
  const DeviceInfo(this.hardware, this.software, this.uid);
  final String hardware;
  final String software;
  final String? uid;
}

DeviceInfo parseDeviceId(String value) {
  final p = value.split(';');
  if (p.length < 2) throw FormatException('Bad deviceId', value);
  return DeviceInfo(p[0], p[1], p.length > 2 && p[2].isNotEmpty ? p[2] : null);
}
