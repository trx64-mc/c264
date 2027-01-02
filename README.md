# Commodore C16, C116 and Plus/4

The Commodore 264 series (C16, C116, Plus/4) for TRX64U MultiCore on the C64 Ultimate and the Ultimate 64 Elite II (XC7A50T or XC7A100T).

| Core | Folder | Version |
|---|---|---|
| Commodore 264 (C16, Plus/4) | `cores/c264/` | 0.9.0 |

Each core is a large core: its own bitstream, its own `.cor`, its own app. State in the registry: maintained.

The 264 series with its TED, drive A as a 1541, 1571 or 1581 and the datasette port. The picture goes to HDMI and to the A/V port.

## New in 0.9.0

- **Apps on F6**: the core's menu has the page `Apps` as soon as an application with a page of its own is installed, for example the terminal (`terminal.u2a`). You add one in the File Browser of the host with **A** (MultiCore 0.4.1).
- **A USB stick comes back** after a failed transfer. Before, one failed read or write gave the stick up until a restart ([#575](https://github.com/Jondalar/TRX64U-MultiCore/issues/575)).
- **`SD` is on the screen only while an SD card is in.**
- **Frame follow (PAL) with the standard HDMI timing**: 576p, 720p and 1080p at 50 Hz now have the standard number of pixels and lines (1080p: 2640 x 1125) at the Plus/4's own rate. Before, the lines were a little too long and 720p had one line too few, which a
  monitor or a capture device can refuse ([#592](https://github.com/Jondalar/TRX64U-MultiCore/issues/592)). `Frame follow` `Off` is unchanged.
- Built with SDK 0.13.0, with new bitstreams.

## New in 0.8.0

Built with SDK 0.11.0. The LED choice, `Sync pause` and `Confirm time` are set in MultiCore host 0.4.1.

- **Case LEDs**: in F8 of the host (`LED 1` to `LED 3`) you choose what each LED shows. `Drive` follows the drive's own LED (drive A).
- **Optical sound**: the 3.5 mm audio jack is also an optical S/PDIF output (a mini-TOSLINK cable). It carries the sound of the core.
- **Steadier picture for capture devices**: the vertical sync now starts together with the horizontal sync.
- **`Sync pause` and `Confirm time`** follow the host's two settings (F8 of the host): how long the output stays off when the picture mode changes, and how long `Keep this picture?` waits for a key.
- **ROM versions**: the menu names a known dump, and the host's ROM import (F8 System > `Cores and ROMs`, key **I**) finds such a dump under any file name. No file is refused for its checksum.
- **A folder up** in the File Browser puts the cursor on the folder you came from.
- **Web page and scripts**: status panels show the machine and the media, the core describes its own operations, and files can be uploaded and downloaded while the core runs.
- **Bug report** in the core's F8 writes the report now. Before, it did nothing ([#563](https://github.com/Jondalar/TRX64U-MultiCore/issues/563)).

## New in 0.7.0

- A real SID in the board's sockets: F5, tab Audio, shows the chip the core has found in each socket, and **SID card** plays it. See [below](#a-real-sid-in-the-boards-sockets)
  ([#543](https://github.com/Jondalar/TRX64U-MultiCore/issues/543)).
- With a SIDKick in a socket, **SIDKick mode** (F5, tab Audio) chooses 6581, 8580 or 8580 DigiBoost for this core, without writing to the chip's flash.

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
| SID card | Off; 6581 or 8580: the emulated SID; Socket 1, Socket 2, Sockets 1 and 2 (stereo): a real SID in the board, see below |
| SID address | `$FD40 and $FE80` as on the ReSeed; one of the two alone; `$D400, $FD40, $FE80` for programs that still play to the C64's address. No effect while SID card is Off |
| SID clock | Plus/4: 887 kHz (PAL), as on the ReSeed; C64: 985 kHz, for tunes taken from the C64 unchanged. No effect while SID card is Off |
| DigiBlaster | Off, On: an 8-bit DAC at `$FD5E` and `$FE9E` (`$80` is silence); only with the emulated SID. No effect while SID card is Off |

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

## A real SID in the board's sockets

The C64 Ultimate and the Ultimate 64 Elite II have two sockets for SID chips. The Plus/4 can play them: a 6581, an 8580, or a replacement such as the SIDKick pico, ARMSID,
SwinSID Ultimate, FPGASID or PDsid.

1. Switch the board off and take it off the power supply. Put the chip into its socket, the notch as printed on the board. Switch on and start this core.
2. Open F5, tab Audio. **SID in socket 1** and **SID in socket 2** show what the core has found. "None" with six numbers: no chip was recognised; switch off and check the chip's seat. "Not detected" names the reason. For a report copy the row: the numbers say what the socket answered.
3. Set **SID card** to Socket 1 or Socket 2. **SID card plays** says what you hear now. The BASIC program above plays it.

| Row | Meaning |
|---|---|
| SID address | as with the emulated SID, while one chip plays |
| Stereo addresses | in its place while two SIDs play: the first at `$FD40`, or at `$D400` (writes only) and `$FD40`; the second at `$FE80` or `$D420` (writes only) |
| SID clock | Plus/4 or C64, as with the emulated SID |
| Socket volume | the chip's level; 0 dB is the normal one. If it is too loud beside the TED, turn it down here |
| SIDKick mode | only with a SIDKick (pico or Teensy) in a socket: As in the chip (default), 6581, 8580, 8580 DigiBoost. It sets the chip's first SID; the chip's flash is never written, so after a restart of the chip it has its own setting again. The state row of the socket names the mode |

You do not set the voltage. The core looks at the chips at every start, with their supply switched off, and gives 12 V to a chip only when it has answered as a 6581 twice; every
other chip gets 9 V, and a socket that does not play gets nothing. A 6581 that was not there at the last start stays off with the message "SID changed. Please review settings":
check the name in the row, then choose the socket again.

Sockets 1 and 2 (stereo) plays one chip on each side. With a SIDKick pico, FPGASID or ARM2SID in socket 1 and nothing found in socket 2 it plays both SIDs of that one chip. This needs the chip's address wire on the board's header "SID A[5..9]", and the chip itself set to two SIDs; the core cannot see whether they are there. Without them you hear one SID with the notes of both. Do not
change chips while the board is on. After "Boot safe graphics mode" the core keeps nothing about the chips, so the next normal start may ask about a new 6581 again.

Not supported: the other settings of a replacement chip (they stay as they are in the chip), the FM sound of the SIDKick, and the DigiBlaster together with a chip in a socket.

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
