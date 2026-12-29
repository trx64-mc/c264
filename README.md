# Commodore C16, C116 and Plus/4

The Commodore 264 series (C16, C116, Plus/4) for TRX64U MultiCore on the C64 Ultimate and the Ultimate 64 Elite II (XC7A50T or XC7A100T).

| Core | Folder | Version |
|---|---|---|
| Commodore 264 (C16, Plus/4) | `cores/c264/` | 0.6.0 |

Each core is a large core: its own bitstream, its own `.cor`, its own app. State in the registry: maintained.

The 264 series with its TED, drive A as a 1541, 1571 or 1581 and the datasette port. The picture goes to HDMI and to the A/V port.

## New in 0.6.0

- **For both FPGAs**: a release holds one file for a board with the XC7A50T (`c264.cor`) and one for a board with the XC7A100T (`c264_100T.cor`), with the same version. F8 System of host 0.4.0 shows the board's FPGA. On the card the name is always `c264.cor`.
- **`Reset` and `Restart Core`** are the first two rows of F1. `Reset` resets the machine. `Restart Core` starts the core completely new, as from the host's menu: the core, the ROMs and the settings. The files in the media slots stay in. This needs MultiCore 0.4.0; an older host loads the ROMs again and resets the machine. The rows `Reload ROMs, reset` and `Restart core` in F8 are gone.
- **A web page for the running core**: open the board's address in a browser and enter the PIN of the host's page. The page shows the core's menu, media and settings. The PIN and the access key for scripts are the host's, one for all cores built with this change; host 0.4.0 sets them (F8, tab Network).
- **One MultiCore folder**: the core finds the library of the network drives in the MultiCore folder of host 0.4.0, no longer only in the flash.
- **`Frame follow`** (F5 Video, default `Off`): scrolling without the hitch every few seconds, see [below](#frame-follow).
- **External datasette and fast disk loaders**: with `Datasette port` on the external datasette, the tape's READ line reaches the machine only while a key of the datasette is down (PLAY). Fast disk loaders that read the whole port `$01` are not disturbed by it any more.

## Frame follow

A Plus/4 makes 49.86 pictures a second (PAL) or 59.92 (NTSC), the HDMI output 50.12 or 59.83 (1080p). So a picture is shown twice about every four seconds with PAL, and one is left out about every ten
seconds with NTSC: scrolling text hitches. With F5, tab Video, `Frame follow` `On` the HDMI output runs at the machine's own rate and shows every picture exactly once.

- The rate is steady: the number of lines and the pixel clock stay, only the blanking at the end of the line gets a little longer or shorter. When a program makes the machine's
  picture a little longer or shorter, the rate glides there in small steps and the screen keeps its picture.
- The screen syncs again when you switch it: once at the switch, once within a second when the rate is known, and once more when a program changes between PAL and NTSC. In 576p and 480p the picture can also jump by a few
  pixels when a program changes the number of lines a lot. After that, after a start, a reset or the menu it can take up to 15 seconds until every picture is shown exactly once.
- The modes at 50 Hz follow PAL (720p and 1080p also NTSC), the modes at 60 Hz follow NTSC. A mode that cannot follow is shown as with `Off`.
- A screen that does not take the rate: switch back to `Off`; the picture is then the one of the older versions.

## SID card

The core has a SID card like the ReSeed (one SID, the reDIP:SID of Dag Lem) and the DAC of the DigiBlaster. It is off until you switch it on in F5, tab Audio:

| Row | Values |
|---|---|
| SID card | Off; 6581 or 8580 |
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

SID chips in the board's sockets are not supported yet ([#543](https://github.com/Jondalar/TRX64U-MultiCore/issues/543)).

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
