# Provenance of Commodore C16, C116 and Plus/4

| Path | Source |
|---|---|
| `cores/c264/` | [Jondalar/TRX64U-MultiCore](https://github.com/Jondalar/TRX64U-MultiCore) `cores/c264/` at commit `c086d4d7ab228ed04f967a069b6d9f789346a93e`: a plain copy, the history stays there. Written here: `core.toml`, `build.tcl`, `stage.toml`, `trx64.sources.toml`. Not taken: `mono/core.toml`, `mono/build.sh`, `mono/reports/` |
| `cores/c1541`, `cores/common`, `tools/vivado_lib.tcl`, `vendor/gideon`, `vendor/icepi` | the files the cores' builds read there, same paths, same commit |
| `vendor/icepi/c64_redip_sid/` | the reDIP-SID of Dag Lem ([daglem/reDIP-SID](https://github.com/daglem/reDIP-SID) `f89f53e`, CERN-OHL-S v2) with TRX64 Ultimate's pipelines for several SIDs (`sid_core.sv`), as in [trx64-mc/c128](https://github.com/trx64-mc/c128) at commit `a0962b7`: byte for byte, without the parts this core does not read (`sid_pot.sv`, `sid_api.sv`, `sid_multi.sv`, `dc_blocker.v`) |
| `cores/c264/rtl/trx/c264_sid.sv` | written here: the bus, the clock and the DAC of a SID card around `sid_core` |
| `cores/common/sid_sockets/`, `cores/c264/app/lib/sid_sockets.*` | the board's SID sockets, written here after TRX64 Ultimate (GPL-3.0-or-later): the bus cycle of its `slot_port.v`, the mix of `sock_audio.v`, the detection and the supply of `u64cfg.cc` and `sid_decide.h` |
| `cores/c264/rtl/trx/c264_sock.v` | written here: the SID card's address decoder in front of the sockets |
| `cores/c264/rtl/trx/c264_iec_dly.v` | written here: a real 1541's reaction time between the serial bus and the built-in drive |
| `cores/c264/mono/host/` `hdmi_timing.v`, `mode_req.v`, `cdce_mode.v`, `hdmi_modes_amiga.vh`, `tools/follow_rom.py`, `cores/c264/sim/tb_c264_follow.cpp` | Frame follow, taken over from [trx64-mc/amiga](https://github.com/trx64-mc/amiga) (`host/`, `tools/`, `cores/amiga/sim/hdmi_timing/`; GPL-3.0-or-later): the code of the gateware unchanged but for the rows 12 to 14 of `hdmi_modes_amiga.vh` and their words in `hdmi_timing.v` (this core's own frame rate, T418), the bench with this core's rates |
| `tools/vendor_c16nano.sh` | the core's generators and helpers, same paths, same commit |
| `ci/`, `.github/`, `tools/` (the rest), `tests/`, `runners/`, `vivado/`, `docs/upstream/` | [trx64-mc/core-example](https://github.com/trx64-mc/core-example) `ab7db40`, changed to build from this repository's own files; a folder with a `FROM` names its older source |
| `contract/` | the port list of the host top from [trx64-mc/sdk-foundation](https://github.com/trx64-mc/sdk-foundation) |
| the SDK, the build and emulator images | not in git: `sdk.pin` and `ci/images.env` name them by digest |

Files that equal a file of the foundation's kit are listed in `trx64.sources.toml` and `cores/<id>/trx64.sources.toml` with the block, the original path
and its SHA-256 (kit-0.1.0; the large-core host files, `gideon-io-misc` and the SD card port `sd-slow` are from kit-0.3.0). `trx64mc-cli outdated` compares them with newer kits.

## Notices of the third-party files

- [cores/c264/mono/host/hdmi_enc/LICENSE-APACHE](cores/c264/mono/host/hdmi_enc/LICENSE-APACHE)
- [cores/c264/mono/host/hdmi_enc/LICENSE-MIT](cores/c264/mono/host/hdmi_enc/LICENSE-MIT)
- [cores/c264/rtl/LICENSE](cores/c264/rtl/LICENSE)
- [cores/c264/rtl/NOTICE](cores/c264/rtl/NOTICE)
- [vendor/gideon/LICENSE.txt](vendor/gideon/LICENSE.txt)
- [vendor/gideon/VENDOR.md](vendor/gideon/VENDOR.md)
- [vendor/icepi/LICENSE](vendor/icepi/LICENSE)
- [vendor/icepi/ORIGIN.md](vendor/icepi/ORIGIN.md)
- [vendor/icepi/c64_redip_sid/reDIP-SID/LICENSE](vendor/icepi/c64_redip_sid/reDIP-SID/LICENSE)
- [vendor/icepi/hdmi/LICENSE-APACHE](vendor/icepi/hdmi/LICENSE-APACHE)
- [vendor/icepi/hdmi/LICENSE-MIT](vendor/icepi/hdmi/LICENSE-MIT)
