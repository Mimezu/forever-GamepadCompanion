# The pad stuck after a window: jump and Interact dead until /reload

Forever 1.60.1, gamepad mode. After the Auction House (Auctionator), the mailbox or another
window, Cross (Interact) and the jump button do nothing. Spells still work. Only `/reload` helps.
Companion says `Pad stuck by <addon> · Cross: reload` (Cross runs /reload) and keeps
the evidence in its trace (`errors`).

## The chain (Blizzard's, from !BugGrabber's stacks, 2026-11-24)

```
HideUIPanel                                   UIParentPanelManager.lua:933 -> :133 -> :530 -> :563 -> :513 -> :486
EventRegistry "UIParentPanelManager.ForcePanelHide"
FrameControlsManager:FrameHidden              FrameControlsManager.lua:473 -> :549
CheckForInputBinding                          FrameControlsManager.lua:114 -> :122
GamepadMode.DeactivateBindingGroup            BindingSetFactory.lua:254
InputBindingManager:RemoveSet                 InputBindingManager.lua:173 -> :190
CheckCoreBindingActive                        InputBindingManager.lua:38 -> :42   (only-core flipped: listeners)
UpdateActionBarFocusedState                   MainActionBarFrame.lua:41 -> :57
UpdateInteractIcons                           MainActionBarFrame.lua:355 -> :373
SetPreferredGamepadInteractTarget             protected: refused when the execution is tainted
```

Twelve addons have been blamed for the same chain (Auctionator, Details, CompanionJournal,
DungeonMap, Spoken, GamepadCompanion, BugSack, GraphicsLab, ...): whichever addon's taint is on
the closing. The closing picks it up when the window's `OnHide` (or a child's) reads a field that
addon wrote. For the Auction House that is Auctionator driving Blizzard's frames from its own
code: `AuctionHouseFrame.displayMode = nil` (LibAHTab.lua:90, Buying/Item/Main.lua:39,
Buying/Commodity/Main.lua:78), `AuctionHouseFrame:SetDisplayMode({})` (LibAHTab.lua:89),
`ItemSellFrame:SetItem(nil)` / `CommoditiesSellFrame:SetItem(nil)` (Selling/Hooks.lua:7-8),
`CachePendingPost` (SaleItem.lua:725, :732), `SetCustomError` (DirectSearchProviderMixin.lua:101).
`AuctionHouseFrame:OnHide -> ClearPostItem -> SetItem(nil)` reads that state before writing it.
Which field exactly: the trace's `SLOTS` line says next time (`issecurevariable` on each).

## Why it stays stuck

The refused call is a no-op; the rest of the listener runs tainted. It rewrites every HUD button's
`ApplyExtraButtonStylesForState` closure (ActionBarStyles.lua:214, :227) and the manager's
`currentCoreBindingActive` and `activeBindings`. Cross, jump and back are plain `OnClick`
handlers (MainActionBarFrame.lua: SetupNonBindableJump, SetupNonBindableInteractFunction) that
call `ApplyPressedStyle` first, which reads that closure: from then on `RunBinding("JUMP")`,
`InteractUnit`, `AttackTarget` are refused. Spell buttons use secure attributes and keep working.
Every later hand-back reads the tainted manager fields before writing them, so no secure
rewrite ever happens: `/reload` is the only way out. Companion cannot clean a Blizzard field.

## 2026-11-25: the name can lie

- Tonight's first block (GPC trace 1537489.39) came on a quest-log toggle, 13 s after the
  Auction House closed (pad moves on `LibAHFrame-1.0-AuctionatorTabs_Selling`, Auctionator's
  config tab, `AuctionatorPostButton`, then Blizzard's Buy tab, 1537353-1537476). Yesterday's
  (1470386) also came after pad use in the AH. The AH's own fields (`ah.*` slots) were clean.
- First tainted slot: `activeBindings[PADLTRIGGER]`. L2 there is the focus manager's
  `FocusPreviousFrame` (FrameControlsManager.lua:193), activated by `CheckForInputBinding`,
  which runs on every `FrameShown` / `FrameHidden`. Those run from EventRegistry's
  `UIParentPanelManager.ShowUIPanel` / `HideUIPanel` callbacks, in the caller's taint: any
  insecure `ShowUIPanel` / `HideUIPanel` (or a popup shown from addon code) writes it.
- Auctionator's own code calls none of ShowUIPanel, HideUIPanel or StaticPopup_Show.
- The name is a LibStub stamp. The game names the addon whose value the execution read last.
  Auctionator's `Libs/LibStub` loads first, so the `LibStub` global is Auctionator's. The
  2026-11-20 taint log shows GatherMate2's `HBD`, Details' DF frames and BugSack's LibDBIcon
  all "tainted by Auctionator", each right after a `LibStub(...)` call. So "Auctionator" may be
  any addon that calls LibStub and then drives a Blizzard panel.
- Not proven which addon: no taint log ran tonight. `PadRescue.lua` now catches it (below).

## The way out

`PadRescue.lua`: while stuck, a Passage line at the bottom left ("Pad stuck", Cross glyph,
"Reload"), and Cross runs `/reload`: a secure macro button (`GamepadCompanionPadRescue`,
`useOnKeyDown` false) bound on PAD1 with priority, out of combat (else at the fight's end),
claimed back with `Sh.Claim` when Blizzard's sets rebind Cross, never cleared (the reload does).
Not `ReloadUI()` from our code: the game refuses it from a timer or a pad pick
(ADDON_ACTION_BLOCKED, BugGrabber session 427, Profiles.lua); a binding's press is the hardware
event, and the macro runs it securely.

## The crafting one (2026-11-25, session 584)

First block 1538775.53 on a panel closed with Circle (SmartNav back -> HideUIPanel ->
ForcePanelHide -> FrameHidden), same slots already tainted: `binding PADLTRIGGER` and the
catcher, "Auctionator". Before it the pad was on `AuctionatorCraftingInfoProfessionsFrame`
(Auctionator's panel inside the Professions window, 1538723), then the AH with Auctionator's
Buy, Shopping, Selling tabs and Post (1538741-1538766). Auctionator's crafting panel hooks the
schematic form (`Init`, `statsChangedHandler`), registers its callbacks and shows itself inside
the open panel. Same unproven writer; the catcher names it next time.

## Catching the writer

`PadRescue.lua` post-hooks (hooksecurefunc, reads only) the focus manager (`FrameShown`,
`FrameHidden`, `SetUIFocusState`, `SetFallThroughCatcherActive`, popups, `FocusNext/Previous`),
`GamepadMode.Activate/DeactivateBindingGroup` and the binding stack (`AddBindingSet`,
`RemoveSet`, `AssumeCoreBindingsAreUsable`). After each call it reads the slots
(`Keys.PadSlots(into)`). The first slot newly tainted (vs. login) gets, once a session:

```
TAINT FIRST binding PADLTRIGGER=Auctionator after ActivateBindingGroup(...); clean after FrameShown
TAINT STACK <the caller's Lua stack: the addon file that drove Blizzard's code>
```

A 1 s check catches a write no hook saw (its stack is ours: only the time counts).

## 2026-12-06: the catcher's seven catches, and what they rule out

Seven sessions caught (trace `errors`, 2026-12-01..06): five "Auctionator", one "FloatingMap"
(after the GPC rescue reload), one more "Auctionator" on the mailbox.

| Entry point (all Blizzard's own) | Set bound | Keys newly tainted |
| --- | --- | --- |
| mouse-down on the bag (`GLOBAL_REGION_MOUSE_DOWN` -> FocusFrame -> bag FocusGamepad), 4x | `ContainerFrameCombinedBagsFooter_<n>` | PAD1 PAD2 PAD4 PADBACK |
| `/click` quest log (secure macro) -> WorldMap FocusQuests, 2x | `questLogTooltipBindings_91` | PAD3 PAD4 |
| `/click` professions (secure macro) -> TabIndicators OnShow | `TabIndicatorBindings_1695` | PADLSHOULDER PADRSHOULDER |
| mailbox opened (TurnOrAction -> PlayerInteractionFrameManager) | `InboxFooter_297` | PAD3 |

- No addon file on any `TAINT STACK`: every one starts on a hardware event or a secure macro.
- The binding stack's slot (`bindingSetStack[i]`, written one line before `bindingSet:BindAll()`
  in `InputBindingManager:AddBindingSet`) stayed clean every time; only `activeBindings[key]`
  went tainted. So the execution was clean up to `BindAll` and the taint is a **stored value
  `BindAll` reads**, written earlier by some addon, not the code running at that moment.
- `BindAll` reads: each binding's fields, its set, the key's previous binding
  (`activeBindings[key]:OnOverbound()`, for prompts its `overboundCallback`), the shared
  `InputFunctionBindingButton_<key>` frames, the manager's methods, globals
  (`SetOverrideBindingClick`, `unpack`, `pairs`...).
- Ruled out by reading Forever's UI source (Gethe/wow-ui-source `forever`): the `ah.*` fields
  (clean at every stuck moment; the AH UI has no gamepad code), menus (private proxies,
  `securecallfunction`), SmartNavigation clicks and its CreateFrame hook (wrapped: re-invoked
  securely from insecure callers), StaticPopups (one fixed binding group), the modifier
  callbacks (no addon registers), addon writes to the globals above (none found), GPC's
  `SetOverrideBindingClick` post-hook (queues a timer only). Auctionator's own folder ships
  only LibStub, LibCBOR, LibAHTab and LibBattlePetTooltipLine, so "Auctionator" stays the
  LibStub stamp until a stored value says otherwise.
- `TAINT READ` (PadRescue.lua, once a session, after TAINT FIRST, reads only) now checks each
  value `BindAll` reads, with the key's previous binding taken from the last clean look, and
  names the tainted ones (`prev PAD1.OnOverbound=X`, `InputFunctionBindingButton_PAD3.key=X`,
  `global unpack=X`...). That value names the writer.

## 2026-12-06 (later): TAINT READ names it, and the fix

- Trace 129012.13 (`InboxFooter_877`): `TAINT READ` found the **new** binding set itself tainted
  (`set.name`, `set.bindings`, `set.stayOnTop`, every binding's fields). The previous binding,
  the shared buttons and the globals were clean. So the set was born tainted.
  `PromptedBindingFooter:RefreshBindingGroup -> GamepadMode.CreateBindingGroup` reads the
  file-local counter `nextBindingGroupId` (BindingSetFactory.lua:4, :228-230). Once one insecure
  `CreateBindingGroup` has written it, every later group is born tainted, so the pad stays stuck
  until /reload.
- The insecure route is in `SmartNavigation:TrackButtonEnabledState` (SmartNavigation.lua:721-740).
  It hooks `OnEnable` / `OnDisable` on the button the cursor sits on and fires
  `SelectedButtonEnabledStateChanged` in the caller's taint, with no `EnsureIsSecure`. Each shown
  `PromptedBindingFooter` (bags, mail) runs `Refresh` from there.
- Auctionator's Selling `OnUpdate` (SaleItem.lua:148-175, :664-674) switches Post, Max, Skip and
  Prev every frame. A real switch under Blizzard's cursor is that caller.
- Fix (`AuctionatorPad.lua`, 0.96.3): Auctionator's own switched buttons (Selling's four, the
  Cancelling scan buttons, Shopping's Finished and Add to list, the commodity Buy) get wrapped
  `Enable` / `Disable` / `SetEnabled`. While `SmartNavigation.currentButton` is that button, the
  switch waits, and it lands once the cursor leaves. A button held "off" ignores its click.
  Blizzard's own buttons are never wrapped, because Blizzard's code would then call ours.
  The first hold of a session traces `HELD <button> on|off`.

## What Companion does

- `Keys.Blocked`: on the game's ADDON_ACTION_BLOCKED / FORBIDDEN for that function, the trace
  gets `BLOCKED`, `STACK` (the Lua stack of the refused call: Blizzard's frames and the addon's),
  `SLOTS` (which slots are tainted, by whom) and `SLOTS+1` a frame later. First three a session.
- `Keys.PadHealth` every 5 s out of combat: Cross's closure tainted means the pad is stuck, even
  with no event seen; `STUCK by <addon>` and `SLOTS` in the trace, said once per addon.
- Reads only (`issecurevariable`); nothing of ours is written into Blizzard's tables.

## To test in game

1. Open the Auction House, switch to an Auctionator tab (Shopping or Selling), close the window
   with its X. Try jump. If dead: `/gpc trace` or read `GamepadCompanionTraceDB.errors`.
2. Same, but switch back to Blizzard's Buy tab before closing. If jump survives, the tainted
   field is one Blizzard's own `SetDisplayMode` rewrites.
3. While stuck, toggle the gamepad off and on in Settings (secure re-init). If jump returns,
   the re-init rewrites the closures securely; the next window may stick it again.
