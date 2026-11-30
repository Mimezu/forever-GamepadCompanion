# Helper link protocol

The addon -> helper link. Addon side: `HelperLink.lua`. Helper side: WowHelper.exe
(`C:\games\WowHelper`, Rust), its `docs/STRIP-COMPACT.md` (the line) and `docs/PROTOCOL-V2.md`
(the main fields).

Why pixels: addons can't use files, the network or processes live. The addon draws one short line
of coloured cells; the helper reads it from the screen (windowed or borderless only) and drives the
DualSense: adaptive triggers (HID output report) and true haptics (USB audio channels 3-4).
Background: `ADAPTIVE-TRIGGERS.md`, `HAPTICS.md` section 5.

## The strip: the compact line

- One row of cells at the very bottom-left of the screen (the game window's client area), never
  inset. Always this layout, always 1 px cells (since 0.91.0: the stacked and one-line layouts,
  the cell size and the old v1 strip are gone).
- Each cell is **one physical pixel**: `(768 / physical height) / effective scale` UI units, from
  `GetPhysicalScreenSize()` and the frame's effective scale.
- Frame: parent nil (shown with the UI hidden), strata `TOOLTIP`, shown only while the link is on.
- 8 levels a channel (drawn as `level / 7`), 9 bits a cell. Cells 0-3: magenta `(7,0,7)`, yellow
  `(7,7,0)`, ramps `(1,3,5)` `(6,4,2)` (the reader learns each level's colour from them every
  frame); then the stream: a header (which rows ride along, the hold value), the main fields (v2's
  96-bit frame without its CRC, then the check pixel's bit), each row present, a CRC-16. 17 cells
  with no row, 68 with every row. `K.EncodeCompact` / `K.DecodeCompact`; vectors:
  `tests/fixtures/helperlink-compact-vectors.txt` (written by `lua5.1 tests/HelperLink.lua . --write`,
  read by WoW Helper's `cargo test compact`).
- Each row in the line carries its fields exactly as its own row coder puts them (`K.EncodeV2`,
  `K.EncodeLight`, `K.EncodeTrigRow`, `K.EncodeSpellRow`, `K.EncodeMapRow`, `K.EncodeNodeRow`):
  those coders are the fields' reference (never drawn), checked against WoW Helper's vectors in
  `tests/fixtures`. Fall damage's cue (moment 92) carries the race and sex in `seed` (bits 0-6
  race id, bit 7 female: `K.RaceSexSeed`): `helperlink-fall-vectors.txt`. Fishing's moments
  (93-95) and the R2 shapes WoW Helper plays while the line is out (18-21):
  `helperlink-fishing-vectors.txt`. Mining's R2 shapes (22 Pickaxe, 23 Strike):
  `helperlink-mining-vectors.txt`.
- Ten Minute Goblin's row rides in the same line (its `HelperRow.lua` gives `R.Fields()`; the
  addon draws nothing of its own).

## Trigger modes

Values are 0-15; the helper maps them to the DualSense's 10 zones (`round(v * 9 / 15)`) and 8
strengths (`1 + round(v * 7 / 15)`).

| Mode | Name | start | finish | force | Effect sent (default) |
|---|---|---|---|---|---|
| 0 | off | | | | 0x05 off |
| 1 | resist | from | | strength | 0x21 feedback |
| 2 | section | from | to | strength | 0x21 with zones from..to only |
| 3 | weapon | click start (zone 2-7) | release (zone 3-8) | strength | 0x25 weapon |
| 4 | vibrate | from | amplitude | frequency (table, 5-200 Hz) | 0x26 vibration |
| 5 | slope | from | full at | end strength | 0x21, strengths rising 1 -> force (progress) |
| 6-7 | (reserved) | | | | off |

With `--legacy-triggers` the helper sends the old raw modes instead (0x01 resistance, 0x02
section / weapon, 0x06 vibration, parameters x17 to 0-255).

## Timing

- Trigger states are **continuous**: the helper applies them when they change (written to the pad
  on change only, at most every 20 ms).
- Events are **edge-triggered by `seq`**: the helper plays the event when `seq` changes. The first
  frame it ever reads (or the first after losing the strip) is a baseline: nothing plays.
- The addon shows each event for **at least 3 frames and at least 50 ms** (so a 60 Hz reader sees
  it on 3 reads at any frame rate), then clears `touch`, `sound` and `gain` to 0 with `seq`
  unchanged.
  Further events wait in a queue (8 at most; more are dropped).
- The helper acts on a frame once it has read it **twice in a row** (`--confirm 2`), so a single
  misread frame never fires anything.
- No valid strip for 1 s (link off, a menu over it, the window moved): both triggers off. No game
  window for 10 s: the helper resets the triggers, stops audio and exits.

## Event ids

Names match `HelperLink.lua` `K.CLIPS` / `K.SOUNDS` and WoW Helper's `src/clips.rs` (its
`tests/addon_parity.rs` checks).

| Id | Haptic clip | | Id | Speaker sound |
|---|---|---|---|---|
| 1 | micro_tap | 200 Hz, 40 ms, faint | 128 | click |
| 2 | micro_tap_left | left grip only | 129 | coin |
| 3 | micro_tap_right | right grip only | 130 | chime (3 notes) |
| 4 | thump | 75 Hz, decaying | 131 | thud |
| 5 | heartbeat | lub-dub | 132 | heartbeat_thump |
| 6 | crackle | sparse 170-240 Hz grains | 133 | error (buzz) |
| 7 | rumble_rise | 60 -> 110 Hz, swelling | | |
| 8 | release_hit | click + 90 Hz hit | | |
| 9 | swing_light | 160 Hz, left -> right | | |
| 10 | swing_heavy | 90 Hz, left -> right | | |
| 11 | landing_soft | | | |
| 12 | landing_hard | | | |

## Addon API (`ns.HelperLink`)

- `K.SetEnabled(on)`, `K.Enabled()`: saved in `GamepadCompanionHapticsDB.link.on`.
- `K.SetTrigger(side, mode, start, finish, force)`: side `"left"`/`"L2"` or `"right"`/`"R2"`;
  mode a number or a `K.MODES` name.
- `K.Play(event, gain)`: an id or a name from `K.CLIPS` / `K.SOUNDS`; gain 0-7 (default 4).
  Ignored while the link is off.
- `K.EncodeCompact(parts)`, `K.DecodeCompact(cells)`; the rows' coders, `K.Crc8(bytes)`,
  `K.Crc16(bytes)`. `K.Play` puts a clip in `touch` and a sound in `sound` (the helper adds the sound's own touch).
  `K.PlayFeel(hdId, gain, side, intensity)`: one of the addon's feels in HD (ids 128-4095, side
  -1..1, intensity 4 = as designed). `K.SetMic("leave"|"off"|"on"|"pulse")`: a state, no cue.
- Gestures (`Gestures.lua`): WoW Helper records and recognises the pad's motion gestures in
  slots 1-12 and presses Ctrl+Shift+Alt+F<slot> while WoW is in front. The addon binds those keys
  to one secure button (`GamepadCompanionGestures`, `g1`..`g12`), each slot an action in the
  touchpad's format, per character (`GamepadCompanionCharDB.gestures`). No protocol change.
- Feel ids: `ns.HapticsLab.HdId(key)`, stable, kept in `GamepadCompanionHapticsDB.hdIds`; the cue
  group **HD feels** (off by default) sends each event's feel by its id.
