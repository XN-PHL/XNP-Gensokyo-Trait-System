require "XNP_PZ_DistanceRunner/XNP_DR_Constants"
require "XNP_PZ_DistanceRunner/XNP_DR_PurplePhoenix_Constants"
require "XNP_PZ_DistanceRunner/XNP_DR_SandboxTuning"
require "XNP_PZ_DistanceRunner/XNP_DR_PurpleCooldownResolver"
require "XNP_PZ_DistanceRunner/XNP_DR_PurpleInvulnerabilityResolver"

local Core = XNP_PZ_DistanceRunner
local Constants = Core.Constants
local P = Core.PurplePhoenixConstants

local function dependencySelfCheck()
    local tuning = Core.SandboxTuning
    local invulnerability = Core.PurpleInvulnerabilityResolver
    local pass = type(tuning) == "table"
        and type(tuning.GetNumber) == "function"
        and type(tuning.GetBoolean) == "function"
        and type(tuning.GetPurpleInvulnerabilitySnapshot) == "function"
        and type(invulnerability) == "table"
        and type(invulnerability.Resolve) == "function"
    if not pass then
        error("PURPLE_CONFIG_DEPENDENCY_CONTRACT_FAILED")
    end
    return true
end

local defaults = {
    enabled = true,
    triggerHealth = P.TRIGGER_MAIN_DEFAULT,
    invulnerabilitySeconds = P.INVULNERABILITY_SECONDS_DEFAULT,
    cooldownMode = P.COOLDOWN_MODE,
    cooldownGameDays = P.COOLDOWN_GAME_DAYS_DEFAULT,
    cooldownRealSeconds = P.COOLDOWN_REAL_SECONDS_DEFAULT,
    fullCure = false,
    clearZombification = true,
    recoveryHealth = 1.0,
    enduranceRestore = 1.0,
    protectRadius = P.PROTECT_RADIUS_DEFAULT,
    protectDuration = P.PROTECT_DURATION_DEFAULT,
    protectPulseInterval = P.PROTECT_PULSE_INTERVAL_DEFAULT,
    showStatusIcon = true,
    tooltipEnabled = true,
    iconShakeDuringInvulnerability = true,
    manualToggleEnabled = true,
    fallProtectionEnabled = true,
    rangedPredeathProtectionEnabled = true,
    maximumTriggerCount = 0,
    diagnosticDeathLogEnabled = false,
    rightClickRepairEnabled = true,
}

local Config = { values = nil, lastHash = nil }

local function numberValue(vars, key, fallback, minValue, maxValue, scale)
    local factor = scale or 1
    local rawFallback = fallback / factor
    local value = Core.SandboxTuning.GetNumber(key, rawFallback, minValue / factor, maxValue / factor)
    value = value * factor
    return Constants.Clamp(value, minValue, maxValue)
end

local function booleanValue(vars, key, fallback)
    return Core.SandboxTuning.GetBoolean(key, fallback)
end

-- Builds one typed snapshot. Gameplay reads only this table, preventing mixed
-- old/new Sandbox keys and preserving deterministic defaults during live refresh.
local function buildSnapshot()
    local vars = nil
    dependencySelfCheck()
    local invulnerability = Core.PurpleInvulnerabilityResolver.Resolve(
        Core.SandboxTuning.GetRawVars())
    local spec = Core.PurpleCooldownResolver.ResolvePurpleCooldownSpec(
        nil, Constants.RELEASE_CHANNEL, Core.SandboxTuning)
    local value = {
        enabled = booleanValue(vars, "PurpleEnabled", booleanValue(vars, "EnablePhoenixTraitLogic", defaults.enabled)),
        -- The legacy Sandbox field is deliberately ignored in Test3. Keeping
        -- the threshold singular prevents normal and projectile routes drifting.
        triggerHealth = P.TRIGGER_MAIN_DEFAULT,
        triggerHealthSource = "TEST3_FIXED_12_PERCENT",
        invulnerabilitySeconds = Constants.Clamp(
            tonumber(invulnerability.value) or defaults.invulnerabilitySeconds,
            0, 30),
        invulnerabilitySourceKey = invulnerability.source_key,
        invulnerabilitySourceValue = invulnerability.source_value,
        invulnerabilityRawEffectiveMatch =
            invulnerability.raw_effective_match == true,
        invulnerabilityMigrationVersion = invulnerability.migration_version,
        cooldownMode = spec.mode,
        cooldownGameDays = spec.mode
            == Core.PurpleCooldownResolver.MODE_GAME_DAYS
            and spec.duration or defaults.cooldownGameDays,
        cooldownRealSeconds = spec.mode
            == Core.PurpleCooldownResolver.MODE_REAL_SECONDS
            and spec.duration or defaults.cooldownRealSeconds,
        -- Kept in the snapshot only as an explicit compatibility tombstone.
        -- Broad healing must never bypass the dedicated infection switches.
        fullCure = false,
        clearZombification = booleanValue(vars, "PurpleClearZombificationEnabled", defaults.clearZombification),
        clearZombieInfection = booleanValue(vars, "PurpleClearZombieInfectionEnabled", true),
        clearFakeInfection = booleanValue(vars, "PurpleClearFakeInfectionEnabled", true),
        recoveryHealth = numberValue(vars, "PurpleRecoveryHealthPercent", defaults.recoveryHealth, 0.01, 1.0, 0.01),
        enduranceRestore = numberValue(vars, "PurpleRecoveryEndurancePercent", numberValue(vars, "PhoenixRestoreEndurancePercent", defaults.enduranceRestore, 0, 1.0, 0.01), 0, 1.0, 0.01),
        protectRadius = numberValue(vars, "PhoenixProtectRadius", defaults.protectRadius, 0, 5),
        protectDuration = 0,
        protectPulseInterval = 0,
        showStatusIcon = booleanValue(vars, "EnableRoundMarkers", booleanValue(vars, "PhoenixShowStatusIcon", defaults.showStatusIcon)),
        tooltipEnabled = booleanValue(vars, "EnableTooltips", booleanValue(vars, "PhoenixTooltipEnable", defaults.tooltipEnabled)),
        iconShakeDuringInvulnerability = booleanValue(vars, "PhoenixIconShakeDuringInvulnerability", defaults.iconShakeDuringInvulnerability),
        manualToggleEnabled = booleanValue(vars, "PurpleManualToggleEnabled", defaults.manualToggleEnabled),
        fallProtectionEnabled = booleanValue(vars, "PurpleFallProtectionEnabled", defaults.fallProtectionEnabled),
        rangedPredeathProtectionEnabled = booleanValue(vars, "PurpleRangedPredeathProtectionEnabled", defaults.rangedPredeathProtectionEnabled),
        maximumTriggerCount = math.floor(numberValue(vars, "PurpleMaximumTriggerCount", defaults.maximumTriggerCount, 0, 999) + 0.5),
        diagnosticDeathLogEnabled = booleanValue(vars, "PurpleDiagnosticDeathLogEnabled", defaults.diagnosticDeathLogEnabled),
        rightClickRepairEnabled = booleanValue(vars, "PurpleRightClickRepairEnabled", defaults.rightClickRepairEnabled),
        localZombiePushEnabled = booleanValue(vars, "PurpleLocalZombiePushEnabled", true),
        multiplayerAuthority = 1,
        cooldownReadyState = 1,
    }
    value.cooldownDuration = spec.duration
    value.cooldownUnit = spec.unit
    value.cooldownSourceKey = spec.source_key
    value.cooldownSourceValue = spec.source_value
    value.cooldownChannelId = spec.channel_id
    value.cooldownClockSource = spec.clock_source
    value.cooldownExplicitCustom = spec.explicit_custom
    value.cooldownResolvedAt = spec.resolved_at
    value.cooldownProvenance = spec.provenance
    value.cooldownMigrationPolicy = Core.PurpleCooldownResolver.MigrationPolicy().version
    return value
end

function Config.Refresh()
    local value = buildSnapshot()
    local fields = {}
    for key, item in pairs(value) do fields[#fields + 1] = key .. "=" .. tostring(item) end
    table.sort(fields)
    local hash = table.concat(fields, "|")
    Config.values = value
    if hash ~= Config.lastHash then
        Config.lastHash = hash
        print(string.format("[XNP PHOENIX CONFIG] enabled=%s trigger=%.2f invulnerable_sec=%.1f cooldown_mode=%s cooldown_duration=%.2f cooldown_unit=%s cooldown_source_key=%s", tostring(value.enabled), value.triggerHealth, value.invulnerabilitySeconds, value.cooldownMode, value.cooldownDuration, value.cooldownUnit, tostring(value.cooldownSourceKey)))
    end
    return value
end

function Config.Get()
    return Config.values or Config.Refresh()
end

function Config.GetInvulnerabilityTransactionSnapshot()
    local value = Config.Get()
    return {
        invulnerability_seconds_snapshot = value.invulnerabilitySeconds,
        source_key = value.invulnerabilitySourceKey,
        source_value = value.invulnerabilitySourceValue,
        raw_effective_match = value.invulnerabilityRawEffectiveMatch,
        migration_version = value.invulnerabilityMigrationVersion,
    }
end

function Config.GetDefaults()
    return defaults
end

function Config.DependencySelfCheck()
    local passed = dependencySelfCheck()
    if passed then print("PURPLE_CONFIG_DEPENDENCY_SELF_CHECK=PASS") end
    return passed
end

Core.PurplePhoenixConfig = Config
return Config
