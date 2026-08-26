XNP_PZ_DistanceRunner = XNP_PZ_DistanceRunner or {}

local Core = XNP_PZ_DistanceRunner
local Cooldowns = {}
local harnessWorldAgeHours = nil

local function invoke(object, method, ...)
    if not object or type(object[method]) ~= "function" then return false, nil end
    return pcall(object[method], object, ...)
end

local function readWorldAgeHours(source)
    local ok, value = invoke(source, "getWorldAgeHours")
    if ok and tonumber(value) then return tonumber(value) end
    return nil
end

function Cooldowns.GetWorldAgeHours()
    if _G.XNP_TEST_HARNESS_ACTIVE == true and harnessWorldAgeHours ~= nil then
        return harnessWorldAgeHours, "HARNESS_WORLD_AGE_HOURS"
    end

    local instance = nil
    if GameTime and type(GameTime.getInstance) == "function" then
        local ok, value = pcall(GameTime.getInstance)
        if ok then instance = value end
    end
    local worldHours = readWorldAgeHours(instance)
    if worldHours ~= nil then return worldHours, "GAMETIME_INSTANCE" end

    if type(getGameTime) == "function" then
        local ok, value = pcall(getGameTime)
        if ok then worldHours = readWorldAgeHours(value) end
    end
    if worldHours ~= nil then return worldHours, "GET_GAME_TIME" end
    return nil, "WORLD_AGE_HOURS_UNAVAILABLE"
end

function Cooldowns.GetPlayerData(player)
    local ok, data = invoke(player, "getModData")
    return ok and type(data) == "table" and data or nil
end

function Cooldowns.GetRemainingDays(player, endWorldHoursKey)
    local data = Cooldowns.GetPlayerData(player)
    if not data then return nil, "PLAYER_MODDATA_UNAVAILABLE" end
    local deadline = tonumber(data[endWorldHoursKey])
    if not deadline then return 0, "NO_COOLDOWN" end
    local now, source = Cooldowns.GetWorldAgeHours()
    if not now then return nil, source end
    return math.max(0, (deadline - now) / 24.0), source
end

function Cooldowns.Start(player, endWorldHoursKey, gameDays)
    local data = Cooldowns.GetPlayerData(player)
    if not data then return false, "PLAYER_MODDATA_UNAVAILABLE" end
    local now, source = Cooldowns.GetWorldAgeHours()
    if not now then return false, source end
    local days = math.max(0, math.min(30, tonumber(gameDays) or 0))
    local deadline = now + days * 24.0
    if days <= 0 then
        data[endWorldHoursKey] = nil
    else
        data[endWorldHoursKey] = deadline
    end
    return true, deadline, source
end

function Cooldowns.Clear(player, endWorldHoursKey)
    local data = Cooldowns.GetPlayerData(player)
    if not data then return false, "PLAYER_MODDATA_UNAVAILABLE" end
    data[endWorldHoursKey] = nil
    return true, "CLEARED"
end

function Cooldowns.TestSetWorldAgeHours(hours)
    if _G.XNP_TEST_HARNESS_ACTIVE ~= true then return false, "HARNESS_GATE_CLOSED" end
    harnessWorldAgeHours = tonumber(hours)
    return harnessWorldAgeHours ~= nil, "HARNESS_WORLD_AGE_SET"
end

Core.GameDayCooldowns = Cooldowns
return Cooldowns
