import '../model/models.dart';
import '../protocol/replies.dart';

/// What the logger needs from the device layer (implemented by DeviceService).
abstract class ReadingSource {
  Stream<LiveReading> get readings;
  double? get sensitivity;
  DeviceInfo? get info;
}
