> **Note:** This is a vibe coded project and was built by Claude Code, working iteratively with the project owner across design, implementation, review, testing, and fixes, feel free to add your own tests and verification, open issues or reuse.

# Rad Pro Link

An Android app that connects to a **UNI-T UT334A** Geiger counter running
[Rad Pro](https://github.com/Gissio/radpro) firmware over a USB cable, shows live readings, records logs
on the phone, and downloads the log stored in the unit.

It was built for one modified unit: a UT334A with the Rad Pro port from
[radpro-ut334a](https://github.com/MazenGomaa/radpro-ut334a) and a CH340G USB serial chip added inside on
the USB-C port. The stock UT334A has no data link, so the app won't work with it as sold.

**Other Rad Pro devices:** the app lists any USB serial device and speaks the same Rad Pro protocol, so
other Rad Pro devices should work, but only the UT334A with Rad Pro 3.1.2 has been tested.

| Device | Link to the phone | USB id | Status |
|---|---|---|---|
| UNI-T UT334A (Rad Pro fork) | CH340G added inside | 1A86:7523 | Tested |
| GQ GMC-800 (v1) | CH340 | 1A86:7523 | Untested |
| GQ GMC-800 v2, FNIRSI GC-01 / GC-03, Bosean FS-600 / FS-1000 / FS-5000 | Processor's own USB serial (CDC) | 0483:5740 | Untested |
| FS2011 | USB serial adapter (FTDI, CP210x, PL2303, ...) | the adapter's | Untested |

**Works today:** USB serial only, and only the CH340 link of the modified UT334A has been tested.
Bluetooth is planned, not built yet.

## What it does

- **Live:** dose rate (µSv/h or cpm), counts per minute, pulse count, battery voltage and unit clock,
  updated every second.
- **Phone logs:** records a reading every second, also with the screen off (foreground service). Unplugging
  and replugging continues the same log.
- **Unit log download:** reads the unit's own data log (`GET datalog`) and stores it as separate logs.
  It skips records it already has, splits a log where the unit clock was set back, and marks logs recorded
  while the unit clock was wrong ("Unknown date").
- **History:** logs grouped by day, with duration, number of records and average dose rate. Open a log for
  a zoomable chart, average / maximum / total dose, and CSV export. Long-press a log to delete it.
- **Controls:** set the unit clock and time zone to the phone's time, turn the unit on or off, set tube
  time and pulse count, and erase the unit log (asks for confirmation first).
- **Device picker:** tap the connection status in the top bar to choose USB or Bluetooth and pick a USB
  device. The app remembers the device you tap and connects only to it (Forget clears it); with nothing
  remembered it connects to the first USB device it finds. Other USB devices coming and going (hub,
  keyboard) do not drop the link.
- **Settings** (gear icon): line settings, polling, timeouts and the kick, logging, datalog import,
  debug log length and the default dose unit, each checked against its allowed range. Changes apply on the
  next connect. Each device also keeps its own profile (baud, data bits, parity, stop bits, DTR/RTS, kick),
  starting from a preset by USB id: kick on for CH340, off for STM32 CDC.
- Fields the device answers `ERROR` to (tube type, sensitivity, time zone) are hidden.
- **Debug log:** every serial command and reply, with a Copy button (bug icon in the top bar).

## Hardware and connection

- A phone with USB OTG, and a plain USB-C to USB-C cable. The phone powers the unit's serial chip.
- 115200 baud, 8N1, no flow control by default (changeable in Settings and per device). Commands and
  replies follow the Rad Pro
  [communication protocol](https://github.com/Gissio/radpro/blob/main/docs/comm.md).
- The CH340 holds back a reply whose length is an exact multiple of its 32-byte packet size until more
  data arrives. When a reply stalls, the app sends a short "kick" query (`GET devicePower`) to flush it,
  and drops the kick's own reply.
- Don't hold the unit while it is plugged into a laptop that is on its charger: leakage from the charger
  through your hand causes false counts. A phone on battery is fine.

## Build

Requires Flutter 3.47 or newer (Dart 3.13).

```sh
flutter pub get
flutter test
flutter build apk --release --split-per-abi
```

The APKs land in `build/app/outputs/flutter-apk/` (`app-arm64-v8a-release.apk` for most phones). Release
builds are signed with the debug key; add your own signing config in `android/app/build.gradle.kts`
before publishing them anywhere.

## Code layout

| Folder | Contents |
|---|---|
| `lib/protocol/` | Line framing, reply parsing, datalog parser |
| `lib/device/` | USB serial transport, request client (timeouts, CH340 kick), device service and polling, device registry, profiles, attach policy |
| `lib/settings/` | Setting specs and ranges, settings snapshot and store (shared_preferences) |
| `lib/logging/` | Phone log recorder and the Android foreground service |
| `lib/datalog/` | Unit log download and import |
| `lib/data/` | SQLite database (sqflite) |
| `lib/ui/` | Screens, theme, chart axes, formatting |
| `third_party/usb_serial/` | Patched copy of the `usb_serial` plugin (builds with AGP 9) |
| `docs/reference/` | Rad Pro serial protocol, UT334A firmware commands, USB serial hardware notes |

## Licence

MIT, see [LICENSE](LICENSE). `third_party/usb_serial` keeps its BSD-style licence, and the Barlow Semi
Condensed font in `assets/fonts/` is under the SIL Open Font License.
