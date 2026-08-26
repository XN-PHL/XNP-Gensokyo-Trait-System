require "XNP_PZ_DistanceRunner/XNP_DR_PurplePhoenix_Constants"
require "XNP_PZ_DistanceRunner/XNP_DR_PurplePhoenix_Config"
require "XNP_PZ_DistanceRunner/XNP_DR_PurplePhoenixTrait"
require "XNP_PZ_DistanceRunner/XNP_DR_GameDayCooldowns"
require "XNP_PZ_DistanceRunner/XNP_DR_PurpleCooldownResolver"

XNP_PZ_DistanceRunner = XNP_PZ_DistanceRunner or {}
local Core = XNP_PZ_DistanceRunner
local P = Core.PurplePhoenixConstants
local GameDayCooldowns = Core.GameDayCooldowns
local Resolver = Core.PurpleCooldownResolver

local State = {
    BLUE = "BLUE",
    WHITE = "WHITE",
    GREEN = "GREEN",
    STATE_READY_ENABLED_BLUE = "READY_ENABLED_BLUE",
    STATE_COOLDOWN_WHITE = "COOLDOWN_WHITE",
    STATE_READY_DISABLED_GREEN = "READY_DISABLED_GREEN",
    STATE_TRIGGER_COMMITTING = "TRIGGER_COMMITTING",
    STATE_VERIFYING_SURVIVAL = "VERIFYING_SURVIVAL",
    STATE_DEAD_TOMBSTONED = "DEAD_TOMBSTONED",
    toggleDebounceMs = 250,
    lastToggleByPlayer = setmetatable({}, { __mode = "k" }),
}

local PERSISTED_STATES = {
    READY_ENABLED_BLUE = true,
    COOLDOWN_WHITE = true,
    READY_DISABLED_GREEN = true,
    DEAD_TOMBSTONED = true,
}

local function nowMs()
    if type(getTimestampMs) == "function" then
        local ok, value = pcall(getTimestampMs)
        if ok and tonumber(value) then return tonumber(value) end
    end
    return (os.time() or 0) * 1000
end

local REAL_SESSION_TOKEN = "XNP2325_" .. tostring(nowMs())

local function clearRealCooldown(data)
    data[P.COOLDOWN_END_REAL_MS_MODDATA_KEY] = nil
    data[P.COOLDOWN_REAL_REMAINING_MS_MODDATA_KEY] = nil
    data[P.COOLDOWN_REAL_LAST_TICK_MS_MODDATA_KEY] = nil
    data[P.COOLDOWN_REAL_SESSION_MODDATA_KEY] = nil
end

local function clearGameCooldown(data)
    data[P.COOLDOWN_END_WORLD_HOURS_MODDATA_KEY] = nil
end

local function clearSpecMetadata(data)
    data[P.COOLDOWN_UNIT_MODDATA_KEY] = nil
    data[P.COOLDOWN_CHANNEL_ID_MODDATA_KEY] = nil
    data[P.COOLDOWN_CLOCK_SOURCE_MODDATA_KEY] = nil
    data[P.COOLDOWN_SOURCE_KEY_MODDATA_KEY] = nil
    data[P.COOLDOWN_PROVENANCE_MODDATA_KEY] = nil
    data[P.COOLDOWN_EXPLICIT_CUSTOM_MODDATA_KEY] = nil
    data[P.COOLDOWN_RESOLVED_AT_MODDATA_KEY] = nil
    data[P.COOLDOWN_AUTHORITY_PENDING_MODDATA_KEY] = nil
end

local function clearCooldown(data)
    clearRealCooldown(data)
    clearGameCooldown(data)
    clearSpecMetadata(data)
end

local function realSecondsRemaining(data)
    local remaining = tonumber(data[P.COOLDOWN_REAL_REMAINING_MS_MODDATA_KEY])
    if remaining == nil then
        local legacyDeadline = tonumber(data[P.COOLDOWN_END_REAL_MS_MODDATA_KEY])
        remaining = legacyDeadline and math.max(0, legacyDeadline - nowMs()) or 0
    end
    local now = nowMs()
    if data[P.COOLDOWN_REAL_SESSION_MODDATA_KEY] == REAL_SESSION_TOKEN then
        local last = tonumber(data[P.COOLDOWN_REAL_LAST_TICK_MS_MODDATA_KEY]) or now
        remaining = math.max(0, remaining - math.max(0, now - last))
    end
    -- A new Lua session intentionally preserves remaining duration without
    -- charging offline time; that is the documented exit-pauses semantic.
    data[P.COOLDOWN_REAL_REMAINING_MS_MODDATA_KEY] = remaining
    data[P.COOLDOWN_REAL_LAST_TICK_MS_MODDATA_KEY] = now
    data[P.COOLDOWN_REAL_SESSION_MODDATA_KEY] = REAL_SESSION_TOKEN
    return remaining / 1000
end

local function invoke(object, method, ...)
    if not object or type(object[method]) ~= "function" then
        return false, nil
    end
    return pcall(object[method], object, ...)
end

local function dataFor(player)
    local ok, data = invoke(player, "getModData")
    return ok and type(data) == "table" and data or nil
end

local function hasPurple(player)
    return Core.PurplePhoenixTrait
        and Core.PurplePhoenixTrait.PlayerHasTrait(player) == true
end

local function stateIsEnabled(state)
    return state == State.STATE_READY_ENABLED_BLUE
end

local function visibleColor(state)
    if state == State.STATE_READY_ENABLED_BLUE then return State.BLUE end
    if state == State.STATE_COOLDOWN_WHITE
        or state == State.STATE_TRIGGER_COMMITTING
        or state == State.STATE_VERIFYING_SURVIVAL then
        return State.WHITE
    end
    return State.GREEN
end

local function writeState(data, state)
    data[P.PHOENIX_STATE_MODDATA_KEY] = state
    local enabled = stateIsEnabled(state)
    -- These booleans are compatibility mirrors. The state field above is the
    -- only authoritative source after the 0.5.60.7.24 migration.
    data[P.PHOENIX_SURVIVAL_MODDATA_KEY] = enabled
    data[P.ENABLED_MODDATA_KEY] = enabled
end

local function writeSpecMetadata(data, spec)
    data[P.COOLDOWN_UNIT_MODDATA_KEY] = spec.mode
    data[P.COOLDOWN_CHANNEL_ID_MODDATA_KEY] = spec.channel_id
    data[P.COOLDOWN_CLOCK_SOURCE_MODDATA_KEY] = spec.clock_source
    data[P.COOLDOWN_SOURCE_KEY_MODDATA_KEY] = spec.source_key
    data[P.COOLDOWN_PROVENANCE_MODDATA_KEY] = spec.provenance
    data[P.COOLDOWN_EXPLICIT_CUSTOM_MODDATA_KEY] =
        spec.explicit_custom == true
    data[P.COOLDOWN_RESOLVED_AT_MODDATA_KEY] = spec.resolved_at
    data[P.COOLDOWN_UNIT_MIGRATION_MODDATA_KEY] =
        Resolver.MigrationPolicy().version
end

local function cooldownBackup(data, source)
    return {
        source = tostring(source or "UNKNOWN"),
        state = data[P.PHOENIX_STATE_MODDATA_KEY],
        unit = data[P.COOLDOWN_UNIT_MODDATA_KEY],
        channel_id = data[P.COOLDOWN_CHANNEL_ID_MODDATA_KEY],
        clock_source = data[P.COOLDOWN_CLOCK_SOURCE_MODDATA_KEY],
        game_deadline = data[P.COOLDOWN_END_WORLD_HOURS_MODDATA_KEY],
        legacy_real_deadline = data[P.COOLDOWN_END_REAL_MS_MODDATA_KEY],
        real_remaining_ms =
            data[P.COOLDOWN_REAL_REMAINING_MS_MODDATA_KEY],
        real_last_tick_ms =
            data[P.COOLDOWN_REAL_LAST_TICK_MS_MODDATA_KEY],
        real_session = data[P.COOLDOWN_REAL_SESSION_MODDATA_KEY],
        captured_at = nowMs(),
    }
end

local function resolveCommitSpec(player)
    local lastReason = "UNRESOLVED"
    for attempt = 1, 2 do
        local ok, spec = pcall(
            Resolver.ResolvePurpleCooldownSpec,
            player, Core.Constants.RELEASE_CHANNEL, Core.SandboxTuning)
        if ok then
            local valid, reason = Resolver.ValidateForCurrentChannel(
                spec, Core.Constants.RELEASE_CHANNEL)
            if valid then return spec, "FRESH_CURRENT_CHANNEL_SPEC" end
            lastReason = reason
        else
            lastReason = tostring(spec)
        end
        print("[XNP PURPLE AUTHORITY VIOLATION] phase=RESOLVE"
            .. " attempt=" .. tostring(attempt)
            .. " reason=" .. tostring(lastReason))
    end
    local fallback = Resolver.ResolveFallbackSpec(Core.Constants.RELEASE_CHANNEL)
    local valid, reason = Resolver.ValidateForCurrentChannel(
        fallback, Core.Constants.RELEASE_CHANNEL)
    if valid then
        print("[XNP PURPLE AUTHORITY FAILSAFE] action=CHANNEL_DEFAULT_SPEC"
            .. " previous_reason=" .. tostring(lastReason)
            .. " channel=" .. tostring(fallback.channel_id)
            .. " duration=" .. tostring(fallback.duration))
        return fallback, "CHANNEL_DEFAULT_FAILSAFE"
    end
    return nil, reason or lastReason
end

local function legacyRegistryValue(player)
    local registry = Core.PurpleLifeStockRegistry
    if not registry or type(registry.GetLineage) ~= "function"
        or type(registry.GetRespawnMode) ~= "function" then
        return nil
    end
    local lineage = registry.GetLineage(player, false)
    if not lineage then return nil end
    local value = registry.GetRespawnMode(lineage)
    return type(value) == "boolean" and value or nil
end

function State.ReconcileCooldownAuthority(player, source)
    local data = dataFor(player)
    if not data then return false, "PLAYER_MODDATA_UNAVAILABLE" end
    if data[P.PHOENIX_STATE_MODDATA_KEY] ~= State.STATE_COOLDOWN_WHITE then
        return true, "NO_ACTIVE_COOLDOWN"
    end

    local spec, resolveSource = resolveCommitSpec(player)
    if not spec then
        data[P.COOLDOWN_AUTHORITY_PENDING_MODDATA_KEY] =
            "CURRENT_CHANNEL_SPEC_UNAVAILABLE"
        return false, resolveSource
    end

    local storedUnit = tostring(data[P.COOLDOWN_UNIT_MODDATA_KEY] or "")
    local storedChannel = tostring(
        data[P.COOLDOWN_CHANNEL_ID_MODDATA_KEY] or "")
    local storedClock = tostring(
        data[P.COOLDOWN_CLOCK_SOURCE_MODDATA_KEY] or "")
    local hasRealState =
        data[P.COOLDOWN_END_REAL_MS_MODDATA_KEY] ~= nil
        or data[P.COOLDOWN_REAL_REMAINING_MS_MODDATA_KEY] ~= nil
        or data[P.COOLDOWN_REAL_LAST_TICK_MS_MODDATA_KEY] ~= nil
        or data[P.COOLDOWN_REAL_SESSION_MODDATA_KEY] ~= nil
    local hasGameState =
        data[P.COOLDOWN_END_WORLD_HOURS_MODDATA_KEY] ~= nil
    local foreign = false
    if spec.mode == Resolver.MODE_GAME_DAYS then
        foreign = storedUnit == Resolver.MODE_REAL_SECONDS
            or hasRealState
            or storedChannel == Resolver.TEST_CHANNEL
            or storedClock:find("REAL", 1, true) ~= nil
    else
        foreign = storedUnit == Resolver.MODE_GAME_DAYS
            or hasGameState
            or storedChannel == Resolver.STABLE_CHANNEL
            or storedClock:find("WORLD", 1, true) ~= nil
    end

    if not foreign then
        writeSpecMetadata(data, spec)
        data[P.COOLDOWN_AUTHORITY_PENDING_MODDATA_KEY] = nil
        return true, "ACTIVE_COOLDOWN_ALREADY_CURRENT_CHANNEL"
    end

    if data[P.COOLDOWN_AUTHORITY_BACKUP_MODDATA_KEY] == nil then
        data[P.COOLDOWN_AUTHORITY_BACKUP_MODDATA_KEY] =
            cooldownBackup(data, source)
    end

    local deadline, clockSource
    if spec.mode == Resolver.MODE_GAME_DAYS then
        local started
        started, deadline, clockSource = GameDayCooldowns.Start(
            player, P.COOLDOWN_END_WORLD_HOURS_MODDATA_KEY, spec.duration)
        if not started then
            local fallback = Resolver.ResolveFallbackSpec(
                Resolver.STABLE_CHANNEL)
            started, deadline, clockSource = GameDayCooldowns.Start(
                player, P.COOLDOWN_END_WORLD_HOURS_MODDATA_KEY,
                fallback.duration)
            if started then
                spec = fallback
                resolveSource = "CHANNEL_DEFAULT_FAILSAFE"
            end
        end
        if not started then
            data[P.COOLDOWN_AUTHORITY_PENDING_MODDATA_KEY] =
                tostring(deadline or "WORLD_AGE_HOURS_UNAVAILABLE")
            print("[XNP PURPLE AUTHORITY VIOLATION]"
                .. " phase=ACTIVE_COOLDOWN_NORMALIZATION"
                .. " channel=" .. tostring(spec.channel_id)
                .. " reason=" .. tostring(deadline)
                .. " settlement_blocked=true")
            return false, deadline
        end
        clearRealCooldown(data)
    else
        clearGameCooldown(data)
        clearRealCooldown(data)
        data[P.COOLDOWN_REAL_REMAINING_MS_MODDATA_KEY] =
            spec.duration * 1000
        data[P.COOLDOWN_REAL_LAST_TICK_MS_MODDATA_KEY] = nowMs()
        data[P.COOLDOWN_REAL_SESSION_MODDATA_KEY] = REAL_SESSION_TOKEN
        deadline = spec.duration
        clockSource = spec.clock_source
    end

    writeSpecMetadata(data, spec)
    data[P.COOLDOWN_AUTHORITY_MIGRATION_MODDATA_KEY] =
        P.COOLDOWN_AUTHORITY_MIGRATION_VERSION
    data[P.COOLDOWN_AUTHORITY_PENDING_MODDATA_KEY] = nil
    writeState(data, State.STATE_COOLDOWN_WHITE)
    print("[XNP PURPLE CHANNEL AUTHORITY] normalized=true"
        .. " source=" .. tostring(source or "UNKNOWN")
        .. " resolve_source=" .. tostring(resolveSource)
        .. " channel=" .. tostring(spec.channel_id)
        .. " mode=" .. tostring(spec.mode)
        .. " duration=" .. tostring(spec.duration)
        .. " clock_source=" .. tostring(spec.clock_source)
        .. " clock_provider=" .. tostring(clockSource)
        .. " deadline=" .. tostring(deadline)
        .. " visible_color=WHITE auto_rearm=false"
        .. " life_stock_registry_changed=false")
    return true, "ACTIVE_COOLDOWN_NORMALIZED_TO_CURRENT_CHANNEL"
end

function State.GetCooldownGameDays(player)
    local spec = Resolver.ResolvePurpleCooldownSpec(
        player, Core.Constants.RELEASE_CHANNEL, Core.SandboxTuning)
    local configured = spec.mode == Resolver.MODE_GAME_DAYS
        and tonumber(spec.duration)
        or tonumber(Core.PurplePhoenixConfig.Get().cooldownGameDays)
        or P.COOLDOWN_GAME_DAYS_DEFAULT
    configured = math.max(0, math.min(30, configured))
    local data = dataFor(player)
    if data then data[P.COOLDOWN_GAME_DAYS_MIGRATION_MODDATA_KEY] = true end
    return configured
end

-- Compatibility surface for callers that only display a duration in seconds.
-- New cooldown state never uses this value as its clock.
function State.GetCooldownSeconds(player)
    local spec = Resolver.ResolvePurpleCooldownSpec(
        player, Core.Constants.RELEASE_CHANNEL, Core.SandboxTuning)
    if spec.mode == Resolver.MODE_REAL_SECONDS then return spec.duration end
    return State.GetCooldownGameDays(player) * 24 * 60 * 60
end

function State.EnsureDefaultMigration(player, source)
    if not player then return false, "PLAYER_MISSING" end
    local data = dataFor(player)
    if not data then return false, "PLAYER_MODDATA_UNAVAILABLE" end
    if not hasPurple(player) then
        return true, "PURPLE_TRAIT_NOT_PRESENT_NO_MIGRATION_REQUIRED"
    end

    local state = data[P.PHOENIX_STATE_MODDATA_KEY]
    if data[P.COLOR_STATE_REPAIR_MIGRATION_MODDATA_KEY] == true
        and PERSISTED_STATES[state] then
        writeState(data, state)
        data[P.COOLDOWN_UNIT_MIGRATION_MODDATA_KEY] = Resolver.MigrationPolicy().version
        State.GetCooldownGameDays(player)
        local reconciled, reconcileReason =
            State.ReconcileCooldownAuthority(
                player, source or "ALREADY_MIGRATED_STATE")
        return true, reconciled
            and "PHOENIX_COLOR_STATE_ALREADY_MIGRATED"
            or ("PHOENIX_AUTHORITY_RECONCILE_PENDING:"
                .. tostring(reconcileReason))
    end

    local gameDeadline = tonumber(data[P.COOLDOWN_END_WORLD_HOURS_MODDATA_KEY])
    local deadline = tonumber(data[P.COOLDOWN_END_REAL_MS_MODDATA_KEY])
    local enabled = type(data[P.PHOENIX_SURVIVAL_MODDATA_KEY]) == "boolean"
        and data[P.PHOENIX_SURVIVAL_MODDATA_KEY] or nil
    local migratedFrom = "NEW_DEFAULT"
    if enabled == nil and type(data[P.ENABLED_MODDATA_KEY]) == "boolean" then
        enabled = data[P.ENABLED_MODDATA_KEY]
        migratedFrom = "PLAYER_LEGACY_ENABLED_FIELD"
    end
    if enabled == nil then
        enabled = legacyRegistryValue(player)
        if enabled ~= nil then migratedFrom = "REGISTRY_READ_ONLY_LEGACY_MODE" end
    end

    if gameDeadline then
        state = State.STATE_COOLDOWN_WHITE
        migratedFrom = "CANONICAL_GAME_DAY_COOLDOWN"
    elseif deadline and deadline > nowMs() then
        state = State.STATE_COOLDOWN_WHITE
        migratedFrom = "ACTIVE_COOLDOWN"
    elseif enabled == false then
        state = State.STATE_READY_DISABLED_GREEN
        clearCooldown(data)
        migratedFrom = migratedFrom == "NEW_DEFAULT"
            and "EXPLICIT_DISABLED" or migratedFrom
    else
        state = State.STATE_READY_ENABLED_BLUE
        clearCooldown(data)
    end

    writeState(data, state)
    data[P.COLOR_STATE_REPAIR_MIGRATION_MODDATA_KEY] = true
    data[P.PHOENIX_SURVIVAL_MIGRATION_MODDATA_KEY] = true
    data[P.COOLDOWN_UNIT_MIGRATION_MODDATA_KEY] = Resolver.MigrationPolicy().version
    State.GetCooldownGameDays(player)
    local reconciled, reconcileReason = State.ReconcileCooldownAuthority(
        player, source or "COLOR_STATE_MIGRATION")
    print("[XNP PHOENIX COLOR MIGRATION] key="
        .. P.COLOR_STATE_REPAIR_MIGRATION_MODDATA_KEY
        .. " source=" .. tostring(source or "UNKNOWN")
        .. " migrated_from=" .. migratedFrom
        .. " state=" .. state
        .. " visible_color=" .. visibleColor(state)
        .. " life_stock_registry_changed=false")
    return true, reconciled and state
        or ("PHOENIX_AUTHORITY_RECONCILE_PENDING:"
            .. tostring(reconcileReason))
end

function State.ResetForNewCharacterCycle(player, source)
    if not player then return false, "PLAYER_MISSING" end
    if not hasPurple(player) then return false, "PURPLE_TRAIT_REQUIRED" end
    local data = dataFor(player)
    if not data then return false, "PLAYER_MODDATA_UNAVAILABLE" end
    clearCooldown(data)
    writeState(data, State.STATE_READY_ENABLED_BLUE)
    data[P.COLOR_STATE_REPAIR_MIGRATION_MODDATA_KEY] = true
    data[P.PHOENIX_SURVIVAL_MIGRATION_MODDATA_KEY] = true
    data[P.COOLDOWN_UNIT_MIGRATION_MODDATA_KEY] = Resolver.MigrationPolicy().version
    State.GetCooldownGameDays(player)
    print("[XNP PHOENIX CYCLE] fresh_character_cycle=true"
        .. " source=" .. tostring(source or "UNKNOWN")
        .. " state=" .. State.STATE_READY_ENABLED_BLUE
        .. " visible_color=BLUE inherited_transient_state=false")
    return true, State.STATE_READY_ENABLED_BLUE
end

local function settleCooldown(player, data)
    local state = data[P.PHOENIX_STATE_MODDATA_KEY]
    if state ~= State.STATE_COOLDOWN_WHITE then return false end
    local reconciled, reconcileReason = State.ReconcileCooldownAuthority(
        player, "COOLDOWN_SETTLEMENT")
    if not reconciled then return false, reconcileReason end
    local unit = data[P.COOLDOWN_UNIT_MODDATA_KEY]
    local gameDeadline = tonumber(data[P.COOLDOWN_END_WORLD_HOURS_MODDATA_KEY])
    if unit == "REAL_SECONDS" then
        if realSecondsRemaining(data) > 0 then return false end
    elseif gameDeadline then
        local remaining, reason = GameDayCooldowns.GetRemainingDays(
            player, P.COOLDOWN_END_WORLD_HOURS_MODDATA_KEY)
        if remaining == nil then return false, reason end
        if remaining > 0 then return false end
    else
        local deadline = tonumber(data[P.COOLDOWN_END_REAL_MS_MODDATA_KEY])
        if deadline and nowMs() < deadline then return false end
    end

    clearCooldown(data)
    writeState(data, State.STATE_READY_DISABLED_GREEN)
    if Core.PhoenixTransaction
        and type(Core.PhoenixTransaction.OnCooldownFinished) == "function" then
        Core.PhoenixTransaction.OnCooldownFinished(player)
    end
    print("[XNP PHOENIX STATE] cooldown_complete=true"
        .. " elapsed_clock=" .. tostring(unit or "LEGACY_GAME_DAYS")
        .. " next_state=" .. State.STATE_READY_DISABLED_GREEN
        .. " visible_color=GREEN auto_rearm=false")
    return true
end

function State.GetState(player)
    if not player then return State.STATE_READY_DISABLED_GREEN end
    local migrated = State.EnsureDefaultMigration(player, "PHOENIX_STATE_READ")
    if not migrated then return State.STATE_READY_DISABLED_GREEN end
    local data = dataFor(player)
    if not data then return State.STATE_READY_DISABLED_GREEN end
    settleCooldown(player, data)
    return data[P.PHOENIX_STATE_MODDATA_KEY]
end

function State.IsEnabled(player)
    return State.GetState(player) == State.STATE_READY_ENABLED_BLUE
end

function State.SetEnabled(player, enabled, source)
    if not player then return false, "PLAYER_MISSING" end
    if not hasPurple(player) then return false, "PURPLE_TRAIT_REQUIRED" end
    if Core.PurplePhoenixConfig.Get().manualToggleEnabled ~= true then
        return false, "MANUAL_TOGGLE_DISABLED_BY_SANDBOX"
    end
    local migrated, migrationReason = State.EnsureDefaultMigration(
        player, source or "PHOENIX_SURVIVAL_WRITE")
    if not migrated then return false, migrationReason end
    local data = dataFor(player)
    if not data then return false, "PLAYER_MODDATA_UNAVAILABLE" end
    settleCooldown(player, data)
    local before = data[P.PHOENIX_STATE_MODDATA_KEY]
    if before == State.STATE_COOLDOWN_WHITE then
        local _, remaining = State.GetRecharge(player)
        return false, "PHOENIX_SURVIVAL_COOLDOWN", remaining
    end
    if before == State.STATE_DEAD_TOMBSTONED then
        return false, "DEAD_TOMBSTONED"
    end
    local after = enabled == true and State.STATE_READY_ENABLED_BLUE
        or State.STATE_READY_DISABLED_GREEN
    if before == after then return false, "TOGGLE_STATE_UNCHANGED" end

    writeState(data, after)
    if Core.PhoenixTransaction then
        if enabled == true
            and type(Core.PhoenixTransaction.OnManualReenabled) == "function" then
            Core.PhoenixTransaction.OnManualReenabled(player)
        elseif enabled ~= true
            and type(Core.PhoenixTransaction.OnManualDisabled) == "function" then
            Core.PhoenixTransaction.OnManualDisabled(player)
        end
    end
    print("[XNP PHOENIX SURVIVAL] source=" .. tostring(source or "SET_ENABLED")
        .. " before=" .. before
        .. " after=" .. after
        .. " enabled=" .. tostring(enabled == true)
        .. " visible_color=" .. visibleColor(after)
        .. " life_stock_registry_changed=false"
        .. " life_stock_gated_by_phoenix=false")
    return true, visibleColor(after)
end

function State.Toggle(player, source)
    local beforeState = State.GetState(player)
    local beforeColor = visibleColor(beforeState)
    if beforeState == State.STATE_COOLDOWN_WHITE then
        local _, remaining = State.GetRecharge(player)
        print("[XNP PHOENIX SURVIVAL INPUT] accepted=false"
            .. " source=" .. tostring(source or "UNKNOWN")
            .. " before=WHITE after=WHITE"
            .. " reject_reason=PHOENIX_SURVIVAL_COOLDOWN"
            .. " remaining_game_days=" .. tostring(remaining))
        return false, "PHOENIX_SURVIVAL_COOLDOWN", remaining
    end

    local now = nowMs()
    local last = State.lastToggleByPlayer[player] or 0
    if now - last < State.toggleDebounceMs then
        print("[XNP PHOENIX SURVIVAL INPUT] accepted=false"
            .. " source=" .. tostring(source or "UNKNOWN")
            .. " before=" .. beforeColor .. " after=" .. beforeColor
            .. " duplicate_same_frame=1 reject_reason=DEBOUNCE")
        return false, "DUPLICATE_SAME_FRAME"
    end
    State.lastToggleByPlayer[player] = now
    local changed, after, remaining = State.SetEnabled(
        player, beforeState ~= State.STATE_READY_ENABLED_BLUE,
        source or "PURPLE_ICON_RIGHT_CLICK")
    print("[XNP PHOENIX SURVIVAL INPUT] accepted=" .. tostring(changed == true)
        .. " source=" .. tostring(source or "UNKNOWN")
        .. " before=" .. beforeColor
        .. " after=" .. tostring(changed and after or beforeColor)
        .. " right_click_controls=PHOENIX_SURVIVAL_ONLY"
        .. " life_stock_registry_changed=false"
        .. " reject_reason=" .. tostring(changed and "NONE" or after))
    return changed, after, remaining
end

function State.ValidateBeginRecovery(player)
    if not player then return false, "PLAYER_MISSING" end
    if not hasPurple(player) then return false, "PURPLE_TRAIT_REQUIRED" end
    local state = State.GetState(player)
    if state ~= State.STATE_READY_ENABLED_BLUE then
        if state == State.STATE_COOLDOWN_WHITE then
            return false, "PHOENIX_SURVIVAL_COOLDOWN"
        end
        return false, "PHOENIX_SURVIVAL_DISABLED"
    end
    return true, "PHOENIX_SURVIVAL_BLUE_ARMED"
end

function State.BeginRecovery(player)
    local ready, reason = State.ValidateBeginRecovery(player)
    if not ready then return false, reason end
    local data = dataFor(player)
    if not data then return false, "PLAYER_MODDATA_UNAVAILABLE" end
    local spec, resolveSource = resolveCommitSpec(player)
    if not spec then return false, resolveSource end
    local deadline, clockProvider
    if spec.mode == Resolver.MODE_REAL_SECONDS then
        clearCooldown(data)
        data[P.COOLDOWN_REAL_REMAINING_MS_MODDATA_KEY] = spec.duration * 1000
        data[P.COOLDOWN_REAL_LAST_TICK_MS_MODDATA_KEY] = nowMs()
        data[P.COOLDOWN_REAL_SESSION_MODDATA_KEY] = REAL_SESSION_TOKEN
        deadline = spec.duration
        clockProvider = spec.clock_source
    else
        local started
        started, deadline, clockProvider = GameDayCooldowns.Start(
            player, P.COOLDOWN_END_WORLD_HOURS_MODDATA_KEY, spec.duration)
        if not started then
            print("[XNP PURPLE AUTHORITY VIOLATION]"
                .. " phase=BEGIN_RECOVERY_COMMIT"
                .. " channel=" .. tostring(spec.channel_id)
                .. " reason=" .. tostring(deadline)
                .. " commit=false")
            return false, deadline
        end
        clearRealCooldown(data)
    end
    writeSpecMetadata(data, spec)
    data[P.COOLDOWN_AUTHORITY_MIGRATION_MODDATA_KEY] =
        P.COOLDOWN_AUTHORITY_MIGRATION_VERSION
    writeState(data, State.STATE_COOLDOWN_WHITE)

    local unitCommitted = data[P.COOLDOWN_UNIT_MODDATA_KEY] == spec.mode
    local channelCommitted =
        data[P.COOLDOWN_CHANNEL_ID_MODDATA_KEY] == spec.channel_id
    local clockCommitted =
        data[P.COOLDOWN_CLOCK_SOURCE_MODDATA_KEY] == spec.clock_source
    local deadlineCommitted = spec.mode == Resolver.MODE_REAL_SECONDS
        and tonumber(data[P.COOLDOWN_REAL_REMAINING_MS_MODDATA_KEY]) ~= nil
        or (spec.mode == Resolver.MODE_GAME_DAYS
            and (spec.duration <= 0
                or tonumber(data[P.COOLDOWN_END_WORLD_HOURS_MODDATA_KEY]) ~= nil))
    if not unitCommitted or not channelCommitted or not clockCommitted
        or not deadlineCommitted then
        clearCooldown(data)
        writeState(data, State.STATE_READY_DISABLED_GREEN)
        print("[XNP PURPLE AUTHORITY VIOLATION]"
            .. " phase=POST_COMMIT_ASSERTION"
            .. " unit_ok=" .. tostring(unitCommitted)
            .. " channel_ok=" .. tostring(channelCommitted)
            .. " clock_ok=" .. tostring(clockCommitted)
            .. " deadline_ok=" .. tostring(deadlineCommitted)
            .. " failsafe_state=" .. State.STATE_READY_DISABLED_GREEN)
        return false, "COOLDOWN_COMMIT_ASSERTION_FAILED"
    end
    print("[XNP PHOENIX STATE] cooldown_started=true"
        .. " mode=" .. tostring(spec.mode)
        .. " duration=" .. tostring(spec.duration)
        .. " unit=" .. tostring(spec.unit)
        .. " deadline=" .. tostring(deadline)
        .. " clock_source=" .. tostring(spec.clock_source)
        .. " clock_provider=" .. tostring(clockProvider)
        .. " channel=" .. tostring(spec.channel_id)
        .. " source_key=" .. tostring(spec.source_key)
        .. " provenance=" .. tostring(spec.provenance)
        .. " resolve_source=" .. tostring(resolveSource)
        .. " state=" .. State.STATE_COOLDOWN_WHITE
        .. " visible_color=WHITE enabled_after_trigger=false"
        .. " life_stock_gated_by_phoenix=false")
    return true, deadline, spec
end

function State.ForceDisabledAfterConsumedRecovery(player, source)
    local data = dataFor(player)
    if not data then return false, "PLAYER_MODDATA_UNAVAILABLE" end
    clearCooldown(data)
    writeState(data, State.STATE_READY_DISABLED_GREEN)
    print("[XNP PHOENIX STATE] forced_disabled=true"
        .. " source=" .. tostring(source or "RECOVERY_FAIL_CLOSED")
        .. " visible_color=GREEN")
    return true, State.STATE_READY_DISABLED_GREEN
end

function State.UpdateRecovery(player)
    local data = dataFor(player)
    if not data then return false, "PLAYER_MODDATA_UNAVAILABLE" end
    settleCooldown(player, data)
    return true, data[P.PHOENIX_STATE_MODDATA_KEY]
end

function State.GetRecharge(player)
    local state = State.GetState(player)
    if state == State.STATE_COOLDOWN_WHITE then
        local data = dataFor(player)
        if data and data[P.COOLDOWN_AUTHORITY_PENDING_MODDATA_KEY] ~= nil then
            return "COOLDOWN_AUTHORITY_PENDING", 0,
                data[P.COOLDOWN_AUTHORITY_PENDING_MODDATA_KEY]
        end
        if data and data[P.COOLDOWN_UNIT_MODDATA_KEY] == Resolver.MODE_REAL_SECONDS then
            return "COOLDOWN_REAL_SECONDS", realSecondsRemaining(data), 0
        end
        local remaining, reason = GameDayCooldowns.GetRemainingDays(
            player, P.COOLDOWN_END_WORLD_HOURS_MODDATA_KEY)
        if remaining ~= nil then return "COOLDOWN_GAME_DAYS", remaining, 0 end
        local deadline = data and tonumber(data[P.COOLDOWN_END_REAL_MS_MODDATA_KEY]) or nil
        if deadline then
            return "COOLDOWN_LEGACY_REAL_SECONDS", math.max(0, (deadline - nowMs()) / 1000), 0
        end
        return "COOLDOWN_CLOCK_UNAVAILABLE", 0, reason
    end
    if state == State.STATE_READY_ENABLED_BLUE then return "READY", 0, 0 end
    if state == State.STATE_DEAD_TOMBSTONED then return "DEAD", 0, 0 end
    return "READY_DISABLED", 0, 0
end

function State.GetVisualState(player)
    local state = State.GetState(player)
    local remaining = 0
    if state == State.STATE_COOLDOWN_WHITE then
        local _, value = State.GetRecharge(player)
        remaining = value
    end
    return visibleColor(state), remaining
end

function State.GetTooltipState(player)
    local state = State.GetState(player)
    if state == State.STATE_COOLDOWN_WHITE then
        return "PHOENIX_SURVIVAL_COOLDOWN"
    end
    return state == State.STATE_READY_ENABLED_BLUE
        and "PHOENIX_SURVIVAL_ENABLED"
        or "PHOENIX_SURVIVAL_DISABLED"
end

function State.AuditConsistency(player, source)
    local state = State.GetState(player)
    local recharge, remaining = State.GetRecharge(player)
    local audit = {
        state = state,
        visible_color = visibleColor(state),
        tooltip_state = State.GetTooltipState(player),
        phoenix_survival_enabled = stateIsEnabled(state),
        cooldown_state = recharge,
        cooldown_remaining = remaining,
        cooldown_unit = (dataFor(player) or {})[P.COOLDOWN_UNIT_MODDATA_KEY] or "GAME_DAYS",
        life_stock_gated_by_phoenix = false,
    }
    print("[XNP PHOENIX SURVIVAL AUDIT] source="
        .. tostring(source or "AUDIT")
        .. " state=" .. audit.state
        .. " visible_color=" .. audit.visible_color
        .. " tooltip_state=" .. audit.tooltip_state
        .. " cooldown_state=" .. audit.cooldown_state
        .. " cooldown_remaining=" .. tostring(audit.cooldown_remaining)
        .. " cooldown_unit=" .. tostring(audit.cooldown_unit)
        .. " life_stock_gated_by_phoenix=false")
    return audit.phoenix_survival_enabled, "PHOENIX_SURVIVAL_AUDIT", audit
end

function State.CancelPendingForDeath(player)
    local data = dataFor(player)
    if data then
        clearCooldown(data)
        writeState(data, State.STATE_DEAD_TOMBSTONED)
    end
    return true, "PHOENIX_SURVIVAL_TRANSIENTS_CLEARED"
end

Core.PurplePhoenixState = State
return State
