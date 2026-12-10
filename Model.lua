local _, PL = ...
local Model = {}
PL.Model = Model

local MAX_HISTORY = 60

local function client(snapshot)
    return snapshot.version .. "/" .. snapshot.build
end

local function equal(a, b)
    if a == b then return true end
    if type(a) ~= "table" or type(b) ~= "table" then return false end
    for key, value in pairs(a) do
        if not equal(value, b[key]) then return false end
    end
    for key in pairs(b) do
        if a[key] == nil then return false end
    end
    return true
end

function Model.OpenDB(db)
    if type(db) ~= "table" then db = {} end
    db.settings = db.settings or {}
    db.characters = db.characters or {}
    if not db.schema or db.schema < 2 then
        for _, char in pairs(db.characters) do
            local latest = char.history and char.history[char.latest]
            -- An old install can establish the current build without claiming the
            -- player actually saw the new journal. A real new release can still open.
            if latest then char.legacyClient = client(latest) end
        end
        db.schema = 2
    end
    if db.settings.autoOpen == nil then db.settings.autoOpen = true end
    return db
end

function Model.Character(db, key)
    local char = db.characters[key]
    if not char then
        char = { history = {}, order = {}, seen = {}, nextID = 1, prior = {} }
        db.characters[key] = char
    end
    char.viewedReleases = char.viewedReleases or {}
    return char
end

local months = {
    Jan = 1, Feb = 2, Mar = 3, Apr = 4, May = 5, Jun = 6,
    Jul = 7, Aug = 8, Sep = 9, Oct = 10, Nov = 11, Dec = 12,
}

function Model.CurrentRelease(version, build, buildDate)
    local key = version .. "/" .. build
    -- Releases are newest first. Exact client binding keeps an older sidecar
    -- from shadowing a different game build. The dates are display metadata.
    for _, release in ipairs(PL.releases) do
        if release.client == key then return release end
    end
    local month, day, year = (buildDate or ""):match("^(%a+)%s+(%d+),?%s+(%d%d%d%d)$")
    local date = month and months[month:sub(1, 3)]
    return {
        id = "client:" .. key, client = key, kind = "client",
        date = date and ("%04d-%02d-%02d"):format(tonumber(year), date, tonumber(day)) or nil,
        build = build,
    }
end

function Model.ShouldPresent(char, release)
    return not char.viewedReleases[release.id]
        and not (release.kind == "client" and char.legacyClient == release.client)
end

function Model.RecordPresentation(char, release)
    char.viewedReleases[release.id] = true
end

local function sameSnapshot(a, b)
    return a.version == b.version and a.build == b.build and a.interface == b.interface
        and a.locale == b.locale and a.level == b.level and a.spec == b.spec and a.group == b.group
        and a.eraReady == b.eraReady and a.legacyReady == b.legacyReady
        and equal(a.spells, b.spells) and equal(a.talents, b.talents)
end

function Model.Save(char, snapshot)
    local previous = char.history[char.latest]
    local changedClient = not previous or client(previous) ~= client(snapshot)
    if changedClient then
        char.primaryBefore = nil
        char.prior = {}
        for _, id in ipairs(char.order) do
            local old = char.history[id]
            if client(old) ~= client(snapshot) then
                char.prior[#char.prior + 1] = id
            end
        end
    end

    for index, id in ipairs(char.order) do
        if sameSnapshot(char.history[id], snapshot) then
            table.remove(char.order, index)
            table.insert(char.order, 1, id)
            char.latest = id
            if changedClient then
                char.anchor = id
                local baseline = Model.DefaultPair(char)
                char.primaryBefore = baseline and baseline.id
            end
            return char.history[id], false
        end
    end

    local id = char.nextID
    char.nextID = id + 1
    snapshot.id = id
    char.history[id] = snapshot
    table.insert(char.order, 1, id)
    char.latest = id
    if changedClient then char.anchor = id end
    local baseline = Model.DefaultPair(char)
    if changedClient then char.primaryBefore = baseline and baseline.id end
    for index = #char.order, 1, -1 do
        if #char.order <= MAX_HISTORY then break end
        local candidate = char.order[index]
        if candidate ~= char.anchor and candidate ~= char.prior[1] and candidate ~= char.primaryBefore
            and (not baseline or candidate ~= baseline.id) then
            char.history[candidate] = nil
            table.remove(char.order, index)
        end
    end
    return snapshot, true
end

local function talentRanksMatch(a, b)
    for id, item in pairs(a) do
        if not b[id] or item.rank ~= b[id].rank then return false end
    end
    for id in pairs(b) do
        if not a[id] then return false end
    end
    return true
end

local function sameBuild(a, b)
    return a.eraReady and b.eraReady and a.legacyReady and b.legacyReady
        and a.spec == b.spec and a.group == b.group and talentRanksMatch(a.talents, b.talents)
end

function Model.DefaultPair(char)
    local latest = char.history[char.latest]
    if not latest then return nil, nil end
    local fallback, compatible
    for _, id in ipairs(char.prior) do
        local old = char.history[id]
        if old then
            fallback = fallback or old
            if sameBuild(old, latest) and old.level == latest.level then
                if old.locale == latest.locale then return old, latest end
                compatible = compatible or old
            end
        end
    end
    local anchor = char.history[char.anchor]
    if anchor == latest and #char.order == 1 then anchor = nil end
    return compatible or fallback or anchor, latest
end

local function entry(result, section, kind, reason, item, old, new, fields)
    result[section][#result[section] + 1] = {
        kind = kind, reason = reason, item = item, old = old, new = new, fields = fields,
    }
end

local properties = { "description", "castTime", "minRange", "maxRange", "learnLevel" }

local function itemFields(old, new, sameLocale, isSpell)
    local fields = {}
    local function add(key)
        local before, after = old[key], new[key]
        if before ~= nil and after ~= nil and not equal(before, after) then
            fields[#fields + 1] = { key = key, old = before, new = after }
        end
    end
    if isSpell then
        for _, key in ipairs(properties) do
            if key ~= "description" or sameLocale then add(key) end
        end
        add("costs")
        if sameLocale then add("subtext") end
        add("spellID")
    elseif sameLocale then
        add("description")
    end
    return fields
end

local function rankFamilies(spells)
    local families = {}
    for _, spell in pairs(spells) do
        if spell.rank and spell.family then
            local family = families[spell.family]
            if not family or spell.rank > family.top.rank then
                families[spell.family] = { top = spell }
            elseif spell.rank == family.top.rank and spell.baseID ~= family.top.baseID then
                family.ambiguous = true
            end
        end
    end
    return families
end

local function spellChanges(result, before, after, canCompare, sameLocale)
    local old, new = before.spells, after.spells
    local oldRanks, newRanks, accounted = {}, {}, {}
    if sameLocale then oldRanks, newRanks = rankFamilies(old), rankFamilies(new) end

    for family, current in pairs(newRanks) do
        local previous = oldRanks[family]
        if previous and not (current.ambiguous or previous.ambiguous) and current.top.rank ~= previous.top.rank then
            entry(result, "build", "rank", "rankChange", current.top, previous.top.rank, current.top.rank)
            accounted[family] = true
        end
    end

    local section = canCompare and "observed" or "build"
    for id, spell in pairs(new) do
        local prev = old[id]
        if not prev and not accounted[spell.family] then
            entry(result, section, "added", "spellAdded", spell, false, true)
        elseif prev and canCompare and (not sameLocale or prev.rank == spell.rank) then
            local fields = itemFields(prev, spell, sameLocale, true)
            if #fields > 0 then
                entry(result, "observed", "changed", "spellChanged", spell, nil, nil, fields)
            end
        end
    end
    for id, spell in pairs(old) do
        if not new[id] and not accounted[spell.family] then
            entry(result, section, "removed", "spellRemoved", spell, true, false)
        end
    end
end

function Model.Compare(before, after)
    local result = { build = {}, observed = {} }
    if not before or not after then return result end
    result.localeChanged = before.locale ~= after.locale
    result.dataMissing = not (before.eraReady and after.eraReady and before.legacyReady and after.legacyReady)
    local specChanged = before.spec ~= after.spec or before.group ~= after.group
    result.buildChanged = specChanged
    result.levelChanged = before.level ~= after.level
    if specChanged then
        entry(result, "build", "changed", "specChange", nil, before, after)
    end
    if result.levelChanged then
        entry(result, "build", "changed", "levelChange", nil, before.level, after.level)
    end
    for _, scope in ipairs({ "era", "legacy" }) do
        local ready = scope .. "Ready"
        if before[ready] and after[ready] then
            for id, talent in pairs(after.talents) do
                local prev = before.talents[id]
                if talent.scope == scope and (not prev or prev.rank ~= talent.rank) then
                    result.buildChanged = true
                    entry(result, "build", "rank", "talentRank", talent, prev and prev.rank or 0, talent.rank)
                end
            end
            for id, talent in pairs(before.talents) do
                if talent.scope == scope and not after.talents[id] then
                    result.buildChanged = true
                    entry(result, "build", "rank", "talentRank", talent, talent.rank, 0)
                end
            end
        end
    end

    local canCompare = not (result.buildChanged or result.levelChanged or result.dataMissing)
    if canCompare then
        for id, talent in pairs(after.talents) do
            local fields = itemFields(before.talents[id], talent, not result.localeChanged, false)
            if #fields > 0 then
                entry(result, "observed", "changed", "talentChanged", talent, nil, nil, fields)
            end
        end
    end
    spellChanges(result, before, after, canCompare, not result.localeChanged)
    return result
end

function Model.ObserveRelease(char, release)
    if release.kind ~= "client" then return nil end
    local saved = char.patchComparison
    if saved and saved.client == release.client then return saved.changes end
    local before, after = Model.DefaultPair(char)
    local changes = {}
    if before and after and client(before) ~= client(after) and sameBuild(before, after)
        and before.level == after.level then
        for _, change in ipairs(Model.Compare(before, after).observed) do
            -- A changed client language can hide rank-family matches; omit those
            -- membership differences. Same-ID numerical changes are comparable.
            if before.locale == after.locale or change.kind == "changed" then
                changes[#changes + 1] = change
            end
        end
    end
    char.patchComparison = { client = release.client, changes = changes }
    return changes
end

local function includes(ids, id)
    if not id then return false end
    for _, candidate in ipairs(ids or {}) do
        if id == candidate then return true end
    end
    return false
end

function Model.Match(snapshot, fix)
    if not snapshot or snapshot.class ~= fix.class then return nil end
    if fix.spellIDs then
        for _, spell in pairs(snapshot.spells) do
            if includes(fix.spellIDs, spell.spellID) or includes(fix.spellIDs, spell.baseID) then
                return spell
            end
        end
    end
    if fix.talentSpellIDs or fix.definitionIDs then
        for _, talent in pairs(snapshot.talents) do
            if talent.rank > 0 and (includes(fix.talentSpellIDs, talent.spellID)
                or includes(fix.definitionIDs, talent.definitionID)) then
                return talent
            end
        end
    end
end

function Model.Applies(snapshot, fix)
    return Model.Match(snapshot, fix) ~= nil
end
