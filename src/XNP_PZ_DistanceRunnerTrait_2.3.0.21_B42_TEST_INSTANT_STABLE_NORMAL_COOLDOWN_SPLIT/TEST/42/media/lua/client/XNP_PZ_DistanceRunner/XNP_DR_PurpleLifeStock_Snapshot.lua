require "XNP_PZ_DistanceRunner/XNP_DR_PurpleLifeStock_Constants"
require "XNP_PZ_DistanceRunner/XNP_DR_PurpleLifeStock_Codec"
require "XNP_PZ_DistanceRunner/XNP_DR_PurpleLifeStock_Registry"
require "XNP_PZ_DistanceRunner/XNP_DR_PurpleTraitCatalog"
require "XNP_PZ_DistanceRunner/XNP_DR_PurpleLifeStock_ExactPerkXP"

local Core = XNP_PZ_DistanceRunner
local Constants = Core.PurpleLifeStockConstants
local Codec = Core.PurpleLifeStockCodec
local Registry = Core.PurpleLifeStockRegistry
local TraitCatalog = Core.PurpleTraitCatalog
local ExactPerkXP = Core.PurpleLifeStockExactPerkXP

local Snapshot = {}

local PERK_XP_TOLERANCE = 0.0001
local PERK_MAX_LEVEL = 10

local function isFrozenPhysicalPerk(id)
    local lowerId = string.lower(tostring(id or ""))
    return lowerId == "fitness" or lowerId == "strength"
end

local function invoke(object, method, ...)
    if not object or type(object[method]) ~= "function" then return false, nil end
    local args = { ... }
    return pcall(function() return object[method](object, unpack(args)) end)
end

local function rounded(value, places)
    value = tonumber(value)
    if not value then return nil end
    local factor = 10 ^ (places or 4)
    if value >= 0 then return math.floor(value * factor + 0.5) / factor end
    return math.ceil(value * factor - 0.5) / factor
end

local function javaList(collection, mapper)
    if not collection then return nil, "COLLECTION_MISSING" end
    local okSize, size = invoke(collection, "size")
    size = okSize and tonumber(size) or nil
    if not size then return nil, "COLLECTION_SIZE_UNAVAILABLE" end
    local result = {}
    for index = 0, size - 1 do
        local okValue, value = invoke(collection, "get", index)
        if not okValue then return nil, "COLLECTION_READ_FAILED:" .. tostring(index) end
        local mapped, reason = mapper(value, index)
        if mapped == nil and reason then return nil, reason end
        if mapped ~= nil then result[#result + 1] = mapped end
    end
    return result, "COLLECTION_CAPTURED"
end

local function captureColor(color)
    if not color then return nil end
    local okR, r = invoke(color, "getRedFloat")
    local okG, g = invoke(color, "getGreenFloat")
    local okB, b = invoke(color, "getBlueFloat")
    local okA, a = invoke(color, "getAlphaFloat")
    if not okR or not okG or not okB then return nil end
    return {
        r = rounded(r, 5),
        g = rounded(g, 5),
        b = rounded(b, 5),
        a = rounded(okA and a or 1, 5),
    }
end

local function readValue(object, method, fallback)
    local ok, value = invoke(object, method)
    if ok and value ~= nil then return value end
    return fallback
end

local function stableRegistryId(object)
    local id = readValue(object, "getId", nil)
    if id == nil then id = object end
    return tostring(id or "")
end

local function captureIdentity(player, descriptor)
    local profession = readValue(descriptor, "getCharacterProfession", nil)
    if not profession then return nil, "PROFESSION_UNAVAILABLE" end
    local professionId = stableRegistryId(profession)
    if professionId == "" then return nil, "PROFESSION_ID_EMPTY" end
    return {
        forename = tostring(readValue(descriptor, "getForename", "")),
        surname = tostring(readValue(descriptor, "getSurname", "")),
        female = readValue(player, "isFemale", false) == true,
        profession_id = professionId,
        profession_display = tostring(readValue(profession, "getName", professionId)),
        voice_prefix = tostring(readValue(descriptor, "getVoicePrefix", "")),
        voice_type = tonumber(readValue(descriptor, "getVoiceType", 0)) or 0,
        voice_pitch = rounded(readValue(descriptor, "getVoicePitch", 0), 5) or 0,
    }, "IDENTITY_CAPTURED"
end

local function captureTraits(player)
    return TraitCatalog.CapturePlayerTraitIds(player)
end

local function buildPerkMap()
    if not Perks or not PerkFactory or type(Perks.getMaxIndex) ~= "function"
        or type(Perks.fromIndex) ~= "function"
        or type(PerkFactory.getPerk) ~= "function" then
        return nil, "PERK_REGISTRY_UNAVAILABLE"
    end
    local okMax, maximum = pcall(Perks.getMaxIndex)
    maximum = okMax and tonumber(maximum) or nil
    if not maximum then return nil, "PERK_MAX_INDEX_UNAVAILABLE" end
    local map = {}
    local ordered = {}
    for index = 0, maximum - 1 do
        local okEnum, enumValue = pcall(Perks.fromIndex, index)
        local okPerk, perk = false, nil
        if okEnum then
            okPerk, perk = pcall(PerkFactory.getPerk, enumValue)
        end
        if okPerk and perk then
            local okParent, parent = invoke(perk, "getParent")
            if okParent and parent ~= Perks.None then
                local id = tostring(readValue(perk, "getId", perk))
                if id ~= "" and not map[id] then
                    map[id] = perk
                    ordered[#ordered + 1] = { id = id, perk = perk }
                end
            end
        end
    end
    table.sort(ordered, function(left, right) return left.id < right.id end)
    return { map = map, ordered = ordered }, "PERK_MAP_READY"
end

local function capturePerks(player)
    local perkMap, reason = buildPerkMap()
    if not perkMap then return nil, reason end
    local okXp, xp = invoke(player, "getXp")
    if not okXp or not xp then return nil, "XP_OBJECT_UNAVAILABLE" end
    local result = {}
    for _, entry in ipairs(perkMap.ordered) do
        local okLevel, level = invoke(player, "getPerkLevel", entry.perk)
        local okValue, value = invoke(xp, "getXP", entry.perk)
        if not okLevel or not okValue then
            return nil, "PERK_READ_FAILED:" .. entry.id
        end
        result[#result + 1] = {
            id = entry.id,
            level = math.floor(tonumber(level) or 0),
            xp = rounded(value, 4) or 0,
        }
    end
    return result, "PERKS_CAPTURED"
end

local function captureKnownRecipes(player)
    local okKnown, known = invoke(player, "getKnownRecipes")
    if not okKnown or not known then return {}, "KNOWN_RECIPES_NOT_SUPPORTED" end
    local result, reason = javaList(known, function(recipe)
        return tostring(recipe or "")
    end)
    if not result then return nil, reason end
    table.sort(result)
    return result, "KNOWN_RECIPES_CAPTURED"
end

local function captureNutrition(player)
    local okNutrition, nutrition = invoke(player, "getNutrition")
    if not okNutrition or not nutrition then return nil, "NUTRITION_UNAVAILABLE" end
    local fields = {
        weight = "getWeight",
        carbohydrates = "getCarbohydrates",
        proteins = "getProteins",
        calories = "getCalories",
        lipids = "getLipids",
    }
    local result = {}
    for name, method in pairs(fields) do
        local ok, value = invoke(nutrition, method)
        if not ok or tonumber(value) == nil then
            return nil, "NUTRITION_READ_FAILED:" .. name
        end
        result[name] = rounded(value, 4)
    end
    return result, "NUTRITION_CAPTURED"
end

local function captureVisual(player, descriptor)
    local okVisual, visual = invoke(player, "getHumanVisual")
    if not okVisual or not visual then
        okVisual, visual = invoke(descriptor, "getHumanVisual")
    end
    if not okVisual or not visual then return nil, "HUMAN_VISUAL_UNAVAILABLE" end
    return {
        female = readValue(visual, "isFemale", readValue(player, "isFemale", false)) == true,
        skin_texture_index = tonumber(readValue(visual, "getSkinTextureIndex", 0)) or 0,
        skin_texture_name = tostring(readValue(visual, "getSkinTexture", "")),
        body_hair_index = tonumber(readValue(visual, "getBodyHairIndex", 0)) or 0,
        hair_model = tostring(readValue(visual, "getHairModel", "")),
        beard_model = tostring(readValue(visual, "getBeardModel", "")),
        non_attached_hair = tostring(readValue(visual, "getNonAttachedHair", "")),
        skin_color = captureColor(readValue(visual, "getSkinColor", nil)),
        hair_color = captureColor(readValue(visual, "getHairColor", nil)),
        beard_color = captureColor(readValue(visual, "getBeardColor", nil)),
        natural_hair_color = captureColor(readValue(visual, "getNaturalHairColor", nil)),
        natural_beard_color = captureColor(readValue(visual, "getNaturalBeardColor", nil)),
    }, "VISUAL_CAPTURED"
end

local function xnpTraitFlags(traits)
    local present = {}
    for _, id in ipairs(traits) do present[id] = true end
    local result = {}
    for _, id in ipairs(Constants.XNP_TRAIT_FULL_IDS) do
        result[id] = present[id] == true
    end
    return result
end

function Snapshot.CapturePayload(player)
    if not player then return nil, "PLAYER_MISSING" end
    local okDead, dead = invoke(player, "isDead")
    if okDead and dead == true then return nil, "PLAYER_DEAD" end
    local okDescriptor, descriptor = invoke(player, "getDescriptor")
    if not okDescriptor or not descriptor then return nil, "DESCRIPTOR_UNAVAILABLE" end

    local identity, identityReason = captureIdentity(player, descriptor)
    if not identity then return nil, identityReason end
    local traits, traitsReason = captureTraits(player)
    if not traits then return nil, traitsReason end
    local perks, perksReason = capturePerks(player)
    if not perks then return nil, perksReason end
    local recipes, recipesReason = captureKnownRecipes(player)
    if not recipes then return nil, recipesReason end
    local nutrition, nutritionReason = captureNutrition(player)
    if not nutrition then return nil, nutritionReason end
    local visual, visualReason = captureVisual(player, descriptor)
    if not visual then return nil, visualReason end

    local traitState = TraitCatalog.BuildTraitState(identity.profession_id, traits)
    local payload = {
        identity = identity,
        traits = traitState.actual_traits,
        trait_state = traitState,
        xnp_traits = xnpTraitFlags(traitState.actual_traits),
        perks = perks,
        nutrition = nutrition,
        known_recipes = recipes,
        known_recipes_status = recipesReason,
        visual = visual,
        inventory_included = false,
        worn_items_included = false,
        world_position_included = false,
        body_damage_included = false,
    }
    local normalized, normalizeReason = Codec.NormalizePayload(payload)
    if not normalized then return nil, normalizeReason end
    return normalized, "PAYLOAD_CAPTURED_CANONICAL"
end

function Snapshot.Build(player, lineage, ownerKey, source)
    local payload, reason = Snapshot.CapturePayload(player)
    if not payload then return nil, reason end
    local realTimeMs = os.time() * 1000
    if type(getTimestampMs) == "function" then
        local okTimestamp, timestamp = pcall(getTimestampMs)
        if okTimestamp and tonumber(timestamp) then realTimeMs = tonumber(timestamp) end
    end
    local snapshot = {
        schema_version = Constants.SNAPSHOT_SCHEMA,
        snapshot_id = Registry.NewSnapshotId(ownerKey),
        lineage_id = lineage,
        created_game_time = rounded(Registry.GameDay(), 5),
        created_real_time_ms = realTimeMs,
        source = source,
        build_marker = Core.Constants
            and Core.Constants.BUILD_ID
            or "XNP_PZ_DISTANCE_TRAIT_0560720_PURPLE_SHARED_INPUT_TRAIT_RESTORE_A",
        game_build_baseline = Core.Constants
            and Core.Constants.GAME_BUILD_TARGET or "42.20.0",
        payload = payload,
    }
    local valid, checksumOrReason = Codec.ValidateSnapshot(snapshot)
    if not valid then return nil, checksumOrReason end
    snapshot.checksum = checksumOrReason
    return snapshot, "SNAPSHOT_BUILT"
end

local function resolveProfession(id)
    if not CharacterProfession or type(CharacterProfession.get) ~= "function"
        or not ResourceLocation or type(ResourceLocation.of) ~= "function" then
        return nil, "PROFESSION_REGISTRY_UNAVAILABLE"
    end
    local okLocation, location = pcall(ResourceLocation.of, id)
    if not okLocation or not location then return nil, "PROFESSION_LOCATION_INVALID:" .. tostring(id) end
    local okProfession, profession = pcall(CharacterProfession.get, location)
    if not okProfession or not profession then return nil, "PROFESSION_NOT_FOUND:" .. tostring(id) end
    return profession, "PROFESSION_RESOLVED"
end

local function resolveTraits(traitState)
    return TraitCatalog.ResolveTraitGroups(traitState)
end

local function makeColor(value)
    if type(value) ~= "table" then return nil, "COLOR_MISSING" end
    if not ImmutableColor or type(ImmutableColor.new) ~= "function" then
        return nil, "IMMUTABLE_COLOR_UNAVAILABLE"
    end
    local ok, color = pcall(ImmutableColor.new,
        tonumber(value.r) or 0, tonumber(value.g) or 0,
        tonumber(value.b) or 0, tonumber(value.a) or 1)
    if not ok or not color then return nil, "COLOR_CREATE_FAILED" end
    return color, "COLOR_CREATED"
end

local function applyIdentity(player, descriptor, payload, profession)
    local identity = payload.identity
    local calls = {
        { descriptor, "setForename", identity.forename },
        { descriptor, "setSurname", identity.surname },
        { descriptor, "setCharacterProfession", profession },
        { player, "setFemale", identity.female == true },
        { descriptor, "setFemale", identity.female == true },
        { descriptor, "setVoicePrefix", identity.voice_prefix },
        { descriptor, "setVoiceType", identity.voice_type },
        { descriptor, "setVoicePitch", identity.voice_pitch },
    }
    for _, call in ipairs(calls) do
        local ok = invoke(call[1], call[2], call[3])
        if not ok then return false, "IDENTITY_WRITE_FAILED:" .. call[2] end
    end
    return true, "IDENTITY_APPLIED"
end

local function characterTraits(player)
    local okTraits, traits = invoke(player, "getCharacterTraits")
    if not okTraits or not traits then return nil, "CHARACTER_TRAITS_UNAVAILABLE" end
    return traits, "CHARACTER_TRAITS_RESOLVED"
end

local function traitInventory(player)
    local traits, traitsReason = characterTraits(player)
    if not traits then return false, traitsReason end
    local okKnown, known = invoke(traits, "getKnownTraits")
    if not okKnown or not known then return false, "KNOWN_TRAITS_UNAVAILABLE" end
    local entries, reason = javaList(known, function(trait)
        if not trait then return nil, "NULL_TRAIT" end
        local canonical = TraitCatalog.CanonicalizeTraitId(TraitCatalog.ObjectFullId(trait))
        return { trait = trait, canonical = canonical }
    end)
    if not entries then return false, reason end
    local groups = {}
    for _, entry in ipairs(entries) do
        groups[entry.canonical] = groups[entry.canonical] or {}
        groups[entry.canonical][#groups[entry.canonical] + 1] = entry
    end
    return traits, entries, groups
end

local function reconcileTraits(player, objects, stage)
    local traits, entries, groups = traitInventory(player)
    if not traits then return false, entries end
    local expected, expectedOrder = {}, {}
    for _, trait in ipairs(objects or {}) do
        local canonical = TraitCatalog.CanonicalizeTraitId(TraitCatalog.ObjectFullId(trait))
        if canonical ~= "" and not expected[canonical] then
            expected[canonical] = trait
            expectedOrder[#expectedOrder + 1] = canonical
        end
    end
    table.sort(expectedOrder)
    local adds, removes = 0, 0
    for _, canonical in ipairs(expectedOrder) do
        local current = groups[canonical] or {}
        if #current == 0 then
            local okAdd = invoke(traits, "add", expected[canonical])
            if not okAdd then return false, "TRAIT_ADD_FAILED:" .. canonical end
            adds = adds + 1
        elseif #current > 1 then
            for index = 2, #current do
                if not invoke(traits, "remove", current[index].trait) then
                    return false, "TRAIT_REMOVE_DUPLICATE_FAILED:" .. canonical
                end
                removes = removes + 1
            end
        end
    end
    local postTraits, postEntries, postGroups = traitInventory(player)
    if not postTraits then return false, "TRAIT_POST_INVENTORY_FAILED:" .. tostring(postEntries) end
    local duplicateCount, eachExpectedOne = 0, true
    for _, list in pairs(postGroups) do if #list > 1 then duplicateCount = duplicateCount + (#list - 1) end end
    for _, canonical in ipairs(expectedOrder) do
        if #(postGroups[canonical] or {}) ~= 1 then eachExpectedOne = false end
    end
    print("[XNP PURPLE TRAIT RESTORE MULTIPLICITY] stage=" .. tostring(stage)
        .. " expected_unique=" .. tostring(#expectedOrder)
        .. " actual_total=" .. tostring(#postEntries)
        .. " actual_unique=" .. tostring((function() local n=0;for _ in pairs(postGroups) do n=n+1 end;return n end)())
        .. " duplicate_count=" .. tostring(duplicateCount)
        .. " adds=" .. tostring(adds) .. " removes=" .. tostring(removes)
        .. " each_expected_count_one=" .. tostring(eachExpectedOne))
    if duplicateCount ~= 0 or not eachExpectedOne then return false, "TRAIT_MULTIPLICITY_READBACK_FAILED" end
    return true, "TRAIT_RECONCILED_ONCE"
end

local function replaceTraits(player, objects, stage, faultStage)
    local traits, entries = traitInventory(player)
    if not traits then return false, entries end
    local removed = 0
    for index = #entries, 1, -1 do
        if not invoke(traits, "remove", entries[index].trait) then
            return false, "TRAIT_REPLACE_CLEAR_FAILED:" .. tostring(entries[index].canonical)
        end
        removed = removed + 1
    end
    local clearedTraits, clearedEntries = traitInventory(player)
    if not clearedTraits then return false, "TRAIT_REPLACE_CLEAR_READBACK_FAILED:" .. tostring(clearedEntries) end
    if #clearedEntries ~= 0 then return false, "TRAIT_REPLACE_CLEAR_INCOMPLETE:" .. tostring(#clearedEntries) end
    if faultStage == "AFTER_TRAIT_CLEAR" then
        return false, "INJECTED_FAILURE_AFTER_TRAIT_CLEAR"
    end
    local expected, expectedOrder = {}, {}
    for _, trait in ipairs(objects or {}) do
        local canonical = TraitCatalog.CanonicalizeTraitId(TraitCatalog.ObjectFullId(trait))
        if canonical ~= "" and not expected[canonical] then
            expected[canonical] = trait
            expectedOrder[#expectedOrder + 1] = canonical
        end
    end
    table.sort(expectedOrder)
    for index, canonical in ipairs(expectedOrder) do
        if not invoke(traits, "add", expected[canonical]) then
            return false, "TRAIT_REPLACE_ADD_FAILED:" .. canonical
        end
        if faultStage == "MID_TRAIT_APPLY" and index == 1 then
            return false, "INJECTED_FAILURE_MID_TRAIT_APPLY"
        end
    end
    local postTraits, postEntries, postGroups = traitInventory(player)
    if not postTraits then return false, "TRAIT_REPLACE_POST_READBACK_FAILED:" .. tostring(postEntries) end
    local duplicates, exact = 0, #postEntries == #expectedOrder
    for canonical, list in pairs(postGroups) do
        if #list ~= 1 then duplicates = duplicates + math.max(0, #list - 1) end
        if not expected[canonical] then exact = false end
    end
    for _, canonical in ipairs(expectedOrder) do
        if #(postGroups[canonical] or {}) ~= 1 then exact = false end
    end
    print("[XNP PURPLE TRAIT REPLACEMENT] stage=" .. tostring(stage)
        .. " current_player_traits_cleared=" .. tostring(removed)
        .. " record_traits_applied=" .. tostring(#expectedOrder)
        .. " total_trait_entries=" .. tostring(#postEntries)
        .. " duplicate_count=" .. tostring(duplicates)
        .. " exact_record_set=" .. tostring(exact))
    if duplicates ~= 0 or not exact then return false, "TRAIT_REPLACEMENT_READBACK_FAILED" end
    return true, "TRAITS_REPLACED_FROM_RECORD"
end

function Snapshot.RepairTraitMultiplicity(player, reason)
    local traits, entries, groups = traitInventory(player)
    if not traits then return false, entries end
    local removed, duplicateIds = 0, {}
    for canonical, list in pairs(groups) do
        if #list > 1 then
            duplicateIds[#duplicateIds + 1] = canonical
            for index = 2, #list do
                if not invoke(traits, "remove", list[index].trait) then
                    return false, "TRAIT_MULTIPLICITY_REMOVE_FAILED:" .. canonical
                end
                removed = removed + 1
            end
        end
    end
    local postTraits, postEntries, postGroups = traitInventory(player)
    if not postTraits then return false, "TRAIT_MULTIPLICITY_POST_READ_FAILED:" .. tostring(postEntries) end
    local duplicates, unique, preUnique = 0, 0, 0
    for _ in pairs(groups) do preUnique = preUnique + 1 end
    for _, list in pairs(postGroups) do unique = unique + 1; if #list > 1 then duplicates = duplicates + (#list - 1) end end
    table.sort(duplicateIds)
    local duplicateText = #duplicateIds > 0 and table.concat(duplicateIds, ",") or "NONE"
    print("[XNP TRAIT MULTIPLICITY REPAIR] reason=" .. tostring(reason or "UNSPECIFIED")
        .. " pre_total=" .. tostring(#entries) .. " pre_unique=" .. tostring(preUnique)
        .. " duplicate_ids=" .. duplicateText .. " removed_duplicates=" .. tostring(removed)
        .. " post_total=" .. tostring(#postEntries) .. " post_unique=" .. tostring(unique)
        .. " post_duplicate_count=" .. tostring(duplicates) .. " legitimate_trait_loss=0")
    return duplicates == 0, duplicates == 0 and "TRAIT_MULTIPLICITY_REPAIRED" or "TRAIT_MULTIPLICITY_REMAINS"
end

local function levelDerivedFromTotalXp(perk, totalXp)
    return ExactPerkXP.DeriveLevelFromTotalXp(perk, totalXp)
end

-- Rollback and legacy exact restore use the same absolute writer as the
-- quarter-delta transaction. Fitness and Strength are read-only invariants.
local function restorePerksExact(player, perkSnapshots, perkMap)
    local okXp, xp = invoke(player, "getXp")
    if not okXp or not xp then return false, "XP_OBJECT_UNAVAILABLE" end
    for _, saved in ipairs(perkSnapshots or {}) do
        local id = tostring(saved.id or "")
        local perk = perkMap.map[id]
        if not perk then return false, "PERK_NOT_FOUND:" .. id end
        local okCurrent, current = invoke(xp, "getXP", perk)
        local okLevel, currentLevel = invoke(player, "getPerkLevel", perk)
        current = okCurrent and tonumber(current) or nil
        currentLevel = okLevel and tonumber(currentLevel) or nil
        if current == nil or currentLevel == nil then
            return false, "PERK_PRESTATE_READ_FAILED:" .. id
        end
        if isFrozenPhysicalPerk(id) then
            local expected = tonumber(saved.xp)
            local unchanged = expected ~= nil
                and math.abs(current - expected) <= PERK_XP_TOLERANCE
            ExactPerkXP.LogExcludedPerk(id, unchanged)
            if not unchanged then return false, "EXCLUDED_PERK_INVARIANT_FAILED:" .. id end
        else
            local target = tonumber(saved.xp)
            if target == nil then return false, "PERK_SOURCE_XP_INVALID:" .. id end
            local restored, restoredData = ExactPerkXP.SetPerkTotalXPExact(player, perk, target)
            if not restored then
                return false, "PERK_EXACT_RESTORE_FAILED:" .. id .. ":" .. tostring(restoredData)
            end
        end
    end
    return true, "PERKS_RESTORED_EXACT"
end

-- Raw rollback may use the engine's administrative setters to restore an
-- already-mutated character. Verify the engine resolves every restored level
-- from total XP before declaring the rollback complete.
function Snapshot.VerifyPerkLevelsFromTotalXp(player)
    local perkMap, perkReason = buildPerkMap()
    if not perkMap then return false, perkReason end
    local okXp, xp = invoke(player, "getXp")
    if not okXp or not xp then return false, "XP_OBJECT_UNAVAILABLE" end
    for _, entry in ipairs(perkMap.ordered or {}) do
        local perk = entry.perk
        local okTotal, total = invoke(xp, "getXP", perk)
        local okLevel, actual = invoke(player, "getPerkLevel", perk)
        total = okTotal and tonumber(total) or nil
        actual = okLevel and tonumber(actual) or nil
        local expected = total and levelDerivedFromTotalXp(perk, total) or nil
        if actual == nil or expected == nil or actual ~= expected then
            return false, "PERK_LEVEL_ENGINE_INCONSISTENT:" .. tostring(entry.id)
        end
    end
    return true, "PERK_LEVELS_DERIVED_FROM_TOTAL_XP"
end

local function addReadbackLog(row)
    if row.result == "PASS" and (tonumber(row.xp_delta) or 0) == 0
        and (tonumber(row.write_count) or 0) == 0 then
        return
    end
    print("[XNP PURPLE PERK READBACK]"
        .. " transaction_id=" .. tostring(row.transaction_id)
        .. " record_id=" .. tostring(row.record_id)
        .. " perk_id=" .. tostring(row.perk_id)
        .. " pre_total_xp=" .. tostring(row.pre_total_xp)
        .. " snapshot_total_xp=" .. tostring(row.snapshot_total_xp)
        .. " expected_total_xp=" .. tostring(row.expected_total_xp)
        .. " actual_total_xp=" .. tostring(row.actual_total_xp)
        .. " xp_delta=" .. tostring(row.xp_delta)
        .. " xp_tolerance=" .. tostring(PERK_XP_TOLERANCE)
        .. " pre_level=" .. tostring(row.pre_level)
        .. " expected_level=" .. tostring(row.expected_level)
        .. " actual_level=" .. tostring(row.actual_level)
        .. " write_route=" .. tostring(row.write_route)
        .. " write_count=" .. tostring(row.write_count)
        .. " result=" .. tostring(row.result))
end

function Snapshot.BuildQuarterDeltaPlan(player, perkSnapshots, metadata)
    metadata = metadata or {}
    if type(metadata.restore_transaction_id) ~= "string"
        or metadata.restore_transaction_id == "" then
        return nil, "PERK_TRANSACTION_ID_REQUIRED"
    end
    local perkMap, perkReason = buildPerkMap()
    if not perkMap then return nil, perkReason end
    local okXp, xp = invoke(player, "getXp")
    if not okXp or not xp then return nil, "XP_OBJECT_UNAVAILABLE" end
    local capable, capabilityReason = ExactPerkXP.CheckCapability(player)
    if not capable then return nil, capabilityReason end
    local plan = {
        transaction_id = metadata.restore_transaction_id,
        record_id = tostring(metadata.record_id or ""),
        item_instance_id = tostring(metadata.item_instance_id or ""),
        rows = {},
        applied = false,
        write_count = 0,
        applied_perk_count = 0,
        write_success_count = 0,
        xp_readback_pass_count = 0,
        level_readback_pass_count = 0,
        writer_capability = "EXACT_PERK_XP_WRITER_CAPABLE",
        rollback_capability = "EXACT_PERK_XP_WRITER_CAPABLE",
        plan_valid = false,
        result = "PLANNED",
    }
    for _, saved in ipairs(perkSnapshots or {}) do
        local id = tostring(saved.id or "")
        local perk = perkMap.map[id]
        if not perk then return nil, "PERK_NOT_FOUND:" .. id end
        local okPreXp, preXp = invoke(xp, "getXP", perk)
        local okPreLevel, preLevel = invoke(player, "getPerkLevel", perk)
        preXp = okPreXp and tonumber(preXp) or nil
        preLevel = okPreLevel and tonumber(preLevel) or nil
        if preXp == nil or preLevel == nil then
            return nil, "PERK_PRESTATE_READ_FAILED:" .. id
        end
        local frozen = isFrozenPhysicalPerk(id)
        local sourceXp = tonumber(saved.xp)
        if sourceXp == nil then
            return nil, "PERK_SOURCE_XP_INVALID:" .. id
        end
        local target = preXp
        if not frozen and sourceXp > preXp then
            target = preXp + (sourceXp - preXp) * 0.25
        end
        local expectedPreLevel = levelDerivedFromTotalXp(perk, preXp)
        if expectedPreLevel == nil or math.floor(preLevel) ~= expectedPreLevel then
            return nil, "PERK_PRESTATE_LEVEL_INCONSISTENT:" .. id
        end
        local capableRow, capabilityReasonRow = ExactPerkXP.CheckCapability(player, perk)
        if not capableRow then return nil, capabilityReasonRow .. ":" .. id end
        plan.rows[#plan.rows + 1] = {
            transaction_id = plan.transaction_id,
            record_id = plan.record_id,
            item_instance_id = plan.item_instance_id,
            perk_id = id,
            perk = perk,
            pre_total_xp = preXp,
            snapshot_total_xp = sourceXp,
            expected_total_xp = target,
            actual_total_xp = nil,
            xp_delta = target - preXp,
            pre_level = math.floor(preLevel),
            expected_level = levelDerivedFromTotalXp(perk, target),
            actual_level = nil,
            frozen = frozen,
            write_route = frozen and "FROZEN_PHYSICAL_PERK"
                or ExactPerkXP.WRITER_ROUTE,
            write_count = 0,
            applied = false,
            result = "PENDING",
        }
    end
    plan.plan_valid = true
    plan.result = "PLAN_VALID"
    print("[XNP PURPLE RESTORE PLAN] PLAN_VALID=true transaction_id="
        .. tostring(plan.transaction_id)
        .. " record_id=" .. tostring(plan.record_id)
        .. " eligible_rows=" .. tostring(#plan.rows)
        .. " writer_capability=" .. tostring(plan.writer_capability)
        .. " rollback_capability=" .. tostring(plan.rollback_capability))
    return plan, "PERK_TRANSACTION_PLAN_READY"
end

function Snapshot.BuildRestoreTransactionPlan(player, payload, metadata)
    if not player or type(payload) ~= "table" then
        return nil, "RESTORE_TRANSACTION_PLAN_INPUT_INVALID"
    end
    local normalized, normalizeReason = Codec.NormalizePayload(payload)
    if not normalized then return nil, normalizeReason end
    local profession, professionReason = resolveProfession(normalized.identity.profession_id)
    if not profession then return nil, professionReason end
    local traits, traitsReason = resolveTraits(normalized.trait_state)
    if not traits then return nil, traitsReason end
    local checksum, checksumReason = Codec.PayloadChecksum(normalized)
    if not checksum then return nil, checksumReason end
    local perkPlan, perkPlanReason = Snapshot.BuildQuarterDeltaPlan(
        player, normalized.perks, metadata)
    if not perkPlan then return nil, perkPlanReason end
    return {
        plan_valid = perkPlan.plan_valid == true,
        payload = normalized,
        payload_digest = checksum,
        profession_id = normalized.identity.profession_id,
        trait_target_count = #(traits.all or {}),
        perk_plan = perkPlan,
        writer_capability = perkPlan.writer_capability,
        rollback_capability = perkPlan.rollback_capability,
    }, "RESTORE_TRANSACTION_PLAN_READY"
end

function Snapshot.ApplyQuarterDeltaPlan(player, plan, faultStage)
    if type(plan) ~= "table" or type(plan.rows) ~= "table" then
        return false, "PERK_TRANSACTION_PLAN_INVALID"
    end
    if plan.plan_valid ~= true then return false, "PERK_TRANSACTION_PLAN_NOT_VALID" end
    if plan.applied == true then return false, "PERK_TRANSACTION_ALREADY_APPLIED" end
    local okXp, xp = invoke(player, "getXp")
    if not okXp or not xp then return false, "XP_OBJECT_UNAVAILABLE" end
    for _, row in ipairs(plan.rows) do
        local okCurrent, current = invoke(xp, "getXP", row.perk)
        current = okCurrent and tonumber(current) or nil
        if current == nil or math.abs(current - row.pre_total_xp) > PERK_XP_TOLERANCE then
            row.result = "PRESTATE_CHANGED"
            addReadbackLog(row)
            return false, "PERK_TRANSACTION_PRESTATE_CHANGED:" .. tostring(row.perk_id)
        end
        if row.frozen then
            local okLevel, level = invoke(player, "getPerkLevel", row.perk)
            row.actual_total_xp = current
            row.actual_level = okLevel and tonumber(level) or nil
            local unchanged = row.actual_level ~= nil
                and math.floor(row.actual_level) == row.pre_level
                and math.abs(current - row.pre_total_xp) <= PERK_XP_TOLERANCE
            ExactPerkXP.LogExcludedPerk(row.perk_id, unchanged)
            if not unchanged then
                row.result = "EXCLUDED_PERK_INVARIANT_FAILED"
                addReadbackLog(row)
                return false, "EXCLUDED_PERK_INVARIANT_FAILED:" .. tostring(row.perk_id)
            end
        elseif row.xp_delta > PERK_XP_TOLERANCE then
            local written, writerData = ExactPerkXP.SetPerkTotalXPExact(
                player, row.perk, row.expected_total_xp)
            if not written then
                row.result = "WRITE_FAILED"
                addReadbackLog(row)
                return false, "PERK_EXACT_WRITE_FAILED:" .. tostring(row.perk_id)
                    .. ":" .. tostring(writerData)
            end
            row.write_count = math.max(1, tonumber(writerData.write_calls) or 1)
            plan.write_count = plan.write_count + row.write_count
            plan.applied_perk_count = plan.applied_perk_count + 1
            plan.write_success_count = plan.write_success_count + 1
        end
        row.applied = true
        if (faultStage == "MID_PERK_APPLY" or faultStage == "AFTER_PERK1")
            and plan.applied_perk_count == 1 then
            row.result = "INJECTED_FAILURE_AFTER_PERK1"
            addReadbackLog(row)
            return false, "INJECTED_FAILURE_AFTER_PERK1"
        end
        if faultStage == "AFTER_PERK3" and plan.applied_perk_count == 3 then
            row.result = "INJECTED_FAILURE_AFTER_PERK3"
            addReadbackLog(row)
            return false, "INJECTED_FAILURE_AFTER_PERK3"
        end
        local okReadback, readback = invoke(xp, "getXP", row.perk)
        row.actual_total_xp = okReadback and tonumber(readback) or nil
        if faultStage == "PERK_XP_READBACK_FAILURE" then
            row.result = "INJECTED_PERK_XP_READBACK_FAILURE"
            addReadbackLog(row)
            return false, "INJECTED_FAILURE_PERK_XP_READBACK_FAILURE"
        end
        if row.actual_total_xp == nil
            or math.abs(row.actual_total_xp - row.expected_total_xp) > PERK_XP_TOLERANCE then
            row.result = "XP_READBACK_MISMATCH"
            addReadbackLog(row)
            return false, "PERK_XP_READBACK_FAILED:" .. tostring(row.perk_id)
        end
        plan.xp_readback_pass_count = plan.xp_readback_pass_count + 1
        local okLevel, level = invoke(player, "getPerkLevel", row.perk)
        row.actual_level = okLevel and tonumber(level) or nil
        if faultStage == "PERK_LEVEL_READBACK_FAILURE" then
            row.result = "INJECTED_PERK_LEVEL_READBACK_FAILURE"
            addReadbackLog(row)
            return false, "INJECTED_FAILURE_PERK_LEVEL_READBACK_FAILURE"
        end
        row.expected_level = levelDerivedFromTotalXp(row.perk, row.actual_total_xp)
        if row.actual_level == nil or row.actual_level ~= row.expected_level then
            row.result = "LEVEL_READBACK_MISMATCH"
            addReadbackLog(row)
            return false, "PERK_LEVEL_READBACK_FAILED:" .. tostring(row.perk_id)
        end
        plan.level_readback_pass_count = plan.level_readback_pass_count + 1
        row.result = "PASS"
        addReadbackLog(row)
    end
    if faultStage == "AFTER_LAST_PERK_BEFORE_TRAITS" then
        return false, "INJECTED_FAILURE_AFTER_LAST_PERK_BEFORE_TRAITS"
    end
    plan.applied = true
    plan.result = "APPLIED_ONCE"
    return true, "PERKS_QUARTER_DELTA_APPLIED_ONCE"
end

local function applyKnownRecipes(player, recipes)
    local okKnown, known = invoke(player, "getKnownRecipes")
    if not okKnown or not known then
        return #recipes == 0, #recipes == 0 and "KNOWN_RECIPES_NOT_SUPPORTED_EMPTY"
            or "KNOWN_RECIPES_UNAVAILABLE"
    end
    if not invoke(known, "clear") then return false, "KNOWN_RECIPE_CLEAR_FAILED" end
    for _, recipe in ipairs(recipes or {}) do
        if not invoke(known, "add", recipe) then
            return false, "KNOWN_RECIPE_ADD_FAILED:" .. tostring(recipe)
        end
    end
    return true, "KNOWN_RECIPES_APPLIED"
end

local function applyNutrition(player, saved)
    local okNutrition, nutrition = invoke(player, "getNutrition")
    if not okNutrition or not nutrition then return false, "NUTRITION_UNAVAILABLE" end
    local fields = {
        weight = "setWeight",
        carbohydrates = "setCarbohydrates",
        proteins = "setProteins",
        calories = "setCalories",
        lipids = "setLipids",
    }
    for name, method in pairs(fields) do
        if not invoke(nutrition, method, saved[name]) then
            return false, "NUTRITION_WRITE_FAILED:" .. name
        end
    end
    return true, "NUTRITION_APPLIED"
end

local function applyVisual(player, descriptor, saved)
    local okVisual, visual = invoke(player, "getHumanVisual")
    if not okVisual or not visual then okVisual, visual = invoke(descriptor, "getHumanVisual") end
    if not okVisual or not visual then return false, "HUMAN_VISUAL_UNAVAILABLE" end

    local colorFields = {
        skin_color = "setSkinColor",
        hair_color = "setHairColor",
        beard_color = "setBeardColor",
        natural_hair_color = "setNaturalHairColor",
        natural_beard_color = "setNaturalBeardColor",
    }
    for name, method in pairs(colorFields) do
        if saved[name] then
            local color, colorReason = makeColor(saved[name])
            if not color then return false, name .. ":" .. colorReason end
            if not invoke(visual, method, color) then
                return false, "VISUAL_COLOR_WRITE_FAILED:" .. name
            end
        end
    end
    local calls = {
        { "setSkinTextureIndex", saved.skin_texture_index },
        { "setBodyHairIndex", saved.body_hair_index },
        { "setHairModel", saved.hair_model },
        { "setBeardModel", saved.beard_model },
        { "setNonAttachedHair", saved.non_attached_hair },
    }
    if saved.skin_texture_name and saved.skin_texture_name ~= "" then
        calls[#calls + 1] = { "setSkinTextureName", saved.skin_texture_name }
    end
    for _, call in ipairs(calls) do
        if not invoke(visual, call[1], call[2]) then
            return false, "VISUAL_WRITE_FAILED:" .. call[1]
        end
    end
    if not invoke(player, "resetModel") then return false, "MODEL_RESET_FAILED" end
    local playerNum = tonumber(readValue(player, "getPlayerNum", nil))
    if playerNum and type(getPlayerInfoPanel) == "function" then
        pcall(function()
            local panel = getPlayerInfoPanel(playerNum)
            if panel and panel.charScreen then panel.charScreen.refreshNeeded = true end
        end)
    end
    return true, "VISUAL_APPLIED"
end

local function joinList(values)
    if type(values) ~= "table" or #values == 0 then return "NONE" end
    return table.concat(values, ",")
end

local function applyStage(name, callback)
    local okCall, applied, reason = pcall(callback)
    if not okCall then return false, name .. "_EXCEPTION:" .. tostring(applied) end
    if applied ~= true then return false, name .. "_FAILED:" .. tostring(reason) end
    return true, reason
end

local function refreshDerivedState(player)
    if player and type(player.resetModelNextFrame) == "function" then
        local ok = invoke(player, "resetModelNextFrame")
        if not ok then return false, "RESET_MODEL_NEXT_FRAME_FAILED" end
    elseif player and type(player.resetModel) == "function" then
        local ok = invoke(player, "resetModel")
        if not ok then return false, "RESET_MODEL_FAILED" end
    end
    return true, "DERIVED_STATE_REFRESH_REQUESTED"
end

function Snapshot.ApplyPayload(player, payload, options)
    if not player or type(payload) ~= "table" then return false, "APPLY_INPUT_INVALID" end
    local okDead, dead = invoke(player, "isDead")
    if okDead and dead == true then return false, "TARGET_PLAYER_DEAD" end
    local okDescriptor, descriptor = invoke(player, "getDescriptor")
    if not okDescriptor or not descriptor then return false, "DESCRIPTOR_UNAVAILABLE" end

    local normalized, normalizeReason = Codec.NormalizePayload(payload)
    if not normalized then return false, normalizeReason end
    payload = normalized
    if options and options.perk_mode == "quarter_delta" then
        local restorePlan = options.restore_transaction_plan
        if type(restorePlan) ~= "table" or restorePlan.plan_valid ~= true
            or restorePlan.payload_digest == nil then
            return false, "RESTORE_TRANSACTION_PLAN_REQUIRED"
        end
        local digest, digestReason = Codec.PayloadChecksum(payload)
        if not digest then return false, digestReason end
        if digest ~= restorePlan.payload_digest then
            return false, "RESTORE_TRANSACTION_PLAN_PAYLOAD_DIGEST_MISMATCH"
        end
    end
    local profession, professionReason = resolveProfession(payload.identity.profession_id)
    if not profession then return false, professionReason end
    local resolvedTraits, traitsReason = resolveTraits(payload.trait_state)
    if not resolvedTraits then return false, traitsReason end
    local perkMap, perkReason = buildPerkMap()
    if not perkMap then return false, perkReason end
    for _, saved in ipairs(payload.perks or {}) do
        if not perkMap.map[saved.id] then return false, "PERK_NOT_FOUND:" .. tostring(saved.id) end
    end

    print("[XNP PURPLE TRAIT RESTORE EXPECTED] count="
        .. tostring(#(payload.trait_state.actual_traits or {}))
        .. " full_ids=" .. joinList(payload.trait_state.actual_traits)
        .. " snapshot_explicit_traits="
        .. joinList(payload.trait_state.snapshot_explicit_traits)
        .. " profession_derived_traits="
        .. joinList(payload.trait_state.profession_derived_traits)
        .. " mandatory_runtime_traits="
        .. joinList(payload.trait_state.mandatory_runtime_traits))

    local stages = {
        { "IDENTITY_PROFESSION_FIRST", function()
            return applyIdentity(player, descriptor, payload, profession)
        end },
        { "PERKS_AND_XP", function()
            if options and options.perk_mode == "quarter_delta" then
                if type(options.perk_plan) ~= "table" then
                    return false, "PERK_TRANSACTION_PLAN_REQUIRED"
                end
                return Snapshot.ApplyQuarterDeltaPlan(player, options.perk_plan,
                    options.fault_injection_stage)
            end
            return restorePerksExact(player, payload.perks, perkMap)
        end },
        { options and options.replace_traits == true and "TRAIT_REPLACE_FROM_RECORD" or "TRAIT_RECONCILE_ONCE", function()
            if options and options.replace_traits == true then
                return replaceTraits(player, resolvedTraits.all,
                    "CLEAR_CURRENT_APPLY_SELECTED_RECORD",
                    options and options.fault_injection_stage)
            end
            return reconcileTraits(player, resolvedTraits.all, "VERIFY_COUNTS_ADD_MISSING_REMOVE_DUPLICATES")
        end },
        { "RECIPES", function()
            return applyKnownRecipes(player, payload.known_recipes or {})
        end },
        { "NUTRITION", function() return applyNutrition(player, payload.nutrition) end },
        { "VISUAL", function() return applyVisual(player, descriptor, payload.visual) end },
        { "DERIVED_STATE_REFRESH", function() return refreshDerivedState(player) end },
    }
    for _, stage in ipairs(stages) do
        if stage[1] == "PERKS_AND_XP" and options
            and options.fault_injection_stage == "BEFORE_PERK_APPLY" then
            return false, "INJECTED_FAILURE_BEFORE_PERK_APPLY"
        end
        local applied, reason = applyStage(stage[1], stage[2])
        if not applied then return false, reason end
        if stage[1] == "PERKS_AND_XP" and options
            and options.fault_injection_stage == "AFTER_PERK_APPLY_BEFORE_READBACK" then
            return false, "INJECTED_FAILURE_AFTER_PERK_APPLY_BEFORE_READBACK"
        end
        if stage[1] == "TRAIT_REPLACE_FROM_RECORD" and options
            and options.fault_injection_stage == "AFTER_TRAIT_REPLACE_BEFORE_COMMIT" then
            return false, "INJECTED_FAILURE_AFTER_TRAIT_REPLACE_BEFORE_COMMIT"
        end
    end
    local matches, readbackReason = Snapshot.ReadbackMatches(player, payload, options)
    if not matches then return false, "READBACK_FAILED:" .. tostring(readbackReason) end
    return true, "PAYLOAD_APPLIED_WITH_CHARACTER_TRAIT_OBJECTS"
end

function Snapshot.RestoreRawPreTransaction(player, payload)
    if not player or type(payload) ~= "table" then
        return false, "RAW_ROLLBACK_INPUT_INVALID"
    end
    local okDescriptor, descriptor = invoke(player, "getDescriptor")
    if not okDescriptor or not descriptor then return false, "RAW_ROLLBACK_DESCRIPTOR_UNAVAILABLE" end
    local normalized, normalizeReason = Codec.NormalizePayload(payload)
    if not normalized then return false, normalizeReason end
    local profession, professionReason = resolveProfession(normalized.identity.profession_id)
    if not profession then return false, professionReason end
    local traits, traitsReason = resolveTraits(normalized.trait_state)
    if not traits then return false, traitsReason end
    local perkMap, perkReason = buildPerkMap()
    if not perkMap then return false, perkReason end
    local stages = {
        { "RAW_IDENTITY", function() return applyIdentity(player, descriptor, normalized, profession) end },
        { "RAW_PERKS", function()
            return restorePerksExact(player, normalized.perks, perkMap)
        end },
        { "RAW_TRAITS", function()
            return replaceTraits(player, traits.all, "RAW_PRE_TRANSACTION_RESTORE", nil)
        end },
        { "RAW_RECIPES", function() return applyKnownRecipes(player, normalized.known_recipes or {}) end },
        { "RAW_NUTRITION", function() return applyNutrition(player, normalized.nutrition) end },
        { "RAW_VISUAL", function() return applyVisual(player, descriptor, normalized.visual) end },
        { "RAW_DERIVED", function() return refreshDerivedState(player) end },
    }
    for _, stage in ipairs(stages) do
        local applied, reason = applyStage(stage[1], stage[2])
        if not applied then return false, "RAW_ROLLBACK_" .. tostring(reason) end
    end
    local levelConsistent, levelReason =
        Snapshot.VerifyPerkLevelsFromTotalXp(player)
    if not levelConsistent then
        return false, "RAW_ROLLBACK_" .. tostring(levelReason)
    end
    local matches, reason = Snapshot.ReadbackMatches(player, normalized,
        { replace_traits = true, perk_mode = "exact" })
    return matches == true, matches and "RAW_ROLLBACK_READBACK_MATCH" or reason
end

function Snapshot.ReadbackMatches(player, expectedPayload, options)
    local normalizedExpected, expectedNormalizeReason = Codec.NormalizePayload(expectedPayload)
    if not normalizedExpected then return false, expectedNormalizeReason end
    local actual, reason = Snapshot.CapturePayload(player)
    if not actual then return false, reason end
    local inventoryTraits, inventoryEntries, inventoryGroups = traitInventory(player)
    if not inventoryTraits then
        return false, "TRAIT_MULTIPLICITY_INVENTORY_UNAVAILABLE:" .. tostring(inventoryEntries)
    end
    local duplicateCount, missingOrRepeated = 0, {}
    for canonical, entries in pairs(inventoryGroups) do
        if #entries > 1 then duplicateCount = duplicateCount + (#entries - 1) end
    end
    for _, expectedId in ipairs(normalizedExpected.trait_state.actual_traits or {}) do
        local canonical = TraitCatalog.CanonicalizeTraitId(expectedId)
        local count = #(inventoryGroups[canonical] or {})
        if count ~= 1 then
            table.insert(missingOrRepeated, tostring(canonical) .. ":" .. tostring(count))
        end
    end
    print("[XNP PURPLE TRAIT RESTORE MULTIPLICITY] expected_unique="
        .. tostring(#(normalizedExpected.trait_state.actual_traits or {}))
        .. " actual_total=" .. tostring(#inventoryEntries)
        .. " duplicate_count=" .. tostring(duplicateCount)
        .. " required_count_failures=" .. joinList(missingOrRepeated))
    if duplicateCount > 0 or #missingOrRepeated > 0 then
        return false, "TRAIT_MULTIPLICITY_READBACK_FAILED"
    end
    local expectedChecksum, expectedReason = Codec.PayloadChecksum(normalizedExpected)
    if not expectedChecksum then return false, expectedReason end
    local actualChecksum, actualReason = Codec.PayloadChecksum(actual)
    if not actualChecksum then return false, actualReason end

    local traitMatches, traitDetails = Codec.CompareTraitStates(
        normalizedExpected, actual)
    local actualSet = {}
    for _, id in ipairs(traitDetails.actual_traits or {}) do actualSet[id] = true end
    for _, expectedId in ipairs(traitDetails.expected_traits or {}) do
        print("[XNP PURPLE TRAIT RESTORE READBACK] expected_id="
            .. tostring(expectedId)
            .. " present=" .. tostring(actualSet[expectedId] == true)
            .. " matched_runtime_id="
            .. tostring(actualSet[expectedId] and expectedId or "NONE")
            .. " matched_alias="
            .. tostring(joinList(traitDetails.equivalent_alias_traits)))
    end
    print("[XNP PURPLE TRAIT RESTORE READBACK] missing_required_traits="
        .. joinList(traitDetails.missing_required_traits)
        .. " unexpected_nonmandatory_traits="
        .. joinList(traitDetails.unexpected_nonmandatory_traits)
        .. " equivalent_alias_traits="
        .. joinList(traitDetails.equivalent_alias_traits)
        .. " expected_only="
        .. joinList(traitDetails.missing_required_traits)
        .. " actual_only="
        .. joinList(traitDetails.unexpected_nonmandatory_traits)
        .. " normalized_match=" .. tostring(traitMatches == true))

    if options and options.perk_mode == "quarter_delta" then
        local plan = options.perk_plan
        if type(plan) ~= "table" or type(plan.rows) ~= "table"
            or plan.applied ~= true then
            return false, "PERK_TRANSACTION_PLAN_NOT_APPLIED"
        end
        local okXp, xp = invoke(player, "getXp")
        if not okXp or not xp then return false, "XP_OBJECT_UNAVAILABLE" end
        for _, row in ipairs(plan.rows) do
            local okXpRead, actualXp = invoke(xp, "getXP", row.perk)
            local okLevelRead, actualLevel = invoke(player, "getPerkLevel", row.perk)
            actualXp = okXpRead and tonumber(actualXp) or nil
            actualLevel = okLevelRead and tonumber(actualLevel) or nil
            row.actual_total_xp = actualXp
            row.actual_level = actualLevel
            row.expected_level = actualXp and levelDerivedFromTotalXp(row.perk, actualXp) or nil
            if actualXp == nil
                or math.abs(actualXp - row.expected_total_xp) > PERK_XP_TOLERANCE then
                row.result = "XP_FINAL_READBACK_MISMATCH"
                addReadbackLog(row)
                return false, "PERK_XP_READBACK_FAILED:" .. tostring(row.perk_id)
            end
            if actualLevel == nil or actualLevel ~= row.expected_level then
                row.result = "LEVEL_FINAL_READBACK_MISMATCH"
                addReadbackLog(row)
                return false, "PERK_LEVEL_READBACK_FAILED:" .. tostring(row.perk_id)
            end
            row.result = "FINAL_PASS"
            addReadbackLog(row)
        end
        if not traitMatches then return false, "TRAIT_REPLACEMENT_SEMANTIC_MISMATCH" end
        return true, "QUARTER_DELTA_TRAIT_AND_PERK_READBACK_MATCH"
    end
    local matches, matchReason = Codec.SemanticPayloadMatches(
        normalizedExpected, actual)
    print("[XNP PURPLE SNAPSHOT READBACK] canonical_expected="
        .. tostring(expectedChecksum)
        .. " canonical_actual=" .. tostring(actualChecksum)
        .. " semantic_match=" .. tostring(matches == true)
        .. " reason=" .. tostring(matchReason))
    if not matches then
        return false, "SEMANTIC_READBACK_MISMATCH:" .. tostring(matchReason)
    end
    return true, "PAYLOAD_SEMANTIC_READBACK_MATCH"
end

Core.PurpleLifeStockSnapshot = Snapshot
return Snapshot
