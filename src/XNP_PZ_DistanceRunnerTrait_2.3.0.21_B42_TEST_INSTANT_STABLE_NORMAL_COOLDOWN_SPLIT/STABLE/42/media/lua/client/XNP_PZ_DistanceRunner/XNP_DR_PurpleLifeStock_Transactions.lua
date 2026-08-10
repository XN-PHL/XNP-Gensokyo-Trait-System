require "TimedActions/ISTimedActionQueue"
require "XNP_PZ_DistanceRunner/XNP_DR_CanonicalPlayerIdentity"
require "XNP_PZ_DistanceRunner/XNP_DR_PurplePhoenixTrait"
require "XNP_PZ_DistanceRunner/XNP_DR_PurplePhoenixState"
require "XNP_PZ_DistanceRunner/XNP_DR_Audio"
require "XNP_PZ_DistanceRunner/XNP_DR_PurpleLifeStock_Constants"
require "XNP_PZ_DistanceRunner/XNP_DR_PurpleLifeStock_Codec"
require "XNP_PZ_DistanceRunner/XNP_DR_PurpleLifeStock_Registry"
require "XNP_PZ_DistanceRunner/XNP_DR_PurpleLifeStock_Snapshot"
require "XNP_PZ_DistanceRunner/XNP_DR_PurpleInheritanceRecords"
require "XNP_PZ_DistanceRunner/XNP_DR_PurpleLifeStock_Items"
require "XNP_PZ_DistanceRunner/XNP_DR_PurpleLifeStock_Sound"
require "XNP_PZ_DistanceRunner/XNP_DR_PurpleLifeStockCraftAction"
require "XNP_PZ_DistanceRunner/XNP_DR_PurpleLifeStockRestoreAction"
require "XNP_PZ_DistanceRunner/XNP_DR_PurpleLifeStockRepair"
require "XNP_PZ_DistanceRunner/XNP_DR_PurpleToggleRepairTransaction"

local Core = XNP_PZ_DistanceRunner
local Constants = Core.PurpleLifeStockConstants
local Codec = Core.PurpleLifeStockCodec
local Registry = Core.PurpleLifeStockRegistry
local Snapshot = Core.PurpleLifeStockSnapshot
local Records = Core.PurpleInheritanceRecords
local Items = Core.PurpleLifeStockItems
local Sound = Core.PurpleLifeStockSound

local Transactions = {
    activeRecord = false,
    activeRestore = false,
    queuedCraftAction = nil,
    queuedRestoreAction = nil,
    recordSubsystemBlocked = false,
    recordSubsystemError = nil,
    manualRecordPass = false,
    autoRecordPass = false,
    initialRecordPass = false,
    restorePass = false,
    restoreRollbackPass = false,
    restoreFailureItemPreserved = false,
    recordRollbackPass = false,
    inventoryDuplicationCount = 0,
    craftActionQueueCount = 0,
    restoreActionQueueCount = 0,
    exactItemRemovedCount = 0,
    consumedTokenCount = 0,
    toggleSerial = 0,
    toggleTransactionCount = 0,
    faultInjectionStage = nil,
    rollbackIntegrityFailureCount = 0,
    perkTransactionPlans = {},
    perkTransactionAlreadyAppliedCount = 0,
    starterFailureLatches = {},
    starterFailureLatchCount = 0,
    restorePerf = {},
}

local function invoke(object, method, ...)
    if not object or type(object[method]) ~= "function" then return false, nil end
    local args = { ... }
    return pcall(function() return object[method](object, unpack(args)) end)
end

local function timestampMs()
    if type(getTimestampMs) == "function" then
        local ok, value = pcall(getTimestampMs)
        if ok and tonumber(value) then return tonumber(value) end
    end
    return math.floor((os.clock() or 0) * 1000)
end

local function identityGeneration()
    local identity = Core.CanonicalPlayerIdentity
    if not identity or type(identity.GetAuditSnapshot) ~= "function" then
        return nil, nil
    end
    local snapshot = identity.GetAuditSnapshot() or {}
    return snapshot.binding_generation, snapshot.character_generation
end

local function sandboxNumber(name, fallback, minimum, maximum)
    local value = Core.SandboxTuning and Core.SandboxTuning.GetNumber
        and Core.SandboxTuning.GetNumber(name, fallback) or fallback
    value = tonumber(value) or fallback
    if minimum and value < minimum then value = minimum end
    if maximum and value > maximum then value = maximum end
    return value
end

local function sandboxBoolean(name, fallback)
    if Core.SandboxTuning and Core.SandboxTuning.GetBoolean then
        return Core.SandboxTuning.GetBoolean(name, fallback) == true
    end
    return fallback == true
end

local function controlledLivingPlayer(player)
    if not player then return false, "PLAYER_MISSING" end
    if not Core.CanonicalPlayerIdentity
        or Core.CanonicalPlayerIdentity.Validate(player, true) ~= true then
        return false, "CONTROLLED_PLAYER_IDENTITY_REJECTED"
    end
    local okDead, dead = invoke(player, "isDead")
    if okDead and dead == true then return false, "PLAYER_DEAD" end
    return true, "CONTROLLED_LIVING_PLAYER"
end

local function hasPurpleTrait(player)
    return Core.PurplePhoenixTrait
        and Core.PurplePhoenixTrait.PlayerHasTrait(player) == true
end

local function safeText(key, fallback)
    if type(getText) == "function" then
        local ok, value = pcall(getText, key)
        if ok and value and value ~= key then return tostring(value) end
    end
    return fallback
end

local function notifyPlayer(player, key, fallback)
    local text = safeText(key, fallback)
    if player and type(player.setHaloNote) == "function" then
        pcall(function() player:setHaloNote(text, 190, 120, 255, 240) end)
    end
    return text
end

local function statRange(stat)
    local okMin, minimum = invoke(stat, "getMinimumValue")
    local okMax, maximum = invoke(stat, "getMaximumValue")
    minimum = okMin and tonumber(minimum) or 0
    maximum = okMax and tonumber(maximum) or 1
    if maximum <= minimum then return 0, 1 end
    return minimum, maximum
end

local function statRead(stats, stat)
    local ok, value = invoke(stats, "get", stat)
    return ok and tonumber(value) or nil
end

local function statWrite(stats, stat, value)
    local minimum, maximum = statRange(stat)
    value = math.max(minimum, math.min(tonumber(value) or minimum, maximum))
    local ok = invoke(stats, "set", stat, value)
    if not ok then return false, nil end
    return true, statRead(stats, stat)
end

local function statId(stat, fallback)
    local ok, value = invoke(stat, "getId")
    if ok and value ~= nil and tostring(value) ~= "" then return tostring(value) end
    return tostring(fallback or "UNKNOWN")
end

local function pointsDelta(stat, points)
    local minimum, maximum = statRange(stat)
    return (maximum - minimum) * ((tonumber(points) or 0) / 100)
end

local function closeEnough(stat, actual, expected)
    if actual == nil or expected == nil then return false end
    local minimum, maximum = statRange(stat)
    return math.abs(actual - expected)
        <= math.max(0.0001, (maximum - minimum) * 0.00001)
end

local function captureCosts(player)
    if not CharacterStat then return nil, "CHARACTER_STAT_API_UNAVAILABLE" end
    local okStats, stats = invoke(player, "getStats")
    if not okStats or not stats then return nil, "PLAYER_STATS_UNAVAILABLE" end
    local fields = {
        boredom = CharacterStat.BOREDOM,
        unhappiness = CharacterStat.UNHAPPINESS,
        endurance = CharacterStat.ENDURANCE,
        hunger = CharacterStat.HUNGER,
    }
    local before = {}
    for name, stat in pairs(fields) do
        before[name] = statRead(stats, stat)
        if before[name] == nil then return nil, "COST_READ_FAILED:" .. name end
    end
    local boredomPoints = sandboxNumber("PurpleBackupBoredomIncreasePoints",
        Constants.RECORD_BOREDOM_POINTS_DEFAULT, 0, 100)
    local unhappinessPoints = sandboxNumber("PurpleBackupUnhappinessDecreasePoints",
        Constants.RECORD_UNHAPPINESS_POINTS_DEFAULT, 0, 100)
    local endurancePoints = sandboxNumber("PurpleBackupEnduranceCostPoints",
        Constants.RECORD_ENDURANCE_POINTS_DEFAULT, 0, 100)
    local hungerPoints = sandboxNumber("PurpleBackupHungerIncreasePoints",
        Constants.RECORD_HUNGER_POINTS_DEFAULT, 0, 100)
    local targets = {
        boredom = before.boredom + pointsDelta(fields.boredom, boredomPoints),
        unhappiness = before.unhappiness
            - pointsDelta(fields.unhappiness, unhappinessPoints),
        endurance = before.endurance
            - pointsDelta(fields.endurance, endurancePoints),
        hunger = before.hunger + pointsDelta(fields.hunger, hungerPoints),
    }
    for name, stat in pairs(fields) do
        local minimum, maximum = statRange(stat)
        targets[name] = math.max(minimum, math.min(targets[name], maximum))
    end
    return {
        stats = stats,
        fields = fields,
        before = before,
        targets = targets,
        points = {
            boredom_increase = boredomPoints,
            unhappiness_decrease = unhappinessPoints,
            endurance_cost = endurancePoints,
            hunger_increase = hungerPoints,
        },
    }, "COST_SNAPSHOT_READY"
end

local function applyCosts(cost)
    cost.after = {}
    for _, name in ipairs({ "boredom", "unhappiness", "endurance", "hunger" }) do
        local written, readback = statWrite(
            cost.stats, cost.fields[name], cost.targets[name])
        cost.after[name] = readback
        if not written or not closeEnough(
            cost.fields[name], readback, cost.targets[name]) then
            return false, "COST_WRITE_READBACK_FAILED:" .. name
        end
    end
    return true, "COSTS_APPLIED"
end

local function restoreCosts(cost)
    if not cost then return true, "NO_COSTS_TO_RESTORE" end
    local complete, failures = true, {}
    for _, name in ipairs({ "boredom", "unhappiness", "endurance", "hunger" }) do
        local written, readback = statWrite(
            cost.stats, cost.fields[name], cost.before[name])
        if not written or not closeEnough(
            cost.fields[name], readback, cost.before[name]) then
            complete = false
            failures[#failures + 1] = name
        end
    end
    return complete, complete and "COSTS_RESTORED"
        or "COST_ROLLBACK_FAILED:" .. table.concat(failures, ",")
end

local function logCosts(source, cost)
    print("[XNP PURPLE BACKUP COST] source=" .. source
        .. " boredom_increase_points=" .. tostring(cost.points.boredom_increase)
        .. " unhappiness_decrease_points=" .. tostring(cost.points.unhappiness_decrease)
        .. " endurance_cost_points=" .. tostring(cost.points.endurance_cost)
        .. " hunger_increase_points=" .. tostring(cost.points.hunger_increase))
    local directions = {
        boredom = "INCREASE",
        unhappiness = "DECREASE",
        endurance = "DECREASE",
        hunger = "INCREASE",
    }
    for _, name in ipairs({ "boredom", "unhappiness", "endurance", "hunger" }) do
        print("[XNP PURPLE BACKUP COST STAT] source=" .. source
            .. " stat_id=" .. statId(cost.fields[name], name)
            .. " before=" .. tostring(cost.before[name])
            .. " target=" .. tostring(cost.targets[name])
            .. " after=" .. tostring(cost.after[name])
            .. " direction=" .. directions[name]
            .. " readback_pass="
            .. tostring(closeEnough(
                cost.fields[name], cost.after[name], cost.targets[name])))
    end
end

local function removeCreatedItem(item)
    if not item then return true end
    local okContainer, container = invoke(item, "getContainer")
    if not okContainer or not container then return true end
    return Items.RemoveExact(container, item) == true
end

local function rollbackRecord(lineage, savedRegistry, cost, newItem)
    local itemRemoved = removeCreatedItem(newItem)
    local registryRestored = Registry.RestoreLineageState(
        lineage, savedRegistry) == true
    local costsRestored = restoreCosts(cost) == true
    local complete = itemRemoved and registryRestored and costsRestored
    Transactions.recordRollbackPass = complete
    if not complete then
        Transactions.recordSubsystemBlocked = true
        Transactions.recordSubsystemError = "RECORD_ROLLBACK_INCOMPLETE"
    end
    return complete, complete and "RECORD_ROLLBACK_COMPLETE"
        or "RECORD_ROLLBACK_INCOMPLETE"
end

local function createUniqueRecordItem(player, snapshot, source, issuedSource,
        targetContainer, commitSnapshot)
    local lineage, ownerKey = Registry.GetLineage(player, true)
    if not lineage or lineage ~= snapshot.lineage_id then
        return nil, "ATOMIC_RECORD_LINEAGE_MISMATCH"
    end
    local savedRegistry, savedReason = Registry.CaptureLineageState(lineage)
    if not savedRegistry then return nil, savedReason end

    -- PREPARE: no record, token, capability, or visible inventory item exists.
    local token, tokenReason = Registry.PrepareToken(
        lineage, snapshot, issuedSource)
    if not token then return nil, tokenReason end
    local record, recordReason = Records.PrepareFromSnapshot(player, snapshot,
        source, token.token_id)
    if not record then return nil, recordReason end
    token.storage_id = record.storage_id
    local item, itemReason = Items.CreateBackupForRecord(
        player, token, record, targetContainer)
    if not item then return nil, itemReason end

    local recordCommitted = false
    local function rollbackPrecommit(reason)
        removeCreatedItem(item)
        if recordCommitted then Records.DiscardUnbound(record) end
        Registry.RestoreLineageState(lineage, savedRegistry)
        print("[XNP PURPLE RECORD ATOMIC] result=ROLLBACK_PRECOMMIT"
            .. " reason=" .. tostring(reason)
            .. " record_registry_write=0 token_write=0 capability_write=0"
            .. " inventory_invalid_item=0")
        return nil, reason
    end

    -- The physical item is already attached, fully populated, and validated.
    -- Registry, record, and token writes intentionally occur last.
    local preparedValid, preparedReason = Items.ValidatePreparedBackupItem(
        player, item, record, targetContainer)
    if not preparedValid then return rollbackPrecommit(preparedReason) end
    if commitSnapshot == true then
        local snapshotCommitted, snapshotReason = Registry.CommitActiveSnapshot(
            ownerKey, snapshot)
        if not snapshotCommitted then return rollbackPrecommit(snapshotReason) end
    end
    local committed, commitReason = Records.CommitPrepared(record)
    if not committed then return rollbackPrecommit(commitReason) end
    recordCommitted = true
    local committedToken, tokenCommitReason = Registry.CommitPreparedToken(token)
    if not committedToken then return rollbackPrecommit(tokenCommitReason) end
    local valid, validReason, metadata = Items.ValidateBoundItem(player, item)
    if not valid or tostring(metadata.record_id) ~= tostring(record.record_id) then
        return rollbackPrecommit(validReason or "UNIQUE_RECORD_ITEM_READBACK_FAILED")
    end
    print("[XNP PURPLE RECORD] action=COMMIT schema=4 record_id=" .. record.record_id
        .. " storage_id=" .. record.storage_id
        .. " snapshot_id=" .. record.snapshot_id
        .. " token_id=" .. record.token_id
        .. " item_instance_id=" .. record.item_instance_id
        .. " restore_capability_id=" .. record.restore_capability_id
        .. " atomic=true")
    return { token = token, record = record, item = item }, "UNIQUE_RECORD_ITEM_READY"
end

-- Death delivery owns an already-committed snapshot and token. It still must
-- not leave behind a new capability record when its final inventory item
-- cannot be configured, added, or read back.
function Transactions.DeliverExistingTokenRecordAtomic(player, snapshot, token,
        source, targetContainer)
    if type(snapshot) ~= "table" or type(token) ~= "table"
        or tostring(snapshot.snapshot_id) ~= tostring(token.snapshot_id) then
        return nil, nil, "DELIVERY_TOKEN_SNAPSHOT_MISMATCH"
    end
    local lineage = Registry.GetLineage(player, true)
    if not lineage or lineage ~= snapshot.lineage_id
        or lineage ~= token.lineage_id then
        return nil, nil, "DELIVERY_LINEAGE_MISMATCH"
    end
    local savedRegistry = Registry.CaptureLineageState(lineage)
    if not savedRegistry then return nil, nil, "DELIVERY_REGISTRY_STATE_UNAVAILABLE" end
    local record, recordReason = Records.PrepareFromSnapshot(player, snapshot,
        source, token.token_id)
    if not record then return nil, nil, recordReason end
    token.storage_id = record.storage_id
    local item, itemReason = Items.CreateBackupForRecord(
        player, token, record, targetContainer)
    if not item then return nil, nil, itemReason end
    local committed = false
    local function rollback(reason)
        Items.RemoveExact(targetContainer or Items.InventoryOf(player), item)
        if committed then Records.DiscardUnbound(record) end
        Registry.RestoreLineageState(lineage, savedRegistry)
        print("[XNP PURPLE RECORD ATOMIC] result=ROLLBACK_PRECOMMIT"
            .. " route=DEATH_DELIVERY reason=" .. tostring(reason)
            .. " record_registry_write=0 token_write=0 capability_write=0"
            .. " inventory_invalid_item=0")
        return nil, nil, reason
    end
    local preparedValid, preparedReason = Items.ValidatePreparedBackupItem(
        player, item, record, targetContainer)
    if not preparedValid then return rollback(preparedReason) end
    local recordCommitted, commitReason = Records.CommitPrepared(record)
    if not recordCommitted then return rollback(commitReason) end
    committed = true
    local valid, validReason, metadata = Items.ValidateBoundItem(player, item)
    if not valid or tostring(metadata.record_id) ~= tostring(record.record_id) then
        return rollback(validReason or "DELIVERY_RECORD_ITEM_READBACK_FAILED")
    end
    return record, item, "DEATH_DELIVERY_RECORD_ITEM_READY"
end

local function actionQueueAdd(action)
    if not ISTimedActionQueue or type(ISTimedActionQueue.add) ~= "function" then
        return false, "TIMED_ACTION_QUEUE_UNAVAILABLE"
    end
    local ok, result = pcall(ISTimedActionQueue.add, action)
    if not ok then return false, "TIMED_ACTION_QUEUE_EXCEPTION:" .. tostring(result) end
    return true, "TIMED_ACTION_QUEUED"
end


function Transactions.TogglePhoenixSurvival(player, source)
    local controlled, reason = controlledLivingPlayer(player)
    if not controlled then return false, reason end
    if not hasPurpleTrait(player) then return false, "PURPLE_TRAIT_REQUIRED" end
    if not Core.PurplePhoenixState then return false, "PURPLE_STATE_UNAVAILABLE" end

    local beforeColor, beforeRemaining =
        Core.PurplePhoenixState.GetVisualState(player)
    local beforeEnabled = Core.PurplePhoenixState.IsEnabled(player) == true
    local changed, stateReason, remaining = Core.PurplePhoenixState.Toggle(
        player, source or "PURPLE_ICON_RIGHT_CLICK")
    if not changed then
        if stateReason == "PHOENIX_SURVIVAL_COOLDOWN" then
            local seconds = tonumber(remaining)
                or tonumber(beforeRemaining) or 0
            local template = safeText(
                "UI_XNPPurpleRespawnCooldown",
                "Phoenix Survival cooldown: %.1f seconds remaining")
            local text = string.format(template, seconds)
            if player and type(player.setHaloNote) == "function" then
                pcall(function()
                    player:setHaloNote(text, 240, 240, 240, 240)
                end)
            end
        end
        return false, stateReason
    end

    local targetEnabled = not beforeEnabled
    local readback =
        Core.PurplePhoenixState.IsEnabled(player) == targetEnabled
    local rolledBack = false
    if not readback then
        local rollbackChanged, rollbackReason = Core.PurplePhoenixState.SetEnabled(
            player, beforeEnabled)
        rolledBack = rollbackChanged == true
            or rollbackReason == "TOGGLE_STATE_UNCHANGED"
        return false, "FULL_COMMIT_READBACK_MISMATCH"
    end

    Transactions.toggleSerial = Transactions.toggleSerial + 1
    Transactions.toggleTransactionCount = Transactions.toggleTransactionCount + 1
    local transactionId = "purple-toggle-" .. tostring(Transactions.toggleSerial)
    local repairRequested = true
    local repairResult = "WRITE_FAILED"
    local repairWriteCount = 0
    if Core.PurpleToggleRepairTransaction
        and type(Core.PurpleToggleRepairTransaction.Request) == "function" then
        local repairOk, repair =
            pcall(Core.PurpleToggleRepairTransaction.Request,
                player, transactionId, "RIGHT_CLICK_TOGGLE_COMMITTED")
        if repairOk and type(repair) == "table" then
            repairResult = tostring(repair.result or "WRITE_FAILED")
            repairWriteCount =
                tonumber(repair.condition_set_call_count) or 0
        elseif not repairOk then
            repairResult = "WRITE_FAILED"
        end
    else
        repairRequested = false
        repairResult = "MODULE_UNAVAILABLE"
    end
    local afterColor = Core.PurplePhoenixState.GetVisualState(player)
    local soundPlayed, soundReason = false, "FULL_COMMIT_REQUIRED"
    if readback and Core.Audio and type(Core.Audio.PlayOnce) == "function" then
        soundPlayed, soundReason = Core.Audio.PlayOnce(
            player, "MARKER_TOGGLE", transactionId)
    end
    print("[XNP PHOENIX SURVIVAL TOGGLE] transaction_id="
        .. transactionId
        .. " from_state=" .. tostring(beforeColor)
        .. " to_state=" .. tostring(afterColor)
        .. " identity_match=true from_enabled=" .. tostring(beforeEnabled)
        .. " to_enabled=" .. tostring(targetEnabled)
        .. " state_commit=" .. tostring(changed == true)
        .. " ui_commit_deferred=true"
        .. " readback_match=" .. tostring(readback)
        .. " rolled_back=" .. tostring(rolledBack)
        .. " sound_after_full_commit=" .. tostring(soundPlayed == true)
        .. " sound_reason=" .. tostring(soundReason or "NONE")
        .. " footwear_repair_requested=" .. tostring(repairRequested)
        .. " footwear_repair_result=" .. tostring(repairResult)
        .. " footwear_repair_write_count=" .. tostring(repairWriteCount)
        .. " right_click_controls=PHOENIX_SURVIVAL_ONLY"
        .. " life_stock_registry_changed=false"
        .. " result="
        .. tostring(readback and "COMMITTED" or "READBACK_MISMATCH"))
    notifyPlayer(player,
        targetEnabled and "UI_XNPPurpleModeEnabled"
            or "UI_XNPPurpleModeDisabled",
        targetEnabled
            and "Phoenix Survival enabled: critical health will recover."
            or "Phoenix Survival disabled. Life Stock inheritance is unchanged.")
    Core.PurplePhoenixState.AuditConsistency(
        player, "TOGGLE_COMMITTED", "NA")
    return true, targetEnabled and "BLUE" or "GREEN"
end

-- Compatibility entry retained for old UI callers. It controls Phoenix
-- Survival only and never reads or writes the Life Stock registry.
Transactions.ToggleRespawnMode = Transactions.TogglePhoenixSurvival

function Transactions.GetCraftDurationSeconds()
    return sandboxNumber("PurpleBackupCraftDurationSeconds",
        Constants.CRAFT_DURATION_SECONDS_DEFAULT, 1, 60)
end

function Transactions.GetRestoreDurationSeconds()
    return sandboxNumber("PurpleBackupRestoreDurationSeconds",
        Constants.RESTORE_DURATION_SECONDS_DEFAULT, 1, 60)
end

function Transactions.PreflightCraft(player, action)
    local controlled, reason = controlledLivingPlayer(player)
    if not controlled then return false, reason end
    if not hasPurpleTrait(player) then return false, "PURPLE_TRAIT_REQUIRED" end
    if not sandboxBoolean("PurpleBackupManualRecordEnabled", true) then
        return false, "MANUAL_RECORD_DISABLED"
    end
    if Transactions.recordSubsystemBlocked then
        return false, "RECORD_SUBSYSTEM_GUARDED:"
            .. tostring(Transactions.recordSubsystemError)
    end
    if Transactions.activeRecord or Transactions.activeRestore then
        return false, "PURPLE_TRANSACTION_ALREADY_ACTIVE"
    end
    if Transactions.queuedCraftAction
        and Transactions.queuedCraftAction ~= action then
        return false, "CRAFT_ACTION_ALREADY_QUEUED"
    end
    return true, "CRAFT_PREFLIGHT_PASS"
end

function Transactions.QueueCraft(player, source)
    local valid, reason = Transactions.PreflightCraft(player, nil)
    if not valid then
        Sound.NotifyFailure(player, "UI_XNPPurpleCraftFailed",
            "Extra Life backup crafting is not available.", reason)
        return false, reason
    end
    local action = XNPPurpleLifeStockCraftAction:new(
        player, Transactions.GetCraftDurationSeconds())
    local queued, queueReason = actionQueueAdd(action)
    if not queued then return false, queueReason end
    Transactions.queuedCraftAction = action
    Transactions.craftActionQueueCount = Transactions.craftActionQueueCount + 1
    print("[XNP PURPLE CRAFT ACTION] queued=true source="
        .. tostring(source or "PURPLE_ICON_LEFT_DOUBLE_CLICK")
        .. " duration_seconds=" .. tostring(Transactions.GetCraftDurationSeconds())
        .. " progress_bar_route=ISBaseTimedAction")
    return true, "CRAFT_TIMED_ACTION_QUEUED"
end

function Transactions.ClearCraftAction(action)
    if Transactions.queuedCraftAction == action then
        Transactions.queuedCraftAction = nil
    end
    return true
end

function Transactions.CommitCraft(player)
    local valid, reason = Transactions.PreflightCraft(
        player, Transactions.queuedCraftAction)
    if not valid then return false, reason end
    Transactions.activeRecord = true
    local lineage, ownerKey = Registry.GetLineage(player, true)
    if not lineage then Transactions.activeRecord = false; return false, ownerKey end
    local snapshot, snapshotReason = Snapshot.Build(
        player, lineage, ownerKey, Constants.SOURCE_MANUAL)
    if not snapshot then
        Transactions.activeRecord = false
        return false, snapshotReason
    end
    local savedRegistry, savedReason = Registry.CaptureLineageState(lineage)
    if not savedRegistry then
        Transactions.activeRecord = false
        return false, savedReason
    end
    local cost, costReason = captureCosts(player)
    if not cost then Transactions.activeRecord = false; return false, costReason end
    local costsApplied, costApplyReason = applyCosts(cost)
    if not costsApplied then
        restoreCosts(cost)
        Transactions.activeRecord = false
        return false, costApplyReason
    end
    logCosts(Constants.SOURCE_MANUAL, cost)
    local created, createReason = createUniqueRecordItem(player, snapshot,
        Constants.SOURCE_MANUAL, Constants.ISSUED_MANUAL, nil, true)
    if not created then
        rollbackRecord(lineage, savedRegistry, cost, nil)
        Transactions.activeRecord = false
        return false, createReason
    end
    local interval = sandboxNumber("PurpleBackupAutoRecordIntervalGameDays",
        Constants.AUTO_INTERVAL_GAME_DAYS_DEFAULT, 1, 365)
    Registry.SetNextAutoRecordDay(lineage, Registry.GameDay() + interval)
    Transactions.manualRecordPass = true
    Transactions.activeRecord = false
    Sound.PlaySuccess(player, "CRAFT_SUCCESS",
        "purple-craft:" .. tostring(created.token.token_id))
    print("[XNP PURPLE BACKUP RECORD] result=SUCCESS source=MANUAL"
        .. " snapshot_id=" .. tostring(snapshot.snapshot_id)
        .. " record_id=" .. tostring(created.record.record_id)
        .. " token_id=" .. tostring(created.token.token_id)
        .. " item_instance_id=" .. tostring(created.record.item_instance_id)
        .. " snapshot_commit=true item_created=true token_count_delta=1"
        .. " progress_complete=true animation=Craft")
    return true, created.token.token_id
end

function Transactions.GrantStarter(player)
    local controlled, reason = controlledLivingPlayer(player)
    if not controlled then return false, reason end
    if not hasPurpleTrait(player) then return false, "PURPLE_TRAIT_REQUIRED" end
    local lineage, ownerKey = Registry.GetLineage(player, true)
    if not lineage then return false, ownerKey end
    if Registry.StarterGrantDone(lineage) then
        return true, "STARTER_ALREADY_GRANTED"
    end
    local existingCount = Registry.CountValidTokens(lineage)
    if existingCount > 0 then
        Registry.MarkStarterGrantDone(lineage)
        return true, "MIGRATED_VALID_TOKEN_COUNTS_AS_STARTER"
    end
    local latchedReason = Transactions.starterFailureLatches[lineage]
    if latchedReason then
        return false, "STARTER_FAILED_LATCHED:" .. tostring(latchedReason)
    end
    local function failStarter(reason)
        Transactions.starterFailureLatches[lineage] = tostring(reason)
        Transactions.starterFailureLatchCount =
            Transactions.starterFailureLatchCount + 1
        print("[XNP PURPLE STARTER] result=FAILED_LATCHED"
            .. " lineage=" .. tostring(lineage)
            .. " reason=" .. tostring(reason)
            .. " automatic_retry=false")
        return false, reason
    end
    local saved, savedReason = Registry.CaptureLineageState(lineage)
    if not saved then return failStarter(savedReason) end
    local entry = Registry.GetLatest(lineage)
    local snapshot = entry and entry.snapshot or nil
    local commitSnapshot = false
    if not snapshot then
        local snapshotReason
        snapshot, snapshotReason = Snapshot.Build(
            player, lineage, ownerKey, Constants.SOURCE_INITIAL)
        if not snapshot then return failStarter(snapshotReason) end
        commitSnapshot = true
    end
    local created, createReason = createUniqueRecordItem(player, snapshot,
        Constants.SOURCE_INITIAL, Constants.ISSUED_STARTER, nil, commitSnapshot)
    if not created then
        Registry.RestoreLineageState(lineage, saved)
        return failStarter(createReason)
    end
    local starterMarked, starterReason = Registry.MarkStarterGrantDone(lineage)
    if not starterMarked then
        removeCreatedItem(created.item)
        Records.DiscardUnbound(created.record)
        Registry.RestoreLineageState(lineage, saved)
        return failStarter(starterReason)
    end
    Transactions.initialRecordPass = true
    print("[XNP PURPLE STARTER] starter_grant_done=true"
        .. " starter_grant_count=1 token_id=" .. tostring(created.token.token_id)
        .. " snapshot_id=" .. tostring(snapshot.snapshot_id)
        .. " record_id=" .. tostring(created.record.record_id)
        .. " item_instance_id=" .. tostring(created.record.item_instance_id)
        .. " issued_source=STARTER")
    return true, created.token.token_id
end

function Transactions.IsStarterFailureLatched(lineage)
    return Transactions.starterFailureLatches[tostring(lineage or "")] ~= nil
end

function Transactions.RefreshWeekly(player)
    local controlled, reason = controlledLivingPlayer(player)
    if not controlled then return false, reason end
    if not hasPurpleTrait(player) then return false, "PURPLE_TRAIT_REQUIRED" end
    if not sandboxBoolean("PurpleBackupAutoRecordEnabled", true) then
        return false, "AUTO_RECORD_DISABLED"
    end
    local lineage, ownerKey = Registry.GetLineage(player, true)
    if not lineage then return false, ownerKey end
    local savedRegistry, savedRegistryReason = Registry.CaptureLineageState(lineage)
    if not savedRegistry then return false, savedRegistryReason end
    local snapshot, snapshotReason = Snapshot.Build(
        player, lineage, ownerKey, Constants.SOURCE_AUTO)
    if not snapshot then return false, snapshotReason end
    local created, createReason = createUniqueRecordItem(player, snapshot,
        Constants.SOURCE_AUTO, Constants.ISSUED_WEEKLY, nil, true)
    if not created then
        Registry.RestoreLineageState(lineage, savedRegistry)
        return false, createReason
    end
    local interval = sandboxNumber("PurpleBackupAutoRecordIntervalGameDays",
        Constants.AUTO_INTERVAL_GAME_DAYS_DEFAULT, 1, 365)
    Registry.SetNextAutoRecordDay(lineage, Registry.GameDay() + interval)
    Transactions.autoRecordPass = true
    print("[XNP PURPLE BACKUP AUTO] result=SUCCESS snapshot_id="
        .. tostring(snapshot.snapshot_id)
        .. " record_id=" .. tostring(created.record.record_id)
        .. " token_id=" .. tostring(created.token.token_id)
        .. " item_instance_id=" .. tostring(created.record.item_instance_id)
        .. " valid_tokens_rebound=0 token_count_delta=1 item_created=true cost_applied=false"
        .. " sound_call=false immutable_snapshot=true")
    return true, snapshot.snapshot_id
end

function Transactions.Record(player, source)
    if source == Constants.SOURCE_MANUAL then return Transactions.QueueCraft(player) end
    if source == Constants.SOURCE_AUTO then return Transactions.RefreshWeekly(player) end
    if source == Constants.SOURCE_INITIAL then return Transactions.GrantStarter(player) end
    return false, "RECORD_SOURCE_INVALID"
end

local function countValidRecords(player)
    local records = Records.ListValid(player)
    return type(records) == "table" and #records or 0
end

local function logRestoreEntitlement(context, result, reason)
    local entitlement = context and context.entitlement or nil
    local token = context and context.token or nil
    local record = context and context.record or nil
    print("[XNP PURPLE RESTORE ENTITLEMENT]"
        .. " record_id=" .. tostring(record and record.record_id or "NONE")
        .. " token_id=" .. tostring(token and token.token_id or "NONE")
        .. " issued_source=" .. tostring(entitlement and entitlement.issued_source
            or token and token.issued_source or "NONE")
        .. " route=" .. tostring(entitlement and entitlement.route or "PER_RECORD")
        .. " death_claim_required=" .. tostring(entitlement
            and entitlement.death_claim_required == true)
        .. " death_serial=" .. tostring(entitlement and entitlement.death_serial or "NA")
        .. " exact_claim_match=" .. tostring(entitlement
            and entitlement.death_claim_required == true or "NA")
        .. " owner_global_claim_used=false"
        .. " result=" .. tostring(result)
        .. " reason=" .. tostring(reason or "NONE"))
end

function Transactions.PreflightRestore(player, item, action)
    local preflightStartMs = timestampMs()
    local controlled, controlledReason = controlledLivingPlayer(player)
    if not controlled then return false, controlledReason end
    if Transactions.activeRestore or Transactions.activeRecord then
        return false, "PURPLE_TRANSACTION_ALREADY_ACTIVE"
    end
    if Transactions.queuedRestoreAction
        and Transactions.queuedRestoreAction ~= action then
        return false, "RESTORE_ACTION_ALREADY_QUEUED"
    end
    local itemValid, itemReason, metadata, token, entry, record =
        Items.ValidateBoundItem(player, item)
    if not itemValid then return false, itemReason end
    local lineage, ownerKey = Registry.GetLineage(player, true)
    if not lineage then return false, ownerKey end
    if token.lineage_id ~= lineage or metadata.owner_key ~= ownerKey then
        return false, "BACKUP_LINEAGE_OWNER_MISMATCH"
    end
    local entitlement, entitlementReason = Registry.GetRestoreEntitlement(
        player, token, lineage, ownerKey)
    if not entitlement then
        logRestoreEntitlement({ token = token, record = record }, "FAIL",
            entitlementReason)
        return false, entitlementReason
    end
    if not entry or not entry.snapshot then return false, "TOKEN_SNAPSHOT_MISSING" end
    local valid, checksum = Codec.ValidateSnapshot(entry.snapshot)
    if not valid then return false, checksum end
    if checksum ~= token.checksum or tostring(record.content_digest or "") == "" then
        return false, "BACKUP_CHECKSUM_MISMATCH"
    end
    local storagePayload, storageReason = Records.ReadExactStoragePayload(record)
    if not storagePayload then
        return false, "EXACT_RECORD_STORAGE_REQUIRED:" .. tostring(storageReason)
    end
    local previewTransactionId = "PREFLIGHT:" .. tostring(record.record_id)
        .. ":" .. tostring(record.item_instance_id)
    local restorePlan, restorePlanReason = Snapshot.BuildRestoreTransactionPlan(
        player, storagePayload, {
            restore_transaction_id = previewTransactionId,
            record_id = record.record_id,
            item_instance_id = record.item_instance_id,
        })
    if not restorePlan or restorePlan.plan_valid ~= true then
        return false, "RESTORE_TRANSACTION_PLAN_PRECHECK_FAILED:"
            .. tostring(restorePlanReason)
    end
    local context = {
        metadata = metadata,
        token = token,
        entry = entry,
        lineage = lineage,
        owner_key = ownerKey,
        entitlement = entitlement,
        record = record,
        storage_payload = storagePayload,
        restore_plan_preview = restorePlan,
        valid_record_count_before = countValidRecords(player),
    }
    if action and action.restoreLease then
        action.restoreLease.perform_preflight_ms = math.max(0,
            timestampMs() - preflightStartMs)
        action.restoreLease.full_preflight_count =
            (action.restoreLease.full_preflight_count or 0) + 1
    end
    logRestoreEntitlement(context, "PASS", "RESTORE_PREFLIGHT_PASS")
    return true, "RESTORE_PREFLIGHT_PASS", context
end

function Transactions.CreateRestoreActionLease(player, item, context)
    if not context or not context.metadata or not context.record then return nil end
    local containerOk, container = invoke(item, "getContainer")
    local bindingGeneration, characterGeneration = identityGeneration()
    local plan = context.restore_plan_preview or {}
    return { exact_player_ref = player, exact_item_ref = item,
        exact_container_ref = containerOk and container or nil,
        player_generation = bindingGeneration,
        character_generation = characterGeneration,
        record_id = context.record.record_id, storage_id = context.record.storage_id,
        snapshot_id = context.record.snapshot_id, token_id = context.token.token_id,
        item_instance_id = context.record.item_instance_id,
        restore_capability_id = context.record.restore_capability_id,
        issued_source = context.token.issued_source,
        queue_digest = context.record.content_digest,
        queue_plan_identity = tostring(plan.payload_digest or "") .. ":"
            .. tostring(plan.profession_id or "") .. ":"
            .. tostring(plan.trait_target_count or 0),
        created_ms = timestampMs(), full_preflight_count = 1,
        action_validation_calls = 0 }
end

function Transactions.ValidateRestoreActionLease(action)
    local lease = action and action.restoreLease
    if not lease or lease.exact_player_ref ~= action.character
        or lease.exact_item_ref ~= action.item then return false, "LEASE_REFERENCE_CHANGED" end
    if action.cancelled == true then return false, "LEASE_CANCELLED" end
    lease.action_validation_calls = (lease.action_validation_calls or 0) + 1
    local bindingGeneration, characterGeneration = identityGeneration()
    if bindingGeneration ~= lease.player_generation
        or characterGeneration ~= lease.character_generation then
        return false, "LEASE_PLAYER_GENERATION_CHANGED"
    end
    local containerOk, container = invoke(action.item, "getContainer")
    if not containerOk or container ~= lease.exact_container_ref then
        return false, "LEASE_ITEM_CONTAINER_CHANGED"
    end
    local metadata = Items.ReadBackupMetadata(action.item)
    if not metadata then return false, "LEASE_METADATA_MISSING" end
    for _, key in ipairs({ "record_id", "storage_id", "snapshot_id", "token_id",
        "item_instance_id", "restore_capability_id" }) do
        if tostring(metadata[key]) ~= tostring(lease[key]) then
            return false, "LEASE_IDENTITY_CHANGED:" .. key
        end
    end
    return true, "LEASE_CONTINUITY_OK"
end

function Transactions.QueueRestore(player, item)
    local queuePreflightStartMs = timestampMs()
    local valid, reason, context = Transactions.PreflightRestore(player, item, nil)
    if not valid then
        Sound.NotifyFailure(player,
            "UI_XNPPurpleRestoreFailed",
            "Extra Life backup cannot be used yet; the item was preserved.",
            reason)
        return false, reason
    end
    local action = XNPPurpleLifeStockRestoreAction:new(
        player, item, Transactions.GetRestoreDurationSeconds())
    action.restoreLease = Transactions.CreateRestoreActionLease(player, item, context)
    if not action.restoreLease then return false, "RESTORE_ACTION_LEASE_CREATE_FAILED" end
    action.restoreLease.queue_preflight_ms = math.max(0,
        timestampMs() - queuePreflightStartMs)
    local queued, queueReason = actionQueueAdd(action)
    if not queued then return false, queueReason end
    Transactions.queuedRestoreAction = action
    Transactions.restoreActionQueueCount = Transactions.restoreActionQueueCount + 1
    print("[XNP PURPLE RESTORE ACTION] queued=true"
        .. " duration_seconds=" .. tostring(Transactions.GetRestoreDurationSeconds())
        .. " exact_item_bound=true progress_bar_route=ISBaseTimedAction")
    return true, "RESTORE_TIMED_ACTION_QUEUED"
end

function Transactions.LogRestorePerf(action, result)
    local lease = action and action.restoreLease
    if not lease or lease.perf_logged == true then return false end
    lease.perf_logged = true
    print("[XNP PURPLE RESTORE PERF]"
        .. " record_id=" .. tostring(lease.record_id)
        .. " source=" .. tostring(lease.issued_source)
        .. " queue_preflight_ms=" .. tostring(lease.queue_preflight_ms or 0)
        .. " action_validation_calls=" .. tostring(lease.action_validation_calls or 0)
        .. " perform_preflight_ms=" .. tostring(lease.perform_preflight_ms or 0)
        .. " perk_apply_ms=NOT_INSTRUMENTED trait_apply_ms=NOT_INSTRUMENTED"
        .. " post_rebind_ms=NOT_INSTRUMENTED ui_rebuild_ms=NOT_INSTRUMENTED"
        .. " total_commit_ms=NOT_INSTRUMENTED"
        .. " full_preflight_count=" .. tostring(lease.full_preflight_count or 1)
        .. " trait_resolve_count=QUEUE_AND_PERFORM_ONLY"
        .. " perk_plan_count=QUEUE_AND_PERFORM_ONLY"
        .. " perk_write_count=COMMIT_ONLY release_detail_line_count=SUMMARY_ONLY"
        .. " result=" .. tostring(result or "UNKNOWN"))
    return true
end

function Transactions.ClearRestoreAction(action)
    if Transactions.queuedRestoreAction == action then
        Transactions.queuedRestoreAction = nil
    end
    return true
end

local function refreshTraitRuntime(player, reason)
    local refreshed = false
    if Snapshot and type(Snapshot.RepairTraitMultiplicity) == "function" then
        local repairOk, repaired, repairReason = pcall(
            Snapshot.RepairTraitMultiplicity, player, reason or "PURPLE_TRAIT_MUTATION")
        if not repairOk or repaired ~= true then
            print("[XNP TRAIT MULTIPLICITY REPAIR] result=FAILED reason="
                .. tostring(repairOk and repairReason or repaired))
        end
    end
    if Core.Runtime and type(Core.Runtime.InvalidateTraitState) == "function" then
        Core.Runtime.InvalidateTraitState(reason or "PURPLE_TRAIT_MUTATION")
    end
    if Core.Runtime and type(Core.Runtime.RefreshTraitState) == "function" then
        local ok = pcall(Core.Runtime.RefreshTraitState,
            player, nil, true)
        refreshed = ok == true
    end
    if reason == "PURPLE_RESTORE_SUCCESS" and Core.PurpleLifeStockUI
        and type(Core.PurpleLifeStockUI.RebindAfterRestore) == "function" then
        local ok, bound, bindReason = pcall(
            Core.PurpleLifeStockUI.RebindAfterRestore, player)
        print("[XNP PURPLE POST RESTORE CONTROL] runtime_refreshed="
            .. tostring(refreshed)
            .. " rebind_call_ok=" .. tostring(ok == true)
            .. " callbacks_bound=" .. tostring(ok and bound == true)
            .. " reason=" .. tostring(ok and bindReason or bound))
    end
    return refreshed
end

local function deprecatedAutoRearmAfterRestore()
    print("[XNP LIFE STOCK INHERITANCE] post_restore_auto_rearm=false"
        .. " PurpleAutoRearmAfterSuccessfulRestore=DEPRECATED"
        .. " phoenix_survival_state_changed=false"
        .. " restore_payload_changed=false")
    return true, "DEPRECATED_OPTION_NO_EFFECT"
end

local function rollbackRestore(player, beforePayload, lineage, savedRegistry,
        item, restoreTransactionId)
    if item then Items.SetConsumed(item, false) end
    local playerRestored, playerReason = Snapshot.RestoreRawPreTransaction(
        player, beforePayload)
    local registryRestored = Registry.RestoreLineageState(lineage, savedRegistry) == true
    local recordRestored = Records.RollbackRestore(restoreTransactionId) == true
    local itemPreserved = item ~= nil and select(1,
        Items.IsExactAccessible(player, item)) == true
    refreshTraitRuntime(player, "PURPLE_RESTORE_ROLLBACK")
    local complete = playerRestored == true and registryRestored and recordRestored
        and itemPreserved
    Transactions.restoreRollbackPass = complete
    Transactions.restoreFailureItemPreserved = itemPreserved
    if not complete then
        Transactions.recordSubsystemBlocked = true
        Transactions.recordSubsystemError = "ROLLBACK_INTEGRITY_FAILURE"
        Transactions.rollbackIntegrityFailureCount =
            Transactions.rollbackIntegrityFailureCount + 1
    end
    return complete, complete and "RESTORE_ROLLBACK_COMPLETE"
        or "ROLLBACK_INTEGRITY_FAILURE:" .. tostring(playerReason)
end

function Transactions.SetFaultInjection(stage)
    local allowed = {
        AFTER_TRAIT_CLEAR = true,
        MID_TRAIT_APPLY = true,
        BEFORE_PERK_APPLY = true,
        MID_PERK_APPLY = true,
        AFTER_PERK1 = true,
        AFTER_PERK3 = true,
        AFTER_LAST_PERK_BEFORE_TRAITS = true,
        AFTER_TRAIT_REPLACE_BEFORE_COMMIT = true,
        AFTER_PERK_APPLY_BEFORE_READBACK = true,
        PERK_LEVEL_READBACK_FAILURE = true,
        PERK_XP_READBACK_FAILURE = true,
        BEFORE_ITEM_CONSUME = true,
    }
    if stage ~= nil and not allowed[stage] then return false, "FAULT_INJECTION_STAGE_INVALID" end
    Transactions.faultInjectionStage = stage
    return true, stage and "FAULT_INJECTION_ARMED" or "FAULT_INJECTION_CLEARED"
end

function Transactions.CommitRestore(player, item)
    local valid, reason, context = Transactions.PreflightRestore(
        player, item, Transactions.queuedRestoreAction)
    if not valid then return false, reason end
    Transactions.activeRestore = true
    local restoreTransactionId, restoreTransactionReason = Records.BeginRestore(
        context.record, context.metadata)
    if not restoreTransactionId then
        Transactions.activeRestore = false
        return false, restoreTransactionReason
    end
    local beforePayload, beforeReason = Snapshot.CapturePayload(player)
    if not beforePayload then
        Records.RollbackRestore(restoreTransactionId)
        Transactions.activeRestore = false
        return false, beforeReason
    end
    local savedRegistry, savedReason = Registry.CaptureLineageState(context.lineage)
    if not savedRegistry then
        Records.RollbackRestore(restoreTransactionId)
        Transactions.activeRestore = false
        return false, savedReason
    end
    local faultStage = Transactions.faultInjectionStage
    Transactions.faultInjectionStage = nil
    local storagePayload = context.storage_payload
    if type(storagePayload) ~= "table" then
        Records.RollbackRestore(restoreTransactionId)
        Transactions.activeRestore = false
        return false, "EXACT_RECORD_STORAGE_REQUIRED:PRECHECK_PAYLOAD_MISSING"
    end
    local restorePlan, restorePlanReason = Snapshot.BuildRestoreTransactionPlan(
        player, storagePayload, {
            restore_transaction_id = restoreTransactionId,
            record_id = context.record.record_id,
            item_instance_id = context.record.item_instance_id,
        })
    if not restorePlan or restorePlan.plan_valid ~= true then
        Records.RollbackRestore(restoreTransactionId)
        Transactions.activeRestore = false
        return false, "RESTORE_TRANSACTION_PLAN_PRECHECK_FAILED:"
            .. tostring(restorePlanReason)
    end
    local perkPlan = restorePlan.perk_plan
    Transactions.perkTransactionPlans[restoreTransactionId] = perkPlan
    local applied, applyReason = Snapshot.ApplyPayload(player,
        restorePlan.payload, {
            replace_traits = true,
            perk_mode = "quarter_delta",
            restore_transaction_id = restoreTransactionId,
            fault_injection_stage = faultStage,
            perk_plan = perkPlan,
            restore_transaction_plan = restorePlan,
        })
    if not applied then
        if applyReason == "PERK_TRANSACTION_ALREADY_APPLIED" then
            Transactions.perkTransactionAlreadyAppliedCount =
                Transactions.perkTransactionAlreadyAppliedCount + 1
        end
        local _, rollbackReason = rollbackRestore(
            player, beforePayload, context.lineage, savedRegistry, item,
            restoreTransactionId)
        Transactions.activeRestore = false
        print("[XNP PURPLE BACKUP RESTORE] result=FAILED stage=APPLY reason="
            .. tostring(applyReason) .. " " .. tostring(rollbackReason)
            .. " item_preserved=true success_sound_call=false")
        return false, applyReason
    end
    if faultStage == "BEFORE_ITEM_CONSUME" then
        local _, rollbackReason = rollbackRestore(
            player, beforePayload, context.lineage, savedRegistry, item,
            restoreTransactionId)
        Transactions.activeRestore = false
        print("[XNP PURPLE BACKUP RESTORE] result=FAILED stage=BEFORE_ITEM_CONSUME"
            .. " reason=INJECTED_FAILURE_BEFORE_ITEM_CONSUME "
            .. tostring(rollbackReason) .. " item_preserved=true")
        return false, "INJECTED_FAILURE_BEFORE_ITEM_CONSUME"
    end
    local itemMarked, itemMarkReason = Items.SetConsumed(item, true)
    if not itemMarked then
        rollbackRestore(player, beforePayload, context.lineage, savedRegistry, item,
            restoreTransactionId)
        Transactions.activeRestore = false
        return false, itemMarkReason
    end
    local consumed, consumeReason = Registry.MarkTokenConsumed(
        context.token.token_id)
    if not consumed then
        rollbackRestore(player, beforePayload, context.lineage, savedRegistry, item,
            restoreTransactionId)
        Transactions.activeRestore = false
        return false, consumeReason
    end
    local deathClaimMutated, deathClaimExactTokenMatch = false, "NA"
    local latestClaimPointerPreserved = true
    if context.entitlement.death_claim_required == true then
        local claimed, claimReason, pointerPreserved =
            Registry.MarkExactDeathClaimed(context.entitlement)
        if not claimed then
            rollbackRestore(player, beforePayload, context.lineage, savedRegistry, item,
                restoreTransactionId)
            Transactions.activeRestore = false
            return false, claimReason
        end
        deathClaimMutated = true
        deathClaimExactTokenMatch = true
        latestClaimPointerPreserved = pointerPreserved == true
    end
    local recordConsumed, recordConsumedReason = Records.MarkRestoreConsumed(
        restoreTransactionId)
    if not recordConsumed then
        rollbackRestore(player, beforePayload, context.lineage, savedRegistry, item,
            restoreTransactionId)
        Transactions.activeRestore = false
        return false, recordConsumedReason
    end
    local okContainer, container = invoke(item, "getContainer")
    local removed, removeReason = Items.RemoveExact(
        okContainer and container or nil, item)
    local stillAccessible = select(1, Items.IsExactAccessible(player, item))
    if not removed or stillAccessible == true then
        rollbackRestore(player, beforePayload, context.lineage, savedRegistry, item,
            restoreTransactionId)
        Transactions.activeRestore = false
        return false, removeReason or "EXACT_ITEM_REMOVE_READBACK_FAILED"
    end
    local rearmed, rearmReason =
        deprecatedAutoRearmAfterRestore()
    refreshTraitRuntime(player, "PURPLE_RESTORE_SUCCESS")
    Sound.PlaySuccess(player, "RESTORE_SUCCESS",
        "purple-restore:" .. tostring(context.token.token_id))
    Transactions.restorePass = true
    Transactions.exactItemRemovedCount = Transactions.exactItemRemovedCount + 1
    Transactions.consumedTokenCount = Transactions.consumedTokenCount + 1
    Transactions.activeRestore = false
    local validRecordCountAfter = countValidRecords(player)
    print("[XNP PURPLE BACKUP RESTORE] result=SUCCESS"
        .. " token_id=" .. tostring(context.token.token_id)
        .. " selected_record_id=" .. tostring(context.record.record_id)
        .. " selected_display_name=" .. tostring(context.record.display_name)
        .. " restore_transaction_id=" .. tostring(restoreTransactionId)
        .. " snapshot_id=" .. tostring(context.record.snapshot_id)
        .. " item_instance_id=" .. tostring(context.record.item_instance_id)
        .. " PURPLE_RESTORE_SUCCESS=true"
        .. " PURPLE_EXACT_ITEM_REMOVED=true"
        .. " PURPLE_CONSUMED_TOKEN_COUNT_DELTA=1"
        .. " PURPLE_OTHER_BACKUP_REMOVED_COUNT=0"
        .. " selected_record_consumed=true"
        .. " selected_token_consumed=true"
        .. " selected_item_removed=true"
        .. " other_backup_removed_count=0"
        .. " other_valid_record_count_before="
        .. tostring(context.valid_record_count_before)
        .. " other_valid_record_count_after=" .. tostring(validRecordCountAfter)
        .. " death_claim_mutated=" .. tostring(deathClaimMutated)
        .. " death_claim_exact_token_match="
        .. tostring(deathClaimExactTokenMatch)
        .. " latest_claim_pointer_preserved="
        .. tostring(latestClaimPointerPreserved)
        .. " owner_global_claim_used=false"
        .. " POST_RESTORE_AUTO_REARM=" .. tostring(rearmed == true)
        .. " POST_RESTORE_AUTO_REARM_REASON=" .. tostring(rearmReason)
        .. " profession_traits_perks_visual_restored=true")
    return true, context.token.token_id
end

function Transactions.RequestDeleteInheritanceRecord(player, recordId)
    if Transactions.activeRestore then return false, "RESTORE_ACTIVE_DELETE_BLOCKED" end
    return Records.RequestDelete(player, recordId)
end

function Transactions.ConfirmDeleteInheritanceRecord(player, recordId)
    if Transactions.activeRestore then return false, "RESTORE_ACTIVE_DELETE_BLOCKED" end
    local record, reason = Records.ConfirmDelete(player, recordId)
    if not record then return false, reason end
    local storage, storageReason = Core.PurpleLifeStockStorage.CaptureExact(record)
    if not storage then
        Records.ReactivateAfterDeleteFailure(record)
        return false, "RECORD_STORAGE_CAPTURE_FAILED:" .. tostring(storageReason)
    end
    local storageDeleted, deleteReason = Core.PurpleLifeStockStorage.DeleteExact(record)
    if not storageDeleted then
        Records.ReactivateAfterDeleteFailure(record)
        return false, "RECORD_STORAGE_DELETE_FAILED:" .. tostring(deleteReason)
    end
    local removed, removeReason = Items.RemoveExactRecordItem(player, record)
    if not removed then
        local restored, restoreReason = Core.PurpleLifeStockStorage.RestoreExact(storage)
        Records.ReactivateAfterDeleteFailure(record)
        if not restored then
            return false, "RECORD_DELETE_ROLLBACK_STORAGE_FAILED:" .. tostring(restoreReason)
        end
        return false, "RECORD_ITEM_DELETE_FAILED_STORAGE_RESTORED:" .. tostring(removeReason)
    end
    return true, "RECORD_AND_EXACT_STORAGE_ITEM_DELETED"
end

function Transactions.Restore(player, item)
    return Transactions.QueueRestore(player, item)
end

local function countEntries(values)
    local count = 0
    for _ in pairs(values or {}) do count = count + 1 end
    return count
end

function Transactions.GetAuditSnapshot()
    return {
        manual_record_transaction_pass = Transactions.manualRecordPass,
        auto_weekly_record_transaction_pass = Transactions.autoRecordPass,
        initial_snapshot_transaction_pass = Transactions.initialRecordPass,
        restore_transaction_pass = Transactions.restorePass,
        restore_rollback_pass = Transactions.restoreRollbackPass,
        restore_failure_item_preserved = Transactions.restoreFailureItemPreserved,
        record_rollback_pass = Transactions.recordRollbackPass,
        inventory_duplication_count = Transactions.inventoryDuplicationCount,
        record_subsystem_blocked = Transactions.recordSubsystemBlocked,
        record_subsystem_error = Transactions.recordSubsystemError,
        craft_action_queue_count = Transactions.craftActionQueueCount,
        restore_action_queue_count = Transactions.restoreActionQueueCount,
        exact_item_removed_count = Transactions.exactItemRemovedCount,
        consumed_token_count = Transactions.consumedTokenCount,
        toggle_transaction_count = Transactions.toggleTransactionCount,
        rollback_integrity_failure_count = Transactions.rollbackIntegrityFailureCount,
        perk_transaction_plan_count = countEntries(Transactions.perkTransactionPlans),
        perk_transaction_already_applied_count =
            Transactions.perkTransactionAlreadyAppliedCount,
        starter_failure_latch_count = Transactions.starterFailureLatchCount,
        starter_failure_latched_lineage_count =
            countEntries(Transactions.starterFailureLatches),
        global_latest_record_fallback_count = 0,
        last_selected_record_fallback_count = 0,
    }
end

Core.PurpleLifeStockTransactions = Transactions
return Transactions
