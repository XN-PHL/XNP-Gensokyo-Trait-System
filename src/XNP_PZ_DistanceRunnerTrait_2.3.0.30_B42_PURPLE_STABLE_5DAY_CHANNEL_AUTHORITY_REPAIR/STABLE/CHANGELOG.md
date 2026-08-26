# Changelog

## 2.3.0.30 Purple channel authority repair Z

- Made the active Test/Stable channel authoritative for Purple cooldown mode; shared saved `PurpleCooldownMode` can no longer select the wrong clock.
- Added a fresh immutable cooldown specification at recovery commit with channel, unit, source key, clock source, custom-value evidence, resolution time, and provenance.
- Backed up and normalized active foreign-channel cooldown state before settlement. Stable real-second residue becomes a fresh configured game-day deadline; Test game-day residue becomes a fresh configured real-session countdown.
- Revised Stable's automatic Purple default from 7 to 5 game days under the one-time `PurpleStableDefaultRevision=2330_5D` marker while retaining reliably proven custom values.
- Preserved Life Stock, 10-second invulnerability, fatal-fall handling, and Green/Red/Yellow behavior. Runtime validation remains required.

## 2.3.0.16 schema4 perk XP exact transaction repair K

- Replaced the false absolute-XP assumption around `AddXPNoMultiplier` with readback-driven adaptive exact target correction for nonphysical Perks.
- Added pre-mutation Perk target plans, plan digest validation, exact XP/level rollback, and failure injection after Perk 1, Perk 3, last Perk before traits, and trait replacement before commit.
- Excluded Fitness and Strength completely: no inheritance, no XP write, no level write, and rollback invariant-only verification.
- Preserved schema4 per-backup storage, item binding, deep-copy, digest, deletion isolation, and migration behavior.

## 2.3.0.14 final polish upload-ready I

- Replaced dynamic Purple tooltip translation placeholders with safe Lua-side value concatenation in CN, EN, and JP.
- Added RELEASE-only Green Rolling and Phoenix Bandits Bridge log throttles; DEBUG/Evidence retains detailed per-call output.
- Preserved all gameplay rules, Sandbox defaults, scheduler cadence, and frozen system behavior.

## 2.3.0.12 Phoenix God Mode invulnerability countdown G

- Replaced the post-recovery primary defense with the proven B42.20.2 `isGodMod()` / `setGodMod(boolean)` API and retained `setInvincible` only as a restored secondary defense.
- Captures one exact player reference, prior God Mode, prior invincible state, and one deadline. Repeated starts for the same player preserve the original prior state and extend that deadline.
- Added an on-marker `INV` / `无敌` / `無敵` countdown derived only from the active protection deadline.
- Added PZ-JRE Kahlua coverage for prior false/true restore, reassert, zero duration, timeout, replacement, repeated start, and the 10-to-zero deadline.
- Synchronous FALLDOWN and authoritative projectile regression harnesses remain passing. Actual game validation is still required.

## 2.3.0.11 synchronous FALLDOWN revival window and native item factory F

- Retired the earlier height/speed pre-landing predictor. A Purple fall is now eligible only when a live airborne update cached the same armed event player and its exact `OnPlayerGetDamage(..., "FALLDOWN", ...)` callback observes that player temporarily dead.
- Added strict same-object, cache-age, dead-state, `killedByFall=false`, `isDead=false`, and `isAlive=true` readbacks before cooldown, audio, pulses, and verification are started.
- Kept the 2.3.0.7 authoritative Bandits2 final-damage gate unchanged.
- Moved Purple backup creation to the verified attached native `ItemContainer:AddItem(fullType)` path with exact-instance metadata rollback.
- Static Kahlua and mock synchronous-window tests pass; actual Project Zomboid runtime behavior remains user verification work.

## 2.3.0.7 authoritative Bandits damage gate and item factory B

- Moved the Phoenix fatal-edge decision from the incomplete `PlayerDamageModel.BulletHit` route to a late-bound server wrapper for the verified Bandits2 `BanditServer.Commands.PlayerDamage` commit immediately before `bodyDamage:ReduceGeneralHealth(args.healthDrop)`.
- Preserved the 12 percent threshold and epsilon `0.000001` using the verified raw `0..100` body-health and `healthDrop` units; a blocked edge creates one unique server-to-client Phoenix transaction and cannot commit the original reduction first.
- Reduced the upstream BulletHit wrapper to telemetry and active-invulnerability protection, preventing a second Phoenix trigger for the same shot.
- Routed runtime and revive death handling through the fatal-route audit entry before the sole remaining `PhoenixTransaction.OnDeath` call.
- Replaced function-type rejection of `InventoryItemFactory.CreateItem` with direct protected capability probing, plus exact `inventory:AddItem(fullType)` fallback and rollback of the same instance on metadata/readback failure.
- Added authoritative-gate, 12-percent matrix, direct-final-handler, full-route deduplication, 1000-event burst, item factory, fallback, and atomic rollback Kahlua harness coverage.
- Runtime and multiplayer validation remain `NOT_TESTED`.

## 2.3.0.6 fatal route and local source sync A

- Added per-player-update identity verification and idempotent late rebinding for the Bandits2 `PlayerDamageModel.BulletHit` bridge.
- Added fatal-route audit evidence for the last known Phoenix state, damage route, bridge identity, predeath observation, and `fatal_guard_miss`.
- Preserved the 2.3.0.5 fixed threshold, exact projectile replay, atomic record delivery, non-stack repair, starter latch, pulse timing, and perk transaction behavior.
- Added a Kahlua fixture that simulates foreign BulletHit reassignment and verifies one rebind with one original call per wrapper invocation.
- Runtime validation remains `NOT_TESTED`.

## 2.3.0-test.2 unique record item binding B

- Replaced the Test1 selected-record route with schema-3 exact item binding: one immutable record, token, item instance, and restore capability per created backup.
- Added deep-copied record payload storage, immutable content digests, active/restoring/consumed/deleted/legacy-ambiguous state transitions, and A/B reference-isolation coverage.
- Made `PurpleLifeStockBackup` instances non-stackable with count one, per-instance metadata, and localized unique display names.
- Removed latest, selected, display-name, snapshot, token-first, and arbitrary restore fallback routes. A missing or conflicting binding rejects without consuming anything.
- Added exact-item context and double-click routing, precise one-to-one consumption, two-step exact deletion, raw rollback for three injected failures, and fail-closed legacy migration.
- Added Project Zomboid Kahlua parser coverage plus focused production-module load and record-isolation execution. Real game validation remains `NOT_TESTED`.

## 2.3.0-test.1 multi-record inheritance A

- Added the world-backed, owner-scoped `XNP_PurpleInheritanceRecordLibraryV2` schema with immutable IDs, ordered records, mutable display names, legacy migration state, selected-record state, and canonical content digests.
- Creates a new record for successful starter, manual, and auto-record transactions; legacy single-slot state migrates once without automatic startup restoration.
- Added right-click direct selection, random selection, and two-step deletion for record IDs.
- Restore now replaces current CharacterTrait objects from the selected record exactly once, reads back multiplicity, and applies only a quarter positive XP delta outside Fitness and Strength.
- Added rollback-aware record transaction tracking, a Test230 static harness, and CN/EN/JP record menu labels.
- Runtime and multiplayer validation remain `NOT_TESTED`.

## 2.2.0 stable inheritance trait dedupe C

- Replaced the two-pass Purple inheritance trait write with one canonical-ID reconciliation pass.
- Repairs polluted current saves by removing only duplicate CharacterTrait objects while retaining one canonical copy.
- Makes post-restore readback multiplicity-aware so present-but-duplicated traits fail closed.
- Preserves Green continuous rolling, strict double click, Red, Yellow, Phoenix combat, sandbox schema, and translations unchanged.

## 2.2.0 stable continuous rolling repair B

- Keeps the strict green double-click ticket gate unchanged.
- Lets production continuous rolling casts saturate configured fatigue and endurance costs.
- Preserves normal resource rejection when continuous rolling is disabled.

## 2.2.0-test.8

- Restored the one-second Green burst route before normal cooldown admission: requests at 0/150/300/500/800 ms share one burst, while a request after the window remains subject to the original five-second cooldown.
- Kept the first projectile on player-forward heading and changed only same-burst continuation projectiles to independent random world directions from the player's current position.
- Preserved independent fatigue, endurance, sound, light, simulation, active-slot, and cleanup ownership for every accepted projectile; maximum fatigue remains a valid saturated no-op.
- Added `CORE_ONLY_PROJECTILE` Style 6 with one opaque core draw per orb and no flight ring, rotation, arc band, glow, trail, crosshair, reticle, target outline, or debug border.
- Changed the effective Green guidance owner to 150 degrees per second and the time-driven acceleration curve to reach the existing speed cap of 8 in 4.5 seconds.
- Added exact-provenance test.7 migration, 1000-angle deterministic coverage, burst/cooldown/cost transaction coverage, 15/30/60/120 FPS motion equivalence checks, and 20-orb Style 6 render coverage.
- Yellow, Purple, Red, Green melee, collision, damage, fire, structure, lifetime, and stable-channel behavior remain unchanged. Runtime status remains `NOT_TESTED`.

## 2.2.0-test.7

- Removed the maximum-fatigue Green admission block; saturated fatigue cost is now a successful no-op while endurance admission remains enforced.
- Added one accepted/rejected outcome for every Green input request, including resource, cooldown, trait, concurrency, and identity snapshots.
- Made Green visual creation, tracking, and impact rendering fail soft so gameplay transactions are not cancelled by visual faults.
- Added `EMERALD_ARC_ORB` Style 5 with a round core, two asymmetric arc bands, 24 pre-rotated frames, bounded glow, one-to-two trails, and no crosshair or target reticle.
- Unified all four marker inputs on screen coordinates with a 12 px drag threshold and a real move-event requirement.
- Restored Yellow, Purple, Red, and Green melee mechanics to test.5-equivalent routes while disabling test.6 VFX defaults.
- Added exact-default-only test.7 migration, Kahlua syntax coverage, and dedicated admission, input, migration, visual, pixel, and slot-leak harnesses.
- Runtime and multiplayer validation remain `NOT_TESTED`.

## 2.2.0-test.6

- Rebuilt Green projectile visuals around an opaque rotating core, continuous bloom, two-to-three bounded trail segments, and an expanding impact ring.
- Added sixteen pre-rotated ring frames plus generated core, glow, trail, impact, Yellow contact, and Purple Phoenix assets with transparent-background audits.
- Added one pooled global VFX manager with a single `OnPostUIDraw` owner, quality tiers, 500 ms hysteresis, reduced-flashing behavior, fail-soft texture fallbacks, and deterministic cleanup.
- Added read-only Yellow momentum decay, strict-contact impact feedback, and a test-preset-only Alt crowd escape route with zero damage.
- Added Purple final-success bloom, invulnerability/cooldown rings, Life Stock provenance/readability, footwear recovery feedback, and retained independent Phoenix/Life Stock semantics.
- Added a Red physical-load expiry ring while freezing the test.5 post-commit cost, wetness, metabolic heat, fatigue, Unhappiness, and Boredom behavior.
- Added a provenance-gated one-time style migration from exact test.5 style 1 to test.6 style 4 without overwriting explicit user choices.
- Preserved reciprocal stable/test channel exclusion; runtime and multiplayer visual validation remain pending.

## 2.2.0-test.5

- Added a post-commit Red P craft physical-load pulse using verified B42.20 metabolic heat, body wetness, and endurance APIs.
- Enabled sweat, body heat, and exertion feedback by default with a 20-second duration, three-layer cap, safe intensity controls, and native visibility modes.
- Changed cancelled and failed Red P crafting to perform zero fatigue or physical-state writes; successful fatigue remains owned by the craft transaction only.
- Added a one-time, test-channel-only migration for the exact test.4 false/false/false default triplet while preserving partial or explicit custom configurations.
- Preserved the corrected Unhappiness decrease, Boredom decrease, no-Halo behavior, and all green/yellow/purple gameplay routes.

## 2.2.0-test.4

- Corrected P Point crafting to decrease raw Unhappiness by the configured amount and removed its overhead success text.
- Added the canonical `RedCraftUnhappinessReductionPoints` sandbox option while retaining the old cost key as hidden deprecated compatibility data only.
- Added persistent-center green rendering with Stable Core, Energy Effect, and Low Cost styles, interpolation snapshots, a 100 ms projection hold, and 1/10/20-cast render budgets.
- Added continuity, frame interval, allocation, projection, center submission, and missing-center diagnostics.
- Configuration migration now reports `NOT_ATTEMPTED` separately from `WRITE_FAILED`.

## 2.2.0-test.3

- Added the test-only XNP Configuration Health Center.
- Added classified raw/effective sandbox inspection, filtering, safe repair, five-entry world backup/restore, and sanitized diagnostics export.
- Added the test-channel + developer-tools + development-preset gate for every green runtime bypass.
- Changed canonical migration refresh to read-only planning; writes now require host authority and explicit confirmation.

## 2.2.0-test.2

- Rebuilt from the stable 2.0.1 behavior baseline through the shared B42.20 Production Core.
- Restored the separate test Mod ID and reciprocal channel incompatibility.
- Added B42.20 runtime diagnostics and opt-in test tools.
- Added explicit sandbox classification and provenance-gated migration.
- Preserved formal gameplay defaults; all development bypasses remain off.
- Runtime validation remains `NOT_TESTED`.
## 2.3.0-test.3 Phoenix 12 percent perk inheritance transaction A

- Replaced normal inheritance level writes with an immutable per-restore quarter-delta total-XP plan and exact XP/level readbacks.
- Kept Fitness and Strength outside record-based perk inheritance.
- Added Test3 rollback fault stages, pre-item-consumption rollback, and duplicate-plan rejection.
- Unified the Phoenix normal and projectile threshold at 12 percent with epsilon `0.000001`.
