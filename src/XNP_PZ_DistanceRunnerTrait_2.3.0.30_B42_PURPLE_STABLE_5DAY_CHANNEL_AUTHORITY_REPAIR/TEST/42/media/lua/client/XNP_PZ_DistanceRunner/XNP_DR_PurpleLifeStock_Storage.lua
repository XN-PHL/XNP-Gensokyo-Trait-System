require "XNP_PZ_DistanceRunner/XNP_DR_PurpleLifeStock_Codec"

local Core = XNP_PZ_DistanceRunner
local Codec = Core.PurpleLifeStockCodec

-- One persistent ModData entry per record. This is intentionally not a
-- "current" snapshot cache: records only retain the storage id and digest.
local Storage = {
    namespace = "XNP_PurpleLifeStockPerBackupStorageV4",
    schema_version = 4,
    serial = 0,
}

local function nowMs()
    if type(getTimestampMs) == "function" then
        local ok, value = pcall(getTimestampMs)
        if ok and tonumber(value) then return tonumber(value) end
    end
    return os.time() * 1000
end

local function root()
    local value = nil
    if ModData and type(ModData.getOrCreate) == "function" then
        local ok, result = pcall(ModData.getOrCreate, Storage.namespace)
        if ok then value = result end
    end
    if not value and GlobalModData and type(GlobalModData.getOrCreate) == "function" then
        local ok, result = pcall(GlobalModData.getOrCreate, Storage.namespace)
        if ok then value = result end
    end
    if type(value) ~= "table" then return nil, "PER_BACKUP_STORAGE_UNAVAILABLE" end
    value.schema_version = Storage.schema_version
    value.storages = type(value.storages) == "table" and value.storages or {}
    return value
end

local function transmit()
    if ModData and type(ModData.transmit) == "function" then
        pcall(ModData.transmit, Storage.namespace)
    elseif GlobalModData and type(GlobalModData.transmit) == "function" then
        pcall(GlobalModData.transmit, Storage.namespace)
    end
end

function Storage.NewId(ownerKey)
    Storage.serial = Storage.serial + 1
    return "storage-v4-" .. tostring(nowMs()) .. "-" .. tostring(Storage.serial)
        .. "-" .. tostring(ownerKey or "OWNER"):gsub("[^%w]", "_")
end

function Storage.Prepare(ownerKey, recordId, snapshot, source)
    if type(snapshot) ~= "table" or type(snapshot.payload) ~= "table" then
        return nil, "STORAGE_SNAPSHOT_INVALID"
    end
    local payload, copyReason = Codec.CopySerializable(snapshot.payload)
    if not payload then return nil, "STORAGE_DEEP_COPY_FAILED:" .. tostring(copyReason) end
    local digest, digestReason = Codec.PayloadChecksum(payload)
    if not digest then return nil, digestReason end
    local storage = {
        storage_id = Storage.NewId(ownerKey), schema_version = 4,
        owner_key = tostring(ownerKey), record_id = tostring(recordId),
        snapshot_id = tostring(snapshot.snapshot_id), source = tostring(source or snapshot.source),
        created_at = nowMs(), payload = payload, content_digest = digest,
    }
    return storage, "STORAGE_PREPARED"
end

function Storage.Commit(storage)
    local state, reason = root()
    if not state then return false, reason end
    if type(storage) ~= "table" or type(storage.storage_id) ~= "string" then
        return false, "STORAGE_PREPARED_INVALID"
    end
    if state.storages[storage.storage_id] then return false, "STORAGE_ID_EXISTS" end
    local copied, copyReason = Codec.CopySerializable(storage)
    if not copied then return false, copyReason end
    local digest, digestReason = Codec.PayloadChecksum(copied.payload)
    if not digest or digest ~= copied.content_digest then
        return false, "STORAGE_DIGEST_INVALID:" .. tostring(digestReason)
    end
    state.storages[copied.storage_id] = copied
    transmit()
    return true, "STORAGE_COMMITTED"
end

function Storage.ReadExact(record)
    local state, reason = root()
    if not state then return nil, reason end
    if type(record) ~= "table" or type(record.storage_id) ~= "string" then
        return nil, "RECORD_STORAGE_ID_MISSING"
    end
    local storage = state.storages[record.storage_id]
    if type(storage) ~= "table" then return nil, "EXACT_STORAGE_NOT_FOUND" end
    if tostring(storage.record_id) ~= tostring(record.record_id)
        or tostring(storage.snapshot_id) ~= tostring(record.snapshot_id) then
        return nil, "EXACT_STORAGE_BINDING_MISMATCH"
    end
    local digest, digestReason = Codec.PayloadChecksum(storage.payload)
    if not digest or digest ~= storage.content_digest
        or digest ~= record.content_digest then
        return nil, "EXACT_STORAGE_DIGEST_MISMATCH:" .. tostring(digestReason)
    end
    return Codec.CopySerializable(storage.payload)
end

-- Deletion is a two-resource transaction with the physical inventory item.
-- Capture the exact persistent object before removing it so a failed item
-- removal can restore the same storage id and never redirect another record.
function Storage.CaptureExact(record)
    local state, reason = root()
    if not state then return nil, reason end
    local storage = state.storages[record and record.storage_id]
    if not storage or tostring(storage.record_id) ~= tostring(record.record_id)
        or tostring(storage.snapshot_id) ~= tostring(record.snapshot_id) then
        return nil, "EXACT_STORAGE_CAPTURE_BINDING_MISMATCH"
    end
    return Codec.CopySerializable(storage)
end

function Storage.RestoreExact(storage)
    local state, reason = root()
    if not state then return false, reason end
    if type(storage) ~= "table" or type(storage.storage_id) ~= "string"
        or type(storage.record_id) ~= "string" or type(storage.payload) ~= "table" then
        return false, "EXACT_STORAGE_RESTORE_INPUT_INVALID"
    end
    if state.storages[storage.storage_id] then
        return false, "EXACT_STORAGE_RESTORE_ID_EXISTS"
    end
    local copied, copyReason = Codec.CopySerializable(storage)
    if not copied then return false, copyReason end
    local digest, digestReason = Codec.PayloadChecksum(copied.payload)
    if not digest or digest ~= copied.content_digest then
        return false, "EXACT_STORAGE_RESTORE_DIGEST_INVALID:" .. tostring(digestReason)
    end
    state.storages[copied.storage_id] = copied
    transmit()
    return true, "EXACT_STORAGE_RESTORED"
end

function Storage.DeleteExact(record)
    local state, reason = root()
    if not state then return false, reason end
    local storage = state.storages[record and record.storage_id]
    if not storage or tostring(storage.record_id) ~= tostring(record.record_id) then
        return false, "EXACT_STORAGE_DELETE_BINDING_MISMATCH"
    end
    state.storages[record.storage_id] = nil
    transmit()
    return true, "EXACT_STORAGE_DELETED"
end

Core.PurpleLifeStockStorage = Storage
return Storage
