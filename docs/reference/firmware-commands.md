# What the UT334A firmware accepts on the serial port

Source of truth: `platform.io/src/peripherals/comm.c` (`getTable`, `setTable`) in the UT334A fork of Rad Pro,
github.com/MazenGomaa/radpro-ut334a, branch `ut334a`, commit `97c4fee` (copied 2026-12-04).
Full protocol (request/reply format, datalog format): [radpro-comm.md](radpro-comm.md).

## GET (`getTable`, in order)
deviceId, devicePower, deviceBatteryVoltage, deviceTime, deviceTimeZone, tubeType, tubeTime, tubePulseCount,
tubeRate, tubeDeadTime, tubeSensitivity, tubeDeadTimeCompensation, datalog, randomData.

Only with build flags the UT334A does **not** set: tubeHVFrequency, tubeHVDutyCycle (`TUBE_HV_PWM`),
electricField, magneticField (`EMFMETER`).

## SET (`setTable`, in order)
devicePower, deviceTime, deviceTimeZone, tubeTime, tubePulseCount.

Not on the UT334A: tubeHVFrequency, tubeHVDutyCycle (`TUBE_HV_PWM` not set).

## UT334A build flags (`platformio.ini`, section `[uni-t-ut334a]`)
```
-DUT334A -DFIRMWARE_BASE=0x00000000 -DPOWER_OFF_SLEEP -DPWR_USB -DUSB_AUTOPOWER_ON -DKEYBOARD_3_KEYS
-DMEASUREMENT_OVERVIEW -DHISTORY_3_MINUTES -DALERT_WAKES_DISPLAY -DAUTO_SHUTDOWN -DDOSE_UNITS_GRAY
-DPOWER_OFF_KEYS_SILENT -DDISPLAY_240X320 -DDISPLAY_COLOR -DBUZZER -DBUZZER_VOLUME -DPULSE_LED -DALERT_LED
-DLED_MULTIPLEX
```
No `TUBE_HV_PWM`, no `EMFMETER`, no `DATA_MODE`, no `BOOTLOADER`.

## Not on the serial interface
Menu settings (alarms, units, averaging, logging interval, display, sound). Controlling them needs new
firmware commands in the fork (radpro-ut334a), not in this app.

## Firmware facts the app relies on
- `GET deviceId` is the only two-part reply (comm.c `TRANSMIT_DEVICEID`). Through the CH340 its 64-byte reply
  can stall until the next write, which would shift every later reply, so the app reads it last and never
  retries it (see the CH340 kick in the README).
- The UART is open only while USB power is present (`updateComm()`), and closed before DeepSleep (fork `99552fe`).
