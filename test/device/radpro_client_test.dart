import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:radprolink/device/radpro_client.dart';

import '../fakes/fake_transport.dart';

late FakeTransport t0;

void main() {
  test('one request in flight, replies matched in order', () async {
    final t = FakeTransport(handler: (r) => r == 'GET a' ? 'OK 1' : 'OK 2');
    final c = RadProClient(t);
    final f1 = c.request('GET a');
    final f2 = c.request('GET b');
    expect((await f1).value, '1');
    expect((await f2).value, '2');
    expect(t.sent, ['GET a', 'GET b']);
    c.dispose();
  });

  test('second request is not written before the first is answered', () {
    fakeAsync((async) {
      final t = FakeTransport(handler: (r) => r == 'GET a' ? null : 'OK 2');
      final c = RadProClient(t);
      c.request('GET a').then((_) {}, onError: (_) {});
      c.request('GET b').then((_) {}, onError: (_) {});
      async.flushMicrotasks();
      expect(t.sent, ['GET a']);
      expect(c.busy, isTrue);
    });
  });

  test('ERROR reply resolves with ok=false', () async {
    final t = FakeTransport(handler: (_) => 'ERROR');
    final c = RadProClient(t);
    final r = await c.request('GET nope');
    expect(r.ok, isFalse);
    c.dispose();
  });

  test('silent device -> RadProTimeout after 3 s inactivity', () {
    fakeAsync((async) {
      final c = RadProClient(FakeTransport());
      Object? err;
      c
          .request('GET a')
          .then(
            (_) {},
            onError: (e) {
              err = e;
            },
          );
      async.elapse(const Duration(milliseconds: 2900));
      expect(err, isNull);
      async.elapse(const Duration(milliseconds: 200));
      expect(err, isA<RadProTimeout>());
      expect(c.busy, isFalse);
    });
  });

  test('slow long reply does not time out while bytes keep arriving', () {
    fakeAsync((async) {
      final t = FakeTransport();
      final c = RadProClient(t);
      String? got;
      c.request('GET datalog').then((r) => got = r.value);
      async.flushMicrotasks();
      for (final b in latin1.encode('OK abcdefghij')) {
        t.emit([b]);
        async.elapse(const Duration(seconds: 1));
      }
      expect(got, isNull);
      t.emit([13, 10]);
      async.elapse(const Duration(milliseconds: 200)); // kick-collect window
      expect(got, 'abcdefghij');
    });
  });

  test('unplug mid-request -> RadProClosed, later requests fail fast', () {
    fakeAsync((async) {
      final t = FakeTransport();
      final c = RadProClient(t);
      Object? err1;
      Object? err2;
      c
          .request('GET a')
          .then(
            (_) {},
            onError: (e) {
              err1 = e;
            },
          );
      async.flushMicrotasks();
      t.unplug();
      async.flushMicrotasks();
      expect(err1, isA<RadProClosed>());
      c
          .request('GET b')
          .then(
            (_) {},
            onError: (e) {
              err2 = e;
            },
          );
      async.flushMicrotasks();
      expect(err2, isA<RadProClosed>());
    });
  });

  test(
    'late reply after a timeout is dropped, next request gets its own reply',
    () {
      fakeAsync((async) {
        final t = FakeTransport(); // silent: replies are emitted by hand
        final c = RadProClient(t);
        Object? errA;
        String? gotB;
        c
            .request('GET a')
            .then(
              (_) {},
              onError: (e) {
                errA = e;
              },
            );
        c.request('GET b').then((r) {
          gotB = r.value;
        });
        async.elapse(const Duration(milliseconds: 3200));
        expect(errA, isA<RadProTimeout>());
        t.emit([...latin1.encode('OK late-a'), 13, 10]);
        async.elapse(const Duration(milliseconds: 1100)); // t = 4.3 s
        expect(t.sent, ['GET a', 'GET devicePower', 'GET b']);
        t.emit([...latin1.encode('OK b'), 13, 10]);
        async.flushMicrotasks();
        expect(gotB, 'b');
      });
    },
  );

  test('reply that is an exact multiple of 32 bytes is flushed by a kick', () {
    fakeAsync((async) {
      final id = 'x' * 59; // 'OK ' + 59 + CRLF = 64 bytes
      final t = FakeTransport(
        holdFullPackets: true,
        handler: (r) => r == 'GET deviceId'
            ? 'OK $id'
            : r == 'GET devicePower'
            ? 'OK 1'
            : r == 'GET a'
            ? 'OK 5'
            : 'ERROR',
      );
      final c = RadProClient(t);
      String? gotId;
      String? gotA;
      c.request('GET deviceId').then((r) {
        gotId = r.value;
      });
      c.request('GET a').then((r) {
        gotA = r.value;
      });
      async.elapse(const Duration(seconds: 2));
      expect(gotId, id);
      expect(gotA, '5');
      expect(t.sent, ['GET deviceId', 'GET devicePower', 'GET a']);
    });
  });

  test('kick ignored while the unit sends; the tail stuck at the end is flushed by another kick', () {
    // test-phone log 2026-11-05 05:01:09: first kick went out mid-transfer (ignored by
    // the unit), the last part was then held by the CH340 until the 3 s timeout.
    fakeAsync((async) {
      var sending = true;
      final t = FakeTransport(
        handler: (r) {
          if (r != 'GET devicePower' || sending) return null; // busy: ignored
          t0.emit(latin1.encode(';3,4\r\n')); // the held tail comes out first
          return 'OK 1';
        },
      );
      t0 = t;
      final c = RadProClient(t);
      String? got;
      c.request('GET datalog').then((r) {
        got = r.value;
      });
      async.elapse(const Duration(milliseconds: 100));
      t.emit(latin1.encode('OK time,tubePulseCount;;1,2'));
      async.elapse(
        const Duration(milliseconds: 600),
      ); // kick 1 at 0.6 s, ignored
      t.emit(latin1.encode(';5,6')); // unit still sending
      sending = false; // unit done; its last bytes are stuck in the CH340
      async.elapse(const Duration(milliseconds: 600)); // kick 2 flushes them
      expect(t.sent, ['GET datalog', 'GET devicePower', 'GET devicePower']);
      expect(got, 'time,tubePulseCount;;1,2;5,6;3,4');
    });
  });

  test(
    'kick reply arriving after the collect window is not the next answer',
    () {
      fakeAsync((async) {
        final t = FakeTransport(); // replies by hand
        final c = RadProClient(t);
        String? gotA, gotB;
        c.request('GET datalog').then((r) => gotA = r.value);
        c.request('GET tubeRate').then((r) => gotB = r.value);
        async.elapse(const Duration(milliseconds: 600)); // kick 1 sent
        t.emit([...latin1.encode('OK x'), 13, 10]); // the real reply
        async.elapse(const Duration(milliseconds: 150)); // collect window over
        expect(gotA, 'x');
        t.emit([...latin1.encode('OK 1'), 13, 10]); // late kick reply
        async.elapse(const Duration(milliseconds: 100));
        expect(t.sent.last, 'GET devicePower'); // tubeRate held back
        async.elapse(const Duration(milliseconds: 100));
        expect(t.sent.last, 'GET tubeRate');
        t.emit([...latin1.encode('OK 12.5'), 13, 10]);
        async.flushMicrotasks();
        expect(gotB, '12.5');
      });
    },
  );

  test('a silent unit gets one kick only', () {
    fakeAsync((async) {
      final t = FakeTransport();
      final c = RadProClient(t);
      Object? err;
      c
          .request('GET a')
          .then(
            (_) {},
            onError: (e) {
              err = e;
            },
          );
      async.elapse(const Duration(milliseconds: 3100));
      expect(t.sent, ['GET a', 'GET devicePower']);
      expect(err, isA<RadProTimeout>());
    });
  });

  test('silent device: the kick reply alone is not taken as the answer', () {
    fakeAsync((async) {
      final t = FakeTransport(
        handler: (r) => r == 'GET devicePower' ? 'OK 1' : null,
      );
      final c = RadProClient(t);
      Object? err;
      String? got;
      c
          .request('GET a')
          .then(
            (r) {
              got = r.value;
            },
            onError: (e) {
              err = e;
            },
          );
      async.elapse(const Duration(seconds: 2));
      expect(got, isNull);
      expect(err, isA<RadProTimeout>());
    });
  });

  // Replies here are emitted by hand, so each case controls what is lost.
  (String?, Object?) customKick(String line) {
    String? got;
    Object? err;
    fakeAsync((async) {
      final t = FakeTransport();
      final c = RadProClient(t, kickCommand: 'GET deviceTime');
      c
          .request('GET tubeRate')
          .then(
            (r) {
              got = r.value;
            },
            onError: (e) {
              err = e;
            },
          );
      async.elapse(const Duration(milliseconds: 600)); // kick sent
      t.emit([...latin1.encode(line), 13, 10]);
      async.elapse(const Duration(seconds: 1));
    });
    return (got, err);
  }

  test('custom kick command: its reply alone is not taken as the answer', () {
    final (got, err) = customKick('OK 1762257600');
    expect(got, isNull);
    expect(err, isA<RadProTimeout>());
  });

  test('custom kick command: a lone long reply is still the answer', () {
    final (got, err) = customKick('OK ${'x' * 40}');
    expect(got, 'x' * 40);
    expect(err, isNull);
  });

  test('no kick when the reply arrives promptly', () async {
    final t = FakeTransport(handler: (_) => 'OK 1');
    final c = RadProClient(t);
    await c.request('GET a');
    await Future<void>.delayed(const Duration(milliseconds: 700));
    expect(t.sent, ['GET a']);
    c.dispose();
  });

  test('onProgress reports bytes received for that request only', () {
    fakeAsync((async) {
      final t = FakeTransport();
      final c = RadProClient(t);
      final progress = <int>[];
      c.request('GET datalog', onProgress: progress.add);
      async.flushMicrotasks();
      t.emit(latin1.encode('OK time,'));
      async.flushMicrotasks();
      t.emit(latin1.encode('tubePulseCount\r\n'));
      async.flushMicrotasks();
      expect(progress, [8, 24]);
      t.handler = (_) => 'OK 1';
      c.request('GET devicePower');
      async.flushMicrotasks();
      expect(progress, [8, 24]);
      c.dispose();
    });
  });

  test('kickEnabled false sends no kick after 5 s of silence (only a timeout)',
      () {
    fakeAsync((async) {
      final t = FakeTransport(holdFullPackets: true, handler: (_) => null);
      final c = RadProClient(t, kickEnabled: false);
      Object? err;
      c.request('GET a').then((_) {}, onError: (Object e) {
        err = e;
      });
      async.elapse(const Duration(seconds: 5));
      expect(t.sent, ['GET a']);
      expect(err, isA<RadProTimeout>());
    });
  });

  test('maxKicks 2 stops after 2 kicks', () {
    fakeAsync((async) {
      final t = FakeTransport(handler: (_) => null);
      final c = RadProClient(t,
          maxKicks: 2, inactivityTimeout: const Duration(seconds: 30));
      c.request('GET a').then((_) {}, onError: (_) {});
      // A kick only repeats while bytes keep arriving: feed noise bytes.
      for (var i = 0; i < 6; i++) {
        t.emit([65]);
        async.elapse(const Duration(milliseconds: 600));
      }
      expect(t.sent.where((r) => r == 'GET devicePower').length, 2);
    });
  });
}
