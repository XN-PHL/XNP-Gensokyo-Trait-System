require "XNP_PZ_DistanceRunner/XNP_DR_Constants"

local Core = XNP_PZ_DistanceRunner
local Constants = Core.Constants

local Resolver = {
    MODE_REAL_SECONDS = "REAL_SECONDS",
    MODE_GAME_DAYS = "GAME_DAYS",
    MODE_REAL_SECONDS_VALUE = 1,
    MODE_GAME_DAYS_VALUE = 2,
    TEST_CHANNEL = "B42_20_TEST_LOCAL",
    STABLE_CHANNEL = "B42_20_STABLE_LOCAL",
    MIGRATION_VERSION = "XNP_2330_PURPLE_CHANNEL_AUTHORITY_V1",
}

local function clamp(value, low, high)
    return Constants.Clamp(tonumber(value) or low, low, high)
end

local function nowMs()
    if type(getTimestampMs) == "function" then
        local ok, value = pcall(getTimestampMs)
        if ok and tonumber(value) then return tonumber(value) end
    end
    return (os.time() or 0) * 1000
end

local function normalizeChannel(channel)
    channel = tostring(channel or Constants.RELEASE_CHANNEL or "")
    if channel == Resolver.TEST_CHANNEL or channel == "TEST" then
        return Resolver.TEST_CHANNEL
    end
    if channel == Resolver.STABLE_CHANNEL or channel == "STABLE" then
        return Resolver.STABLE_CHANNEL
    end
    if Constants.IsLocalTestChannel and Constants.IsLocalTestChannel() then
        return Resolver.TEST_CHANNEL
    end
    return Resolver.STABLE_CHANNEL
end

local function rawVars(authority)
    if type(authority) == "table" and type(authority.GetRawVars) == "function" then
        local ok, value = pcall(authority.GetRawVars)
        if not ok then ok, value = pcall(authority.GetRawVars, authority) end
        if ok and type(value) == "table" then return value end
    end
    if type(authority) == "table" and type(authority.GetNumber) ~= "function" then
        return authority
    end
    local tuning = Core.SandboxTuning
    if type(tuning) == "table" and type(tuning.GetRawVars) == "function" then
        local ok, value = pcall(tuning.GetRawVars)
        if ok and type(value) == "table" then return value end
    end
    return nil
end

local function getNumber(authority, key, fallback, low, high)
    if type(authority) == "table" and type(authority.GetNumber) == "function" then
        local ok, value = pcall(authority.GetNumber, key, fallback, low, high)
        if not ok then
            ok, value = pcall(authority.GetNumber, authority, key, fallback, low, high)
        end
        if ok and tonumber(value) then return clamp(value, low, high) end
    end
    local vars = rawVars(authority)
    if vars and tonumber(vars[key]) then return clamp(vars[key], low, high) end
    local tuning = Core.SandboxTuning
    if type(tuning) == "table" and type(tuning.GetNumber) == "function" then
        local ok, value = pcall(tuning.GetNumber, key, fallback, low, high)
        if ok and tonumber(value) then return clamp(value, low, high) end
    end
    return clamp(fallback, low, high)
end

local function immutableSnapshot(values)
    local proxy = {}
    return setmetatable(proxy, {
        __index = values,
        __newindex = function()
            error("PURPLE_COOLDOWN_SPEC_IS_IMMUTABLE")
        end,
        __metatable = false,
    })
end

function Resolver.GetChannelDefaultMode(currentChannel)
    if normalizeChannel(currentChannel) == Resolver.TEST_CHANNEL then
        return Resolver.MODE_REAL_SECONDS, Resolver.MODE_REAL_SECONDS_VALUE
    end
    return Resolver.MODE_GAME_DAYS, Resolver.MODE_GAME_DAYS_VALUE
end

function Resolver.ResolvePurpleCooldownSpec(player, currentChannel,
        currentSandboxAuthority)
    local channel = normalizeChannel(currentChannel)
    local vars = rawVars(currentSandboxAuthority)
    local key, fallback, low, high, mode, unit, clockSource
    if channel == Resolver.TEST_CHANNEL then
        key, fallback, low, high = "PurpleCooldownRealSeconds", 5, 1, 300
        mode, unit = Resolver.MODE_REAL_SECONDS, "SECONDS"
        clockSource = "REAL_SESSION_MONOTONIC_EXIT_PAUSES"
    else
        key, fallback, low, high = "PurpleBaseCooldownDays", 5, 0, 30
        mode, unit = Resolver.MODE_GAME_DAYS, "GAME_DAYS"
        clockSource = "WORLD_AGE_HOURS"
    end

    local duration = getNumber(currentSandboxAuthority, key, fallback, low, high)
    local raw = vars and tonumber(vars[key]) or nil
    local explicitCustom = raw ~= nil and math.abs(raw - fallback) > 0.0001
    local provenance = raw ~= nil and "CURRENT_CHANNEL_SANDBOX_VALUE"
        or "CURRENT_CHANNEL_DEFAULT_FALLBACK"
    return immutableSnapshot({
        channel_id = channel,
        mode = mode,
        duration = duration,
        unit = unit,
        source_key = key,
        source_value = duration,
        clock_source = clockSource,
        explicit_custom = explicitCustom,
        resolved_at = nowMs(),
        provenance = provenance,
        migration_version = Resolver.MIGRATION_VERSION,
        player_present = player ~= nil,
    })
end

function Resolver.Resolve(player, currentChannel, currentSandboxAuthority)
    return Resolver.ResolvePurpleCooldownSpec(
        player, currentChannel, currentSandboxAuthority)
end

function Resolver.ResolveFallbackSpec(currentChannel)
    local channel = normalizeChannel(currentChannel)
    local authority = channel == Resolver.TEST_CHANNEL
        and { PurpleCooldownRealSeconds = 5 }
        or { PurpleBaseCooldownDays = 5 }
    return Resolver.ResolvePurpleCooldownSpec(nil, channel, authority)
end

function Resolver.ValidateForCurrentChannel(spec, currentChannel)
    if type(spec) ~= "table" then return false, "SPEC_MISSING" end
    local channel = normalizeChannel(currentChannel)
    if spec.channel_id ~= channel then return false, "CHANNEL_ID_MISMATCH" end
    if channel == Resolver.TEST_CHANNEL then
        if spec.mode ~= Resolver.MODE_REAL_SECONDS or spec.unit ~= "SECONDS"
            or spec.clock_source ~= "REAL_SESSION_MONOTONIC_EXIT_PAUSES" then
            return false, "TEST_CHANNEL_AUTHORITY_MISMATCH"
        end
    elseif spec.mode ~= Resolver.MODE_GAME_DAYS or spec.unit ~= "GAME_DAYS"
        or spec.clock_source ~= "WORLD_AGE_HOURS" then
        return false, "STABLE_CHANNEL_AUTHORITY_MISMATCH"
    end
    if tonumber(spec.duration) == nil then return false, "DURATION_MISSING" end
    return true, "CURRENT_CHANNEL_AUTHORITY_CONFIRMED"
end

function Resolver.MigrationPolicy()
    local mode = Resolver.GetChannelDefaultMode(Constants.RELEASE_CHANNEL)
    return {
        version = Resolver.MIGRATION_VERSION,
        test_default = "REAL_SECONDS_5",
        stable_default = "GAME_DAYS_5",
        active_foreign_unit = "NORMALIZE_TO_CURRENT_CHANNEL_BEFORE_SETTLEMENT",
        current_channel_commit = "FRESH_IMMUTABLE_SPEC_REQUIRED",
        channel_default_mode = mode,
    }
end

Core.PurpleCooldownResolver = Resolver
return Resolver
