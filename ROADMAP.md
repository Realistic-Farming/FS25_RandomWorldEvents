# Roadmap: FS25_RandomWorldEvents

> Ecosystem role: **World and NPCs** · Part of the Realistic Farming connected suite
> Status: FILLED from the ecosystem audit/baseline.
> Forward-looking only. Shipped history lives in CHANGELOG.md and the releases.

## How to use this file
- Populate the milestones below from the audit baseline once it lands.
- Each item should be small enough to map to a `TODO.md` entry.
- Keep it honest: near-term is committed, mid-term is intended, long-term is aspirational.

## Current baseline
- Version at baseline: v2.1.7.1
- Audit reference: ecosystem-dev-tracking Point 1-5 (FS25_RandomWorldEvents, 2026-06-30)
- Baseline date: 2026-06-30 (updated 2026-07-25)

## Near-term (next release cycle)
- [x] Redesign NON-PRICE HALF (2026-08-14, branch `feat/RWE-redesign-nonprice`, v2.2.0.0): keep the role, delegate the mechanism.
  - CUT 13 arcade edges entirely: time_acceleration, time_slowdown, bonus_xp, malus_xp, money_bonus, money_malus, vehicle_fuel_bonus, vehicle_fuel_penalty, vehicle_free_upgrade, vehicle_cleaning_bonus, vehicle_steering_pull, vehicle_slippery_roads, fuel_discount. No more timeScale writes, no more repPoints writes, no more cash-from-nowhere trickles for the field/animal/special read-signals (the field and animal per-60-second money tick handlers are removed; the harvest festival's money trickle stays until the gated money half lands).
  - World/sim events (crop_yield, fertilizer, seed_growth, animal_product, wolf_sighting, bumper_wool_season, disease_scare, wildlife_pest_invasion) are now PULL read-signals: RWE announces and exposes them; SoilFertilizer / CropDisease / DairyCore apply their own model. The read surface is complete on the manager: getActiveEvent, isEventActive, getProgress, getRemainingTime, getIntensity (nil when nothing active), getEventIntensity (numeric).
  - Arcade physics moved behind the opt-in `RandomWorldEvents.arcadePhysics` toggle (default OFF, admin SettingsHub key): vehicle_speed_boost, vehicle_engine_trouble, equipment_durability_boost/drop only enter the trigger pool when ON, and the durability hook (each vehicle's own `updateDamageAmount`, wrapped from `Wearable.onLoad`) scales the usage damage of every vehicle in use when ON, decided on the server (a dedicated server included). The 4 events keep the current player-vehicle scoping.
  - Difficulty rides the Option-Scaling Spine: vendored the pure `OptionScalingResolver` (byte-identical to SettingsHub's spine branch); `getDifficulty()` reads the World-events dial (frequency + base intensity, applied to the scheduler) and the Economy dial (exposed for the gated economic half). Spine absent or dial off = neutral = RWE's own settings.
  - Event catalog 53 -> 40 (economic 14, field 10, vehicle 4, wildlife 8, special 4). Help text and category counts updated in 26 languages; new arcadePhysics strings in 26 languages.
- [x] Release gate mechanism (2026-08-04): wired per Arissani's 2026-08-03 lock set (EMPTY for RWE - the redesign is unbuilt; only bug fixes have shipped, and fixes flow free). `ReleaseGate.lua` with an empty registry, `experimentalSystems` opt-in (default false, orthogonal to difficulty) through settings/persistence/SettingsHub/panel, and the `rweRelease` status command. Nothing gated today.
- [x] MP money bug (F16): DONE in v2.1.7.1. Money routes through `rweAddMoney`, gated on `getIsServer` (confirmed by the 2026-07-09 money-authority sweep).
- [x] Server-gate the special-event reputation write (7b076c4) and remove the last `Logging.debug` nil-call crash in the vehicle input hook (#20, a49fcbc). DONE.
- [x] Crash-safe save: event state persists on the game save cycle (server-only), not only on delete(). DONE.
- [x] Event id `geopolitical`: N/A for RWE. It was misattributed - the id belongs to MarketDynamics (correct in source); the wrong `geopolitical_crisis` was only in the DairyCore brief (handed to Arissani). No RWE change.
- [x] 2026-07-26 bug sweep: RWE-001 (server-only event guard), RWE-002 (duplicate HUD drag), RWE-003 (cooldown only on fire), RWE-004 (yieldMalus self-assignment) fixed and merged to main.

## Mid-term (this season)
- [x] StateLedger split: `RandomWorldEvents_Settings` + `RandomWorldEvents_EventState` bridged (remaining-ms to absolute-timestamp conversion preserved on load).
- [x] NetworkSync: N/A by design (server-authoritative event state).
- [~] MasterHUD: EventHUD + settings panel bridged (own draw stands down); removing the FSBaseMission.draw and mouseEvent hooks is deferred (kept as fallback).
- [~] SettingsHub: 20 settings registered (selfPersisted); removing the RWESettingsIntegration ESC injection is deferred (kept as fallback).

## Long-term / aspirational
- [ ] Richer event catalogue and categories without breaking the economic subsystem API.

## Cross-mod / ecosystem dependencies
- [ ] Read by MarketDynamics (`getPriceModifier` via the economic subsystem).
- [x] Bedrock migrations DONE: StateLedger + SettingsHub + MasterHUD bridged (NetworkSync N/A by design).

## Redesign remaining half (EC-6, brief v1.7)
The NON-PRICE HALF was built 2026-08-14. EC-6 builds the rest (branch `feat/EC-6-rwe-redesign-remaining-half`), paired with MarketDynamics PR #154 and LOCKED to ship in one release:
- [x] PRICE half: the EffectHooks getPricePerLiter patch is gone. Price events reach selling points only through one registered MarketDynamics consumer modifier (integrations/RWEMarketBridge.lua), gated on MarketDynamics' rweConsumerContractVersion >= 1, eligible only while the price status is "available", with a live status watch and refreshConsumerPrices on a change.
- [x] MONEY half: every money event queues one statement line per eligible farm, settled once at the next in-game day (utils/RWESettlement.lua; DAY_CHANGED plus the Time Guard accrual, TaxMod recordExpense as a mirror only). BALANCE CHANGE: money events now pay farms in every mode, single player included. seed_discount, fertilizer_discount, equipment_discount and tax_refund are retired (catalogue 40 -> 36). The festival money trickle is gone.
- [x] Client surface: RWEEventStateEvent (shared state, summary, price status, join state) and RWESettlementNoticeEvent (private amount to the paid farm); unconditional client gate in update.
- [x] Reload keeps an active event whole (applyFlags, summary and crisis parts saved in both paths, StateLedger schema 2).
- [x] Vehicle writes removed from the two bill events; terrain traction governor behind Arcade Physics; steering-pull machinery removed.
- [ ] Economy-dial application: the spine's Economy dial is read and exposed via getDifficulty() but not applied. Authority 1 is on HOLD (API5-H1 to H5); no parallel setting.

## Deferred / parked
- Event scheduling / prediction API: parked by design. Events are probabilistic; peers read active state and cooldown only.
- Stale help copy outside the redesign's cut list (pre-existing fiction in helpLine_rwe_cat3_wildlife and similar) is fixed where it named cut features; the remainder is a docs sweep, not a code issue.

## 2026-10-07 (Fred): event settlements reach TaxMod's companion ledger (MAINTENANCE row 246)

- [x] The settlement mirror read TaxMod through the bare global `g_TaxManager`, which TaxMod sets only in its own mod environment, so no event settlement was ever recorded in TaxMod's ledger. `mirrorToTaxMod` now reads `g_currentMission.taxManager` first, the bare global as the fallback. Design origin none.
- The in-game check is TESTING row 507.

## 2026-10-08 (Fred): the SettingsHub bridge saves on the server only (MAINTENANCE row 254)

- [x] The bridge's `applyChange` ended in `mgr:saveSettings()` on every peer, and RWE's writer also writes the event-state snapshot and the settlement lines, so a client reached through its own SettingsHub would write its own unsynced copy of them. It now applies the value on every peer and saves only on the server. Design origin none.
- The in-game check is TESTING row 514.

## 2026-10-14 (Fred (via Desk)): keyboard defaults (Wizard, #54)

- [x] Toggle RWE Settings is bound to Right Shift + equals (it was unbound); Toggle RWE HUD and HUD drag stay on Right Shift + E and Right Shift + Q. The settings panel stops printing 'Shift+O', and its footer names the live key only when one is bound, otherwise the action's name and its status (`utils/RweLiveKeyLabel.lua`). (Wizard's #54, merged at 652917b3 on 2026-10-11, one PR of his keyboard-defaults wave.)
- The in-game check is TESTING row 537. Docs by Fred's catch-up (R-51), on Tyson's word of 2026-10-14.

## 2026-12-10: event clock on the game calendar (Time Guard #11, RWE-A4 duration part, RWE-E6)

- [x] Event length, cooldown, ambient timing and the price hook's expiry read `RWEClock.now()` (`utils/RWEClock.lua`, new), which follows the game calendar, not `g_currentMission.time`. One authored minute is one game hour in a 15 day month and scales with days per month. Works without Time Guard.
- [x] `loan_interest` and `economic_crisis` charge an annual surcharge rate over the event's share of a game year, not one hit of the loan.
- [ ] Waits on the maintainers: the target length and number of events per game year, whether price events hit one crop group, whether the cooldown starts when an event ends (proposal on the repo).

## 2026-12-12: an event's speed scale reaches the speed limit once (RWE-T3)

- [x] A vehicle with its own finite speed limit (self-propelled sprayers and windrowers, for example) ran an event's speed scale twice: `enforce` wrote `vehicle.speedLimit = base x scale` and the `getSpeedLimit` overwrite then scaled the result again, so a 0.5 slowdown on a 20 km/h limit gave 5 km/h and a 1.5 boost gave 45 km/h. The raw field now carries only the terrain governor's share (and only while the governor lowers it), the event scale reaches the engine through the overwrite alone, and the field is put back only when this mod wrote it (also when the player gets out). A vehicle type that never got the spec has no overwrite, so there the raw field still carries the whole scale.
- [x] Bar `RWE-T3_speed_limit_once_test.lua` (development fails 16 of 35 rows); battery `tools/test/mutate_rwe_speed_limit.py`, 17 of 17 killed.
- [~] Not proved: in game (see the PR). Not changed: the working limit of an implement is still scaled by the event (RWE-E5, a design question), `motor.speedLimit = math.huge` while a boost runs (RWE-T3, left for the maintainers).
## 2026-12-11: the wait between events survives a reload

- [x] The wait between random events is kept across a save and reload when no event is running. Before, it was forgotten and a new event could start right after loading.
- [x] Tests: `RWE-cooldown_restore_spec_test.lua` (development fails 5), battery 13 of 13.
- [~] Not proved: in game.
