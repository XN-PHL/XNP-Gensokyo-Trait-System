require "XNP_PZ_DistanceRunner/XNP_DR_PurpleLifeStock_Constants"
require "XNP_PZ_DistanceRunner/XNP_DR_PurpleLifeStock_Codec"
require "XNP_PZ_DistanceRunner/XNP_DR_PurpleLifeStock_Registry"
require "XNP_PZ_DistanceRunner/XNP_DR_PurpleLifeStock_Storage"

local Core = XNP_PZ_DistanceRunner
local Constants = Core.PurpleLifeStockConstants
local Codec = Core.PurpleLifeStockCodec
local Registry = Core.PurpleLifeStockRegistry
local Storage = Core.PurpleLifeStockStorage

local Records = {
    schema_version = 4,
    namespace = "XNP_PurpleInheritanceRecordLibraryV4",
    serial = 0,
}

local STATE_ACTIVE = "ACTIVE"
local STATE_RESTORING = "RESTORING"
local STATE_CONSUMED = "CONSUMED"
local STATE_DELETED = "DELETED"
local STATE_LEGACY_AMBIGUOUS = "LEGACY_AMBIGUOUS"
local LEGACY_V3_NAMESPACE = "XNP_PurpleInheritanceRecordLibraryV3"
local library

local function nowMs()
    if type(getTimestampMs) == "function" then
        local ok, value = pcall(getTimestampMs)
        if ok and tonumber(value) then return tonumber(value) end
    end
    return os.time() * 1000
end

local function transmit()
    if ModData and type(ModData.transmit) == "function" then
        pcall(ModData.transmit, Records.namespace)
    elseif GlobalModData and type(GlobalModData.transmit) == "function" then
        pcall(GlobalModData.transmit, Records.namespace)
    end
end

local function safePart(value)
    return tostring(value or "OWNER"):gsub("[^%w]", "_")
end

local function newId(prefix, ownerKey)
    Records.serial = Records.serial + 1
    return prefix .. "-v3-" .. tostring(nowMs()) .. "-" .. tostring(Records.serial)
        .. "-" .. safePart(ownerKey)
end

local function listCopy(values)
    local result, seen = {}, {}
    for _, value in ipairs(values or {}) do
        local id = tostring(value or "")
        if id ~= "" and not seen[id] then
            seen[id] = true
            result[#result + 1] = id
        end
    end
    table.sort(result)
    return result
end

local function perkMap(values)
    local result = {}
    for _, perk in ipairs(values or {}) do
        if type(perk) == "table" and tostring(perk.id or "") ~= "" then
            result[tostring(perk.id)] = tonumber(perk.xp) or 0
        end
    end
    return result
end

local function sourceName(snapshot)
    local identity = snapshot and snapshot.payload and snapshot.payload.identity or {}
    local name = (tostring(identity.forename or "") .. " "
        .. tostring(identity.surname or "")):gsub("^%s+", ""):gsub("%s+$", "")
    return name ~= "" and name or "Unknown"
end

local function digest(payload)
    return Codec.PayloadChecksum(payload)
end

local function deepFreezePayload(payload)
    local copied, copyReason = Codec.CopySerializable(payload)
    if not copied then return nil, copyReason end
    local normalized, normalizeReason = Codec.NormalizePayload(copied)
    if not normalized then return nil, normalizeReason end
    local frozen, frozenReason = Codec.CopySerializable(normalized)
    if not frozen then return nil, frozenReason end
    local contentDigest, digestReason = digest(frozen)
    if not contentDigest then return nil, digestReason end
    return frozen, contentDigest
end

local function validState(state)
    return state == STATE_ACTIVE or state == STATE_RESTORING or state == STATE_CONSUMED
        or state == STATE_DELETED or state == STATE_LEGACY_AMBIGUOUS
end

local function legacyV3Library()
    local result = nil
    if ModData and type(ModData.getOrCreate) == "function" then
        local ok, value = pcall(ModData.getOrCreate, LEGACY_V3_NAMESPACE)
        if ok then result = value end
    end
    if not result and GlobalModData and type(GlobalModData.getOrCreate) == "function" then
        local ok, value = pcall(GlobalModData.getOrCreate, LEGACY_V3_NAMESPACE)
        if ok then result = value end
    end
    return type(result) == "table" and result or nil
end

local function legacyV3RecordValid(record)
    if type(record) ~= "table" or tonumber(record.schema_version) ~= 3
        or type(record.snapshot_payload) ~= "table" or not validState(record.state) then
        return false
    end
    for _, key in ipairs({ "record_id", "snapshot_id", "token_id", "item_instance_id",
        "restore_capability_id", "owner_key", "content_digest" }) do
        if type(record[key]) ~= "string" or record[key] == "" then return false end
    end
    local actualDigest = Codec.PayloadChecksum(record.snapshot_payload)
    return actualDigest ~= nil and actualDigest == record.content_digest
end

local function cleanupPreparedMigration(result)
    local pending = result.schema3_to_schema4_migration
    if type(pending) ~= "table" or pending.phase ~= "PREPARED" then return true end
    for _, binding in ipairs(pending.storage_bindings or {}) do
        Storage.DeleteExact(binding)
    end
    result.schema3_to_schema4_migration = nil
    transmit()
    return true
end

-- Schema 3 stored the payload inside every record. Schema 4 moves each
-- payload into exactly one dedicated ModData entry. The v4 index is changed
-- only after every storage copy has passed a digest readback; an interrupted
-- prepare is cleaned on the next access and leaves v3 untouched.
function Records.MigrateSchema3(result)
    cleanupPreparedMigration(result)
    if type(result.schema3_to_schema4_migration) == "table"
        and result.schema3_to_schema4_migration.phase == "COMPLETE" then
        return true, "SCHEMA3_MIGRATION_ALREADY_COMPLETE"
    end
    local legacy = legacyV3Library()
    local legacyRecords = legacy and legacy.records_by_id
    local legacyCount = 0
    for _ in pairs(legacyRecords or {}) do legacyCount = legacyCount + 1 end
    if type(legacyRecords) ~= "table" or legacyCount == 0 then
        result.schema3_to_schema4_migration = { phase = "COMPLETE", migrated_count = 0 }
        return true, "SCHEMA3_MIGRATION_NOT_REQUIRED"
    end

    local prepared, ordered, seen = {}, {}, {}
    for _, recordId in ipairs(legacy.ordered_record_ids or {}) do
        recordId = tostring(recordId or "")
        if recordId ~= "" and not seen[recordId] then
            seen[recordId] = true
            ordered[#ordered + 1] = recordId
        end
    end
    for recordId in pairs(legacyRecords) do
        recordId = tostring(recordId or "")
        if recordId ~= "" and not seen[recordId] then
            seen[recordId] = true
            ordered[#ordered + 1] = recordId
        end
    end
    table.sort(ordered)
    for _, recordId in ipairs(ordered) do
        local oldRecord = legacyRecords[recordId]
        if not legacyV3RecordValid(oldRecord) then
            return false, "SCHEMA3_MIGRATION_RECORD_INVALID:" .. tostring(recordId)
        end
        local copied, copyReason = Codec.CopySerializable(oldRecord)
        if not copied then return false, "SCHEMA3_MIGRATION_COPY_FAILED:" .. tostring(copyReason) end
        local storage, storageReason = Storage.Prepare(copied.owner_key, copied.record_id, {
            snapshot_id = copied.snapshot_id, payload = copied.snapshot_payload, source = copied.source,
        }, "SCHEMA3_TO_SCHEMA4")
        if not storage then return false, "SCHEMA3_MIGRATION_STORAGE_PREPARE_FAILED:" .. tostring(storageReason) end
        copied.schema_version = Records.schema_version
        copied.storage_id = storage.storage_id
        copied.snapshot_payload = nil
        copied.content_digest = storage.content_digest
        copied.content_sha256 = storage.content_digest
        prepared[#prepared + 1] = { record = copied, storage = storage }
    end

    result.schema3_to_schema4_migration = {
        phase = "PREPARED", source_schema = 3, target_schema = 4,
        storage_bindings = {}, prepared_real_ms = nowMs(),
    }
    for _, candidate in ipairs(prepared) do
        result.schema3_to_schema4_migration.storage_bindings[#result.schema3_to_schema4_migration.storage_bindings + 1] = {
            storage_id = candidate.storage.storage_id,
            record_id = candidate.record.record_id,
            snapshot_id = candidate.record.snapshot_id,
        }
    end
    transmit()
    local committed = {}
    for _, candidate in ipairs(prepared) do
        local ok, reason = Storage.Commit(candidate.storage)
        if not ok then
            for _, rollback in ipairs(committed) do Storage.DeleteExact(rollback.record) end
            result.schema3_to_schema4_migration = nil
            transmit()
            return false, "SCHEMA3_MIGRATION_STORAGE_COMMIT_FAILED:" .. tostring(reason)
        end
        local payload, readReason = Storage.ReadExact(candidate.record)
        if not payload then
            for _, rollback in ipairs(committed) do Storage.DeleteExact(rollback.record) end
            Storage.DeleteExact(candidate.record)
            result.schema3_to_schema4_migration = nil
            transmit()
            return false, "SCHEMA3_MIGRATION_STORAGE_READBACK_FAILED:" .. tostring(readReason)
        end
        committed[#committed + 1] = candidate
    end
    for _, candidate in ipairs(prepared) do
        result.records_by_id[candidate.record.record_id] = candidate.record
    end
    result.ordered_record_ids = ordered
    result.schema3_to_schema4_migration = {
        phase = "COMPLETE", source_schema = 3, target_schema = 4,
        migrated_count = #prepared, completed_real_ms = nowMs(),
    }
    transmit()
    print("[XNP PURPLE SCHEMA MIGRATION] result=SCHEMA3_TO_SCHEMA4_COMPLETE count="
        .. tostring(#prepared))
    return true, "SCHEMA3_MIGRATION_COMPLETE"
end

library = function()
    local result = nil
    if ModData and type(ModData.getOrCreate) == "function" then
        local ok, value = pcall(ModData.getOrCreate, Records.namespace)
        if ok then result = value end
    end
    if not result and GlobalModData and type(GlobalModData.getOrCreate) == "function" then
        local ok, value = pcall(GlobalModData.getOrCreate, Records.namespace)
        if ok then result = value end
    end
    if type(result) ~= "table" then return nil, "WORLD_MODDATA_UNAVAILABLE" end
    result.schema_version = Records.schema_version
    result.records_by_id = type(result.records_by_id) == "table" and result.records_by_id or {}
    result.ordered_record_ids = type(result.ordered_record_ids) == "table" and result.ordered_record_ids or {}
    result.pending_delete_by_owner = type(result.pending_delete_by_owner) == "table" and result.pending_delete_by_owner or {}
    result.restore_transactions = type(result.restore_transactions) == "table" and result.restore_transactions or {}
    result.legacy_item_migration = type(result.legacy_item_migration) == "table" and result.legacy_item_migration or {}
    local migrated, migrationReason = Records.MigrateSchema3(result)
    if not migrated then return nil, migrationReason end
    return result, "RECORD_LIBRARY_READY"
end

local function validRecord(record)
    if type(record) ~= "table" or record.schema_version ~= Records.schema_version then
        return false, "RECORD_SCHEMA_INVALID"
    end
    for _, key in ipairs({ "record_id", "storage_id", "snapshot_id", "token_id", "item_instance_id",
        "restore_capability_id", "owner_key", "content_digest" }) do
        if type(record[key]) ~= "string" or record[key] == "" then
            return false, "RECORD_FIELD_INVALID:" .. key
        end
    end
    if not validState(record.state) then return false, "RECORD_STATE_INVALID" end
    return true, "RECORD_VALID"
end

local function ownedBy(record, ownerKey)
    return type(record) == "table" and tostring(record.owner_key or "")
        == tostring(ownerKey or "")
end

local function removeOrdered(values, id)
    for index = #values, 1, -1 do
        if values[index] == id then table.remove(values, index) end
    end
end

local function activeRecord(record)
    local valid, reason = validRecord(record)
    if not valid then return false, reason end
    if record.state ~= STATE_ACTIVE then return false, "RECORD_NOT_ACTIVE:" .. tostring(record.state) end
    return true, "RECORD_ACTIVE"
end

function Records.PrepareFromSnapshot(player, snapshot, source, tokenId)
    local lib, reason = library()
    if not lib then return nil, reason end
    if type(snapshot) ~= "table" or type(snapshot.payload) ~= "table" then
        return nil, "SNAPSHOT_INVALID"
    end
    if type(snapshot.snapshot_id) ~= "string" or snapshot.snapshot_id == "" then
        return nil, "SNAPSHOT_ID_INVALID"
    end
    if type(tokenId) ~= "string" or tokenId == "" then return nil, "TOKEN_ID_REQUIRED" end
    local ownerKey, ownerReason = Registry.OwnerKey(player)
    if not ownerKey then return nil, ownerReason end
    local payload, contentDigest = deepFreezePayload(snapshot.payload)
    if not payload then return nil, contentDigest end
    local recordId = newId("record", ownerKey)
    while lib.records_by_id[recordId] do recordId = newId("record", ownerKey) end
    local sequence = #lib.ordered_record_ids + 1
    local identity = payload.identity or {}
    local storage, storageReason = Storage.Prepare(ownerKey, recordId, snapshot, source)
    if not storage then return nil, storageReason end
    payload = storage.payload
    contentDigest = storage.content_digest
    local record = {
        schema_version = Records.schema_version,
        record_id = recordId,
        storage_id = storage.storage_id,
        snapshot_id = tostring(snapshot.snapshot_id),
        token_id = tostring(tokenId),
        item_instance_id = newId("item", ownerKey),
        restore_capability_id = newId("restore-capability", ownerKey),
        owner_key = ownerKey,
        source = tostring(source or snapshot.source or "UNKNOWN"),
        source_character_name = sourceName(snapshot),
        source_profession_id = tostring(identity.profession_id or ""),
        display_name = sourceName(snapshot) .. " | "
            .. tostring(identity.profession_display or identity.profession_id or "Unknown")
            .. " | #" .. tostring(sequence),
        created_real_ms = nowMs(),
        state = STATE_ACTIVE,
        traits_canonical = listCopy(payload.trait_state and payload.trait_state.actual_traits or payload.traits),
        perks_total_xp = perkMap(payload.perks),
        content_digest = contentDigest,
        content_sha256 = contentDigest,
        _prepared_storage = storage,
    }
    return record, "RECORD_PREPARED"
end

function Records.CommitPrepared(record)
    local lib, reason = library()
    if not lib then return false, reason end
    local valid, validReason = validRecord(record)
    if not valid then return false, validReason end
    if lib.records_by_id[record.record_id] then
        return false, "RECORD_ID_ALREADY_EXISTS"
    end
    local storageCommitted, storageReason = Storage.Commit(record._prepared_storage)
    if not storageCommitted then return false, storageReason end
    lib.records_by_id[record.record_id] = record
    record._prepared_storage = nil
    lib.ordered_record_ids[#lib.ordered_record_ids + 1] = record.record_id
    transmit()
    return true, "RECORD_COMMITTED"
end

function Records.ReadExactStoragePayload(record)
    return Storage.ReadExact(record)
end

-- Kept for old callers only. Production record creation uses the explicit
-- prepare/commit path in PurpleLifeStock_Transactions.
function Records.CreateFromSnapshot(player, snapshot, source, tokenId)
    local record, prepareReason = Records.PrepareFromSnapshot(
        player, snapshot, source, tokenId)
    if not record then return nil, prepareReason end
    local committed, commitReason = Records.CommitPrepared(record)
    return committed and record or nil, committed and "RECORD_CREATED" or commitReason
end

function Records.Get(recordIdValue)
    local lib, reason = library()
    if not lib then return nil, reason end
    local record = lib.records_by_id[tostring(recordIdValue or "")]
    local valid, validReason = validRecord(record)
    return valid and record or nil, valid and "RECORD_FOUND" or validReason
end

function Records.DiscardUnbound(record)
    local lib, reason = library()
    if not lib then return false, reason end
    if type(record) ~= "table" or type(record.record_id) ~= "string" then
        return false, "RECORD_DISCARD_INPUT_INVALID"
    end
    local current = lib.records_by_id[record.record_id]
    if current ~= record or current.state ~= STATE_ACTIVE then
        return false, "RECORD_DISCARD_NOT_ACTIVE"
    end
    lib.records_by_id[record.record_id] = nil
    removeOrdered(lib.ordered_record_ids, record.record_id)
    local storageDeleted, storageReason = Storage.DeleteExact(record)
    if not storageDeleted then
        lib.records_by_id[record.record_id] = record
        lib.ordered_record_ids[#lib.ordered_record_ids + 1] = record.record_id
        return false, "UNBOUND_RECORD_STORAGE_ROLLBACK_FAILED:" .. tostring(storageReason)
    end
    transmit()
    return true, "UNBOUND_RECORD_DISCARDED"
end

function Records.ListActive(player)
    local lib, reason = library()
    if not lib then return nil, reason end
    local ownerKey, ownerReason = Registry.OwnerKey(player)
    if not ownerKey then return nil, ownerReason end
    local result = {}
    for _, id in ipairs(lib.ordered_record_ids) do
        local record = lib.records_by_id[id]
        if ownedBy(record, ownerKey) and activeRecord(record) then
            result[#result + 1] = record
        end
    end
    return result, "ACTIVE_RECORDS_LISTED"
end

function Records.ListValid(player)
    return Records.ListActive(player)
end

function Records.ResolveExactItemRecord(player, metadata)
    if type(metadata) ~= "table" then return nil, "ITEM_RECORD_BINDING_INVALID" end
    local record, reason = Records.Get(metadata.record_id)
    if not record then return nil, reason end
    local ownerKey, ownerReason = Registry.OwnerKey(player)
    if not ownerKey then return nil, ownerReason end
    if not ownedBy(record, ownerKey) then return nil, "ITEM_RECORD_BINDING_INVALID" end
    local active, activeReason = activeRecord(record)
    if not active then return nil, activeReason end
    for _, key in ipairs({ "storage_id", "snapshot_id", "token_id", "item_instance_id",
        "restore_capability_id", "content_digest", "owner_key" }) do
        if tostring(metadata[key] or "") ~= tostring(record[key] or "") then
            return nil, "ITEM_RECORD_BINDING_INVALID"
        end
    end
    return record, "EXACT_ITEM_RECORD_BOUND"
end

function Records.FindLegacyBinding(player, tokenId, snapshotId)
    local lib, reason = library()
    if not lib then return nil, reason end
    local ownerKey, ownerReason = Registry.OwnerKey(player)
    if not ownerKey then return nil, ownerReason end
    for _, id in ipairs(lib.ordered_record_ids) do
        local record = lib.records_by_id[id]
        if ownedBy(record, ownerKey) and tostring(record.token_id) == tostring(tokenId)
            and tostring(record.snapshot_id) == tostring(snapshotId)
            and record.state == STATE_ACTIVE and validRecord(record) then
            return record, "LEGACY_BINDING_FOUND"
        end
    end
    return nil, "LEGACY_BINDING_NOT_FOUND"
end

function Records.RequestDelete(player, recordIdValue)
    local record, reason = Records.Get(recordIdValue)
    if not record then return false, reason end
    local ownerKey, ownerReason = Registry.OwnerKey(player)
    if not ownerKey then return false, ownerReason end
    if not ownedBy(record, ownerKey) or record.state ~= STATE_ACTIVE then
        return false, "RECORD_DELETE_NOT_ALLOWED"
    end
    local lib = library()
    lib.pending_delete_by_owner[ownerKey] = record.record_id
    transmit()
    return true, "DELETE_CONFIRM_REQUIRED"
end

function Records.ConfirmDelete(player, recordIdValue)
    local lib, reason = library()
    if not lib then return nil, reason end
    local ownerKey, ownerReason = Registry.OwnerKey(player)
    if not ownerKey then return nil, ownerReason end
    local id = tostring(recordIdValue or "")
    if lib.pending_delete_by_owner[ownerKey] ~= id then
        return nil, "DELETE_CONFIRMATION_MISMATCH"
    end
    local record = lib.records_by_id[id]
    if not ownedBy(record, ownerKey) or record.state ~= STATE_ACTIVE then
        return nil, "RECORD_DELETE_NOT_ALLOWED"
    end
    record.state = STATE_DELETED
    record.deleted_real_ms = nowMs()
    removeOrdered(lib.ordered_record_ids, id)
    lib.pending_delete_by_owner[ownerKey] = nil
    transmit()
    print("[XNP PURPLE RECORD] action=DELETE record_id=" .. id
        .. " item_instance_id=" .. record.item_instance_id .. " confirmed=true")
    return record, "RECORD_DELETED"
end

function Records.ReactivateAfterDeleteFailure(record)
    local lib, reason = library()
    if not lib then return false, reason end
    if type(record) ~= "table" or record.state ~= STATE_DELETED then
        return false, "RECORD_REACTIVATION_NOT_ALLOWED"
    end
    record.state = STATE_ACTIVE
    local present = false
    for _, id in ipairs(lib.ordered_record_ids) do
        if id == record.record_id then present = true end
    end
    if not present then lib.ordered_record_ids[#lib.ordered_record_ids + 1] = record.record_id end
    transmit()
    return true, "RECORD_DELETE_ROLLED_BACK"
end

function Records.IsDeletePending(player, recordIdValue)
    local lib, reason = library()
    if not lib then return false, reason end
    local ownerKey, ownerReason = Registry.OwnerKey(player)
    if not ownerKey then return false, ownerReason end
    return lib.pending_delete_by_owner[ownerKey] == tostring(recordIdValue or ""), "DELETE_PENDING_READ"
end

function Records.Rename(player, recordIdValue, displayName)
    local record, reason = Records.Get(recordIdValue)
    if not record then return false, reason end
    local ownerKey, ownerReason = Registry.OwnerKey(player)
    if not ownerKey then return false, ownerReason end
    if not ownedBy(record, ownerKey) or record.state ~= STATE_ACTIVE then
        return false, "RECORD_RENAME_NOT_ALLOWED"
    end
    local normalized = tostring(displayName or ""):gsub("[\r\n]", " ")
    if normalized == "" or #normalized > 96 then return false, "DISPLAY_NAME_INVALID" end
    record.display_name = normalized
    transmit()
    return true, "RECORD_RENAMED"
end

function Records.BeginRestore(record, metadata)
    local lib, reason = library()
    if not lib then return nil, reason end
    if not record or not metadata then return nil, "ITEM_RECORD_BINDING_INVALID" end
    local active, activeReason = activeRecord(record)
    if not active then return nil, activeReason end
    if tostring(record.item_instance_id) ~= tostring(metadata.item_instance_id)
        or tostring(record.restore_capability_id) ~= tostring(metadata.restore_capability_id) then
        return nil, "ITEM_RECORD_BINDING_INVALID"
    end
    local transactionId = newId("restore-transaction", record.owner_key)
    record.state = STATE_RESTORING
    lib.restore_transactions[transactionId] = {
        transaction_id = transactionId,
        record_id = record.record_id,
        item_instance_id = record.item_instance_id,
        restore_capability_id = record.restore_capability_id,
        status = STATE_RESTORING,
        created_real_ms = nowMs(),
    }
    transmit()
    return transactionId, "RESTORE_TRANSACTION_STARTED"
end

function Records.MarkRestoreConsumed(transactionId)
    local lib, reason = library()
    if not lib then return false, reason end
    local tx = lib.restore_transactions[tostring(transactionId or "")]
    local record = tx and lib.records_by_id[tx.record_id] or nil
    if not tx or not record or tx.status ~= STATE_RESTORING
        or record.state ~= STATE_RESTORING then
        return false, "RESTORE_TRANSACTION_STATE_INVALID"
    end
    record.state = STATE_CONSUMED
    record.consumed_real_ms = nowMs()
    tx.status = STATE_CONSUMED
    tx.completed_real_ms = record.consumed_real_ms
    transmit()
    return true, "RESTORE_RECORD_CONSUMED"
end

function Records.RollbackRestore(transactionId)
    local lib = library()
    local tx = lib and lib.restore_transactions[tostring(transactionId or "")] or nil
    local record = tx and lib.records_by_id[tx.record_id] or nil
    if record and (record.state == STATE_RESTORING or record.state == STATE_CONSUMED) then
        record.state = STATE_ACTIVE
    end
    if tx then
        tx.status = "ROLLED_BACK"
        tx.rolled_back_real_ms = nowMs()
    end
    if lib then transmit() end
    return record ~= nil, record and "RESTORE_TRANSACTION_ROLLED_BACK" or "RESTORE_TRANSACTION_MISSING"
end

function Records.MarkLegacyAmbiguous(player, itemInstanceId, reason)
    local lib, libraryReason = library()
    if not lib then return false, libraryReason end
    local ownerKey, ownerReason = Registry.OwnerKey(player)
    if not ownerKey then return false, ownerReason end
    local key = tostring(ownerKey) .. "|" .. tostring(itemInstanceId or "UNKNOWN")
    lib.legacy_item_migration[key] = {
        owner_key = ownerKey,
        item_instance_id = tostring(itemInstanceId or "UNKNOWN"),
        state = STATE_LEGACY_AMBIGUOUS,
        reason = tostring(reason or "LEGACY_AMBIGUOUS"),
        created_real_ms = nowMs(),
    }
    transmit()
    return true, STATE_LEGACY_AMBIGUOUS
end

function Records.GetAuditSnapshot()
    local lib = library()
    local active, consumed, deleted, ambiguous = 0, 0, 0, 0
    if lib then
        for _, record in pairs(lib.records_by_id) do
            if type(record) == "table" then
                if record.state == STATE_ACTIVE then active = active + 1 end
                if record.state == STATE_CONSUMED then consumed = consumed + 1 end
                if record.state == STATE_DELETED then deleted = deleted + 1 end
            end
        end
        for _ in pairs(lib.legacy_item_migration) do ambiguous = ambiguous + 1 end
    end
    return {
        schema_version = Records.schema_version,
        active_record_count = active,
        consumed_record_count = consumed,
        deleted_record_count = deleted,
        legacy_ambiguous_count = ambiguous,
        global_latest_record_fallback_count = 0,
        last_selected_record_fallback_count = 0,
        snapshot_global_slot_fallback_count = 0,
    }
end

Core.PurpleInheritanceRecords = Records
return Records
