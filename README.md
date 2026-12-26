# Commodore C16, C116 and Plus/4

The Commodore 264 series (C16, C116, Plus/4) for TRX64U MultiCore on the C64 Ultimate and the Ultimate 64 Elite II (XC7A50T).

| Core | Folder | Version |
|---|---|---|
| Commodore 264 (C16, Plus/4) | `cores/c264/` | 0.6.0 |

Each core is a large core: its own bitstream, its own `.cor`, its own app. State in the registry: maintained.

The 264 series with its TED, drive A as a 1541, 1571 or 1581 and the datasette port. The picture goes to HDMI and to the A/V port.

## SID card

The core has a SID card like the ReSeed (one SID, the reDIP:SID of Dag Lem) and the DAC of the DigiBlaster. It is off until you switch it on in F5, tab Audio:

| Row | Values |
|---|---|
| SID card | Off, 6581, 8580 |
| SID address | `$FD40 and $FE80` as on the ReSeed; one of the two alone; `$D400, $FD40, $FE80` for programs that still play to the C64's address. No effect while SID card is Off |
| SID clock | Plus/4: 887 kHz (PAL), as on the ReSeed; C64: 985 kHz, for tunes taken from the C64 unchanged. No effect while SID card is Off |
| DigiBlaster | Off, On: an 8-bit DAC at `$FD5E` and `$FE9E` (`$80` is silence). No effect while SID card is Off |

Every row acts at once. The registers are the C64's: `$FD40` is `$D400`, `$FD58` is `$D418`. At `$D400` the card only listens: the RAM below gets each write as well, and a
read returns the RAM or the ROM. The DAC goes through the SID, so the volume in `$FD58` must not be 0. With the DigiBlaster choose the 8580: a 6581 with three loud voices distorts. While the card is on,
the TED plays at half its level, so that the TED and the three voices of either chip together do not clip; the DigiBlaster on top of loud voices can still overload the
SID's mixer, and the sound then flattens instead of wrapping. The card has no paddles (`$FD59` and `$FD5A` read `$FF`), no joystick port at `$FD80`, and the DigiBlaster no sampler.

To hear it, set **SID card** to 8580, leave the menu and run this program:

```
10 s=64832:for i=0 to 24:poke s+i,0:next
20 poke s+24,15:poke s+5,9:poke s+6,240
30 poke s,214:poke s+1,28:poke s+4,17
40 for i=1 to 2000:next:poke s+4,16
```

It plays a tone of 390 Hz (433 Hz with the C64's clock) until the loop in line 40 ends. Programs that find the card by themselves or have a SID version are listed at
[Plus/4 World](https://plus4world.powweb.com/effects/SID_Support).

## ROMs

Not in this repository and not in a `.cor`. Put the KERNAL, the BASIC and, for the Plus/4, the 3-plus-1 ROMs into the core's ROM folder; VICE's file names are
accepted and the menu names a missing one.

## Get it

Install from the host menu (F5 Download) once the core is in the [registry](https://github.com/trx64-mc/registry), or take the `.cor` of a
[release](https://github.com/trx64-mc/c264/releases) and copy it to `cores/` on the USB stick or the SD card. `manifest.json` and `SHA256SUMS` beside it give its SHA-256.

## Build

[BUILD.md](BUILD.md). Everything the bitstream is built from is in this repository.

## Issues and changes

Report problems with this core in the [issues of TRX64U MultiCore](https://github.com/Jondalar/TRX64U-MultiCore/issues), not in this repository. [CONTRIBUTING.md](CONTRIBUTING.md).

## Licence

GPL-3.0 ([LICENSE](LICENSE)). Files copied from elsewhere keep their own notices ([LICENSING.md](LICENSING.md), [PROVENANCE.md](PROVENANCE.md)).
