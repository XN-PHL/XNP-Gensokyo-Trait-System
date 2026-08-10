local Core = XNP_PZ_DistanceRunner

local ExactPerkXP = {}

ExactPerkXP.TOLERANCE = 0.0001
ExactPerkXP.MAX_LEVEL = 10
ExactPerkXP.MAX_WRITE_ATTEMPTS = 4
ExactPerkXP.WRITER_ROUTE = "ADAPTIVE_ADDXP_NO_MULTIPLIER_EXACT"

local function invoke(object, method, ...)
    if not object or type(object[method]) ~= "function" then return false, nil end
    local args = { ... }
    return pcall(function() return object[method](object, unpack(args)) end)
end

local function readTotalXp(xp, perk)
    local ok, value = invoke(xp, "getXP", perk)
    value = ok and tonumber(value) or nil
    if value == nil then return nil, "PERK_XP_READ_UNAVAILABLE" end
    return value, "PERK_XP_READ"
end

function ExactPerkXP.IsExcludedPerkId(perkId)
    local id = string.lower(tostring(perkId or ""))
    return id == "fitness" or id == "strength"
end

function ExactPerkXP.DeriveLevelFromTotalXp(perk, totalXp)
    totalXp = tonumber(totalXp)
    if not perk or totalXp == nil or totalXp < 0 then return nil end
    local level = 0
    for candidate = 1, ExactPerkXP.MAX_LEVEL do
        local okThreshold, threshold = invoke(perk, "getTotalXpForLevel", candidate)
        threshold = okThreshold and tonumber(threshold) or nil
        if threshold == nil then return nil end
        if totalXp + ExactPerkXP.TOLERANCE >= threshold then
            level = candidate
        end
    end
    return level
end

function ExactPerkXP.CheckCapability(player, perk)
    local okXp, xp = invoke(player, "getXp")
    if not okXp or not xp then return false, "XP_OBJECT_UNAVAILABLE" end
    if type(xp.AddXPNoMultiplier) ~= "function"
        or type(xp.getXP) ~= "function" then
        return false, "ADAPTIVE_XP_METHOD_UNAVAILABLE"
    end
    if perk then
        local current, currentReason = readTotalXp(xp, perk)
        if current == nil then return false, currentReason end
        local okLevel = invoke(player, "getPerkLevel", perk)
        if not okLevel then return false, "PERK_LEVEL_READ_UNAVAILABLE" end
        if ExactPerkXP.DeriveLevelFromTotalXp(perk, 0) == nil then
            return false, "PERK_TOTAL_XP_THRESHOLD_UNAVAILABLE"
        end
        if type(player.LevelPerk) ~= "function"
            or type(player.LoseLevel) ~= "function" then
            return false, "PERK_LEVEL_SYNC_METHOD_UNAVAILABLE"
        end
    end
    return true, "EXACT_PERK_XP_WRITER_CAPABLE"
end

local function syncLevel(player, perk, targetTotalXp)
    local expected = ExactPerkXP.DeriveLevelFromTotalXp(perk, targetTotalXp)
    if expected == nil then return false, "PERK_EXPECTED_LEVEL_UNAVAILABLE" end
    local okCurrent, current = invoke(player, "getPerkLevel", perk)
    current = okCurrent and tonumber(current) or nil
    if current == nil then return false, "PERK_LEVEL_READ_UNAVAILABLE" end
    current = math.floor(current)
    local steps = 0
    while current < expected and steps < ExactPerkXP.MAX_LEVEL + 1 do
        if not invoke(player, "LevelPerk", perk) then return false, "PERK_LEVEL_UP_FAILED" end
        steps = steps + 1
        local okRead, readback = invoke(player, "getPerkLevel", perk)
        current = okRead and tonumber(readback) or nil
        if current == nil then return false, "PERK_LEVEL_READBACK_UNAVAILABLE" end
        current = math.floor(current)
    end
    while current > expected and steps < (ExactPerkXP.MAX_LEVEL + 1) * 2 do
        if not invoke(player, "LoseLevel", perk) then return false, "PERK_LEVEL_DOWN_FAILED" end
        steps = steps + 1
        local okRead, readback = invoke(player, "getPerkLevel", perk)
        current = okRead and tonumber(readback) or nil
        if current == nil then return false, "PERK_LEVEL_READBACK_UNAVAILABLE" end
        current = math.floor(current)
    end
    if current ~= expected then return false, "PERK_LEVEL_SYNC_READBACK_MISMATCH" end
    return true, expected
end

local function writeRelativeAndRead(xp, perk, input)
    local okWrite = invoke(xp, "AddXPNoMultiplier", perk, input)
    if not okWrite then return nil, "ADAPTIVE_XP_WRITE_FAILED" end
    return readTotalXp(xp, perk)
end

local function estimateMultiplier(before, after, input)
    if input == 0 then return nil end
    local observed = after - before
    if math.abs(observed) <= ExactPerkXP.TOLERANCE then return nil end
    local multiplier = observed / input
    if multiplier <= 0 then return nil end
    return multiplier
end

local function calibrationInput(current, target)
    local direction = target >= current and 1 or -1
    if direction > 0 then
        return math.max(0.0005, math.min(0.05, math.abs(target - current) * 0.25))
    end
    -- A small negative calibration avoids the zero clamp before measuring a
    -- live multiplier when an exact rollback must lower existing XP.
    return -math.min(math.max(current / 10000, 0.0005), math.abs(target - current) * 0.25)
end

function ExactPerkXP.SetPerkTotalXPExact(player, perk, targetTotalXp)
    targetTotalXp = tonumber(targetTotalXp)
    if not player or not perk or targetTotalXp == nil or targetTotalXp < 0 then
        return false, "EXACT_PERK_XP_INPUT_INVALID"
    end
    local capable, capabilityReason = ExactPerkXP.CheckCapability(player, perk)
    if not capable then return false, capabilityReason end
    local _, xp = invoke(player, "getXp")
    local current, currentReason = readTotalXp(xp, perk)
    if current == nil then return false, currentReason end
    local writes = 0
    local multiplier = nil

    local initialInput = targetTotalXp - current
    if math.abs(initialInput) > ExactPerkXP.TOLERANCE then
        local before = current
        local after, afterReason = writeRelativeAndRead(xp, perk, initialInput)
        if after == nil then return false, afterReason end
        writes = writes + 1
        multiplier = estimateMultiplier(before, after, initialInput)
        current = after
    end

    for _ = 1, ExactPerkXP.MAX_WRITE_ATTEMPTS do
        if math.abs(current - targetTotalXp) <= ExactPerkXP.TOLERANCE then break end
        if multiplier == nil then
            local calibration = calibrationInput(current, targetTotalXp)
            local before = current
            local after, calibrationReason = writeRelativeAndRead(xp, perk, calibration)
            if after == nil then return false, calibrationReason end
            writes = writes + 1
            multiplier = estimateMultiplier(before, after, calibration)
            current = after
            if multiplier == nil then
                return false, "ADAPTIVE_XP_MULTIPLIER_UNOBSERVABLE"
            end
        end
        local correction = (targetTotalXp - current) / multiplier
        if math.abs(correction) <= ExactPerkXP.TOLERANCE then break end
        local before = current
        local after, correctionReason = writeRelativeAndRead(xp, perk, correction)
        if after == nil then return false, correctionReason end
        writes = writes + 1
        local observed = estimateMultiplier(before, after, correction)
        if observed then multiplier = observed end
        current = after
    end

    if math.abs(current - targetTotalXp) > ExactPerkXP.TOLERANCE then
        return false, "ADAPTIVE_XP_FINAL_READBACK_MISMATCH"
    end
    local synced, expectedOrReason = syncLevel(player, perk, targetTotalXp)
    if not synced then return false, expectedOrReason end
    local okLevel, actualLevel = invoke(player, "getPerkLevel", perk)
    actualLevel = okLevel and tonumber(actualLevel) or nil
    if actualLevel == nil or math.floor(actualLevel) ~= expectedOrReason then
        return false, "PERK_LEVEL_FINAL_READBACK_MISMATCH"
    end
    return true, {
        target_total_xp = targetTotalXp,
        actual_total_xp = current,
        expected_level = expectedOrReason,
        actual_level = math.floor(actualLevel),
        write_calls = writes,
        observed_multiplier = multiplier,
        write_route = ExactPerkXP.WRITER_ROUTE,
    }
end

function ExactPerkXP.LogExcludedPerk(perkId, unchanged)
    print("[XNP PURPLE EXCLUDED PERK] perk=" .. tostring(perkId)
        .. " write_count=0 rollback_write_count=0 unchanged="
        .. tostring(unchanged == true))
end

Core.PurpleLifeStockExactPerkXP = ExactPerkXP
return ExactPerkXP
