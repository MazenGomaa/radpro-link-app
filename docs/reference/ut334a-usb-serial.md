# UT334A USB serial: hardware, OTG test, usage rule

Copied 2026-12-04 from the firmware project's hardware map (§4, §7) and log (2026-11-04 entries), so this app
repo is self-contained. The firmware project is the source; update this copy if the hardware changes.

## Hardware (user mod, 2026-11-04)
- CH340G (12 MHz crystal) inside the unit, powered from USB 5 V. USB-C D+/D- go to CH340G UD+/UD-, **one D pair
  only**: data works with the plug in one orientation; charging works in both.
- MCU UART5: PD1 (TX) -> 1 kOhm -> CH340G RXD; CH340G TXD -> 1 kOhm -> PD0 (RX), 1 kOhm PD0 -> GND (about 2.5 V).
  Extra GND wire MCU GND to CH340G GND.
- USB-C has 5.1 kOhm on CC, so a phone sources VBUS: plain USB-C to USB-C cable, no OTG adapter.
- Serial: 115200 8N1, no flow control. USB ID 1A86:7523 ("USB Serial").
- UART5 is open only while USB power is present (PA9 high, Rad Pro `updateComm()`), and closed before DeepSleep
  (fork `99552fe`). With the cable unplugged the divider holds PD0 low (UART break).

## Android OTG test (2026-11-04, passed)
Phone (Android) to unit over a plain USB-C to USB-C cable, app "Serial USB Terminal" (Kai Morich), 115200 8N1:
CH340 detected, phone powers VBUS, `GET deviceId` / battery / tubeRate / tubePulseCount replied
(`OK UNI-T UT334A;Rad Pro 3.1.2test2/en`), held near the tube with the phone on battery, replug all worked.

## 50 Hz hum: known hardware issue, handled by a usage rule
- Cause (confirmed 2026-11-04): unit on USB to a laptop **on its charger**, unit held or a hand near the GM tube.
  The charger's leakage reaches the GM input through USB GND and the hand. About 650 cpm false counts
  (peaks 2460-2890 cpm), comparator pulses 460-1000 us wide, exactly 20 ms apart. Real GM pulses: 140-187 us.
  About 7 % of the hum pulses look like real ones, so there is no firmware filter.
- Charger pulled, laptop on battery, or a phone over OTG: no hum.
- **Usage rule (user decision):** do not take readings while the unit is plugged into a PC whose charger is
  connected (or any unearthed mains-powered host). A phone on battery is fine. No hardware or firmware change.
