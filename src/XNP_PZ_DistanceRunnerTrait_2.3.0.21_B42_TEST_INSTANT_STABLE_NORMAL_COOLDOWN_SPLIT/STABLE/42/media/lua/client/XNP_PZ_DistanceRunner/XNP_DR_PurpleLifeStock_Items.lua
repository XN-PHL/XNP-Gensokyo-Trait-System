local XNPChannelGuard = require "XNP_PZ_DistanceRunner/XNP_DR_ChannelGuard"
if type(XNPChannelGuard) == "table" and type(XNPChannelGuard.allowRuntime) == "function"
    and not XNPChannelGuard.allowRuntime() then return end

require "ISUI/ISInventoryPane"
require "XNP_PZ_DistanceRunner/XNP_DR_PurpleLifeStock_Constants"
require "XNP_PZ_DistanceRunner/XNP_DR_PurpleLifeStock_Registry"
require "XNP_PZ_DistanceRunner/XNP_DR_PurpleInheritanceRecords"

local Core = XNP_PZ_DistanceRunner
local Constants = Core.PurpleLifeStockConstants
local Registry = Core.PurpleLifeStockRegistry
local Records = Core.PurpleInheritanceRecords

local Items = {
    doubleClickInstalled = false,
    contextMenuInstalled = false,
    originalContextualDoubleClick = nil,
    originalMouseDoubleClick = nil,
    legacyMigrationCount = 0,
    legacyAmbiguousCount = 0,
    exactBindingRejectCount = 0,
    containerCreateAttemptCount = 0,
    containerCreateSuccessCount = 0,
    containerCreateRollbackCount = 0,
}

local function invoke(object, method, ...)
    if not object or type(object[method]) ~= "function" then return false, nil end
    local args = { ... }
    return pcall(function() return object[method](object, unpack(args)) end)
end

local function itemType(item)
    local ok, value = invoke(item, "getFullType")
    return ok and tostring(value or "") or ""
end

local function itemData(item)
    local ok, data = invoke(item, "getModData")
    if not ok or type(data) ~= "table" then return nil, "ITEM_MODDATA_UNAVAILABLE" end
    return data, "ITEM_MODDATA_READY"
end

local function inventoryOf(player)
    local ok, inventory = invoke(player, "getInventory")
    return ok and inventory or nil, ok and "INVENTORY_READY" or "INVENTORY_UNAVAILABLE"
end

local function playerByIndex(playerIndex)
    if type(playerIndex) == "table" or type(playerIndex) == "userdata" then return playerIndex end
    if type(getSpecificPlayer) == "function" then
        local ok, player = pcall(getSpecificPlayer, tonumber(playerIndex) or 0)
        if ok then return player end
    end
    return nil
end

local function containerOf(item)
    local ok, container = invoke(item, "getContainer")
    return ok and container or nil
end

local function containsExact(container, item)
    if not container or not item then return false end
    local ok, contains = invoke(container, "contains", item)
    if ok and contains == true then return true end
    return containerOf(item) == container
end

local function inventoryItems(inventory)
    local ok, collection = invoke(inventory, "getItems")
    if not ok or not collection then return nil, "INVENTORY_ITEMS_UNAVAILABLE" end
    local sized, size = invoke(collection, "size")
    if not sized or tonumber(size) == nil then return nil, "INVENTORY_SIZE_UNAVAILABLE" end
    local result = {}
    for index = 0, tonumber(size) - 1 do
        local itemOk, item = invoke(collection, "get", index)
        if itemOk and item then result[#result + 1] = item end
    end
    return result, "INVENTORY_ITEMS_READY"
end

local function addToContainer(container, fullType)
    if not container then return nil, "TARGET_CONTAINER_MISSING" end
    local ok, item = invoke(container, "AddItem", fullType)
    if not ok or not item or not containsExact(container, item) then
        if item then invoke(item, "Remove") end
        return nil, "ITEM_CREATE_FAILED"
    end
    return item, "ITEM_CREATED"
end

local function shortId(value)
    value = tostring(value or "")
    return value:sub(math.max(1, #value - 7))
end

local function localizedItemName(record)
    local fallback = "Extra Life Record | " .. tostring(record.source_character_name or "Unknown")
        .. " | " .. tostring(record.display_name or "Record")
        .. " | " .. shortId(record.record_id)
    if type(getText) == "function" then
        local ok, text = pcall(getText, "UI_XNPPurpleRecordItemName",
            tostring(record.source_character_name or "Unknown"),
            tostring(record.display_name or "Record"), shortId(record.record_id))
        if ok and text and text ~= "UI_XNPPurpleRecordItemName" then return text end
    end
    return fallback
end

local function configureNonStack(item, record)
    local countCallOk, countWrite = invoke(item, "setCount", 1)
    local name = localizedItemName(record)
    local nameCallOk, named = invoke(item, "setName", name)
    invoke(item, "setCustomName", true)
    -- 42.20.2 exposes canStack as a Java field, not a safe Kahlua setter.
    -- The item script owns CanStack=false; verify it through the Java method.
    local stackReadOk, canStack = invoke(item, "CanStack", item)
    local countReadOk, count = invoke(item, "getCount")
    -- Java void setters read back as nil after a successful Kahlua call. Only
    -- a failed invocation or an explicit false result is a failed write.
    if not countCallOk or countWrite == false
        or not nameCallOk or named == false then
        return false, "ITEM_NONSTACK_WRITE_FAILED"
    end
    if stackReadOk and canStack == true then return false, "ITEM_CAN_STACK_READBACK_TRUE" end
    if not countReadOk or tonumber(count) ~= 1 then return false, "ITEM_COUNT_READBACK_INVALID" end
    return true, "ITEM_NONSTACK_CONFIGURED"
end

local function newMetadata(data, record)
    data[Constants.RECORD_ITEM_SCHEMA_KEY] = Constants.RECORD_ITEM_SCHEMA_VERSION
    data[Constants.RECORD_ITEM_RECORD_ID_KEY] = record.record_id
    data[Constants.RECORD_ITEM_STORAGE_ID_KEY] = record.storage_id
    data[Constants.RECORD_ITEM_SNAPSHOT_ID_KEY] = record.snapshot_id
    data[Constants.RECORD_ITEM_TOKEN_ID_KEY] = record.token_id
    data[Constants.RECORD_ITEM_INSTANCE_ID_KEY] = record.item_instance_id
    data[Constants.RECORD_ITEM_CAPABILITY_ID_KEY] = record.restore_capability_id
    data[Constants.RECORD_ITEM_OWNER_KEY] = record.owner_key
    data[Constants.RECORD_ITEM_CONTENT_DIGEST_KEY] = record.content_digest
    data[Constants.RECORD_ITEM_DISPLAY_NAME_KEY] = record.display_name
    data[Constants.RECORD_ITEM_CREATED_REAL_MS_KEY] = record.created_real_ms
    data[Constants.RECORD_ITEM_CONSUMED_KEY] = false
    data[Constants.RECORD_ITEM_STATE_KEY] = record.state
    data[Constants.RECORD_ITEM_LEGACY_AMBIGUOUS_KEY] = nil
end

function Items.ItemType(item) return itemType(item) end
function Items.InventoryOf(player) return inventoryOf(player) end

function Items.IsExactInMainInventory(player, item)
    local inventory = inventoryOf(player)
    return inventory ~= nil and containsExact(inventory, item)
end

function Items.IsExactAccessible(player, item)
    if not player or not item then return false, "ACCESS_INPUT_INVALID" end
    local container = containerOf(item)
    if not container or not containsExact(container, item) then
        return false, "EXACT_ITEM_CONTAINER_MISSING"
    end
    local inventory = inventoryOf(player)
    if inventory and containsExact(inventory, item) then return true, "MAIN_INVENTORY" end
    if inventory and type(inventory.containsRecursive) == "function" then
        local ok, contained = invoke(inventory, "containsRecursive", item)
        if ok and contained == true then return true, "NESTED_PLAYER_INVENTORY" end
    end
    return true, "OPEN_ACCESSIBLE_CONTAINER"
end

function Items.RemoveExact(container, item)
    container = container or containerOf(item)
    if not container or not item or not containsExact(container, item) then
        return false, "EXACT_ITEM_NOT_IN_CONTAINER"
    end
    local removed = select(1, invoke(item, "Remove"))
    if not removed or containsExact(container, item) then
        removed = select(1, invoke(container, "Remove", item))
    end
    if not removed or containsExact(container, item) then
        return false, "EXACT_ITEM_REMOVE_READBACK_FAILED"
    end
    return true, "EXACT_ITEM_REMOVED"
end

function Items.FindByType(player, fullType)
    local inventory, reason = inventoryOf(player)
    if not inventory then return nil, reason end
    local items, itemsReason = inventoryItems(inventory)
    if not items then return nil, itemsReason end
    local result = {}
    for _, item in ipairs(items) do
        if itemType(item) == fullType then result[#result + 1] = item end
    end
    return result, inventory
end

function Items.ReadBackupMetadata(item)
    if itemType(item) ~= Constants.BACKUP_ITEM then return nil, "NOT_BACKUP_ITEM" end
    local data, reason = itemData(item)
    if not data then return nil, reason end
    if data[Constants.RECORD_ITEM_LEGACY_AMBIGUOUS_KEY] == true then
        return nil, "LEGACY_AMBIGUOUS"
    end
    local metadata = {
        schema_version = data[Constants.RECORD_ITEM_SCHEMA_KEY],
        record_id = data[Constants.RECORD_ITEM_RECORD_ID_KEY],
        storage_id = data[Constants.RECORD_ITEM_STORAGE_ID_KEY],
        snapshot_id = data[Constants.RECORD_ITEM_SNAPSHOT_ID_KEY],
        token_id = data[Constants.RECORD_ITEM_TOKEN_ID_KEY],
        item_instance_id = data[Constants.RECORD_ITEM_INSTANCE_ID_KEY],
        restore_capability_id = data[Constants.RECORD_ITEM_CAPABILITY_ID_KEY],
        owner_key = data[Constants.RECORD_ITEM_OWNER_KEY],
        content_digest = data[Constants.RECORD_ITEM_CONTENT_DIGEST_KEY],
        display_name = data[Constants.RECORD_ITEM_DISPLAY_NAME_KEY],
        created_real_ms = data[Constants.RECORD_ITEM_CREATED_REAL_MS_KEY],
        consumed = data[Constants.RECORD_ITEM_CONSUMED_KEY] == true,
        record_state = data[Constants.RECORD_ITEM_STATE_KEY],
    }
    if metadata.schema_version ~= Constants.RECORD_ITEM_SCHEMA_VERSION then
        return nil, "ITEM_RECORD_SCHEMA_MISMATCH"
    end
    for _, key in ipairs({ "record_id", "storage_id", "snapshot_id", "token_id", "item_instance_id",
        "restore_capability_id", "owner_key", "content_digest" }) do
        if type(metadata[key]) ~= "string" or metadata[key] == "" then
            return nil, "ITEM_RECORD_METADATA_MISSING:" .. key
        end
    end
    if metadata.consumed then return nil, "BACKUP_ITEM_ALREADY_CONSUMED" end
    return metadata, "ITEM_RECORD_METADATA_VALID"
end

function Items.WriteRecordMetadata(item, record)
    if not item or type(record) ~= "table" then return false, "ITEM_RECORD_WRITE_INPUT_INVALID" end
    local data, reason = itemData(item)
    if not data then return false, reason end
    newMetadata(data, record)
    local stackOk, stackReason = configureNonStack(item, record)
    if not stackOk then return false, stackReason end
    local metadata, metadataReason = Items.ReadBackupMetadata(item)
    if not metadata then return false, metadataReason end
    for _, key in ipairs({ "record_id", "storage_id", "snapshot_id", "token_id", "item_instance_id",
        "restore_capability_id", "owner_key", "content_digest" }) do
        if tostring(metadata[key]) ~= tostring(record[key]) then
            return false, "ITEM_RECORD_METADATA_READBACK_MISMATCH:" .. key
        end
    end
    return true, "ITEM_RECORD_METADATA_WRITTEN"
end

function Items.CreateBackupForRecord(player, token, record, targetContainer)
    if type(token) ~= "table" or type(record) ~= "table" then
        return nil, "ITEM_RECORD_CREATE_INPUT_INVALID"
    end
    if tostring(token.token_id) ~= tostring(record.token_id)
        or tostring(token.snapshot_id) ~= tostring(record.snapshot_id)
        or tostring(token.storage_id or "") ~= tostring(record.storage_id) then
        return nil, "ITEM_RECORD_TOKEN_BINDING_INVALID"
    end
    local container = targetContainer or inventoryOf(player)
    if not container then return nil, "TARGET_CONTAINER_UNAVAILABLE" end
    Items.containerCreateAttemptCount = Items.containerCreateAttemptCount + 1
    -- This is the native 42.20.2 Lua route. The game itself calls
    -- inventory:AddItem(fullType) and returns the exact attached instance.
    local attached, attachedReason = addToContainer(container, Constants.BACKUP_ITEM)
    if not attached then
        return nil, "NATIVE_ATTACHED_ITEM_CREATE_FAILED:"
            .. tostring(attachedReason)
    end
    local written, writeReason = Items.WriteRecordMetadata(attached, record)
    if not written then
        local removed, removeReason = Items.RemoveExact(container, attached)
        if not removed then
            return nil, "NATIVE_ATTACHED_ITEM_ROLLBACK_FAILED:"
                .. tostring(writeReason) .. "|" .. tostring(removeReason)
        end
        Items.containerCreateRollbackCount =
            Items.containerCreateRollbackCount + 1
        return nil, "NATIVE_ATTACHED_ITEM_METADATA_WRITE_ROLLED_BACK:"
            .. tostring(writeReason)
    end
    local metadata, metadataReason = Items.ReadBackupMetadata(attached)
    if not metadata then
        local removed, removeReason = Items.RemoveExact(container, attached)
        if not removed then
            return nil, "NATIVE_ATTACHED_ITEM_READBACK_ROLLBACK_FAILED:"
                .. tostring(metadataReason) .. "|" .. tostring(removeReason)
        end
        Items.containerCreateRollbackCount =
            Items.containerCreateRollbackCount + 1
        return nil, "NATIVE_ATTACHED_ITEM_METADATA_READBACK_ROLLED_BACK:"
            .. tostring(metadataReason)
    end
    Items.containerCreateSuccessCount = Items.containerCreateSuccessCount + 1
    return attached, "UNIQUE_RECORD_ITEM_CREATED_NATIVE_ATTACHED"
end

-- This check deliberately avoids registry lookups. It is used while the
-- record and token are still provisional, before their final commit.
function Items.ValidatePreparedBackupItem(player, item, record, targetContainer)
    if not player or not item or type(record) ~= "table" then
        return false, "PREPARED_ITEM_VALIDATION_INPUT_INVALID"
    end
    if itemType(item) ~= Constants.BACKUP_ITEM then
        return false, "PREPARED_ITEM_FULL_TYPE_MISMATCH"
    end
    local container = targetContainer or inventoryOf(player)
    if not container or not containsExact(container, item) then
        return false, "PREPARED_ITEM_NOT_EXACTLY_ATTACHED"
    end
    local countOk, count = invoke(item, "getCount")
    if not countOk or tonumber(count) ~= 1 then
        return false, "PREPARED_ITEM_COUNT_INVALID"
    end
    local stackOk, canStack = invoke(item, "CanStack", item)
    if not stackOk then return false, "PREPARED_ITEM_CAN_STACK_UNREADABLE" end
    if canStack == true then return false, "PREPARED_ITEM_CAN_STACK_TRUE" end
    local metadata, metadataReason = Items.ReadBackupMetadata(item)
    if not metadata then return false, metadataReason end
    for _, key in ipairs({ "record_id", "storage_id", "snapshot_id", "token_id", "item_instance_id",
        "restore_capability_id", "owner_key", "content_digest" }) do
        if tostring(metadata[key]) ~= tostring(record[key]) then
            return false, "PREPARED_ITEM_METADATA_MISMATCH:" .. key
        end
    end
    return true, "PREPARED_ITEM_VALID"
end

function Items.ValidateBoundItem(player, item)
    local accessible, accessReason = Items.IsExactAccessible(player, item)
    if not accessible then return false, accessReason end
    local metadata, metadataReason = Items.ReadBackupMetadata(item)
    if not metadata then
        Items.exactBindingRejectCount = Items.exactBindingRejectCount + 1
        return false, metadataReason
    end
    local record, recordReason = Records.ResolveExactItemRecord(player, metadata)
    if not record then
        Items.exactBindingRejectCount = Items.exactBindingRejectCount + 1
        return false, recordReason
    end
    local validToken, tokenReason, token, entry = Registry.ValidateToken(
        metadata.token_id, nil)
    if not validToken or not token or not entry then return false, tokenReason end
    if tostring(token.snapshot_id) ~= tostring(record.snapshot_id)
        or tostring(token.token_id) ~= tostring(record.token_id) then
        return false, "ITEM_RECORD_BINDING_INVALID"
    end
    return true, "EXACT_ITEM_RECORD_VALID", metadata, token, entry, record
end

function Items.SetConsumed(item, consumed)
    local data, reason = itemData(item)
    if not data then return false, reason end
    data[Constants.RECORD_ITEM_CONSUMED_KEY] = consumed == true
    data[Constants.RECORD_ITEM_STATE_KEY] = consumed == true and "CONSUMED" or "ACTIVE"
    return true, "ITEM_CONSUMED_STATE_WRITTEN"
end

function Items.FindExactRecordItem(player, record)
    local backups, inventory = Items.FindByType(player, Constants.BACKUP_ITEM)
    if not backups then return nil, inventory end
    for _, item in ipairs(backups) do
        local metadata = Items.ReadBackupMetadata(item)
        if metadata and tostring(metadata.record_id) == tostring(record.record_id)
            and tostring(metadata.item_instance_id) == tostring(record.item_instance_id)
            and tostring(metadata.restore_capability_id) == tostring(record.restore_capability_id) then
            return item, "EXACT_RECORD_ITEM_FOUND"
        end
    end
    return nil, "EXACT_RECORD_ITEM_NOT_FOUND"
end

function Items.RemoveExactRecordItem(player, record)
    local item, reason = Items.FindExactRecordItem(player, record)
    if not item then return false, reason end
    return Items.RemoveExact(containerOf(item), item)
end

local function markLegacyAmbiguous(player, item, reason)
    local data = itemData(item)
    if data then
        data[Constants.RECORD_ITEM_LEGACY_AMBIGUOUS_KEY] = true
        data[Constants.RECORD_ITEM_STATE_KEY] = "LEGACY_AMBIGUOUS"
        data[Constants.RECORD_ITEM_CONSUMED_KEY] = false
    end
    invoke(item, "setCount", 1)
    invoke(item, "setCustomName", true)
    invoke(item, "setName", "Legacy record ownership ambiguous")
    Records.MarkLegacyAmbiguous(player, tostring(item), reason)
    Items.legacyAmbiguousCount = Items.legacyAmbiguousCount + 1
    print("[XNP PURPLE LEGACY MIGRATION] result=LEGACY_AMBIGUOUS"
        .. " item_preserved=true reason=" .. tostring(reason))
    return false, "LEGACY_AMBIGUOUS"
end

function Items.MigrateLegacyItem(player, item)
    if itemType(item) ~= Constants.BACKUP_ITEM then return false, "NOT_LEGACY_BACKUP_ITEM" end
    local already = Items.ReadBackupMetadata(item)
    if already then return true, "ITEM_ALREADY_SCHEMA3" end
    local countOk, count = invoke(item, "getCount")
    if not countOk or tonumber(count) ~= 1 then
        return markLegacyAmbiguous(player, item, "LEGACY_STACK_METADATA_SHARED")
    end
    local data, dataReason = itemData(item)
    if not data then return false, dataReason end
    local tokenId = data[Constants.ITEM_TOKEN_ID_KEY]
    local snapshotId = data[Constants.ITEM_SNAPSHOT_ID_KEY]
    if type(tokenId) ~= "string" or tokenId == "" or type(snapshotId) ~= "string" or snapshotId == "" then
        return markLegacyAmbiguous(player, item, "LEGACY_METADATA_MISSING")
    end
    local token = Registry.GetToken(tokenId)
    local entry = Registry.GetEntry(snapshotId)
    if not token or not entry or tostring(token.snapshot_id) ~= tostring(snapshotId)
        or type(entry.snapshot) ~= "table" then
        return markLegacyAmbiguous(player, item, "LEGACY_METADATA_CONFLICT")
    end
    local record = Records.FindLegacyBinding(player, tokenId, snapshotId)
    if not record then
        local created, createReason = Records.CreateFromSnapshot(player, entry.snapshot,
            "LEGACY_ITEM_EXACT", tokenId)
        if not created then return markLegacyAmbiguous(player, item, createReason) end
        record = created
    end
    local written, writeReason = Items.WriteRecordMetadata(item, record)
    if not written then return markLegacyAmbiguous(player, item, writeReason) end
    Items.legacyMigrationCount = Items.legacyMigrationCount + 1
    print("[XNP PURPLE LEGACY MIGRATION] result=UNIQUE_ITEM_MIGRATED"
        .. " record_id=" .. record.record_id
        .. " item_instance_id=" .. record.item_instance_id)
    return true, "LEGACY_ITEM_MIGRATED"
end

function Items.MigrateVisibleLegacyItems(player)
    local backups = Items.FindByType(player, Constants.BACKUP_ITEM)
    local migrated, ambiguous = 0, 0
    for _, item in ipairs(backups or {}) do
        local ok, reason = Items.MigrateLegacyItem(player, item)
        if ok and reason == "LEGACY_ITEM_MIGRATED" then migrated = migrated + 1 end
        if reason == "LEGACY_AMBIGUOUS" then ambiguous = ambiguous + 1 end
    end
    return true, "VISIBLE_LEGACY_ITEM_SCAN_COMPLETE", migrated, ambiguous
end

local function inputLog(route, item, accepted, reason)
    local metadata = Items.ReadBackupMetadata(item)
    print("[XNP PURPLE ITEM INPUT] route=" .. tostring(route)
        .. " accepted=" .. tostring(accepted == true)
        .. " record_id=" .. tostring(metadata and metadata.record_id or "NONE")
        .. " item_instance_id=" .. tostring(metadata and metadata.item_instance_id or "NONE")
        .. " reason=" .. tostring(reason or "NONE"))
end

function Items.HandleInput(route, playerIndex, item)
    if itemType(item) ~= Constants.BACKUP_ITEM then return false, "NOT_XNP_PURPLE_BACKUP_ITEM" end
    local player = playerByIndex(playerIndex)
    if not player then return true, "PLAYER_RESOLUTION_FAILED" end
    local metadata = Items.ReadBackupMetadata(item)
    if not metadata then
        local migrated, migrationReason = Items.MigrateLegacyItem(player, item)
        if not migrated then
            inputLog(route, item, false, migrationReason)
            return true, migrationReason
        end
    end
    local transaction = Core.PurpleLifeStockTransactions
    if not transaction or type(transaction.QueueRestore) ~= "function" then
        return true, "TRANSACTION_MODULE_UNAVAILABLE"
    end
    local ok, queued, reason = pcall(transaction.QueueRestore, player, item)
    inputLog(route, item, ok and queued == true, ok and reason or queued)
    return true, ok and reason or "TRANSACTION_EXCEPTION"
end

function Items.HandleDoubleClick(playerIndex, item)
    return Items.HandleInput("DOUBLE_CLICK", playerIndex, item)
end

local function forEachContextEntry(collection, callback)
    if type(collection) == "table" then
        for _, entry in ipairs(collection) do callback(entry) end
        return
    end
    local ok, size = invoke(collection, "size")
    for index = 0, (ok and tonumber(size) or 0) - 1 do
        local got, entry = invoke(collection, "get", index)
        if got and entry then callback(entry) end
    end
end

local function collectBackupItem(items)
    local found = nil
    forEachContextEntry(items, function(entry)
        if found or not entry then return end
        if itemType(entry) == Constants.BACKUP_ITEM then found = entry; return end
        if type(entry) == "table" and entry.items then
            forEachContextEntry(entry.items, function(child)
                if not found and itemType(child) == Constants.BACKUP_ITEM then found = child end
            end)
        end
    end)
    return found
end

function Items.OnContextAction(item, playerIndex)
    return Items.HandleInput("CONTEXT_MENU", playerIndex, item)
end

function Items.OnRequestDeleteRecord(record, playerIndex)
    local player = playerByIndex(playerIndex)
    local tx = Core.PurpleLifeStockTransactions
    if not player or not tx then return false, "RECORD_DELETE_UNAVAILABLE" end
    return tx.RequestDeleteInheritanceRecord(player, record.record_id)
end

function Items.OnConfirmDeleteRecord(record, playerIndex)
    local player = playerByIndex(playerIndex)
    local tx = Core.PurpleLifeStockTransactions
    if not player or not tx then return false, "RECORD_DELETE_UNAVAILABLE" end
    return tx.ConfirmDeleteInheritanceRecord(player, record.record_id)
end

-- This intentionally stays below the transaction boundary. It only joins the
-- already-authoritative record order with each exact inventory item and its
-- existing binding validator; opening a context menu must not preflight or
-- mutate a restore transaction.
function Items.QueryCurrentValidBackupRows(player)
    local records, recordsReason = Records.ListValid(player)
    if type(records) ~= "table" then return {}, recordsReason end
    local rows = {}
    for _, record in ipairs(records) do
        local item = Items.FindExactRecordItem(player, record)
        if item then
            local valid, _, metadata = Items.ValidateBoundItem(player, item)
            if valid and metadata
                and tostring(metadata.record_id) == tostring(record.record_id)
                and tostring(metadata.item_instance_id) == tostring(record.item_instance_id) then
                rows[#rows + 1] = { record = record, item = item, metadata = metadata }
            end
        end
    end
    return rows, "CURRENT_VALID_BACKUP_ROWS"
end

function Items.OnContextRestoreRecord(row, playerIndex)
    if type(row) ~= "table" or not row.item then
        return false, "CURRENT_VALID_BACKUP_ROW_MISSING"
    end
    return Items.OnContextAction(row.item, playerIndex)
end

local function removeGeneratedMenuRoots(context)
    if type(context) ~= "table" or type(context.options) ~= "table" then return end
    for index = #context.options, 1, -1 do
        local option = context.options[index]
        if type(option) == "table" and option.xnpPurpleBackupMenuRoot == true then
            table.remove(context.options, index)
        end
    end
end

local function addRecordOptions(context, root, rows, playerIndex)
    local canUseSubmenus = ISContextMenu and type(ISContextMenu.getNew) == "function"
        and type(context.addSubMenu) == "function"
    if canUseSubmenus then
        local menu = ISContextMenu:getNew(context)
        context:addSubMenu(root, menu)
        for _, row in ipairs(rows) do
            local recordRoot = menu:addOption(tostring(row.record.display_name), row)
            local recordMenu = ISContextMenu:getNew(menu)
            menu:addSubMenu(recordRoot, recordMenu)
            recordMenu:addOption(getText("ContextMenu_XNPPurpleUseBackup"), row,
                Items.OnContextRestoreRecord, playerIndex)
            local pending = Records.IsDeletePending(playerByIndex(playerIndex),
                row.record.record_id) == true
            local key = pending and "ContextMenu_XNPPurpleConfirmDeleteRecord"
                or "ContextMenu_XNPPurpleDeleteRecord"
            local callback = pending and Items.OnConfirmDeleteRecord or Items.OnRequestDeleteRecord
            recordMenu:addOption(getText(key), row.record, callback, playerIndex)
        end
        return
    end
    for _, row in ipairs(rows) do
        context:addOption(getText("ContextMenu_XNPPurpleUseBackup") .. ": "
            .. tostring(row.record.display_name), row, Items.OnContextRestoreRecord, playerIndex)
        context:addOption(getText("ContextMenu_XNPPurpleDeleteRecord") .. ": "
            .. tostring(row.record.display_name), row.record, Items.OnRequestDeleteRecord, playerIndex)
    end
end

function Items.OnFillInventoryObjectContextMenu(playerIndex, context, items)
    local player = playerByIndex(playerIndex)
    if not player or not context then return end
    local backup = collectBackupItem(items)
    if not backup then return end
    removeGeneratedMenuRoots(context)
    local rows = Items.QueryCurrentValidBackupRows(player)
    if #rows == 0 then return end
    local root = context:addOption(getText("ContextMenu_XNPPurpleUseBackup"))
    if type(root) == "table" then root.xnpPurpleBackupMenuRoot = true end
    addRecordOptions(context, root, rows, playerIndex)
end

local function hoveredPurpleItem(pane)
    if not pane or not pane.items or not pane.mouseOverOption then return nil end
    local entry = pane.items[pane.mouseOverOption]
    if itemType(entry) == Constants.BACKUP_ITEM then return entry end
    if type(entry) == "table" and entry.items then return collectBackupItem(entry.items) end
    return nil
end

function Items.InstallContextMenu()
    if Items.contextMenuInstalled then return true, "CONTEXT_MENU_ALREADY_INSTALLED" end
    if not Events or not Events.OnFillInventoryObjectContextMenu then
        return false, "INVENTORY_CONTEXT_MENU_EVENT_UNAVAILABLE"
    end
    Events.OnFillInventoryObjectContextMenu.Add(Items.OnFillInventoryObjectContextMenu)
    Items.contextMenuInstalled = true
    return true, "CONTEXT_MENU_INSTALLED"
end

function Items.InstallDoubleClick()
    if Items.doubleClickInstalled then return true, "DOUBLE_CLICK_ALREADY_INSTALLED" end
    if not ISInventoryPane or type(ISInventoryPane.doContextualDblClick) ~= "function"
        or type(ISInventoryPane.onMouseDoubleClick) ~= "function" then
        return false, "INVENTORY_DOUBLE_CLICK_API_UNAVAILABLE"
    end
    Items.originalContextualDoubleClick = ISInventoryPane.doContextualDblClick
    ISInventoryPane.doContextualDblClick = function(pane, item)
        if Items.HandleDoubleClick(pane and pane.player or 0, item) then return true end
        return Items.originalContextualDoubleClick(pane, item)
    end
    Items.originalMouseDoubleClick = ISInventoryPane.onMouseDoubleClick
    ISInventoryPane.onMouseDoubleClick = function(pane, x, y)
        local item = hoveredPurpleItem(pane)
        if item and Items.HandleDoubleClick(pane and pane.player or 0, item) then
            pane.previousMouseUp = nil
            return true
        end
        return Items.originalMouseDoubleClick(pane, x, y)
    end
    Items.doubleClickInstalled = true
    return true, "DOUBLE_CLICK_INSTALLED"
end

function Items.InstallInteractions()
    local contextOk, contextReason = Items.InstallContextMenu()
    local doubleOk, doubleReason = Items.InstallDoubleClick()
    return contextOk and doubleOk, tostring(contextReason) .. "|" .. tostring(doubleReason)
end

function Items.GetAuditSnapshot()
    return {
        schema_version = Constants.RECORD_ITEM_SCHEMA_VERSION,
        item_can_stack = false,
        item_count_per_instance = 1,
        nonstack_route = "SCRIPT_CANSTACK_FALSE_AND_CANSTACK_READBACK",
        exact_binding_reject_count = Items.exactBindingRejectCount,
        legacy_migration_count = Items.legacyMigrationCount,
        legacy_ambiguous_count = Items.legacyAmbiguousCount,
        global_latest_record_fallback_count = 0,
        last_selected_record_fallback_count = 0,
        snapshot_global_slot_fallback_count = 0,
        item_factory_route = "DISABLED_NOT_EXPOSED_TO_KAHLUA",
        native_attached_create_route = "ItemContainer:AddItem(fullType)",
        native_attached_create_attempt_count = Items.containerCreateAttemptCount,
        native_attached_create_success_count = Items.containerCreateSuccessCount,
        native_attached_create_rollback_count = Items.containerCreateRollbackCount,
    }
end

Core.PurpleLifeStockItems = Items
return Items
