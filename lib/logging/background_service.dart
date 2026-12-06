/// Keeps the app process alive while logging (Android foreground service).
abstract class BackgroundService {
  Future<void> start(String text);
  Future<void> update(String text);
  Future<void> stop();
}
