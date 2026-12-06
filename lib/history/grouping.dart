import '../model/models.dart';
import '../ui/format.dart';

class SessionGroup {
  const SessionGroup(this.heading, this.sessions, {this.unknownDate = false});
  final String heading;
  final List<Session> sessions;

  /// Sessions logged while the unit clock was wrong: their dates mean nothing.
  final bool unknownDate;
}

/// History sections: one per local day for sessions with a real date (in the
/// order given, newest first), then one "Unknown date" section for the
/// clock_suspect ones, so a year-2102 session does not sort to the top.
List<SessionGroup> groupSessions(List<Session> list, DateTime now) {
  final groups = <SessionGroup>[];
  final unknown = <Session>[];
  String? key;
  for (final s in list) {
    if (s.clockSuspect) {
      unknown.add(s);
      continue;
    }
    final h = fmtDay(DateTime.fromMillisecondsSinceEpoch(s.startedAt), now);
    if (h != key) {
      groups.add(SessionGroup(h, []));
      key = h;
    }
    groups.last.sessions.add(s);
  }
  if (unknown.isNotEmpty) {
    groups.add(SessionGroup('Unknown date', unknown, unknownDate: true));
  }
  return groups;
}
