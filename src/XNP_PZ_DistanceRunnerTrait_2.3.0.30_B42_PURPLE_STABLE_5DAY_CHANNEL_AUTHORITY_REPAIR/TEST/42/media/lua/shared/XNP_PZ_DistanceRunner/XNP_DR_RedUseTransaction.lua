-- Durable commit-forward transaction for Red item use.  BodyDamage and Stats
-- changes cannot be generically rolled back, so an effect attempt is recorded
-- before it runs and is never replayed after a failure or reload.
XNP_PZ_DistanceRunner = XNP_PZ_DistanceRunner or {}

local Transaction = {}

Transaction.JOURNAL_KEY = "XNP_RED_USE_TRANSACTION_2324"
Transaction.ITEM_TOKEN_KEY = "XNP_RED_USE_ITEM_TOKEN_2324"
Transaction.ITEM_LOCK_KEY = "XNP_RED_USE_ITEM_LOCK_2324"
Transaction.ITEM_LOCKED = "LOCKED_AFTER_EFFECT"
Transaction.SCHEMA = 1

local function call(fn, ...)
    return pcall(fn, ...)
end

local function journalFor(player, api)
    local data = api.getPlayerData(player)
    return data, data and data[Transaction.JOURNAL_KEY] or nil
end

local function setLock(item, api, transactionId)
    local data = api.getItemData(item)
    if not data then return false, "ITEM_MODDATA_UNAVAILABLE" end
    data[Transaction.ITEM_LOCK_KEY] = transactionId or Transaction.ITEM_LOCKED
    return true
end

local function clearLock(item, api, transactionId)
    local data = api.getItemData(item)
    if data and data[Transaction.ITEM_LOCK_KEY] == transactionId then
        data[Transaction.ITEM_LOCK_KEY] = nil
    end
end

local function clearJournal(player, api, item, journal)
    if item then clearLock(item, api, journal and journal.transaction_id) end
    local data = api.getPlayerData(player)
    if data and data[Transaction.JOURNAL_KEY] == journal then
        data[Transaction.JOURNAL_KEY] = nil
    end
end

local function result(ok, code, journal)
    return ok, code, journal
end

local function settle(player, item, api, journal)
    if journal.state == "COMMITTED" then
        return result(true, "COMMITTED_ALREADY", journal)
    end

    item = item or api.findExactItem(player, journal.item_token)
    if not journal.item_settled then
        if not item and journal.remove_intent == true then
            -- A crash after Remove() but before the next modData write means
            -- the exact item is absent. Treat it as spent; never substitute a
            -- different mark and never run the effect again.
            journal.item_settled = true
            journal.item_settle_method = "RECOVERED_ABSENT_AFTER_REMOVE_INTENT"
        elseif not item then
            journal.state = "PENDING_ITEM_SETTLEMENT"
            return result(false, "PENDING_EXACT_ITEM_NOT_FOUND", journal)
        else
            local lockOk, lockReason = setLock(item, api, journal.transaction_id)
            if not lockOk then
                journal.state = "PENDING_ITEM_SETTLEMENT"
                return result(false, lockReason, journal)
            end
            journal.remove_intent = true
            if api.shouldFault("BEFORE_ITEM_REMOVE") or api.shouldFault("ITEM_REMOVE_THROW") then
                journal.state = "PENDING_ITEM_SETTLEMENT"
                return result(false, "PENDING_ITEM_REMOVE", journal)
            end
            local removeOk = call(api.removeExactItem, item)
            if not removeOk then
                journal.state = "PENDING_ITEM_SETTLEMENT"
                return result(false, "PENDING_ITEM_REMOVE", journal)
            end
            local present = api.isStillInOriginalContainer(item, journal.original_container_token)
            if api.shouldFault("ITEM_READBACK_STILL_PRESENT") then present = true end
            if present then
                journal.state = "PENDING_ITEM_SETTLEMENT"
                return result(false, "PENDING_ITEM_READBACK", journal)
            end
            journal.item_settled = true
            journal.item_settle_method = "EXACT_ITEM_REMOVED"
        end
    end

    if not journal.cooldown_settled then
        if api.shouldFault("BEFORE_COOLDOWN_WRITE") or api.shouldFault("COOLDOWN_WRITE_THROW") then
            journal.state = "PENDING_COOLDOWN_SETTLEMENT"
            return result(false, "PENDING_COOLDOWN_WRITE", journal)
        end
        local cooldownOk, cooldownReason = api.writeCooldown(player, journal.cooldown_days,
            journal.cooldown_deadline)
        if not cooldownOk or api.shouldFault("COOLDOWN_READBACK_MISMATCH") then
            journal.state = "PENDING_COOLDOWN_SETTLEMENT"
            return result(false, cooldownReason or "PENDING_COOLDOWN_READBACK", journal)
        end
        journal.cooldown_settled = true
    end

    if api.shouldFault("AFTER_COOLDOWN_BEFORE_COMMIT") then
        journal.state = "PENDING_COMMIT_MARKER"
        return result(false, "PENDING_COMMIT_MARKER", journal)
    end
    journal.state = "COMMITTED"
    journal.committed_at_ms = api.nowMs()
    return result(true, journal.effect_success and "COMMITTED_SUCCESS" or "COMMITTED_EFFECT_PARTIAL", journal)
end

function Transaction.Reconcile(player, api)
    local _, journal = journalFor(player, api)
    if type(journal) ~= "table" or journal.schema ~= Transaction.SCHEMA then
        return true, "NO_PENDING_TRANSACTION"
    end
    if journal.state == "PREPARED" and journal.effect_attempted ~= true then
        local item = api.findExactItem(player, journal.item_token)
        clearJournal(player, api, item, journal)
        return true, "ABORTED_PRE_EFFECT_TRANSACTION"
    end
    return settle(player, api.findExactItem(player, journal.item_token), api, journal)
end

function Transaction.Execute(player, item, api)
    local data, existing = journalFor(player, api)
    if not data then return result(false, "PLAYER_MODDATA_UNAVAILABLE") end
    if type(existing) == "table" then
        if existing.state == "COMMITTED" then
            data[Transaction.JOURNAL_KEY] = nil
        else
            return Transaction.Reconcile(player, api)
        end
    end

    local itemToken = api.getOrCreateItemToken(player, item)
    local originalToken = api.getOriginalContainerToken(item)
    if not itemToken or not originalToken then return result(false, "EXACT_ITEM_BINDING_UNAVAILABLE") end
    local transactionId = "red-use-2324-" .. tostring(api.nextSerial(data)) .. "-" .. tostring(api.nowMs())
    local journal = {
        schema = Transaction.SCHEMA,
        transaction_id = transactionId,
        state = "PREPARED",
        item_token = itemToken,
        original_container_token = originalToken,
        cooldown_days = api.cooldownDays,
        cooldown_deadline = api.cooldownDays > 0 and api.getCooldownDeadline() or nil,
        effect_attempted = false,
        effect_success = false,
        item_settled = false,
        cooldown_settled = api.cooldownDays <= 0,
        remove_intent = false,
    }
    if api.cooldownDays > 0 and not journal.cooldown_deadline then
        return result(false, "COOLDOWN_DEADLINE_UNAVAILABLE")
    end
    data[Transaction.JOURNAL_KEY] = journal
    local lockOk, lockReason = setLock(item, api, transactionId)
    if not lockOk then
        data[Transaction.JOURNAL_KEY] = nil
        return result(false, lockReason)
    end

    if api.shouldFault("BEFORE_EFFECT") then
        clearJournal(player, api, item, journal)
        return result(false, "ABORTED_BEFORE_EFFECT", journal)
    end

    journal.effect_attempted = true
    journal.state = "EFFECT_ATTEMPTED"
    local effectOk, applied, effectReason
    if api.shouldFault("EFFECT_FIRST_MUTATION") or api.shouldFault("EFFECT_MID_MUTATION")
        or api.shouldFault("EFFECT_FINAL_MUTATION") then
        effectOk, applied, effectReason = true, false, "INJECTED_EFFECT_MUTATION_FAILURE"
    else
        effectOk, applied, effectReason = call(api.applyEffect, player)
    end
    journal.effect_success = effectOk and applied == true
    journal.effect_reason = tostring(effectOk and effectReason or applied)
    return settle(player, item, api, journal)
end

XNP_PZ_DistanceRunner.RedUseTransaction = Transaction
return Transaction
