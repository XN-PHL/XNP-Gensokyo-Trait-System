local XNPChannelGuard = require "XNP_PZ_DistanceRunner/XNP_DR_ChannelGuard"
if type(XNPChannelGuard) == "table"
    and type(XNPChannelGuard.allowRuntime) == "function"
    and not XNPChannelGuard.allowRuntime() then
    return
end

local Core = XNP_PZ_DistanceRunner
local GateCore = {
    RAW_HEALTH_MAX = 100,
    PENDING_TRANSACTION_KEY = "xnp_phoenix_authoritative_pending_tx",
    PENDING_EDGE_KEY = "xnp_phoenix_authoritative_pending_edge",
    PENDING_DROP_KEY = "xnp_phoenix_authoritative_pending_drop_raw",
    PENDING_HEALTH_KEY = "xnp_phoenix_authoritative_pending_health_raw",
    PENDING_CREATED_KEY = "xnp_phoenix_authoritative_pending_created_ms",
}

function GateCore.Evaluate(rawHealth, rawHealthDrop, armed, pendingTransactionId,
    triggerHealthNormalized, epsilonNormalized)
    local health = tonumber(rawHealth)
    local healthDrop = tonumber(rawHealthDrop)
    if health == nil then
        return false, "RAW_HEALTH_UNAVAILABLE", nil
    end
    if healthDrop == nil then
        return false, "RAW_HEALTH_DROP_UNAVAILABLE", nil
    end

    local normalizedThreshold = tonumber(triggerHealthNormalized) or 0.12
    local normalizedEpsilon = tonumber(epsilonNormalized) or 0.000001
    local thresholdRaw = normalizedThreshold * GateCore.RAW_HEALTH_MAX
    local epsilonRaw = normalizedEpsilon * GateCore.RAW_HEALTH_MAX
    local projectedRaw = math.max(0, health - math.max(0, healthDrop))
    local result = {
        health_before_raw = health,
        health_drop_raw = healthDrop,
        projected_raw = projectedRaw,
        threshold_raw = thresholdRaw,
        epsilon_raw = epsilonRaw,
        health_unit = "OVERALL_BODY_HEALTH_0_100",
    }

    if healthDrop <= 0 then
        result.action = "CALL_ORIGINAL"
        result.reason = "NON_POSITIVE_HEALTH_DROP"
        return true, result.reason, result
    end
    if pendingTransactionId and tostring(pendingTransactionId) ~= "" then
        result.action = "BLOCK_PENDING"
        result.reason = "AUTHORITATIVE_TRANSACTION_PENDING"
        return true, result.reason, result
    end
    if armed ~= true then
        result.action = "CALL_ORIGINAL"
        result.reason = "PHOENIX_NOT_ARMED"
        return true, result.reason, result
    end
    if health <= thresholdRaw + epsilonRaw
        or projectedRaw <= thresholdRaw + epsilonRaw then
        result.action = "BLOCK_AND_TRIGGER"
        result.reason = "PHOENIX_AUTHORITATIVE_THRESHOLD_EDGE"
        return true, result.reason, result
    end
    result.action = "CALL_ORIGINAL"
    result.reason = "PROJECTED_ABOVE_THRESHOLD"
    return true, result.reason, result
end

Core.PurplePhoenixDamageGateCore = GateCore
return GateCore
