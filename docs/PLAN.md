# chimera-core-gpgx: Genesis Plus GX as a Chimera waterbox core

Sega Genesis / Mega Drive (and Sega CD; later SMS, Game Gear, SG-1000)
emulation for Chimera, built from ekeeke's Genesis Plus GX compiled into
miniBox's deterministic sandbox and packaged as `core.wbx` + `waterbox.config`,
the same shape as chimera-core-quickernes, chimera-core-neshawk,
chimera-core-ppsspp and chimera-core-dosbox-x.

## Sources and their roles

- **BizHawk gpgx64 + waterbox/gpgx** (the author's own integration): the
  reference we imitate almost verbatim - the cinterface surface (init
  settings, memory domains, SRAM composition, input model, FPS math), the
  sync-settings catalogue, the firmware names, the controller naming.
- **Upstream ekeeke/Genesis-Plus-GX @ 27426f0** (47 commits past BizHawk's
  956fdba pin): the emulation core, vendored as submodule
  `extern/Genesis-Plus-GX`. THE RULE: keep upstream as clean as possible.
  The BizHawk-era savestate rework (quickerGPGX) was a mistake we do not
  repeat - the waterbox host savestates guest memory, so upstream's own
  savestate code is simply unused, not modified.
- **quickerGPGX**: only its test base - 17 games' .sol movies + .test
  descriptors (5 homebrew roms are public; commercial roms stay local,
  gated like dosbox's run-roms.sh).

## What we take from the BizHawk upstream diff (956fdba..051d430) - and what we drop

Kept as `patches/0001-chimera-hooks.patch` (applied in the submodule tree,
re-applied by build scripts if missing):

1. `eeprom_i2c_get_size()` / `sms_cart_is_codies()` / `sms_cart_bootrom_size()`
   peek helpers (SRAM sizing, memory domains).
2. `sram.c`: default-SRAM-for-<2MB-carts gated behind `cinterface_force_sram`.
   BizHawk fed this from its game DB; chimera has no game DB, so it becomes
   the `forceSram` setting (default false = BizHawk's no-DB-entry behavior).
3. `io_ctrl.c`: `real_input_callback()` on controller port reads - feeds the
   guest's `InputWasRead` lag export (chimera's `lag` config group), no host
   callback involved.
4. `m68kconf.h`: `M68K_CHECK_PC_ADDRESS_ERROR OPT_ON` (accuracy; BizHawk had it).
5. `s68kcpu.c`: exec hook for the Sega CD sub-68K (trace tooling, later).
6. `vdp_render.c` `DRAW_SPRITE_TILE`: the `sprites_always_on_top` bit (a kept
   sync setting; the field lives in OUR config struct, see osd.h).

Dropped (they served BizHawk features chimera deliberately does not have):

- The layer-toggle / custom-backdrop rendering patches (~100 lines of
  vdp_render.c): BizHawk NON-SYNC display knobs. Chimera has one kind of
  setting and no runtime display toggles. With them go the `backdropColor`
  sync setting (its only consumer was the dropped custom-backdrop path)
  and the `border`/`bg_pattern_cache`/`pixel` static-removals (only the VDP
  viewer needed those; revisit in the tooling milestone).
- The cpuhook signature change (returning values from read/write hooks):
  only BizHawk's value-modifying memory callbacks needed it; upstream's
  void-return hook is enough for tracing.
- `USE_RAM_DEEPFREEZE` (RamWatch freeze); not a chimera feature.
- The entire host-callback CD plumbing (`cdStreamImpl.c`, `gpgx_set_cdd_callback`,
  TOC marshalling): chimera passes RAW files (.cue/.bin/.iso) into the guest
  FS and upstream's own `cdStream` = stdio default (core/macros.h) parses and
  reads them in-guest. Zero CD patches.

## Settings (all of BizHawk's sync settings, renamed to chimera style)

From GPGXSyncSettings, 1:1: `useSixButton`, `port1`/`port2` (controller type;
BizHawk ControlTypeLeft/Right), `region`, `forceVDP`, `loadBios`, `overscan`,
`ggExtra`, `smsFmSoundChip`, `genesisFmSoundChip`, `filter`, `lowPassRange`,
`lowFreq`, `highFreq`, `lowGain`, `midGain`, `highGain`, `spritesAlwaysOnTop`.
Added: `forceSram` (was game-DB "sram" flag). Dropped: `backdropColor` (see
above). Hardcoded exactly as BizHawk's cinterface: psg/fm preamps, hq_fm,
hq_psg, cdda/pcm volumes, mono=0, cd_latency=1, enhanced_vscroll=0,
no lock-on carts (config.lock_on=0).

## Milestones

- **M1 - skeleton + native reference**: repo layout, submodule pin, patches,
  waterbox/osd.h (config struct + firmware name externs, modeled on BizHawk
  util/osd.h minus the CD callback machinery), shared adapter
  `waterbox/cinterface.c` (chimera guest ABI: Init/FrameAdvance/GetVideoBgra/
  GetAudio/memory domains/InputWasRead/SetButton), `run-native` driver builds
  and runs a homebrew rom, digests video+audio+domains. DONE when a
  quickerGPGX homebrew .sol replays with a stable digest.
- **M2 - core.wbx + equivalence gate**: meson cross build via miniBox
  toolchain (C only, no libstdc++), `run-wbx` host driver, `run-gate.sh`:
  native == sandbox == savestate-rerecord == on all digests, over the 5
  public homebrew roms (Genesis .bin x3, SMS, SG-1000 - the last two also
  prove the core's non-MD paths early).
- **M3 - settings + package**: full settings catalogue in waterbox.config
  (wired in Init exactly like BizHawk's InitSettings), file_slots.json
  (cart XOR cd via exposedWhen), default_keybinds.json, firmware
  declarations (CD_BIOS_US/EU/JP requiredWhen cd slot + region;
  MD_BIOS requiredWhen loadBios), build-package.sh (deterministic zip),
  gate legs proving a setting reaches the guest (e.g. region flips FPS,
  forceVDP flips vsync).
- **M4 - frontend gate**: tests/run-frontend.sh boots the package inside
  Chimera headless, lua digests a RAM domain vs native, keybinds adopted.
- **M5 - Sega CD**: cue/bin + iso mounted raw into the guest, upstream cdd.c
  loads them via stdio; CD BIOS via firmware channel; disc swap via
  Previous/Next Disk buttons + gpgx_swap_disc; gate with a homebrew/mini
  CD image. RISKS: miniBox VFS one-open-per-file vs cdd.c holding track FILE*
  open (and reopening the same bin per track); FILE* handles inside
  savestated guest memory. The gate decides what needs a shim.
- **M6 - the other systems**: DONE for packaging (see the log). Still open:
  exotic input devices (mouse, lightgun, XE-1AP, activator, paddle - the
  axes channel), lock-on carts if ever wanted.
- **M7 - tooling**: registers (M68K/Z80/S68K via m68k_get_reg), trace
  (HOOK_CPU exec ring buffer), VDP surfaces (nametables/patterns/sprites -
  this is where the static-removal patches return if needed).

## Input (M1-M4 scope)

The Genesis package's wire format, superset style like quickerNES/DOSBox:
`Power`, `Reset`, then P1..P8 x {Up,Down,Left,Right,A,B,C,Start,X,Y,Z,Mode}
(98 buttons > 64, so the wide SetButton channel). Ports carry gamepads only
until M6; `port1`/`port2` = none/gamepad/teamplayer/wayplay decide how many
players exist and which t_input.pad index each P# maps to (the guest mirrors
GPGXControlConverter's device walk). `useSixButton` picks 3B/6B. Power/Reset
edges call gpgx_reset(hard/soft).

## Build

- native: `meson setup build/meson-native && ninja -C build/meson-native`
- guest: `waterbox/setup-guest.sh` (cross file over miniBox's musl toolchain,
  C only) then `ninja -C build/meson-guest core.wbx`
- package: `waterbox/build-package.sh` -> `<chimera>/build/Cores/gpgx.chimeraCore`

## Milestone log

- 2026-08-26: repo created, upstream pinned at 27426f0.
- 2026-08-26: M1+M2 DONE in one stroke. Native reference and core.wbx build
  from the same cinterface.c (meson native + miniBox cross); the ~40-line
  patch set applied; run-gate.sh 13/13: all five quickerGPGX homebrew movies
  (3 Genesis, Master System, SG-1000) native == sandbox == per-frame
  savestate round-trip on every digest, and the pad-exercise leg proves
  input shapes the machine. Guest needed -std=c99 (musl's BSD uint typedef
  vs m68k.h's '#define uint').
- 2026-08-26: M3+M4 DONE. waterbox.config (19 settings - all of BizHawk's
  sync catalogue plus forceSram, minus backdropColor - 99-button wire,
  lag group, GEN extensions), file_slots.json (cart; cd waits for M5),
  default_keybinds.json (BizHawk's GPGX Genesis defaults),
  build-package.sh -> chimera build/Cores/gpgx.chimeraCore (deterministic,
  check-wbx clean). run-gate.sh grew vsync in the digest block and the
  settings:forceVDP leg (14/14). tests/run-frontend.sh 3/3: 68K RAM
  byte-identical to native inside Chimera, forceVDP=pal through the
  frontend config matches ITS native reference, keybinds adopted.
- 2026-08-26: M5 wired, smoke-gated (16/16 + frontend 3/3). The cd slot
  (min 1, max unbounded = the swap list) is mutually exclusive with cart
  via exposedWhen; firmware declares cdBiosUS/EU/JP requiredWhen cd+region
  (BizHawk's ideal-dump sha1s) and mdBios requiredWhen loadBios. The wire
  gained Previous/Next Disk at indices 3-4 (pads moved to 5; nothing was
  released, so renumbering was free). Upstream cdd.c parses the cue and
  reads the tracks over plain stdio in-guest - zero CD patches held. The
  gate's cdsmoke legs run a SYNTHESIZED cue/bin disc pair plus a
  deterministic dummy BIOS (load_rom refuses CD without one): equivalence,
  hot swap at frame 100, and per-frame savestate round-trips with open disc
  FILE handles all hold. REMAINING for real-game proof: the user's own CD
  BIOS dumps in tests/firmware-local/ and images in tests/roms-local/ light
  up tests/run-roms.sh (21-entry quickerGPGX manifest: ecco + throne are
  the Sega CD ones; 5 homebrews already PASS, savestart entries stay
  skipped - quickerGPGX-format states). CI workflow added (core gate +
  manifest + frontend on public runners).
- 2026-08-26: savedata export group done (17/17 + frontend 3/3): the cart's
  battery SRAM ("SRAM.sav") and the Sega CD backup rams
  ("InternalBackupRAM.brm" / "CartBackupRAM.brm") ride chimera's
  GetSaveDataFile* channel; both runners take --savedata-out and the gate
  compares the export trees across flavors. SaveRAM still starts empty
  every boot; a continue-from-save project flow is a chimera-side item.
- 2026-08-26 (later): M6 PACKAGING DONE - the Master System, Game Gear and
  SG-1000 joined the package. ONE core.wbx, ONE package, four MACHINES
  declared in waterbox.config (the `systemHardware` setting picks one, so
  the project pins it and the movie cites it). It shipped briefly as four
  packages - gpgx / gpgx-sms / gpgx-gg / gpgx-sg - which was wrong twice
  over: four copies of one binary, and all four registering the same core
  name, so installing them together silently kept only the first.
  waterbox.config holds each machine's controller, picture, extensions and
  narrowed settings (the author's BizHawk controller
  definitions, shape for shape: SMS/SG = Power/Reset/Pause + 2 pads x
  {U,D,L,R,B1,B2}; GG = Power/Reset + 1 pad x {U,D,L,R,B1,B2,Start}, its
  Start being a pad bit while the Master System's Pause is a console
  button - both are INPUT_START on pad 0 inside gpgx).
  THE KEY DECISION: the guest picks its wire from `system_hw` AFTER
  load_rom - the machine it actually booted - never from a setting that
  could disagree with the package. Verified the remap changed no
  emulation: the SMS movie's Main RAM digest is still dd9b10520296d6ac,
  bit for bit, because Button 1/2 were always the same hardware bits as
  B/C. Core gate 17/17 with the 8-bit legs now on the 8-bit wire.
  The 8-bit packages declare their own firmware (MS_BIOS_US/EU/JP, GG_BIOS
  behind loadBios + region) and drop the CD slot.
  THE BUG THIS EXPOSED (and the fix): the frontend mounts a plain rom under
  the fixed name "rom" with NO extension, while a project mounts real names.
  gpgx picks its hardware from the file extension, so an SMS cartridge
  opened through the frontend became a Mega Drive machine - and a Mega Drive
  fed 8-bit code SPINS INSIDE A FRAME FOREVER (the engine and the GUI both
  hung; --frames 0 completed, so it was the frame loop, not the load). The
  fix is the author's own BizHawk design: the package passes the hardware
  explicitly (BizHawk's romExtension parameter) instead of trusting a name.
  Each package now pins a `systemHardware` setting (auto/genesis/sms/gg/sg),
  and the guest feeds that to load_rom through load_archive's extension
  out-param. A cartridge from the wrong console is now REFUSED at Init with
  a message naming the problem (the Mega Drive header's "SEGA" at 0x100
  decides), instead of hanging.
  IDEA for chimera (not done): the engine could mount "rom.name" for plain
  opens too, the way it already does for projects - then any core could
  sniff the name. Not needed by any gate today.

- 2026-10-15 - the Sega Pico (owner: "Wire Sega Pico", for BizHawk
  parity; the core's previous owner, another session, handed it over).
  Upstream already emulates it (system_hw SYSTEM_PICO from "SEGA PICO" in
  the header; its IO, pen and page registers at 0x800000), without the
  ADPCM speech chip. What was added:
  - machine `pico` (system id PICO): the cartridge is loaded as a Mega
    Drive one and the header must say SEGA PICO; a cartridge that does not
    match the chosen machine is refused, both ways.
  - its wire: Power, Reset, then Up, Down, Left, Right, Red Button, Pen
    Button, Previous Page, Next Page, and two axes, Pen X and Pen Y, 0 to
    65535 over the drawing pad, mapped to the pad's coordinates as
    upstream's libretro frontend maps a pointer (X 0x03C..0x17C, Y
    0x1FC..0x2F7). A page button acts when it goes down; the book stops at
    the cover (0) and at page 7 (upstream's frontend wraps 0 to 7).
  - patch 0002: a read of the Pico's IO, pen or page register counts as
    reading the controls (lag frames). apply-patches.sh now applies each
    patch that is not already in the tree.
  - the harness: a `pico` wire, `--press I:F:N`, `--axis I:V`, and the
    axis export in both runners. tests/make-pico.py writes a Pico cartridge
    (68000 code) that copies the registers to RAM once a frame.
  Measured: run-gate.sh 30/0 (the 23 before, and 7 Pico tests: native ==
  sandbox under an exercise of every control and the pen, input shapes the
  machine, savestates lossless, each button its own IO bit, the pen over the
  whole pad, page turns and their ends, lag 1 of 600 reading the controls
  and 600 of 600 reading none, the cartridge check). A planted fault (red
  and pen buttons swapped) failed the controls test. Chimera's package
  checks 18/0. Through chimera-run, a project's movie holding the pen at a
  corner and pressing Next Page reaches the machine (60, 759, page 1).

## 2026-12-11: the picture handed out is in no state (Chimera's turbo states check)

Chimera's Turbo seek runs frames without drawing them
(`SetRenderingEnabled(0)`) and stores states on the way. A state stored on
such a frame must be the same bytes as one stored on the same frame played
with every frame drawn, or TAStudio's state history check reports it as bad.

The packed copy of the picture handed out (`g_videoOut`) was in memory a
state holds, so a state stored in a seek held the last picture drawn before
it. Every frame drawn writes the whole copy again and nothing reads it back,
so it is now `ECL_INVISIBLE`. The drawing switch already was, the picture
gpgx draws into (`bitmap.data`) already was, and the picture's size is
worked out on every frame, drawn or not. A state at frame 200 of the test
below, every frame drawn, went from 1,101,380 to 810,564 bytes.

The owner decided that every core's test script runs Chimera's check for
this (user-decided, 2026-12-10): `engine:turbo-states` in
`waterbox/tests/run-frontend.sh` records 300 idle frames of the test
cartridge (Dino Runner) into a project and compares the states at frames
100, 200 and 300 stored drawn and not drawn (`chimera-run
--check-turbo-states`, about a second). Before the change it named
`g_videoOut`; with only that line put back, broken on purpose, it failed
again and named `g_videoOut`.
