# Gamepad Companion

Binds every button of a PlayStation pad in WoW Forever's gamepad UI, adds touchpad zones, and moves and resizes the controller bars.

## Install

1. Battle.net › WoW Forever › ⚙ › Show in Explorer.
2. Unzip into `_forever_\Interface\AddOns\` (so `AddOns\GamepadCompanion\GamepadCompanion.toc`).
3. Optional: WoW Helper (its own zip) for triggers, HD feels, the pad's speaker. Then `/gpc` › Setup › Link on.

## Use

- `/gpc` opens the window. Side tabs: Controller, Moments, Gestures, Setup, Cards, Bars, Tools, Profiles, Help (Lab: Tools › Lab).
- Controller: click a button on the drawing, then Choose what it runs: spells, items, macros, Quick use, Halo rings, windows, pets, typed macros. Every button takes them all. Or drop one on it.
- Hold L2 / R2 to see their layer. L3, R3, Create, Options, PS, Mute: a Hold too (WoW Helper). The touchpad's zones and settings are on the same page.
- Moments: what the pad does when, as Feel, Light or Sound; each moment Try, Default, Edit. Patterns from Improved Forever: Vibration (MIT; licenses/).
- Gestures: what each WoW Helper gesture runs. Setup: WoW Helper link, range, base colour, triggers, timing, camera (Lazy one hand: sticks swapped, camera follows; a key too), bag grid. Cards: the slips that rise and fade (catch, ore and herbs, meal, campfire, bedroll, flight, loot rolls, party chat). See [UX](docs/UX.md), [Haptics](docs/HAPTICS.md).
- Bars: where the controller bars sit, and their size. Offsets from Blizzard's spot.
- Tools: Blizzard's spellbook, macros, Edit Mode and gamepad options; spread view; window key; minimap icon.
- Also: Esc > Options > AddOns > Gamepad Companion, and the minimap icon.
- Profiles: each character uses a Controls and a Feel profile. Who uses which, shared ones, copies, safety copies, what new characters start with. The footer chips open it.
- Bindings are per character; a new character starts from a copy.
- Changes made in combat apply after combat.

| Command | Does |
|---|---|
| `/gpc` | Window |
| `/gpc bars` | Bars page |
| `/gpc rumble` | Moments (`test`: each motor) |
| `/gpc light` | Moments: Light |
| `/gpc gestures`, `/gpc setup`, `/gpc cards`, `/gpc profiles` | Their tab |
| `/gpc lab` | Lab: mixer, editor, probes |
| `/gpc debug` | What vibrates and why |
| `/gpc nav` | Bag cursor log |
| `/gpc on`, `/gpc off` | My bar layout or Blizzard's |
| `/gpc reset` | Reset both bar layouts |
| `/gpc gamepad` | Blizzard gamepad options |
| `/gpc edit` | Gamepad Edit Mode layout |
| `/gpc touch` | Controller page, touchpad |
| `/gpc pad` | Controller page |
| `/gpc help` | Commands in chat |

## Data

`WTF\Account\<account>\SavedVariables\GamepadCompanion.lua`

## Tests

From the client root, with `lua5.1`:

```
lua5.1 Interface/AddOns/GamepadCompanion/tests/NativeMigration.lua Interface/AddOns/GamepadCompanion
```

## More

- [Touchpad zones](docs/TOUCHPAD.md)
- [Helper: triggers, true haptics, speaker](docs/HELPER.md) · [helper\README](helper/README.md)
- [Adaptive triggers (idea)](docs/ADAPTIVE-TRIGGERS.md)
- [Edit Mode layouts](docs/EDIT-MODE.md)
- [Features and tests](docs/FEATURES.md)
- [Addon API (Frame Gambit)](docs/INTEGRATION.md)
- [Changelog](CHANGELOG.md)
