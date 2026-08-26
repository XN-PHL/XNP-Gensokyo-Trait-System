require "XNP_PZ_DistanceRunner/XNP_DR_Constants"

XNP_PZ_DistanceRunner = XNP_PZ_DistanceRunner or {}

local Core = XNP_PZ_DistanceRunner
local Constants = Core.Constants or {}
local Migration = Core.ChannelCooldownMigration or {}

Migration.PROVENANCE_KEY = "XNP_2323_COOLDOWN_LAST_CHANNEL"
Migration.LAST_DEFAULT_PREFIX = "XNP_2323_COOLDOWN_LAST_DEFAULT_"
Migration.STABLE_DEFAULT_REVISION_KEY = "PurpleStableDefaultRevision"
Migration.STABLE_DEFAULT_REVISION = "2330_5D"
Migration.STABLE_DEFAULT_BACKUP_KEY = "PurpleStableDefaultRevisionBackupValue"
Migration.STABLE_DEFAULT_RECORDED_BACKUP_KEY =
    "PurpleStableDefaultRevisionBackupRecordedDefault"
Migration.TEST_CHANNEL = "TEST"
Migration.STABLE_CHANNEL = "STABLE"
Migration.KEYS = {
    { name = "PurpleBaseCooldownDays", channel_key = "purple" },
    { name = "GreenBarrageCooldownGameDays", channel_key = "green" },
    { name = "RedUseCooldownGameDays", channel_key = "red" },
}

local function channelName()
    if Constants.IsLocalTestChannel and Constants.IsLocalTestChannel() then
        return Migration.TEST_CHANNEL
    end
    return Migration.STABLE_CHANNEL
end

local function defaults()
    return Constants.CHANNEL_COOLDOWN_DEFAULTS or {}
end

local function sameNumber(left, right)
    return tonumber(left) ~= nil and tonumber(right) ~= nil
        and math.abs(tonumber(left) - tonumber(right)) < 0.0001
end

local function lastDefaultKey(name)
    return Migration.LAST_DEFAULT_PREFIX .. name
end

local function channelDefaultMode(channel)
    return channel == Migration.TEST_CHANNEL and 1 or 2
end

local function applyStableDefaultRevision(vars, result, current)
    if current ~= Migration.STABLE_CHANNEL
        or tostring(vars[Migration.STABLE_DEFAULT_REVISION_KEY] or "")
            == Migration.STABLE_DEFAULT_REVISION then
        return
    end

    local raw = vars.PurpleBaseCooldownDays
    local recorded = vars[lastDefaultKey("PurpleBaseCooldownDays")]
    vars[Migration.STABLE_DEFAULT_BACKUP_KEY] = raw
    vars[Migration.STABLE_DEFAULT_RECORDED_BACKUP_KEY] = recorded

    local reliableCustomSeven = sameNumber(raw, 7)
        and recorded ~= nil and not sameNumber(recorded, 7)
    if raw == nil or (sameNumber(raw, 7) and not reliableCustomSeven) then
        vars.PurpleBaseCooldownDays = 5
        vars[lastDefaultKey("PurpleBaseCooldownDays")] = 5
        result.stable_default_revision_action =
            raw == nil and "FRESH_OR_ABSENT_DEFAULT_SET_TO_5"
            or "OLD_AUTOMATIC_OR_AMBIGUOUS_7_MIGRATED_TO_5"
    elseif reliableCustomSeven then
        result.stable_default_revision_action =
            "RELIABLE_EXPLICIT_CUSTOM_7_PRESERVED"
    else
        result.stable_default_revision_action =
            "NON_DEFAULT_EXPLICIT_VALUE_PRESERVED"
    end
    vars[Migration.STABLE_DEFAULT_REVISION_KEY] =
        Migration.STABLE_DEFAULT_REVISION
    result.stable_default_revision_applied = true
    print("[XNP PURPLE STABLE DEFAULT REVISION] revision="
        .. Migration.STABLE_DEFAULT_REVISION
        .. " before=" .. tostring(raw)
        .. " after=" .. tostring(vars.PurpleBaseCooldownDays)
        .. " recorded_before=" .. tostring(recorded)
        .. " action=" .. tostring(result.stable_default_revision_action))
end

-- A channel switch only writes values previously recorded as automatic
-- defaults. Purple's clock mode is not user-selectable across channels:
-- Test always uses real-session seconds and Stable always uses game days.
function Migration.Apply(vars)
    local current = channelName()
    local result = {
        current_channel = current,
        previous_channel = vars and vars[Migration.PROVENANCE_KEY] or nil,
        migrated_count = 0,
        explicit_preserved_count = 0,
        ambiguous_preserved_count = 0,
        stable_runtime_bypass_cleared = false,
        records = {},
    }
    if type(vars) ~= "table" then
        result.reason = "SANDBOX_NAMESPACE_MISSING"
        return result
    end

    local previous = tostring(result.previous_channel or "")
    local targetDefaults = defaults()
    if previous ~= "" and previous ~= current
        and (previous == Migration.TEST_CHANNEL
            or previous == Migration.STABLE_CHANNEL) then
        for index = 1, #Migration.KEYS do
            local item = Migration.KEYS[index]
            local raw = vars[item.name]
            local recorded = vars[lastDefaultKey(item.name)]
            local target = targetDefaults[item.channel_key]
            local record = { key = item.name, before = raw, after = raw }
            if raw ~= nil and recorded ~= nil and sameNumber(raw, recorded) then
                vars[item.name] = target
                vars[lastDefaultKey(item.name)] = target
                record.after = vars[item.name]
                record.reason = "RECORDED_CHANNEL_DEFAULT_MIGRATED"
                result.migrated_count = result.migrated_count + 1
            elseif raw == nil then
                record.reason = "NO_RAW_VALUE_CURRENT_CHANNEL_FALLBACK_APPLIES"
            elseif recorded == nil then
                record.reason = "AMBIGUOUS_NO_RECORDED_DEFAULT_PRESERVED"
                result.ambiguous_preserved_count =
                    result.ambiguous_preserved_count + 1
            else
                record.reason = "EXPLICIT_CUSTOM_VALUE_PRESERVED"
                result.explicit_preserved_count =
                    result.explicit_preserved_count + 1
            end
            result.records[#result.records + 1] = record
        end
    end

    applyStableDefaultRevision(vars, result, current)

    local requiredMode = channelDefaultMode(current)
    result.purple_mode_before = vars.PurpleCooldownMode
    vars.PurpleCooldownMode = requiredMode
    result.purple_mode_after = requiredMode
    result.purple_mode_authority = current == Migration.TEST_CHANNEL
        and "TEST_REAL_SECONDS" or "STABLE_GAME_DAYS"

    if current == Migration.STABLE_CHANNEL then
        vars.GreenRuntimeTestModeEnabled = false
        vars.GreenRuntimeTestNoCooldown = false
        result.stable_runtime_bypass_cleared = true
    end

    for index = 1, #Migration.KEYS do
        local item = Migration.KEYS[index]
        local currentDefault = targetDefaults[item.channel_key]
        if vars[item.name] == nil then
            vars[lastDefaultKey(item.name)] = currentDefault
        elseif vars[lastDefaultKey(item.name)] == nil
            and sameNumber(vars[item.name], currentDefault) then
            vars[lastDefaultKey(item.name)] = currentDefault
        elseif previous == current
            and sameNumber(vars[item.name], vars[lastDefaultKey(item.name)]) then
            vars[lastDefaultKey(item.name)] = currentDefault
        end
    end
    vars[Migration.PROVENANCE_KEY] = current
    result.reason = "APPLIED"
    return result
end

Core.ChannelCooldownMigration = Migration
return Migration
