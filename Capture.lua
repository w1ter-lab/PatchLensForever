local _, PL = ...
local Capture = {}
PL.Capture = Capture

local requested = {}
local rankLabels = {
    enUS = { "Rank %d" }, enGB = { "Rank %d" }, ruRU = { "Уровень %d", "Ранг %d" },
    deDE = { "Rang %d" }, frFR = { "Rang %d" }, esES = { "Rango %d" }, esMX = { "Rango %d" },
    itIT = { "Grado %d", "Rango %d" }, ptBR = { "Grau %d", "Rank %d" },
    koKR = { "%d 레벨", "%d레벨", "%d 등급" }, zhCN = { "等级 %d", "等级%d", "%d级" },
    zhTW = { "等級 %d", "等級%d", "%d級" },
}

local function plain(value, kind)
    if issecretvalue and issecretvalue(value) then return nil end
    if type(value) == kind then return value end
end

local function id(value)
    value = plain(value, "number")
    if value and value > 0 then return value end
end

local function clean(value)
    value = plain(value, "string")
    if not value or value == "" then return nil end
    -- Keep content from game text, with no executable links or embedded UI markup.
    value = value:gsub("|H[^|]*|h(.-)|h", "%1")
        :gsub("|cn[^:]+:", ""):gsub("|c%x%x%x%x%x%x%x%x", "")
        :gsub("|r", ""):gsub("|[TA].-|[ta]", ""):gsub("|[nN]", "\n")
        :gsub("%s+$", ""):gsub("^%s+", "")
    if value ~= "" then return value:gsub("|", "||") end
end

local function descriptionText(value)
    if plain(value, "string") then return clean(value) or "" end
end

local function spellCached(spellID, state)
    if not C_Spell.IsSpellDataCached or C_Spell.IsSpellDataCached(spellID) then return true end
    state.waiting = true
    if C_Spell.RequestLoadSpellData and not requested[spellID] then
        requested[spellID] = true
        C_Spell.RequestLoadSpellData(spellID)
    end
    return false
end

local function rankNumber(text, locale)
    if not text then return nil end
    local digits = text:match("(%d+)")
    if not digits then return nil end
    local value = tonumber(digits)
    for _, key in ipairs({ "SPELL_RANK", "RANK" }) do
        local global = plain(_G[key], "string")
        if global and global:find("%%d") and global:gsub("%%d", digits) == text then
            return value
        end
    end
    for _, format in ipairs(rankLabels[locale] or {}) do
        if format:format(value) == text then return value end
    end
end

local function powerCosts(spellID)
    if not C_Spell.GetSpellPowerCost then return nil end
    local info = C_Spell.GetSpellPowerCost(spellID)
    if issecretvalue and issecretvalue(info) then return nil end
    if not info then return {} end
    local costs = {}
    for _, cost in ipairs(info) do
        local power, amount = plain(cost.type, "number"), plain(cost.cost, "number")
        local minimum = plain(cost.minCost, "number")
        local percent, perSecond = plain(cost.costPercent, "number"), plain(cost.costPerSec, "number")
        local aura = plain(cost.requiredAuraID, "number")
        if power and amount and minimum and percent and perSecond and aura then
            local key = ("%d/%d"):format(power, aura)
            costs[key] = { power = power, amount = amount, minimum = minimum,
                percent = percent, perSecond = perSecond, aura = aura }
        else
            return nil
        end
    end
    return costs
end

local function captureSpell(snapshot, state, baseID, spellID, item, level, slotFamily)
    if not baseID or not spellID or snapshot.spells[baseID] then return end
    local cached = spellCached(spellID, state)
    local info = plain(C_Spell.GetSpellInfo(spellID), "table") or {}
    local name = clean(info.name) or (item and clean(item.name))
    local subtext = (item and clean(item.subName))
        or (cached and clean(C_Spell.GetSpellSubtext(spellID))) or nil
    local description = cached and descriptionText(C_Spell.GetSpellDescription(spellID)) or nil
    local rank = rankNumber(subtext, snapshot.locale)
    -- Spellbook slots may move. The line and localized name only infer ranked families;
    -- the base ID is always the primary key when both snapshots have it.
    local family = rank and name and slotFamily and (slotFamily .. ":" .. name)
    snapshot.spells[baseID] = {
        baseID = baseID, spellID = spellID, name = name, subtext = subtext, rank = rank, family = family,
        icon = plain(info.originalIconID, "number") or (item and plain(item.iconID, "number")),
        description = description, castTime = PL.Model.CastTime(plain(info.castTime, "number")),
        minRange = plain(info.minRange, "number"), maxRange = plain(info.maxRange, "number"),
        learnLevel = id(level), costs = cached and info.spellID and powerCosts(spellID) or nil,
    }
end

local function readSpellbook(snapshot, state)
    local book, bank, kinds = C_SpellBook, Enum.SpellBookSpellBank.Player, Enum.SpellBookItemType
    local lineCount = book.GetNumSpellBookSkillLines()
    if not lineCount or lineCount == 0 then return false end
    for line = 1, lineCount do
        local info = book.GetSpellBookSkillLineInfo(line)
        if not info then return false end
        if not info.offSpecID then
            local family = id(info.specID) or clean(info.name)
            for slot = info.itemIndexOffset + 1, info.itemIndexOffset + info.numSpellBookItems do
                local item = book.GetSpellBookItemInfo(slot, bank)
                if not item then return false end
                if not item.isOffSpec and item.itemType == kinds.Spell then
                    local baseID, spellID = id(item.actionID), id(item.spellID)
                    local level = book.GetSpellBookItemLevelLearned and book.GetSpellBookItemLevelLearned(slot, bank)
                    captureSpell(snapshot, state, baseID or spellID, spellID or baseID, item, level, family)
                elseif not item.isOffSpec and item.itemType == kinds.Flyout and C_Flyout then
                    local flyoutID = id(item.actionID)
                    local flyout = flyoutID and C_Flyout.GetFlyoutInfo(flyoutID)
                    if flyout and flyout.isKnown then
                        for index = 1, flyout.numSlots do
                            local child = C_Flyout.GetFlyoutSlotInfo(flyoutID, index)
                            if child and child.isKnown then
                                local baseID = id(child.spellID)
                                local spellID = id(child.overrideSpellID) or baseID
                                captureSpell(snapshot, state, baseID, spellID, child, nil, family)
                            end
                        end
                    end
                end
            end
        end
    end
    return next(snapshot.spells) ~= nil
end

local function readEntry(snapshot, state, configID, nodeID, entryID, rank, scope)
    local entry = C_Traits.GetEntryInfo(configID, entryID)
    if not entry then return false end
    local definitionID = id(entry.definitionID)
    local definition = definitionID and C_Traits.GetDefinitionInfo(definitionID)
    if definitionID and not definition then return false end
    definition = definition or {}
    local spellID = id(definition.spellID)
    local cached = spellID and spellCached(spellID, state)
    local description = C_Traits.GetTraitDescription and clean(C_Traits.GetTraitDescription(entryID, rank))
    local name = clean(definition.overrideName) or (spellID and clean(C_Spell.GetSpellName(spellID)))
    local icon = id(definition.overrideIcon) or (spellID and id(C_Spell.GetSpellTexture(spellID)))
    snapshot.talents[scope .. ":" .. nodeID .. ":" .. entryID] = {
        nodeID = nodeID, entryID = entryID, definitionID = definitionID, spellID = spellID,
        scope = scope, rank = rank, name = name, icon = icon,
        description = description or clean(definition.overrideDescription)
            or (cached and clean(C_Spell.GetSpellDescription(spellID))) or nil,
    }
    return true
end

local function readTree(snapshot, state, configID, treeID, scope)
    local nodes = C_Traits.GetTreeNodes(treeID)
    if not nodes or #nodes == 0 then return false end
    local ready = true
    for _, nodeID in ipairs(nodes) do
        local node = C_Traits.GetNodeInfo(configID, nodeID)
        if not node then
            ready = false
        elseif node.subTreeActive ~= false and id(node.activeRank) then
            local active, committed = node.activeEntry, node.entryIDsWithCommittedRanks
            if committed and #committed > 1 then
                -- Tiered nodes distribute their ranks across ordered entries.
                local remaining = node.activeRank
                for _, entryID in ipairs(committed) do
                    local entry = C_Traits.GetEntryInfo(configID, entryID)
                    local rank = entry and math.min(entry.maxRanks, remaining) or 0
                    if rank > 0 then
                        if not readEntry(snapshot, state, configID, nodeID, entryID, rank, scope) then
                            ready = false
                        end
                        remaining = remaining - rank
                    end
                end
                if remaining > 0 then ready = false end
            else
                local entryID = active and active.entryID or (committed and committed[1])
                local rank = active and id(active.rank) or node.activeRank
                if not entryID or not readEntry(snapshot, state, configID, nodeID, entryID, rank, scope) then
                    ready = false
                end
            end
        end
    end
    return ready
end

function Capture.CombatConfig(group)
    local spec = C_SpecializationInfo
    if not spec or not C_Traits then return end
    group = group or (spec.GetActiveSpecGroup and id(spec.GetActiveSpecGroup()))
    local configID = group and spec.GetCombatConfigIDForSpecGroup and id(spec.GetCombatConfigIDForSpecGroup(group))
    if not configID and C_ClassTalents and C_ClassTalents.GetActiveConfigID then
        configID = id(C_ClassTalents.GetActiveConfigID())
    end
    return configID, configID and C_Traits.GetConfigInfo(configID)
end

function Capture.ClassTalentRanks(configID, config)
    local snapshot, state = { talents = {} }, {}
    for _, treeID in ipairs(config.treeIDs) do
        if not readTree(snapshot, state, configID, treeID, "era") then return end
    end
    return snapshot.talents
end

local function readClassTalents(snapshot, state)
    local spec = C_SpecializationInfo
    if not spec or not C_Traits then return false end
    local group = spec.GetActiveSpecGroup and id(spec.GetActiveSpecGroup())
    snapshot.group = group
    local index = spec.GetSpecialization and id(spec.GetSpecialization(false, false, group))
    if index and spec.GetSpecializationInfo then
        local specID, name = spec.GetSpecializationInfo(index, false, false, nil, nil, group)
        snapshot.spec, snapshot.specName = id(specID), clean(name)
    end
    local configID, config = Capture.CombatConfig(group)
    if not config or not config.treeIDs or #config.treeIDs == 0 then
        -- Forever's normal unlock is level 10. Legacy's Talented node can lower it.
        local levels = Constants and Constants.LevelConstsExposed_Camelot
        local legacy = Constants and Constants.LegacyConsts
        local minimum = levels and levels.MIN_TALENT_LEVEL or 10
        if snapshot.level >= minimum or not snapshot.legacyReady then return false end
        if snapshot.level < 5 then return true end
        for _, talent in pairs(snapshot.talents) do
            if legacy and talent.nodeID == legacy.LEGACY_TREE_ADVENTURE_TALENTED_NODE_ID then return false end
        end
        return true
    end
    if C_Traits.ConfigHasStagedChanges and C_Traits.ConfigHasStagedChanges(configID) then
        state.staged = true
        return false
    end
    local ready = true
    for _, treeID in ipairs(config.treeIDs) do
        if not readTree(snapshot, state, configID, treeID, "era") then ready = false end
    end
    return ready
end

local function readLegacy(snapshot, state)
    local constants = Constants and Constants.LegacyConsts
    if not constants or not C_Traits or not C_Traits.GetConfigIDByTreeID then return false end
    local treeIDs = { constants.LEGACY_TREE_PROFESSIONS_ID, constants.LEGACY_TREE_ADVENTURE_ID,
        constants.LEGACY_TREE_PROGRESSION_ID }
    if #treeIDs ~= 3 then return false end
    local ready, hasConfig = true, false
    for _, treeID in ipairs(treeIDs) do
        local configID = id(C_Traits.GetConfigIDByTreeID(treeID))
        if configID then
            hasConfig = true
            if C_Traits.ConfigHasStagedChanges and C_Traits.ConfigHasStagedChanges(configID) then
                state.staged = true
                return false
            end
            if not readTree(snapshot, state, configID, treeID, "legacy") then ready = false end
        end
    end
    -- Below the Legacy UI's unlock, an empty configuration is expected.
    return ready and (hasConfig or snapshot.level < 25)
end

function Capture.Read()
    if not C_SpellBook or not C_Spell or not Enum or not Enum.SpellBookSpellBank then return nil, "unavailable" end
    local name, class = UnitClass("player")
    local level = id(UnitLevel("player"))
    if not name or not class or not level then return nil, "loading" end
    local version, build, _, interface = GetBuildInfo()
    local race = UnitRace and plain(select(2, UnitRace("player")), "string")
    local snapshot = {
        version = version, build = build, interface = interface, locale = GetLocale(),
        level = level, class = class, race = race, spells = {}, talents = {}, time = GetServerTime(),
    }
    local state = {}
    snapshot.legacyReady = readLegacy(snapshot, state)
    snapshot.eraReady = readClassTalents(snapshot, state)
    if state.staged then return nil, "staged" end
    if not readSpellbook(snapshot, state) then return nil, "loading" end
    return snapshot, (state.waiting or not snapshot.eraReady or not snapshot.legacyReady) and "partial" or nil
end

function Capture.Hydrated(spellID)
    if not requested[spellID] then return false end
    requested[spellID] = nil
    return true
end
