local XNPChannelGuard = require "XNP_PZ_DistanceRunner/XNP_DR_ChannelGuard"
if type(XNPChannelGuard) == "table"
    and type(XNPChannelGuard.allowRuntime) == "function"
    and not XNPChannelGuard.allowRuntime() then
    return
end

require "XNP_PZ_DistanceRunner/XNP_DR_PhoenixTransaction"
require "XNP_PZ_DistanceRunner/XNP_DR_PurplePhoenixDamageGateCore"

local Core = XNP_PZ_DistanceRunner
local GateCore = Core.PurplePhoenixDamageGateCore
local Client = {
    registered = false,
    consumedTransactionIds = {},
    triggerCount = 0,
    deferredCount = 0,
    rejectedCount = 0,
}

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

local function clearPending(data)
    if not data then return end
    data[GateCore.PENDING_TRANSACTION_KEY] = nil
    data[GateCore.PENDING_EDGE_KEY] = nil
    data[GateCore.PENDING_DROP_KEY] = nil
    data[GateCore.PENDING_HEALTH_KEY] = nil
    data[GateCore.PENDING_CREATED_KEY] = nil
end

local function acknowledge(player, transactionId, result)
    if type(sendClientCommand) ~= "function" then return false end
    local ok = pcall(sendClientCommand, player, "XNPDistanceRunner",
        "phoenixAuthoritativeAck", {
            transaction_id = transactionId,
            result = result,
        })
    return ok
end

local function retryable(reason)
    return reason == "TRANSACTION_IN_PROGRESS"
        or reason == "IDENTITY_REJECTED:CANONICAL_PLAYER_UNAVAILABLE"
        or reason == "PLAYER_MISSING"
end

function Client.Consume(player, source)
    local data = dataFor(player)
    if not data then return false, "PLAYER_MODDATA_UNAVAILABLE" end
    local transactionId = data[GateCore.PENDING_TRANSACTION_KEY]
    if not transactionId or tostring(transactionId) == "" then
        return false, "NO_AUTHORITATIVE_TRANSACTION"
    end
    transactionId = tostring(transactionId)
    if Client.consumedTransactionIds[transactionId] then
        clearPending(data)
        acknowledge(player, transactionId, "DUPLICATE_ALREADY_CONSUMED")
        return false, "DUPLICATE_ALREADY_CONSUMED"
    end

    local healthDrop = tonumber(data[GateCore.PENDING_DROP_KEY])
    local triggered, reason = Core.PhoenixTransaction.TryPredeathIntercept(player, {
        sourceEvent = "Bandits2.AuthoritativePlayerDamage",
        sourceType = "PROJECTILE_FATAL_EDGE",
        anticipatedDamage = healthDrop,
        preDamage = true,
        allowAvoidDamage = true,
        transactionId = transactionId,
    })
    if triggered == true then
        Client.consumedTransactionIds[transactionId] = true
        Client.triggerCount = Client.triggerCount + 1
        clearPending(data)
        acknowledge(player, transactionId, "TRIGGERED")
        print("[XNP PHOENIX AUTHORITATIVE CLIENT] trigger=true"
            .. " transaction_id=" .. transactionId
            .. " source=" .. tostring(source)
            .. " health_drop_raw=" .. tostring(healthDrop))
        return true, "AUTHORITATIVE_TRANSACTION_TRIGGERED"
    end
    if retryable(reason) then
        Client.deferredCount = Client.deferredCount + 1
        return false, "AUTHORITATIVE_TRANSACTION_DEFERRED:" .. tostring(reason)
    end
    Client.rejectedCount = Client.rejectedCount + 1
    clearPending(data)
    acknowledge(player, transactionId, "REJECTED:" .. tostring(reason))
    print("[XNP PHOENIX AUTHORITATIVE CLIENT] trigger=false"
        .. " transaction_id=" .. transactionId
        .. " source=" .. tostring(source)
        .. " reason=" .. tostring(reason))
    return false, "AUTHORITATIVE_TRANSACTION_REJECTED:" .. tostring(reason)
end

function Client.OnServerCommand(module, command, args)
    if module ~= "XNPDistanceRunner" or command ~= "phoenixAuthoritativeTrigger" then return end
    if type(getPlayer) ~= "function" then return end
    local ok, player = pcall(getPlayer)
    if ok and player then Client.Consume(player, "SERVER_COMMAND") end
end

function Client.Update(player)
    return Client.Consume(player, "CLIENT_UPDATE")
end

function Client.Register()
    if Client.registered then return true end
    if Events and Events.OnServerCommand and type(Events.OnServerCommand.Add) == "function" then
        Events.OnServerCommand.Add(Client.OnServerCommand)
    end
    Client.registered = true
    return true
end

function Client.GetAuditSnapshot()
    return {
        registered = Client.registered,
        trigger_count = Client.triggerCount,
        deferred_count = Client.deferredCount,
        rejected_count = Client.rejectedCount,
    }
end

Client.Register()
Core.PurplePhoenixAuthoritativeClient = Client
return Client
