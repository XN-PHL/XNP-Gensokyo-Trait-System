local XNPChannelGuard = require "XNP_PZ_DistanceRunner/XNP_DR_ChannelGuard"
if type(XNPChannelGuard) == "table"
    and type(XNPChannelGuard.allowRuntime) == "function"
    and not XNPChannelGuard.allowRuntime() then
    return
end

require "XNP_PZ_DistanceRunner/XNP_DR_Constants"
require "XNP_PZ_DistanceRunner/XNP_DR_PurplePhoenixState"
require "XNP_PZ_DistanceRunner/XNP_DR_PurplePhoenix_Config"
require "XNP_PZ_DistanceRunner/XNP_DR_PurplePhoenix_Constants"
require "XNP_PZ_DistanceRunner/XNP_DR_PurplePhoenixDamageGateCore"

local Core = XNP_PZ_DistanceRunner
local GateCore = Core.PurplePhoenixDamageGateCore
local Gate = {
    installed = false,
    originalHandler = nil,
    wrapper = nil,
    installAttempts = 0,
    verifyCount = 0,
    rebindCount = 0,
    authoritativeSeenCount = 0,
    authoritativeTriggerCount = 0,
    originalCommitCount = 0,
    pendingBlockCount = 0,
    originalExceptionCount = 0,
    serial = 0,
    pendingByPlayer = {},
    registered = false,
}

local function nowMs()
    if type(getTimestampMs) == "function" then
        local ok, value = pcall(getTimestampMs)
        if ok and tonumber(value) then return tonumber(value) end
    end
    return (os.time() or 0) * 1000
end

local function invoke(object, method, ...)
    if not object then return false, nil end
    local args = { ... }
    return pcall(function()
        local fn = object[method]
        if fn == nil then error("METHOD_UNAVAILABLE:" .. tostring(method)) end
        return fn(object, unpack(args))
    end)
end

local function dataFor(player)
    local ok, data = invoke(player, "getModData")
    return ok and type(data) == "table" and data or nil
end

local function playerKey(player)
    local ok, onlineId = invoke(player, "getOnlineID")
    if ok and onlineId ~= nil then return "online:" .. tostring(onlineId) end
    local okName, username = invoke(player, "getUsername")
    if okName and username then return "name:" .. tostring(username) end
    return "player:" .. tostring(player)
end

local function pendingTransaction(data)
    if not data then return nil end
    local value = data[GateCore.PENDING_TRANSACTION_KEY]
    return value and tostring(value) ~= "" and tostring(value) or nil
end

local function clearPending(player, data, reason)
    if not data then return end
    local transactionId = pendingTransaction(data)
    data[GateCore.PENDING_TRANSACTION_KEY] = nil
    data[GateCore.PENDING_EDGE_KEY] = nil
    data[GateCore.PENDING_DROP_KEY] = nil
    data[GateCore.PENDING_HEALTH_KEY] = nil
    data[GateCore.PENDING_CREATED_KEY] = nil
    Gate.pendingByPlayer[playerKey(player)] = nil
    if transactionId then
        print("[XNP PHOENIX AUTHORITATIVE GATE] pending_cleared=true"
            .. " transaction_id=" .. tostring(transactionId)
            .. " reason=" .. tostring(reason))
    end
end

local function phoenixArmed(player)
    local state = Core.PurplePhoenixState
    if not state or type(state.ValidateBeginRecovery) ~= "function" then
        return false, "PHOENIX_STATE_API_UNAVAILABLE"
    end
    local ok, armed, reason = pcall(state.ValidateBeginRecovery, player)
    if not ok then return false, "PHOENIX_STATE_EXCEPTION:" .. tostring(armed) end
    return armed == true, reason
end

local function readRawHealth(player)
    local bodyOk, bodyDamage = invoke(player, "getBodyDamage")
    if not bodyOk or not bodyDamage then return nil, "BODY_DAMAGE_UNAVAILABLE" end
    local healthOk, health = invoke(bodyDamage, "getOverallBodyHealth")
    if not healthOk or tonumber(health) == nil then
        return nil, "OVERALL_BODY_HEALTH_UNAVAILABLE"
    end
    return tonumber(health), "OVERALL_BODY_HEALTH_0_100"
end

local function nextTransactionId()
    Gate.serial = Gate.serial + 1
    return "authoritative-bandits-" .. tostring(nowMs()) .. "-" .. tostring(Gate.serial)
end

local function edgeIdFor(args)
    if type(args) == "table" and args.__xnp_authoritative_damage_edge_id then
        return tostring(args.__xnp_authoritative_damage_edge_id)
    end
    local edgeId = "bandits-command-" .. tostring(nowMs()) .. "-" .. tostring(Gate.serial + 1)
    if type(args) == "table" then args.__xnp_authoritative_damage_edge_id = edgeId end
    return edgeId
end

local function callOriginalOnce(original, player, args, callState)
    if callState.originalCalled then return nil, "ORIGINAL_ALREADY_CALLED" end
    callState.originalCalled = true
    Gate.originalCommitCount = Gate.originalCommitCount + 1
    return original(player, args)
end

local function notifyClient(player, transactionId, edgeId, decision)
    local payload = {
        transaction_id = transactionId,
        damage_edge_id = edgeId,
        health_before_raw = decision.health_before_raw,
        health_drop_raw = decision.health_drop_raw,
        projected_raw = decision.projected_raw,
        threshold_raw = decision.threshold_raw,
    }
    if type(sendServerCommand) ~= "function" then
        return false, "SEND_SERVER_COMMAND_UNAVAILABLE"
    end
    local ok, err = pcall(sendServerCommand, player, "XNPDistanceRunner",
        "phoenixAuthoritativeTrigger", payload)
    return ok, ok and "SERVER_COMMAND_SENT" or tostring(err)
end

local function queueAuthoritativeTransaction(player, data, edgeId, decision)
    local transactionId = nextTransactionId()
    data[GateCore.PENDING_TRANSACTION_KEY] = transactionId
    data[GateCore.PENDING_EDGE_KEY] = edgeId
    data[GateCore.PENDING_DROP_KEY] = decision.health_drop_raw
    data[GateCore.PENDING_HEALTH_KEY] = decision.health_before_raw
    data[GateCore.PENDING_CREATED_KEY] = nowMs()
    Gate.pendingByPlayer[playerKey(player)] = transactionId
    Gate.authoritativeTriggerCount = Gate.authoritativeTriggerCount + 1
    local sent, notifyReason = notifyClient(player, transactionId, edgeId, decision)
    print("[XNP PHOENIX AUTHORITATIVE GATE] trigger=true"
        .. " transaction_id=" .. tostring(transactionId)
        .. " damage_edge_id=" .. tostring(edgeId)
        .. " health_before_raw=" .. tostring(decision.health_before_raw)
        .. " health_drop_raw=" .. tostring(decision.health_drop_raw)
        .. " projected_raw=" .. tostring(decision.projected_raw)
        .. " threshold_raw=" .. tostring(decision.threshold_raw)
        .. " health_unit=" .. tostring(decision.health_unit)
        .. " original_health_commit_count=0"
        .. " notify_sent=" .. tostring(sent == true)
        .. " notify_reason=" .. tostring(notifyReason))
    return transactionId
end

function Gate.HandlePlayerDamage(original, player, args, callState)
    Gate.authoritativeSeenCount = Gate.authoritativeSeenCount + 1
    local healthDrop = type(args) == "table" and tonumber(args.healthDrop) or nil
    if healthDrop == nil then
        return callOriginalOnce(original, player, args, callState)
    end
    local health, healthReason = readRawHealth(player)
    if health == nil then
        print("[XNP PHOENIX AUTHORITATIVE GATE] gate=false"
            .. " reason=" .. tostring(healthReason)
            .. " original_health_commit_count=1")
        return callOriginalOnce(original, player, args, callState)
    end

    local data = dataFor(player)
    if not data then
        return callOriginalOnce(original, player, args, callState)
    end
    local armed, armedReason = phoenixArmed(player)
    local pending = pendingTransaction(data)
    if pending and armed ~= true then
        clearPending(player, data, "PHOENIX_NO_LONGER_ARMED:" .. tostring(armedReason))
        pending = nil
    end
    local config = Core.PurplePhoenixConfig.Get()
    local epsilon = Core.PurplePhoenixConstants.TRIGGER_EPSILON or 0.000001
    local evaluated, evaluationReason, decision = GateCore.Evaluate(
        health, healthDrop, armed, pending, config.triggerHealth, epsilon)
    if not evaluated then return callOriginalOnce(original, player, args, callState) end

    if decision.action == "BLOCK_PENDING" then
        Gate.pendingBlockCount = Gate.pendingBlockCount + 1
        print("[XNP PHOENIX AUTHORITATIVE GATE] dedup=true"
            .. " transaction_id=" .. tostring(pending)
            .. " reason=" .. tostring(evaluationReason)
            .. " original_health_commit_count=0")
        return nil
    end
    if decision.action == "BLOCK_AND_TRIGGER" then
        local edgeId = edgeIdFor(args)
        queueAuthoritativeTransaction(player, data, edgeId, decision)
        return nil
    end
    print("[XNP PHOENIX AUTHORITATIVE GATE] pass=true"
        .. " reason=" .. tostring(evaluationReason)
        .. " health_before_raw=" .. tostring(decision.health_before_raw)
        .. " health_drop_raw=" .. tostring(decision.health_drop_raw)
        .. " projected_raw=" .. tostring(decision.projected_raw)
        .. " armed_reason=" .. tostring(armedReason))
    return callOriginalOnce(original, player, args, callState)
end

function Gate.TryInstall(source)
    Gate.verifyCount = Gate.verifyCount + 1
    local commands = BanditServer and BanditServer.Commands or nil
    if type(commands) ~= "table" or type(commands.PlayerDamage) ~= "function" then
        return false, "BANDITS_PLAYER_DAMAGE_NOT_LOADED"
    end
    if Gate.wrapper and commands.PlayerDamage == Gate.wrapper then
        Gate.installed = true
        return true, "AUTHORITATIVE_GATE_ALREADY_INSTALLED"
    end
    local replaced = Gate.installed == true
    local original = commands.PlayerDamage
    Gate.installAttempts = Gate.installAttempts + 1
    Gate.wrapper = function(player, args)
        local callState = { originalCalled = false }
        local ok, first, second = pcall(Gate.HandlePlayerDamage,
            original, player, args, callState)
        if ok then return first, second end
        Gate.originalExceptionCount = Gate.originalExceptionCount + 1
        print("[XNP PHOENIX AUTHORITATIVE GATE] fail_open_original_once=true"
            .. " reason=" .. tostring(first))
        if not callState.originalCalled then
            return callOriginalOnce(original, player, args, callState)
        end
        return nil
    end
    commands.PlayerDamage = Gate.wrapper
    if commands.PlayerDamage ~= Gate.wrapper then
        return false, "AUTHORITATIVE_GATE_ASSIGNMENT_REJECTED"
    end
    Gate.originalHandler = original
    Gate.installed = true
    if replaced then Gate.rebindCount = Gate.rebindCount + 1 end
    print("[XNP PHOENIX AUTHORITATIVE GATE] installed=true"
        .. " source=" .. tostring(source)
        .. " rebind=" .. tostring(replaced)
        .. " target=BanditServer.Commands.PlayerDamage"
        .. " commit=bodyDamage:ReduceGeneralHealth(args.healthDrop)")
    return true, "AUTHORITATIVE_GATE_INSTALLED"
end

function Gate.Update()
    return Gate.TryInstall("SERVER_TICK")
end

function Gate.OnClientCommand(module, command, player, args)
    if module ~= "XNPDistanceRunner" or command ~= "phoenixAuthoritativeAck" then return end
    local data = dataFor(player)
    local acknowledged = args and tostring(args.transaction_id or "") or ""
    if data and acknowledged ~= "" and pendingTransaction(data) == acknowledged then
        clearPending(player, data, "CLIENT_ACK:" .. tostring(args.result or "UNKNOWN"))
    end
end

function Gate.Register()
    if Gate.registered then return true end
    if Events and Events.OnTick and type(Events.OnTick.Add) == "function" then
        Events.OnTick.Add(Gate.Update)
    end
    if Events and Events.OnClientCommand and type(Events.OnClientCommand.Add) == "function" then
        Events.OnClientCommand.Add(Gate.OnClientCommand)
    end
    Gate.registered = true
    Gate.TryInstall("SERVER_REGISTER")
    return true
end

function Gate.GetAuditSnapshot()
    return {
        installed = Gate.installed,
        install_attempts = Gate.installAttempts,
        verify_count = Gate.verifyCount,
        rebind_count = Gate.rebindCount,
        authoritative_seen_count = Gate.authoritativeSeenCount,
        authoritative_trigger_count = Gate.authoritativeTriggerCount,
        original_health_commit_count = Gate.originalCommitCount,
        pending_block_count = Gate.pendingBlockCount,
        original_exception_count = Gate.originalExceptionCount,
        target = "BanditServer.Commands.PlayerDamage",
        health_unit = "OVERALL_BODY_HEALTH_0_100",
    }
end

Gate.Register()
Core.PurplePhoenixAuthoritativeDamageGate = Gate
return Gate
