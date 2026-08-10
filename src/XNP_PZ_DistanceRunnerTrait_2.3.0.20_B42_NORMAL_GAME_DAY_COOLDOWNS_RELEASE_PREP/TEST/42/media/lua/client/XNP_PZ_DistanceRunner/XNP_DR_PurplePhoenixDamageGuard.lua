local XNPChannelGuard = require "XNP_PZ_DistanceRunner/XNP_DR_ChannelGuard"
if type(XNPChannelGuard) == "table"
    and type(XNPChannelGuard.allowRuntime) == "function"
    and not XNPChannelGuard.allowRuntime() then
    return
end

require "XNP_PZ_DistanceRunner/XNP_DR_PhoenixTransaction"
require "XNP_PZ_DistanceRunner/XNP_DR_PurplePhoenixInvulnerability"
require "XNP_PZ_DistanceRunner/XNP_DR_CanonicalPlayerIdentity"

local Core = XNP_PZ_DistanceRunner
local Guard = {
    registered = false,
    eventNames = {},
    handling = false,
    eventSerial = 0,
    pendingWeaponTransaction = nil,
    rawWeaponEventLogged = false,
    normalizerEvidenceLogged = false,
    weaponRoleGateLogKeys = {},
    normalizedWeaponEventCount = 0,
    rejectedWeaponEventCount = 0,
    playerAttackerRejectedCount = 0,
    playerTargetAcceptedCount = 0,
    weaponTransactionCreatedCount = 0,
    hardCodedArgumentOrder = true,
    banditsBridgeInstalled = false,
    banditsBridgeInstallAttempts = 0,
    banditsBridgeVerifyCount = 0,
    banditsBridgeRebindCount = 0,
    banditsBridgeReplacementCount = 0,
    banditsBridgeInterceptCount = 0,
    banditsBridgeProtectedCount = 0,
    banditsUpstreamTelemetryCount = 0,
    banditsExactPlanCount = 0,
    banditsExactReplayCount = 0,
    banditsExactUnavailableCount = 0,
    banditsOriginalBulletHit = nil,
    banditsWrapper = nil,
    banditsBridgeIdentity = "UNAVAILABLE",
    banditsOriginalIdentity = "UNAVAILABLE",
    banditsBridgeLastInstallSource = "UNAVAILABLE",
    banditsBridgeLastVerifiedAtMs = 0,
    lastKnownPhoenixState = "UNKNOWN",
    lastKnownStateAtMs = 0,
    lastKnownStateSource = "UNAVAILABLE",
    lastDamageRoute = "NONE",
    lastDamageRouteAtMs = 0,
    lastBridgeSeenAtMs = 0,
    lastPredeathSeen = false,
    lastPredeathAtMs = 0,
    fallEdgeByPlayer = setmetatable({}, { __mode = "k" }),
    fallEdgeSerial = 0,
    synchronousFalldownSeenCount = 0,
    synchronousFalldownAcceptedCount = 0,
    synchronousFalldownRejectedCount = 0,
    synchronousFalldownLastReason = "NOT_SEEN",
    banditsBridgeReleaseLogByPlayer = setmetatable({}, { __mode = "k" }),
}

local FALLDOWN_CACHE_MAX_AGE_MS = 1500

-- Bandits2 BulletHit chooses its damage per hit. It remains an identity and
-- telemetry hook only; the server-side PlayerDamage commit gate owns the
-- exact health edge before ReduceGeneralHealth is called.
local BANDITS2_BULLETHIT_SOURCE_SHA256 =
    "FAF7B3251954DD7844A3039B54D9317985920FC2D1B2FA47542292C80C253C6B"

local function nowMs()
    if type(getTimestampMs) == "function" then
        local ok, value = pcall(getTimestampMs)
        if ok and tonumber(value) then return tonumber(value) end
    end
    return (os.time() or 0) * 1000
end

local function verboseReleaseDiagnostics()
    local tuning = Core.SandboxTuning
    if not tuning or type(tuning.GetBoolean) ~= "function" then return false end
    return tuning.GetBoolean("EnableRuntimeDebug", false) == true
        or tuning.GetBoolean("EvidenceLogEnabled", false) == true
end

-- Output suppression is deliberately isolated from the Bandits bridge call
-- path. The wrapper still evaluates every hit and still blocks every hit in
-- an active Phoenix window.
local function logBanditsActiveWindow(target, evidence)
    local message = "[XNP PHOENIX BANDITS2 BRIDGE] active_window_block=true"
        .. " selected_player_index=" .. tostring(evidence and evidence.target_index)
        .. " original_bullet_function_called=false"
    if verboseReleaseDiagnostics() then
        print(message .. " log_mode=DEBUG_OR_EVIDENCE")
        return
    end
    local state = Guard.banditsBridgeReleaseLogByPlayer[target]
    if not state then
        state = { active = false, blockedAttemptCount = 0 }
        Guard.banditsBridgeReleaseLogByPlayer[target] = state
    end
    state.blockedAttemptCount = state.blockedAttemptCount + 1
    if state.active ~= true then
        state.active = true
        print(message .. " log_mode=RELEASE event=ACTIVE_WINDOW_START")
    end
end

local function summarizeBanditsWindowIfEnded(player)
    local state = Guard.banditsBridgeReleaseLogByPlayer[player]
    if not state or state.active ~= true then return end
    if Core.PurplePhoenixInvulnerability.IsActive(player) then return end
    print("[XNP PHOENIX BANDITS2 BRIDGE] active_window_summary=true"
        .. " blocked_attempt_count=" .. tostring(state.blockedAttemptCount)
        .. " original_bullet_function_called_count=0"
        .. " log_mode=RELEASE")
    state.active = false
    state.blockedAttemptCount = 0
end

local function invoke(object, method, ...)
    local objectType = type(object)
    if not object
        or (objectType ~= "table" and objectType ~= "userdata")
        or type(object[method]) ~= "function" then
        return false, nil
    end
    return pcall(object[method], object, ...)
end

local function safeBoolean(object, method)
    local ok, value = invoke(object, method)
    return ok and value == true or nil
end

local function isZombie(object)
    if not object then return false end
    if type(instanceof) == "function" then
        local ok, value = pcall(instanceof, object, "IsoZombie")
        if ok then return value == true end
    end
    return safeBoolean(object, "isZombie") == true
end

local function isControlledPlayer(object)
    local objectType = type(object)
    if not object
        or (objectType ~= "table" and objectType ~= "userdata")
        or type(object.getBodyDamage) ~= "function"
        or type(object.getModData) ~= "function" then
        return false
    end
    local ok, valid = pcall(function()
        return Core.CanonicalPlayerIdentity.Validate(object, true)
    end)
    return ok and valid == true
end

local function looksLikeWeapon(object)
    local objectType = type(object)
    if not object
        or (objectType ~= "table" and objectType ~= "userdata") then
        return false
    end
    return type(object.isRanged) == "function"
        or type(object.isExplosive) == "function"
        or type(object.getMaxDamage) == "function"
        or type(object.getWeaponPart) == "function"
end

local function looksLikeCharacter(object)
    local objectType = type(object)
    if not object
        or (objectType ~= "table" and objectType ~= "userdata")
        or looksLikeWeapon(object) then return false end
    return type(object.getX) == "function"
        and type(object.getY) == "function"
end

local function classifyWeapon(attacker, weapon)
    if safeBoolean(weapon, "isExplosive") == true then
        return "EXPLOSION_FATAL_EDGE"
    end
    if safeBoolean(weapon, "isRanged") == true then
        return "PROJECTILE_FATAL_EDGE"
    end
    if safeBoolean(weapon, "isRanged") == false or isZombie(attacker) then
        return "MELEE_FATAL_EDGE"
    end
    return "DAMAGE_THRESHOLD_EDGE"
end

local function classifyDamageType(damageType)
    local value = string.upper(tostring(damageType or "UNKNOWN"))
    if value == "FALLDOWN" or string.find(value, "FALL", 1, true) then
        return "FALL_FATAL_EDGE"
    end
    if string.find(value, "EXPLOS", 1, true)
        or string.find(value, "FIRE", 1, true) then
        return "EXPLOSION_FATAL_EDGE"
    end
    if string.find(value, "BLEED", 1, true)
        or string.find(value, "POISON", 1, true)
        or string.find(value, "SICK", 1, true) then
        return "BLEED_OR_CONTINUOUS_EDGE"
    end
    return "DAMAGE_THRESHOLD_EDGE"
end

local function newTransactionId(sourceType)
    Guard.eventSerial = Guard.eventSerial + 1
    return "damage-edge-" .. tostring(nowMs()) .. "-"
        .. tostring(Guard.eventSerial) .. "-" .. tostring(sourceType)
end

local function captureDeathCandidate(player, source)
    local controller = Core.PurpleLifeStockController
    if controller and type(controller.CaptureDeathCandidate) == "function" then
        pcall(controller.CaptureDeathCandidate, player, source)
    end
end

local function isFalling(player)
    local falling = safeBoolean(player, "isFalling")
    if falling ~= nil then return falling == true end
    return safeBoolean(player, "isbFalling") == true
end

local function updateFallEdgeCache(player)
    if not player then return false, "PLAYER_MISSING" end
    local valid = Core.CanonicalPlayerIdentity.Validate(player, true)
    if not valid then
        Guard.fallEdgeByPlayer[player] = nil
        return false, "LIVE_IDENTITY_REQUIRED_FOR_FALL_CACHE"
    end
    local config = Core.PurplePhoenixConfig.Get()
    local armed = config.fallProtectionEnabled == true
        and Core.PurplePhoenixState.GetState(player)
            == Core.PurplePhoenixState.STATE_READY_ENABLED_BLUE
        and isFalling(player)
    if armed ~= true then
        Guard.fallEdgeByPlayer[player] = nil
        return false, "NOT_ARMED_AIRBORNE"
    end
    local cache = Guard.fallEdgeByPlayer[player]
    if not cache then
        Guard.fallEdgeSerial = Guard.fallEdgeSerial + 1
        cache = {
            armed_before_landing = true,
            fall_edge_id = "fall-edge-cache-" .. tostring(nowMs())
                .. "-" .. tostring(Guard.fallEdgeSerial),
            armed_at_ms = nowMs(),
        }
        Guard.fallEdgeByPlayer[player] = cache
        print("[XNP PHOENIX FALLDOWN CACHE] armed_before_landing=true"
            .. " fall_edge_id=" .. tostring(cache.fall_edge_id))
    end
    cache.last_seen_airborne_at_ms = nowMs()
    return true, cache
end

local function takeFreshFallEdgeCache(eventPlayer)
    local cache = Guard.fallEdgeByPlayer[eventPlayer]
    Guard.fallEdgeByPlayer[eventPlayer] = nil
    if not cache or cache.armed_before_landing ~= true
        or type(cache.fall_edge_id) ~= "string" then
        return nil, "SYNC_FALLDOWN_ARMED_CACHE_MISSING"
    end
    local age = nowMs() - (tonumber(cache.last_seen_airborne_at_ms) or 0)
    if age < 0 or age > FALLDOWN_CACHE_MAX_AGE_MS then
        return nil, "SYNC_FALLDOWN_ARMED_CACHE_STALE"
    end
    return cache, "SYNC_FALLDOWN_ARMED_CACHE_READY"
end

local function functionIdentity(value)
    if type(value) ~= "function" then return "NOT_FUNCTION" end
    return tostring(value)
end

local function observePhoenixState(player, source)
    if not player or not Core.PhoenixTransaction
        or type(Core.PhoenixTransaction.GetState) ~= "function" then
        return "UNAVAILABLE"
    end
    local ok, state = pcall(Core.PhoenixTransaction.GetState, player)
    if not ok or type(state) ~= "string" then return "UNAVAILABLE" end
    Guard.lastKnownPhoenixState = state
    Guard.lastKnownStateAtMs = nowMs()
    Guard.lastKnownStateSource = tostring(source or "UNKNOWN")
    return state
end

local function noteDamageRoute(route, bridgeSeen)
    Guard.lastDamageRoute = tostring(route or "UNKNOWN")
    Guard.lastDamageRouteAtMs = nowMs()
    if bridgeSeen == true then Guard.lastBridgeSeenAtMs = nowMs() end
end

local function bridgeIdentityOk()
    local model = PlayerDamageModel
    return type(model) == "table"
        and type(model.BulletHit) == "function"
        and Guard.banditsWrapper ~= nil
        and model.BulletHit == Guard.banditsWrapper
end

local function describeArgument(value)
    local kind = type(value)
    if kind ~= "table" and kind ~= "userdata" then return kind end
    local capabilities = {}
    if isControlledPlayer(value) then
        capabilities[#capabilities + 1] = "CONTROLLED_PLAYER"
    end
    if looksLikeWeapon(value) then
        capabilities[#capabilities + 1] = "WEAPON"
    end
    if looksLikeCharacter(value) then
        capabilities[#capabilities + 1] = "CHARACTER"
    end
    if #capabilities == 0 then capabilities[1] = "OBJECT" end
    return kind .. ":" .. table.concat(capabilities, "+")
end

local function collectArguments(...)
    local count = select("#", ...)
    local values = {}
    for index = 1, count do
        values[index] = select(index, ...)
    end
    return values, count
end

local function normalizeWeaponArguments(eventName, ...)
    local values, count = collectArguments(...)
    local target, weapon, attacker, damage
    local targetIndex, weaponIndex, attackerIndex, damageIndex
    for index = 1, count do
        local value = values[index]
        if not target and isControlledPlayer(value) then
            target, targetIndex = value, index
        elseif not weapon and looksLikeWeapon(value) then
            weapon, weaponIndex = value, index
        elseif type(value) == "number" then
            damage, damageIndex = value, index
        end
    end
    for index = 1, count do
        local value = values[index]
        if value ~= target and value ~= weapon
            and looksLikeCharacter(value) then
            attacker, attackerIndex = value, index
            break
        end
    end
    local evidence = {
        count = count,
        target_index = targetIndex,
        weapon_index = weaponIndex,
        attacker_index = attackerIndex,
        damage_index = damageIndex,
        hard_coded_argument_order = false,
    }
    if not Guard.rawWeaponEventLogged then
        Guard.rawWeaponEventLogged = true
        local fields = {
            "[XNP PHOENIX WEAPON EVENT RAW]",
            "event=" .. tostring(eventName or "UNKNOWN"),
            "arg_count=" .. tostring(count),
        }
        for index = 1, count do
            fields[#fields + 1] = "arg_" .. tostring(index)
                .. "_type=" .. describeArgument(values[index])
        end
        fields[#fields + 1] = "controlled_player_arg_index="
            .. tostring(targetIndex or 0)
        fields[#fields + 1] = "weapon_arg_index="
            .. tostring(weaponIndex or 0)
        fields[#fields + 1] = "damage_arg_index="
            .. tostring(damageIndex or 0)
        fields[#fields + 1] = "object_dump=false"
        fields[#fields + 1] = "one_time=true"
        print(table.concat(fields, " "))
    end
    if not target then
        return nil, nil, nil, nil, evidence,
            "CONTROLLED_PLAYER_ARGUMENT_NOT_FOUND"
    end
    Guard.normalizedWeaponEventCount =
        Guard.normalizedWeaponEventCount + 1
    return attacker, target, weapon, damage, evidence, nil
end

local function logWeaponRoleGate(accepted, reason, evidence)
    local key = tostring(accepted == true) .. ":" .. tostring(reason)
    if Guard.weaponRoleGateLogKeys[key] then return end
    Guard.weaponRoleGateLogKeys[key] = true
    print("[XNP PHOENIX WEAPON ROLE GATE]"
        .. " accepted=" .. tostring(accepted == true)
        .. " reason=" .. tostring(reason)
        .. " attacker_index=" .. tostring(evidence.attacker_index or 0)
        .. " target_index=" .. tostring(evidence.target_index or 0)
        .. " weapon_index=" .. tostring(evidence.weapon_index or 0)
        .. " damage_index=" .. tostring(evidence.damage_index or 0)
        .. " controlled_player_role="
        .. tostring(evidence.controlledPlayerRole or "NONE")
        .. " victim_role_verified="
        .. tostring(evidence.victimRoleVerified == true)
        .. " phoenix_transaction_created="
        .. tostring(evidence.phoenixTransactionCreated == true)
        .. " throttled_once_per_result=true")
end

local function normalizeOnWeaponHitCharacterArguments(...)
    local values, count = collectArguments(...)
    local evidence = {
        count = count,
        attacker_index = 1,
        target_index = 2,
        weapon_index = 3,
        damage_index = 4,
        hard_coded_argument_order = true,
        victimRoleVerified = false,
        controlledPlayerRole = "NONE",
        phoenixTransactionCreated = false,
    }

    if not Guard.rawWeaponEventLogged then
        Guard.rawWeaponEventLogged = true
        local fields = {
            "[XNP PHOENIX WEAPON EVENT RAW]",
            "event=OnWeaponHitCharacter",
            "arg_count=" .. tostring(count),
        }
        for index = 1, count do
            fields[#fields + 1] = "arg_" .. tostring(index)
                .. "_type=" .. describeArgument(values[index])
        end
        fields[#fields + 1] = "verified_position_contract="
            .. "attacker,target,weapon,damage"
        fields[#fields + 1] = "object_dump=false"
        fields[#fields + 1] = "one_time=true"
        print(table.concat(fields, " "))
    end

    if count < 4 then
        return nil, nil, nil, nil, evidence,
            "AMBIGUOUS_WEAPON_EVENT_ROLE"
    end
    local attacker = values[1]
    local target = values[2]
    local weapon = values[3]
    local damage = values[4]
    if not looksLikeCharacter(attacker)
        or not looksLikeCharacter(target)
        or attacker == target
        or weapon == nil
        or looksLikeCharacter(weapon)
        or type(damage) ~= "number" then
        return nil, nil, nil, nil, evidence,
            "AMBIGUOUS_WEAPON_EVENT_ROLE"
    end
    if isControlledPlayer(attacker) then
        evidence.controlledPlayerRole = "ATTACKER"
        Guard.playerAttackerRejectedCount =
            Guard.playerAttackerRejectedCount + 1
        return nil, nil, nil, nil, evidence,
            "CONTROLLED_PLAYER_IS_ATTACKER"
    end
    if not isControlledPlayer(target) then
        return nil, nil, nil, nil, evidence,
            "CONTROLLED_PLAYER_NOT_VICTIM"
    end

    evidence.victimRoleVerified = true
    evidence.controlledPlayerRole = "TARGET"
    evidence.attackerRef = attacker
    evidence.targetRef = target
    Guard.normalizedWeaponEventCount =
        Guard.normalizedWeaponEventCount + 1
    Guard.playerTargetAcceptedCount =
        Guard.playerTargetAcceptedCount + 1
    return attacker, target, weapon, damage, evidence, nil
end

function Guard.OnWeaponHitCharacter(
    attacker, target, weapon, damage, roleEvidence)
    if type(roleEvidence) ~= "table"
        or roleEvidence.victimRoleVerified ~= true
        or roleEvidence.controlledPlayerRole ~= "TARGET"
        or roleEvidence.attackerRef ~= attacker
        or roleEvidence.targetRef ~= target
        or attacker == target then
        return false, "WEAPON_EVENT_VICTIM_ROLE_UNVERIFIED"
    end
    local valid, identityReason =
        Core.CanonicalPlayerIdentity.Validate(target, true)
    if not valid then
        return false, "IDENTITY_REJECTED:" .. tostring(identityReason)
    end
    if Core.PurplePhoenixInvulnerability.IsActive(target) then
        return Core.PurplePhoenixInvulnerability.ProtectDamage(
            target, "OnWeaponHitCharacter", nil)
    end
    local burstActive, burstTransactionId =
        Core.PhoenixTransaction.IsBurstGuardActive(target)
    if burstActive then
        print("[XNP PHOENIX BURST GUARD]"
            .. " transaction_id=" .. tostring(burstTransactionId)
            .. " event=OnWeaponHitCharacter"
            .. " suppressed_current_batch_callback=true")
        return true, "CURRENT_BATCH_BURST_GUARD_ACTIVE"
    end
    if Guard.handling then return false, "TRANSACTION_IN_PROGRESS" end
    captureDeathCandidate(target, "PRE_WEAPON_HIT")
    local sourceType = classifyWeapon(attacker, weapon)
    observePhoenixState(target, "OnWeaponHitCharacter")
    noteDamageRoute("OnWeaponHitCharacter:" .. tostring(sourceType), false)
    if sourceType == "PROJECTILE_FATAL_EDGE"
        and Core.PurplePhoenixConfig.Get()
            .rangedPredeathProtectionEnabled ~= true then
        return false, "RANGED_PREDEATH_PROTECTION_DISABLED_BY_SANDBOX"
    end

    local transactionId = newTransactionId(sourceType)
    Guard.weaponTransactionCreatedCount =
        Guard.weaponTransactionCreatedCount + 1
    Core.PhoenixTransaction.NoteDamageEvent(
        target, "OnWeaponHitCharacter:" .. sourceType,
        damage, transactionId)
    Guard.handling = true
    local triggered, result = Core.PhoenixTransaction.TryPredeathIntercept(
        target, {
            sourceEvent = "OnWeaponHitCharacter",
            sourceType = sourceType,
            anticipatedDamage = damage,
            damageScale = "PLAYER_HEALTH",
            preDamage = true,
            allowAvoidDamage = true,
            transactionId = transactionId,
            victimRoleVerified = true,
            controlledPlayerRole = "TARGET",
            attackerRef = attacker,
            targetRef = target,
        })
    Guard.handling = false
    if triggered == true then
        Guard.lastPredeathSeen = true
        Guard.lastPredeathAtMs = nowMs()
    end
    Guard.pendingWeaponTransaction = {
        player = target,
        transactionId = transactionId,
        atMs = nowMs(),
        triggered = triggered == true,
    }
    return triggered, result
end

function Guard.OnPlayerGetDamage(player, damageType, damage)
    if string.upper(tostring(damageType or "")) == "FALLDOWN" then
        Guard.synchronousFalldownSeenCount =
            Guard.synchronousFalldownSeenCount + 1
        local cache, cacheReason = takeFreshFallEdgeCache(player)
        if not cache then
            Guard.synchronousFalldownRejectedCount =
                Guard.synchronousFalldownRejectedCount + 1
            Guard.synchronousFalldownLastReason = cacheReason
            print("[XNP PHOENIX SYNCHRONOUS FALLDOWN] accepted=false"
                .. " reason=" .. tostring(cacheReason))
            return false, cacheReason
        end
        local deadOk, dead = invoke(player, "isDead")
        if not deadOk or dead ~= true then
            Guard.synchronousFalldownRejectedCount =
                Guard.synchronousFalldownRejectedCount + 1
            Guard.synchronousFalldownLastReason =
                "SYNC_FALLDOWN_REQUIRES_DEAD_EVENT_PLAYER"
            return false, Guard.synchronousFalldownLastReason
        end
        Guard.handling = true
        local triggered, result =
            Core.PhoenixTransaction.TrySynchronousFallDownRevival(
                player, cache, damage)
        Guard.handling = false
        Guard.synchronousFalldownLastReason = tostring(result)
        if triggered == true then
            Guard.synchronousFalldownAcceptedCount =
                Guard.synchronousFalldownAcceptedCount + 1
            Guard.lastPredeathSeen = true
            Guard.lastPredeathAtMs = nowMs()
            return true, result
        end
        Guard.synchronousFalldownRejectedCount =
            Guard.synchronousFalldownRejectedCount + 1
        return false, result
    end
    local valid, identityReason =
        Core.CanonicalPlayerIdentity.Validate(player, true)
    if not valid then
        return false, "IDENTITY_REJECTED:" .. tostring(identityReason)
    end
    if Core.PurplePhoenixInvulnerability.IsActive(player) then
        return Core.PurplePhoenixInvulnerability.ProtectDamage(
            player, "OnPlayerGetDamage:" .. tostring(damageType), nil)
    end
    captureDeathCandidate(player, "DAMAGE_NOTIFICATION")
    local sourceType = classifyDamageType(damageType)
    observePhoenixState(player, "OnPlayerGetDamage")
    noteDamageRoute("OnPlayerGetDamage:" .. tostring(sourceType), false)
    local pending = Guard.pendingWeaponTransaction
    local pendingTransactionId = pending and pending.player == player
        and nowMs() - pending.atMs <= 1000
        and pending.transactionId or nil
    Core.PhoenixTransaction.NoteDamageEvent(
        player, "OnPlayerGetDamage:" .. sourceType,
        damage, pendingTransactionId)
    if pending and pending.player == player
        and nowMs() - pending.atMs <= 1000 then
        Guard.pendingWeaponTransaction = nil
        if pending.triggered then
            return false, "TRANSACTION_ALREADY_CONSUMED"
        end
    end
    return Core.PhoenixTransaction.TryPredeathIntercept(player, {
        sourceEvent = "OnPlayerGetDamage",
        sourceType = sourceType,
        anticipatedDamage = damage,
        preDamage = false,
        transactionId = newTransactionId(sourceType),
    })
end

local function bodyHealth(player)
    local bodyOk, body = invoke(player, "getBodyDamage")
    local healthOk, health = invoke(bodyOk and body or nil,
        "getOverallBodyHealth")
    if not healthOk or tonumber(health) == nil then return nil end
    health = tonumber(health)
    return health > 1 and health / 100 or health
end

local function callOriginal(original, values, count)
    return original(unpack(values, 1, count))
end

local function callOriginalOnce(original, values, count, callState)
    if callState then callState.originalAttempted = true end
    return callOriginal(original, values, count)
end

local function currentBanditsRandom()
    if type(ZombRand) ~= "function" then
        return nil, "ZOMBRAND_UNAVAILABLE"
    end
    return ZombRand, "ZOMBRAND_READY"
end

local function canReplayBanditsRandom(random)
    local ok, restored = pcall(function()
        ZombRand = random
        return ZombRand == random
    end)
    return ok and restored == true, ok and "RANDOM_REPLAY_READY"
        or "RANDOM_REPLAY_GLOBAL_UNAVAILABLE"
end

local function buildBandits2BulletPlan(target, random)
    if not target or not random or type(BodyPartType) ~= "table" then
        return nil, "BANDITS2_PLAN_INPUT_UNAVAILABLE"
    end
    local bodyOk, body = invoke(target, "getBodyDamage")
    if not bodyOk or not body then return nil, "BODY_DAMAGE_UNAVAILABLE" end

    -- This table and its pairs traversal intentionally match the installed
    -- Bandits2 42.18 BulletHit implementation.
    local bodyPartTypes = {
        Foot_R = {prob = 1, dmg = 5},
        Foot_L = {prob = 1, dmg = 5},
        LowerLeg_R = {prob = 4, dmg = 5},
        LowerLeg_L = {prob = 4, dmg = 5},
        UpperLeg_R = {prob = 6, dmg = 5},
        UpperLeg_L = {prob = 6, dmg = 5},
        Groin = {prob = 7, dmg = 10},
        Neck = {prob = 1, dmg = 10},
        Head = {prob = 2, dmg = 75},
        Torso_Lower = {prob = 18, dmg = 10},
        Torso_Upper = {prob = 28, dmg = 10},
        UpperArm_R = {prob = 5, dmg = 5},
        UpperArm_L = {prob = 5, dmg = 5},
        ForeArm_R = {prob = 4, dmg = 5},
        ForeArm_L = {prob = 4, dmg = 5},
        Hand_R = {prob = 2, dmg = 5},
        Hand_L = {prob = 2, dmg = 5},
    }
    local roll = random(100)
    local cumulative, hitPart, hitDmg = 0, nil, nil
    for part, data in pairs(bodyPartTypes) do
        cumulative = cumulative + data.prob
        if roll <= cumulative then
            hitPart, hitDmg = part, data.dmg
            break
        end
    end
    local hitBodyPart = hitPart and BodyPartType[hitPart] or nil
    if not hitPart or not hitBodyPart or tonumber(hitDmg) == nil then
        return nil, "BANDITS2_HIT_PART_UNRESOLVED"
    end

    local superficial = random(100)
    local plan = {
        source = "BANDITS2_42_18_BULLETHIT_SHARED_RANDOM_REPLAY",
        hit_part = hitPart,
        hit_damage = tonumber(hitDmg),
        random_draws = {
            { maximum = 100, value = roll },
            { maximum = 100, value = superficial },
        },
    }
    if superficial == 1 then
        plan.health_drop = 0
        plan.outcome = "SUPERFICIAL_WOUND"
        return plan, "BANDITS2_PLAN_READY"
    end

    local indexOk, bodyPartIndex = pcall(BodyPartType.ToIndex, hitBodyPart)
    local defenseOk, defense = invoke(target, "getBodyPartClothingDefense",
        indexOk and bodyPartIndex or nil, false, true)
    if not indexOk or not defenseOk or tonumber(defense) == nil then
        return nil, "BANDITS2_BULLET_DEFENSE_UNAVAILABLE"
    end
    local armorRoll = random(101)
    plan.random_draws[#plan.random_draws + 1] = {
        maximum = 101, value = armorRoll,
    }
    plan.defense = tonumber(defense)
    plan.armor_roll = armorRoll
    if armorRoll < plan.defense then
        plan.health_drop = 0
        plan.outcome = "CLOTHING_DEFENDED"
    else
        plan.health_drop = plan.hit_damage
        plan.outcome = "HEALTH_DROP"
    end
    return plan, "BANDITS2_PLAN_READY"
end

local function callOriginalWithRandomReplay(original, values, count, plan, callState)
    local originalRandom, randomReason = currentBanditsRandom()
    if not originalRandom then return false, randomReason end
    local replayReady, replayReason = canReplayBanditsRandom(originalRandom)
    if not replayReady then return false, replayReason end
    local drawIndex = 0
    local replay = function(maximum)
        drawIndex = drawIndex + 1
        local draw = plan.random_draws and plan.random_draws[drawIndex] or nil
        if draw and tonumber(draw.maximum) == tonumber(maximum) then
            return draw.value
        end
        return originalRandom(maximum)
    end
    local installed = false
    local installOk = pcall(function()
        ZombRand = replay
        installed = ZombRand == replay
    end)
    if not installOk or not installed then
        pcall(function() ZombRand = originalRandom end)
        return false, "RANDOM_REPLAY_INSTALL_FAILED"
    end
    if callState then callState.originalAttempted = true end
    local called, callResult = pcall(callOriginal, original, values, count)
    local restored, restoredValue = pcall(function()
        ZombRand = originalRandom
        return ZombRand == originalRandom
    end)
    if not restored or restoredValue ~= true then
        return false, "RANDOM_REPLAY_RESTORE_FAILED"
    end
    if not called then return false, "ORIGINAL_BULLETHIT_EXCEPTION:" .. tostring(callResult) end
    Guard.banditsExactReplayCount = Guard.banditsExactReplayCount + 1
    return true, "ORIGINAL_BULLETHIT_CALLED_ONCE"
end

local function describeProjectileItem(item)
    local ok, fullType = invoke(item, "getFullType")
    if ok and fullType and tostring(fullType) ~= "" then return tostring(fullType) end
    return item and type(item) or "UNAVAILABLE"
end

local function describeShooterIdentity(shooter)
    for _, method in ipairs({ "getUsername", "getDisplayName", "getForename" }) do
        local ok, value = invoke(shooter, method)
        if ok and value and tostring(value) ~= "" then return tostring(value) end
    end
    local ok, onlineId = invoke(shooter, "getOnlineID")
    if ok and onlineId ~= nil then return "online_id:" .. tostring(onlineId) end
    return shooter and type(shooter) or "UNAVAILABLE"
end

local function logDisabledCalibration(target, plan, healthBefore, shooter, item)
    local healthAfter = bodyHealth(target)
    print("[XNP PHOENIX PROJECTILE CALIBRATION]"
        .. " weapon_full_type=" .. describeProjectileItem(item)
        .. " shooter_identity=" .. describeShooterIdentity(shooter)
        .. " health_before=" .. tostring(healthBefore)
        .. " predicted_health=" .. tostring(math.max(0,
            (tonumber(healthBefore) or 0) - (tonumber(plan.health_drop) or 0) / 100))
        .. " predicted_loss=" .. tostring((tonumber(plan.health_drop) or 0) / 100)
        .. " prediction_source=" .. tostring(plan.source)
        .. " original_call_count=1"
        .. " health_after=" .. tostring(healthAfter)
        .. " actual_loss=DEFERRED_RUNTIME_READBACK"
        .. " prediction_error=NOT_VERIFIABLE_BY_IMMEDIATE_CLIENT_READBACK")
end

local function handleBanditsBulletHit(original, values, count, callState)
    local _, target, _, _, evidence = normalizeWeaponArguments(
        "Bandits2.PlayerDamageModel.BulletHit", unpack(values, 1, count))
    if target then
        observePhoenixState(target, "Bandits2.PlayerDamageModel.BulletHit")
        noteDamageRoute("Bandits2.PlayerDamageModel.BulletHit", true)
        if Core.PurplePhoenixInvulnerability.IsActive(target) then
            Guard.banditsBridgeProtectedCount = Guard.banditsBridgeProtectedCount + 1
            Core.PurplePhoenixInvulnerability.ProtectDamage(
                target, "BANDITS2_BULLET_HIT_ACTIVE_WINDOW", nil)
            logBanditsActiveWindow(target, evidence)
            return nil
        end
    end
    Guard.banditsUpstreamTelemetryCount = Guard.banditsUpstreamTelemetryCount + 1
    print("[XNP PHOENIX BANDITS2 BRIDGE] upstream_telemetry=true"
        .. " authoritative_gate_required=true"
        .. " original_bullet_function_called=true")
    return callOriginalOnce(original, values, count, callState)
end

function Guard.TryInstallBandits2Bridge(source)
    Guard.banditsBridgeVerifyCount = Guard.banditsBridgeVerifyCount + 1
    local model = PlayerDamageModel
    if type(model) ~= "table"
        or type(model.BulletHit) ~= "function" then
        return false, "PLAYER_DAMAGE_MODEL_NOT_LOADED"
    end
    if Guard.banditsWrapper
        and model.BulletHit == Guard.banditsWrapper then
        Guard.banditsBridgeInstalled = true
        Guard.banditsBridgeIdentity = functionIdentity(model.BulletHit)
        Guard.banditsBridgeLastVerifiedAtMs = nowMs()
        return true, "ALREADY_INSTALLED"
    end

    local replaced = Guard.banditsBridgeInstalled == true
    Guard.banditsBridgeInstallAttempts =
        Guard.banditsBridgeInstallAttempts + 1
    if replaced then
        Guard.banditsBridgeReplacementCount =
            Guard.banditsBridgeReplacementCount + 1
    end
    local original = model.BulletHit
    Guard.banditsOriginalBulletHit = original
    Guard.banditsOriginalIdentity = functionIdentity(original)
    Guard.banditsWrapper = function(...)
        local values, count = collectArguments(...)
        local callState = { originalAttempted = false }
        local ok, a, b, c, d = pcall(
            handleBanditsBulletHit, original, values, count, callState)
        if ok then return a, b, c, d end
        print("[XNP PHOENIX BANDITS2 BRIDGE] fail_closed=true"
            .. " reason=" .. tostring(a)
            .. " original_bullet_function_called="
            .. tostring(callState.originalAttempted == true))
        if callState.originalAttempted then return nil end
        return callOriginalOnce(original, values, count, callState)
    end
    model.BulletHit = Guard.banditsWrapper
    if model.BulletHit ~= Guard.banditsWrapper then
        return false, "BANDITS_BRIDGE_ASSIGNMENT_REJECTED"
    end
    Guard.banditsBridgeInstalled = true
    Guard.banditsBridgeIdentity = functionIdentity(model.BulletHit)
    Guard.banditsBridgeLastInstallSource = tostring(source or "UNKNOWN")
    Guard.banditsBridgeLastVerifiedAtMs = nowMs()
    if replaced then
        Guard.banditsBridgeRebindCount = Guard.banditsBridgeRebindCount + 1
    end
    print("[XNP PHOENIX BANDITS2 BRIDGE] installed=true"
        .. " rebind=" .. tostring(replaced)
        .. " install_source=" .. tostring(Guard.banditsBridgeLastInstallSource)
        .. " original_identity=" .. tostring(Guard.banditsOriginalIdentity)
        .. " wrapper_identity=" .. tostring(Guard.banditsBridgeIdentity)
        .. " source=Bandits2.PlayerDamageModel.BulletHit"
        .. " verified_local_signature=shooter,item,player"
        .. " runtime_normalizer=CAPABILITY_BASED"
        .. " bandits_files_modified=0")
    return true, "BANDITS2_BRIDGE_INSTALLED"
end

function Guard.Update(player)
    if player then
        updateFallEdgeCache(player)
        observePhoenixState(player, "PLAYER_UPDATE")
        if verboseReleaseDiagnostics() ~= true then
            summarizeBanditsWindowIfEnded(player)
        end
    end
    return Guard.TryInstallBandits2Bridge("PLAYER_UPDATE")
end

function Guard.CancelForDeath(player, reason)
    local now = nowMs()
    local stateAge = Guard.lastKnownStateAtMs > 0
        and math.max(0, now - Guard.lastKnownStateAtMs) or -1
    local routeAge = Guard.lastDamageRouteAtMs > 0
        and math.max(0, now - Guard.lastDamageRouteAtMs) or -1
    local bridgeAge = Guard.lastBridgeSeenAtMs > 0
        and math.max(0, now - Guard.lastBridgeSeenAtMs) or -1
    local predeathAge = Guard.lastPredeathAtMs > 0
        and math.max(0, now - Guard.lastPredeathAtMs) or -1
    local predeathSeen = predeathAge >= 0 and predeathAge <= 500
    local guardMiss = Guard.lastKnownPhoenixState
        == "READY_ENABLED_BLUE"
        and stateAge >= 0 and stateAge <= 500
        and predeathSeen ~= true
    print("[XNP PHOENIX FATAL ROUTE AUDIT]"
        .. " state_before=" .. tostring(Guard.lastKnownPhoenixState)
        .. " state_age_ms=" .. tostring(stateAge)
        .. " last_damage_route=" .. tostring(Guard.lastDamageRoute)
        .. " last_damage_route_age_ms=" .. tostring(routeAge)
        .. " last_bridge_seen_age_ms=" .. tostring(bridgeAge)
        .. " bridge_wrapper_identity_ok="
        .. tostring(bridgeIdentityOk())
        .. " predeath_seen=" .. tostring(predeathSeen)
        .. " predeath_seen_age_ms=" .. tostring(predeathAge)
        .. " actual_death=true"
        .. " fatal_guard_miss=" .. tostring(guardMiss))
    Guard.handling = false
    Guard.pendingWeaponTransaction = nil
    if player then
        return Core.PhoenixTransaction.OnDeath(
            player, reason or "PLAYER_DEATH")
    end
    return true, "NO_PLAYER"
end

local function addEvent(name, callback)
    local event = Events and Events[name] or nil
    if not event or type(event.Add) ~= "function" then
        print("[XNP PHOENIX SURVIVAL GUARD] event_missing="
            .. tostring(name))
        return false
    end
    event.Add(callback)
    Guard.eventNames[#Guard.eventNames + 1] = name
    return true
end

function Guard.OnWeaponHitCharacterEvent(...)
    local attacker, target, weapon, damage, evidence, normalizeReason =
        normalizeOnWeaponHitCharacterArguments(...)
    if not target then
        Guard.rejectedWeaponEventCount =
            Guard.rejectedWeaponEventCount + 1
        logWeaponRoleGate(false, normalizeReason, evidence)
        return false, normalizeReason
    end
    logWeaponRoleGate(true, "CONTROLLED_PLAYER_IS_TARGET", evidence)
    local ok, triggered, result = pcall(
        Guard.OnWeaponHitCharacter,
        attacker, target, weapon, damage, evidence)
    Guard.handling = false
    if not ok then
        print("[XNP PHOENIX SURVIVAL FAIL CLOSED]"
            .. " reason=WEAPON_EVENT_EXCEPTION detail="
            .. tostring(triggered))
        return false, "INTERNAL_EXCEPTION"
    end
    return triggered, result
end

function Guard.OnPlayerGetDamageEvent(player, damageType, damage)
    local ok, triggered, result = pcall(
        Guard.OnPlayerGetDamage, player, damageType, damage)
    Guard.handling = false
    if not ok then
        print("[XNP PHOENIX SURVIVAL FAIL CLOSED]"
            .. " reason=DAMAGE_EVENT_EXCEPTION detail="
            .. tostring(triggered))
        return false, "INTERNAL_EXCEPTION"
    end
    return triggered, result
end

function Guard.RegisterEvents()
    if Guard.registered then return true, "ALREADY_REGISTERED" end
    local weaponAdded = addEvent(
        "OnWeaponHitCharacter", Guard.OnWeaponHitCharacterEvent)
    local damageAdded = addEvent(
        "OnPlayerGetDamage", Guard.OnPlayerGetDamageEvent)
    Guard.TryInstallBandits2Bridge("REGISTER_EVENTS")
    Guard.registered = weaponAdded and damageAdded
    print("[XNP PHOENIX SURVIVAL GUARD] candidate_events="
        .. table.concat(Guard.eventNames, ",")
        .. " predeath_order=SELECTIVELY_PORTED_FROM_0.5.60.7.6"
        .. " proven_ranged_source=0.5.60.7.6"
        .. " predeath_intercept_reachable="
        .. tostring(weaponAdded == true)
        .. " postdamage_final_success_allowed=false"
        .. " invulnerability=true"
        .. " central_entrypoint=1"
        .. " hard_coded_argument_order=true")
    return Guard.registered, Guard.registered
        and "PHOENIX_DAMAGE_EVENTS_REGISTERED"
        or "PHOENIX_DAMAGE_EVENT_REGISTRATION_INCOMPLETE"
end

function Guard.GetAuditSnapshot()
    return {
        registered = Guard.registered,
        predeath_intercept_reachable =
            Guard.registered and #Guard.eventNames >= 1,
        candidate_events = table.concat(Guard.eventNames, ","),
        postdamage_final_success_allowed = false,
        transient_current_hit_neutralizer = true,
        burst_guard_max_ms = 250,
        burst_guard_max_frames = 2,
        same_batch_only = true,
        persistent_invulnerability = true,
        raw_weapon_event_logged = Guard.rawWeaponEventLogged,
        normalized_weapon_event_count =
            Guard.normalizedWeaponEventCount,
        rejected_weapon_event_count =
            Guard.rejectedWeaponEventCount,
        player_attacker_rejected_count =
            Guard.playerAttackerRejectedCount,
        player_target_accepted_count =
            Guard.playerTargetAcceptedCount,
        weapon_transaction_created_count =
            Guard.weaponTransactionCreatedCount,
        pending_weapon_transaction =
            Guard.pendingWeaponTransaction ~= nil,
        hard_coded_argument_order =
            Guard.hardCodedArgumentOrder,
        bandits_bridge_installed =
            Guard.banditsBridgeInstalled,
        bandits_bridge_install_attempts =
            Guard.banditsBridgeInstallAttempts,
        bandits_bridge_verify_count = Guard.banditsBridgeVerifyCount,
        bandits_bridge_rebind_count = Guard.banditsBridgeRebindCount,
        bandits_bridge_replacement_count = Guard.banditsBridgeReplacementCount,
        bandits_bridge_identity_ok = bridgeIdentityOk(),
        bandits_bridge_wrapper_identity = Guard.banditsBridgeIdentity,
        bandits_bridge_original_identity = Guard.banditsOriginalIdentity,
        bandits_bridge_last_install_source = Guard.banditsBridgeLastInstallSource,
        bandits_bridge_last_verified_at_ms = Guard.banditsBridgeLastVerifiedAtMs,
        bandits_bridge_intercept_count =
            Guard.banditsBridgeInterceptCount,
        bandits_bridge_protected_count =
            Guard.banditsBridgeProtectedCount,
        bandits_upstream_telemetry_count = Guard.banditsUpstreamTelemetryCount,
        bandits_exact_plan_count = Guard.banditsExactPlanCount,
        bandits_exact_replay_count = Guard.banditsExactReplayCount,
        bandits_exact_unavailable_count = Guard.banditsExactUnavailableCount,
        bandits_prediction_source = "UPSTREAM_TELEMETRY_ONLY",
        bandits2_bullethit_source_sha256 = BANDITS2_BULLETHIT_SOURCE_SHA256,
        bandits_files_modified = 0,
        last_known_phoenix_state = Guard.lastKnownPhoenixState,
        last_known_state_at_ms = Guard.lastKnownStateAtMs,
        last_known_state_source = Guard.lastKnownStateSource,
        last_damage_route = Guard.lastDamageRoute,
        last_damage_route_at_ms = Guard.lastDamageRouteAtMs,
        last_bridge_seen_at_ms = Guard.lastBridgeSeenAtMs,
        predeath_seen = Guard.lastPredeathSeen,
        last_predeath_at_ms = Guard.lastPredeathAtMs,
        synchronous_falldown_cache_max_age_ms = FALLDOWN_CACHE_MAX_AGE_MS,
        synchronous_falldown_seen_count = Guard.synchronousFalldownSeenCount,
        synchronous_falldown_accepted_count =
            Guard.synchronousFalldownAcceptedCount,
        synchronous_falldown_rejected_count =
            Guard.synchronousFalldownRejectedCount,
        synchronous_falldown_last_reason =
            Guard.synchronousFalldownLastReason,
    }
end

Core.PurplePhoenixDamageGuard = Guard
return Guard
