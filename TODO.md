# TODO: FS25_RandomWorldEvents

> Ecosystem role: **World and NPCs** · Part of the Realistic Farming connected suite
> Status: FILLED from the ecosystem audit/baseline, kept current.
> Convention: `[ ]` open · `[~]` in progress · `[x]` done · `[!]` blocked. Newest at the top of each section.

## From the ecosystem audit (Arissani)
- [x] Fast-track F17: MISATTRIBUTED to RandomWorldEvents. The `geopolitical` event id belongs to MarketDynamics (GeopoliticalEvent.lua:14, correct in source); RWE defines no such event. The wrong `geopolitical_crisis` appears only in the DairyCore BUILD-BRIEF. No RWE code change; handed to Arissani to correct the brief (ledger 2026-07-09).
- [x] Add a save hook so state is crash-safe. DONE: event state persists on the game save cycle (server-only), not just on delete().
- [~] SettingsHub + MasterHUD bridged; removing the RWESettingsIntegration ESC injection (20 settings) and the FSBaseMission draw + mouseEvent hooks is deferred (kept as the standalone fallback; Shift+O RWESettingsPanel retained).

## Bugs
- [x] Special-event reputation write not server-gated (7b076c4): the special-event reputation write is now behind a server check, matching the money-authority gating.
- [x] Logging.debug nil-call crash (#20, a49fcbc): the last `Logging.debug` nil call in the vehicle input hook removed.
- [x] MP money bug (F16): RESOLVED in v2.1.7.1. Money now routes through `rweAddMoney`, which gates on `getIsServer` across all five event files (confirmed by the 2026-07-09 ecosystem money-authority sweep).
- [x] Crash data loss RESOLVED: event state now persists on the game save cycle (server-only), not only on delete().
- [x] RWE-001 / RWE-002 / RWE-003 / RWE-004: additional RandomWorldEvents bugs fixed in 2026-07-26 bug sweep, merged to main.

## Features / enhancements
- [x] Redesign NON-PRICE HALF (2026-08-14, branch `feat/RWE-redesign-nonprice`, v2.2.0.0). CUT 13 arcade edges (time warps, rep, cash-from-nowhere, magic fuel, free upgrades/cleaning, steering pull, slippery roads, fuel discount); world/sim events are now PULL read-signals; arcade physics behind the opt-in `arcadePhysics` toggle (default OFF, player-vehicle only, never economy); difficulty rides the Option-Scaling Spine (vendored resolver, World-events dial applied to frequency + base intensity, Economy dial exposed); read surface completed (getActiveEvent / isEventActive / getProgress / getRemainingTime / getIntensity / getIntensity-nil). Event catalog 53 -> 40. Bench at `tools/test/rwe-redesign-bench.mjs` (16 checks).
- [x] Release gate mechanism (2026-08-04): `ReleaseGate.lua` with an EMPTY registry (Arissani 2026-08-03). `experimentalSystems` opt-in (default false, orthogonal to difficulty) through the settings manager load/save, the SettingsHub mirror and a settings-panel toggle. `rweRelease` status command. Nothing gated; a row drops in the moment a system needs locking.
- [x] Bedrock migration DONE: StateLedger + SettingsHub + MasterHUD bridged (NetworkSync N/A by design).

## Cross-mod integration
- [x] StateLedger: `RandomWorldEvents_Settings` + `RandomWorldEvents_EventState` bridge live, with the game-save-cycle save hook (delegate-when-present).
- [x] NetworkSync: N/A by design (server-authoritative event state; no per-frame sync channel needed).
- [x] MasterHUD: EventHUD + settings panel bridged (own draw stands down when active).
- [x] SettingsHub: 20 settings registered (selfPersisted). ESC injection retained as the standalone fallback.
- [x] Companion surface: `RWEEconomicAPI` subsystem (getPriceModifier) is consumed by MarketDynamics; top-level reads defined.

## Docs / localization
- [ ] Keep all 27 FS25 languages in step for any new setting (dataS/settings.xml lists 27: cs is Simplified Chinese, fc is French Canadian).
- [ ] Update README/version on each release.

## Blocked / waiting on
- [x] Redesign PRICE and MONEY halves (EC-6, brief v1.7, branch `feat/EC-6-rwe-redesign-remaining-half`, paired with MarketDynamics #154, one release): MarketDynamics consumer modifier with status watch and refresh; statement lines settled at the next in-game day (BALANCE CHANGE, money events now pay); 4 events retired (40 -> 36); shared state and private settlement notice events; reload keeps events whole (StateLedger schema 2); bill events no longer write vehicles; governor behind Arcade Physics; steering pull removed; 27-language player text. Bench: 5 fengari specs + structural bench; 50 mutations killed.
- [!] Economy-dial application: read + exposed via getDifficulty(), not applied. Authority 1 on HOLD (API5-H1 to H5).
- [!] Vehicle-event server-gate exemption decision (waits on: audit answer, whether physics events skip the getIsServer gate since they are local-player physics, not farm balance). Superseded in practice by the arcadePhysics opt-in + player-vehicle scoping.

## 2026-10-07 (Fred): TaxMod mirror handle (MAINTENANCE row 246)

- [x] `utils/RWESettlement.lua` mirrorToTaxMod reads `g_currentMission.taxManager` first; bar `MAINT-246-taxmanager_handle_spec_test.lua`, battery `tools/test/mutate_maint246.py`, 1 of 1.
- [~] In game (owed): TESTING row 507.

## 2026-10-08 (Fred): SettingsHub bridge server guard (MAINTENANCE row 254)

- [x] `integrations/RWESettingsHubBridge.lua` `applyChange`: save behind `g_server ~= nil`. Bar `MAINT-254-hub_save_server_guard_spec_test.lua`; battery `tools/test/mutate_maint254.py`, 1 of 1.
- [~] In game (owed): TESTING row 514.

## 2026-10-14 (Fred (via Desk)): keyboard defaults (Wizard, #54)

- [x] `modDesc.xml`: RWE_TOGGLE_SETTINGS on Right Shift + equals; `gui/RWESettingsPanel.lua` reads the live key through `utils/RweLiveKeyLabel.lua` (new, loaded first in modDesc's extraSourceFiles); bar `RSF-F201-rwe_input_context_test.lua` updated.
- [~] In game (owed): TESTING row 537.

## 2026-12-10: event clock on the game calendar (Time Guard #11)

- [x] `utils/RWEClock.lua` (new, loaded before `RandomWorldEvents.lua`); every `g_currentMission.time` read that drove an event, the cooldown or a price term now reads it. HUD shows game hours. Bar `RWE-clock_contract_test.lua`; battery `tools/test/mutate_rwe_clock.py`.
- [x] `RWESettlement.loanLine` takes the share of a year; loan events pass the event's length.
- [~] In game (owed): TESTING row.
- [ ] Not in this change: all fill types move at once (RWE-A4 scope part), the event rate per frame (RWE-T1), cooldown from the event's end (RWE-E4), the Debug tab (RWE-E1).

## 2026-12-12: an event's speed scale reaches the speed limit once (RWE-T3)

- [x] `utils/VehiclePhysics.lua`: `enforce` no longer writes the event scale into `vehicle.speedLimit`; the raw field carries the terrain governor's share only, with a `speedLimitWritten` flag so a restore never overwrites a limit this mod did not write; a vehicle without the spec (`hasSpeedLimitOverwrite` unset) keeps the old raw write; `onLeaveVehicle` drops the governor's share at once. Bar `RWE-T3_speed_limit_once_test.lua`; battery `tools/test/mutate_rwe_speed_limit.py`, 17 of 17.
- [~] In game (see the PR).
- [ ] Known gaps: the boost sets `motor.speedLimit = math.huge` every physics tick and `restoreMotor` does not reset it (the engine rewrites it every frame on a driven or AI vehicle); the implement working limit is still scaled by events (RWE-E5).
## 2026-12-11: event cooldown kept across a reload (persistence audit D12)

- [x] `RandomWorldEvents:restoreFromSave` applies the saved cooldown whether or not an event resumes (it was applied only inside the resume branch, so a save with no active event reloaded with no cooldown). Bar `RWE-cooldown_restore_spec_test.lua` (development fails 5); battery `tools/test/mutate_rwe_cooldown_restore.py`, 13 of 13.
- [ ] `nextAmbientTime` is not saved or restored; it is reset when an event starts. Not changed here.
- [~] In game (not run).
