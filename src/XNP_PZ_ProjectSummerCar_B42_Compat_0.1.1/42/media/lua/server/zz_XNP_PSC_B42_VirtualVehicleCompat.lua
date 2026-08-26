require "Vehicles/Vehicles"

XNP_PZ_PSC_B42_Compat = XNP_PZ_PSC_B42_Compat or {}

local Compat = XNP_PZ_PSC_B42_Compat

Compat.VERSION = "0.1.1"
Compat.BUILD_MARKER = "XNP_PSC_B42_COMPAT_011_VIRTUAL_ENGINE_POWER_EQUIVALENT_A"
Compat.stats = Compat.stats or {
    battery_passthrough = 0,
    battery_virtual_adapter = 0,
    gas_passthrough = 0,
    gas_virtual_adapter = 0,
    charge_passthrough = 0,
    charge_virtual_adapter = 0,
    engine_passthrough = 0,
    engine_power_capture = 0,
    engine_power_capture_unchanged = 0,
    engine_power_cache_hit = 0,
    engine_power_cache_miss = 0,
    engine_power_cache_script_mismatch = 0,
    engine_power_cache_vehicle_mismatch = 0,
    unsupported_fallback = 0,
    unknown_exception_swallow_count = 0,
}
Compat.logCounts = Compat.logCounts or {}

local CACHE_SCHEMA_KEY = "xnpPscCompat011Schema"
local CACHE_POWER_KEY = "xnpPscCompat011EnginePower"
local CACHE_SCRIPT_KEY = "xnpPscCompat011ScriptName"
local CACHE_VEHICLE_ID_KEY = "xnpPscCompat011VehicleId"
local CACHE_SOURCE_KEY = "xnpPscCompat011Source"
local CACHE_SCHEMA = 1
local CACHE_SOURCE = "BASEVEHICLE_GETENGINEPOWER"

local STAT_KEYS = {
    "battery_passthrough",
    "battery_virtual_adapter",
    "gas_passthrough",
    "gas_virtual_adapter",
    "charge_passthrough",
    "charge_virtual_adapter",
    "engine_passthrough",
    "engine_power_capture",
    "engine_power_capture_unchanged",
    "engine_power_cache_hit",
    "engine_power_cache_miss",
    "engine_power_cache_script_mismatch",
    "engine_power_cache_vehicle_mismatch",
    "unsupported_fallback",
    "unknown_exception_swallow_count",
}

for _, key in ipairs(STAT_KEYS) do
    Compat.stats[key] = tonumber(Compat.stats[key]) or 0
end

local function increment(key)
    Compat.stats[key] = (tonumber(Compat.stats[key]) or 0) + 1
end

local function limitedLog(key, message)
    local count = tonumber(Compat.logCounts[key]) or 0
    if count >= 3 then return end
    Compat.logCounts[key] = count + 1
    print("[XNP PSC COMPAT] " .. tostring(message))
end

local function member(object, name)
    if object == nil then return nil end
    local ok, value = pcall(function() return object[name] end)
    if ok and type(value) == "function" then return value end
    return nil
end

local function invoke(object, name, ...)
    local callback = member(object, name)
    if callback == nil then return false, nil end
    return pcall(callback, object, ...)
end

local function batteryModData(vehicle, preferredPart)
    local part = preferredPart
    if part == nil then
        local ok, value = invoke(vehicle, "getBattery")
        if ok then part = value end
    end
    if part == nil then
        local ok, value = invoke(vehicle, "getPartById", "Battery")
        if ok then part = value end
    end
    local ok, value = invoke(part, "getModData")
    if ok and value ~= nil then return value end
    return nil
end

local function finiteNumber(value)
    local number = tonumber(value)
    if number == nil or number ~= number then return nil end
    return number
end

local function vehicleScriptName(vehicle)
    local ok, value = invoke(vehicle, "getScriptName")
    if ok and value ~= nil then return tostring(value) end
    local okScript, script = invoke(vehicle, "getScript")
    if not okScript or script == nil then return nil end
    local okFullType, fullType = invoke(script, "getFullType")
    if okFullType and fullType ~= nil then return tostring(fullType) end
    local okFullName, fullName = invoke(script, "getFullName")
    if okFullName and fullName ~= nil then return tostring(fullName) end
    return nil
end

local function vehicleId(vehicle)
    local ok, value = invoke(vehicle, "getId")
    if not ok then return nil end
    return finiteNumber(value)
end

local function engineModData(vehicle)
    local okEngine, enginePart = invoke(vehicle, "getEngine")
    if not okEngine or enginePart == nil then
        okEngine, enginePart = invoke(vehicle, "getPartById", "Engine")
    end
    if not okEngine or enginePart == nil then
        return nil, nil, "ENGINE_PART_UNAVAILABLE"
    end
    local okData, data = invoke(enginePart, "getModData")
    if not okData or type(data) ~= "table" then
        return nil, enginePart, "ENGINE_PART_MODDATA_UNAVAILABLE"
    end
    return data, enginePart, "ENGINE_PART_MODDATA"
end

local function captureEnginePower(vehicle, reason)
    if member(vehicle, "getEnginePower") == nil then
        return false, nil, "BASE_ENGINE_POWER_GETTER_UNAVAILABLE"
    end
    local okPower, rawPower = invoke(vehicle, "getEnginePower")
    local power = okPower and finiteNumber(rawPower) or nil
    if power == nil then
        return false, nil, "BASE_ENGINE_POWER_READ_FAILED"
    end
    local data, _, dataReason = engineModData(vehicle)
    if data == nil then return false, nil, dataReason end

    local scriptName = vehicleScriptName(vehicle)
    local id = vehicleId(vehicle)
    local changed = data[CACHE_SCHEMA_KEY] ~= CACHE_SCHEMA
        or finiteNumber(data[CACHE_POWER_KEY]) ~= power
        or data[CACHE_SCRIPT_KEY] ~= scriptName
        or finiteNumber(data[CACHE_VEHICLE_ID_KEY]) ~= id
        or data[CACHE_SOURCE_KEY] ~= CACHE_SOURCE

    data[CACHE_SCHEMA_KEY] = CACHE_SCHEMA
    data[CACHE_POWER_KEY] = power
    data[CACHE_SCRIPT_KEY] = scriptName
    data[CACHE_VEHICLE_ID_KEY] = id
    data[CACHE_SOURCE_KEY] = CACHE_SOURCE

    if changed then
        increment("engine_power_capture")
        limitedLog("engine_power_capture",
            "route=ENGINE_POWER_CAPTURE owner=BASE source=getEnginePower"
            .. " reason=" .. tostring(reason) .. " power=" .. tostring(power))
    else
        increment("engine_power_capture_unchanged")
    end
    return true, power, changed and "CAPTURED" or "UNCHANGED"
end

local function cachedEnginePower(vehicle)
    local data, _, dataReason = engineModData(vehicle)
    if data == nil then
        increment("engine_power_cache_miss")
        return false, nil, dataReason
    end
    if data[CACHE_SCHEMA_KEY] ~= CACHE_SCHEMA
        or data[CACHE_SOURCE_KEY] ~= CACHE_SOURCE then
        increment("engine_power_cache_miss")
        return false, nil, "CACHE_SCHEMA_OR_SOURCE_MISMATCH"
    end
    local power = finiteNumber(data[CACHE_POWER_KEY])
    if power == nil then
        increment("engine_power_cache_miss")
        return false, nil, "CACHE_POWER_INVALID"
    end

    local cachedScript = data[CACHE_SCRIPT_KEY]
    local currentScript = vehicleScriptName(vehicle)
    if cachedScript ~= nil and currentScript ~= nil
        and tostring(cachedScript) ~= tostring(currentScript) then
        increment("engine_power_cache_script_mismatch")
        return false, nil, "CACHE_SCRIPT_MISMATCH"
    end

    local cachedId = finiteNumber(data[CACHE_VEHICLE_ID_KEY])
    local currentId = vehicleId(vehicle)
    if cachedId ~= nil and currentId ~= nil and cachedId ~= currentId then
        increment("engine_power_cache_vehicle_mismatch")
        return false, nil, "CACHE_VEHICLE_ID_MISMATCH"
    end

    increment("engine_power_cache_hit")
    return true, power, "EXACT_BASE_CAPTURE"
end

local function forwardedProxy(vehicle, overrides)
    return setmetatable({}, {
        __index = function(_, key)
            local override = overrides[key]
            if override ~= nil then return override end
            local original = member(vehicle, key)
            if original ~= nil then
                return function(_, ...)
                    return original(vehicle, ...)
                end
            end
            local ok, value = pcall(function() return vehicle[key] end)
            if ok then return value end
            return nil
        end,
    })
end

local function failClosed(kind, vehicle, original, reason, ...)
    increment("unsupported_fallback")
    limitedLog("unsupported_" .. kind,
        "route=" .. kind .. " result=FAIL_CLOSED owner="
        .. tostring(vehicle) .. " reason=" .. tostring(reason)
        .. " original_exception_preserved=true")
    return original(vehicle, ...)
end

local function installNow()
    if Compat.installed then return true, "ALREADY_INSTALLED" end
    if type(Vehicles) ~= "table" or type(Vehicles.Update) ~= "table"
        or type(VehicleUtils) ~= "table" then
        return false, "VEHICLE_GLOBALS_NOT_READY"
    end

    local originalEngine = Vehicles.Update.Engine
    local originalBattery = Vehicles.Update.Battery
    local originalGasTank = Vehicles.Update.GasTank
    local originalChargeBattery = VehicleUtils.chargeBattery
    if type(originalBattery) ~= "function"
        or type(originalGasTank) ~= "function"
        or type(originalChargeBattery) ~= "function" then
        return false, "PSC_CALLBACKS_NOT_READY"
    end

    Compat.originalEngine = originalEngine
    Compat.originalBattery = originalBattery
    Compat.originalGasTank = originalGasTank
    Compat.originalChargeBattery = originalChargeBattery

    if type(originalEngine) == "function" then
        Vehicles.Update.Engine = function(vehicle, part, elapsedMinutes)
            increment("engine_passthrough")
            local result = originalEngine(vehicle, part, elapsedMinutes)
            if member(vehicle, "getEnginePower") ~= nil then
                captureEnginePower(vehicle, "PSC_ENGINE_UPDATE")
            end
            return result
        end
    end

    VehicleUtils.chargeBattery = function(vehicle, delta)
        if member(vehicle, "getModData") ~= nil then
            increment("charge_passthrough")
            return originalChargeBattery(vehicle, delta)
        end
        local modData = batteryModData(vehicle, nil)
        if modData == nil then
            return failClosed("CHARGE_BATTERY", vehicle,
                originalChargeBattery, "BATTERY_PART_MODDATA_UNAVAILABLE", delta)
        end
        modData.batteryDraw = (modData.batteryDraw or 0) - delta
        increment("charge_virtual_adapter")
        limitedLog("charge_virtual",
            "route=CHARGE_BATTERY owner=VIRTUAL capability=PART_MOD_DATA result=ADAPTED")
    end

    Vehicles.Update.Battery = function(vehicle, part, elapsedMinutes)
        if member(vehicle, "getModData") ~= nil then
            increment("battery_passthrough")
            return originalBattery(vehicle, part, elapsedMinutes)
        end
        local modData = batteryModData(vehicle, part)
        if modData == nil then
            return failClosed("BATTERY", vehicle, originalBattery,
                "BATTERY_PART_MODDATA_UNAVAILABLE", part, elapsedMinutes)
        end
        local proxy = forwardedProxy(vehicle, {
            getModData = function() return modData end,
        })
        increment("battery_virtual_adapter")
        limitedLog("battery_virtual",
            "route=BATTERY owner=VIRTUAL missing=getModData equivalent=BatteryPart.getModData result=ADAPTED")
        return originalBattery(proxy, part, elapsedMinutes)
    end

    Vehicles.Update.GasTank = function(vehicle, part, elapsedMinutes)
        if member(vehicle, "getEnginePower") ~= nil then
            increment("gas_passthrough")
            captureEnginePower(vehicle, "PSC_GASTANK_UPDATE")
            return originalGasTank(vehicle, part, elapsedMinutes)
        end
        local okPower, power, powerReason = cachedEnginePower(vehicle)
        if not okPower then
            return failClosed("GAS_TANK", vehicle, originalGasTank,
                powerReason, part, elapsedMinutes)
        end
        local proxy = forwardedProxy(vehicle, {
            getEnginePower = function() return power end,
        })
        increment("gas_virtual_adapter")
        limitedLog("gas_virtual",
            "route=GAS_TANK owner=VIRTUAL missing=getEnginePower"
            .. " equivalent=EXACT_BASE_CAPTURE result=ADAPTED"
            .. " power=" .. tostring(power))
        return originalGasTank(proxy, part, elapsedMinutes)
    end

    Compat.installed = true
    print("[XNP PSC COMPAT] BUILD_MARKER=" .. Compat.BUILD_MARKER
        .. " installed=true original_callbacks_preserved=true"
        .. " engine_power_route=EXACT_BASE_CAPTURE"
        .. " unknown_exception_swallow=false")
    return true, "INSTALLED"
end

function Compat.Install()
    return installNow()
end

function Compat.CaptureEnginePower(vehicle, reason)
    return captureEnginePower(vehicle, reason or "EXPLICIT_CAPTURE")
end

function Compat.ResolveEnginePower(vehicle)
    if member(vehicle, "getEnginePower") ~= nil then
        local ok, value = invoke(vehicle, "getEnginePower")
        local power = ok and finiteNumber(value) or nil
        return power ~= nil, power,
            power ~= nil and "DIRECT_BASE_GETTER" or "DIRECT_BASE_GETTER_FAILED"
    end
    return cachedEnginePower(vehicle)
end

function Compat.GetStatus()
    return {
        version = Compat.VERSION,
        build_marker = Compat.BUILD_MARKER,
        installed = Compat.installed == true,
        engine_power_route = "EXACT_BASE_CAPTURE_TO_ENGINE_PART_MODDATA",
        cache_schema = CACHE_SCHEMA,
        original_engine_preserved = Compat.originalEngine == nil
            or type(Compat.originalEngine) == "function",
        original_battery_preserved = type(Compat.originalBattery) == "function",
        original_gas_preserved = type(Compat.originalGasTank) == "function",
        original_charge_preserved = type(Compat.originalChargeBattery) == "function",
        stats = Compat.stats,
    }
end

local installed, reason = Compat.Install()
if not installed and not Compat.deferredRegistered and type(Events) == "table" then
    local event = Events.OnGameBoot or Events.OnGameStart
    if event and type(event.Add) == "function" then
        event.Add(function()
            local ok, retryReason = Compat.Install()
            limitedLog("deferred_install",
                "deferred_install=" .. tostring(ok)
                .. " reason=" .. tostring(retryReason))
        end)
        Compat.deferredRegistered = true
    end
end

if not installed then
    limitedLog("initial_install", "installed=false reason=" .. tostring(reason))
end

return Compat
