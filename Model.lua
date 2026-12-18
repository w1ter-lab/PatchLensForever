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
    if type(char.favorites) ~= "table" then char.favorites = {} end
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

local function releaseBuild(release)
    return release.client and tonumber(release.client:match("/(%d+)$"))
end

function Model.ReleasesForClient(current)
    for index, release in ipairs(PL.releases) do
        if release.id == current.id then
            local releases = {}
            for i = index, #PL.releases do releases[#releases + 1] = PL.releases[i] end
            return releases
        end
    end

    -- Keep the live build's presentation ID even before it has official notes.
    -- A catalog entry for an older build can still provide the latest notes.
    local releases = { current }
    local build = releaseBuild(current)
    for _, release in ipairs(PL.releases) do
        local knownBuild = releaseBuild(release)
        if (knownBuild and build and knownBuild <= build)
            or (not knownBuild and release.date and current.date and release.date <= current.date) then
            releases[#releases + 1] = release
        end
    end
    return releases
end

function Model.PendingReleases(char, releases)
    local latest = releases[1]
    -- A synthetic build has no rows of its own. Show one real release with it
    -- on first use, if there are notes for this or an earlier client.
    local latestNotes = latest.build and releases[2] or latest
    local pending = {}
    for _, release in ipairs(releases) do
        if char.viewedReleases[release.id]
            or (release.kind == "client" and char.legacyClient == release.client) then
            return pending, latestNotes, #pending > 0
        end
        pending[#pending + 1] = release
    end

    -- With no known viewing boundary, the older catalog is still available
    -- in All Changes, but it does not count as missed updates.
    if latestNotes ~= latest then return { latest, latestNotes }, latestNotes, false end
    return { latest }, latestNotes, false
end

-- Server bulletins and client builds have independent viewing boundaries.
-- A player can already have seen the build when the bulletin arrives.
function Model.LoginReleases(char, current)
    local catalog, bulletins = {}, {}
    for _, release in ipairs(Model.ReleasesForClient(current)) do
        if release.kind ~= "bulletin" then catalog[#catalog + 1] = release end
    end
    for _, release in ipairs(PL.releases) do
        if release.kind == "bulletin" then
            bulletins[#bulletins + 1] = release
        else
            break
        end
    end
    if not bulletins[1] then
        return Model.PendingReleases(char, Model.ReleasesForClient(current))
    end
    local pending, _, recap = Model.PendingReleases(char, catalog)
    local updates, latest, missed = Model.PendingReleases(char, bulletins)
    if #updates > 0 and not missed then
        -- Returning players may predate the first build-independent bulletin.
        for _, release in ipairs(catalog) do
            if char.viewedReleases[release.id] or char.legacyClient and release.client == char.legacyClient then
                updates, missed = bulletins, true
                break
            end
        end
    end
    -- A first login gets just the latest bulletin, plus the silent build marker.
    if not recap then
        pending = pending[1] and pending[1].id == current.id and { current } or {}
    end
    for _, release in ipairs(pending) do updates[#updates + 1] = release end
    return updates, latest, #updates > 0 and (missed or recap)
end

function Model.RecordPresentation(char, releases)
    for _, release in ipairs(releases) do char.viewedReleases[release.id] = true end
end

local function sameSnapshot(a, b)
    return a.version == b.version and a.build == b.build and a.interface == b.interface
        and a.locale == b.locale and a.race == b.race and a.level == b.level and a.spec == b.spec and a.group == b.group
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

-- The client reports effective milliseconds. Negative sentinel values are
-- not durations. Round only for display and comparisons, never in storage.
function Model.CastTime(ms)
    if type(ms) == "number" and ms >= 0 and ms < math.huge then return ms end
end

function Model.CastHundredths(ms)
    if not Model.CastTime(ms) then return nil end
    return ms == 0 and 0 or math.max(1, math.floor(ms / 10 + .5))
end

-- Two distinct casts moving by a common factor can reflect a temporary
-- speed modifier. Allow rounding to whole milliseconds in both snapshots.
-- This is a noise filter, not evidence of a particular aura.
local function sharedSpeed(a, samples, item)
    if a.old == 0 or a.new == 0 then return false end
    for _, sample in ipairs(samples) do
        local b, other = sample.field, sample.item
        if b.old > 0 and b.new > 0 and a.old ~= b.old
            and item.spellID ~= other.spellID
            and (not item.family or item.family ~= other.family)
            and (a.old < a.new) == (b.old < b.new) then
            local errorMS = math.abs(a.new * b.old - b.new * a.old)
            if errorMS <= (a.old + a.new + b.old + b.new) / 2 then return true end
        end
    end
    return false
end

-- Run on old cached comparisons too, without discarding unrelated fields.
local function filterCasts(changes)
    local samples = {}
    for _, change in ipairs(changes) do
        for _, field in ipairs(change.fields or {}) do
            if field.key == "castTime" and Model.CastTime(field.old) and Model.CastTime(field.new)
                and Model.CastHundredths(field.old) ~= Model.CastHundredths(field.new) then
                samples[#samples + 1] = { field = field, item = change.item }
            end
        end
    end
    for i = #changes, 1, -1 do
        local change = changes[i]
        local fields = change.fields
        if fields then
            for j = #fields, 1, -1 do
                local f = fields[j]
                if f.key == "castTime" and (not Model.CastTime(f.old) or not Model.CastTime(f.new)
                    or Model.CastHundredths(f.old) == Model.CastHundredths(f.new)
                    or sharedSpeed(f, samples, change.item)) then
                    table.remove(fields, j)
                end
            end
            if #fields == 0 then table.remove(changes, i) end
        end
    end
    return changes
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
    filterCasts(result.observed)
    return result
end

function Model.ObserveRelease(char, release)
    if release.kind ~= "client" then return nil end
    local saved = char.patchComparison
    if saved and saved.client == release.client then return filterCasts(saved.changes) end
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

-- Only compare the first complete read with the previous session. Learning
-- spells or changing equipment mid-session must not move this baseline.
function Model.LoginObservations(char, release, previous, current)
    local patch = Model.ObserveRelease(char, release) or {}
    if not previous or client(previous) ~= client(current) then
        char.loginComparison = nil
        return patch
    end
    if previous.level ~= current.level or not sameBuild(previous, current)
        or previous.locale ~= current.locale then
        char.loginComparison = nil
        return {}
    end
    local saved = char.loginComparison
    if saved and saved.snapshot == current.id then return filterCasts(saved.changes) end
    local changes = {}
    for _, change in ipairs(Model.Compare(previous, current).observed) do
        if change.kind == "changed" then
            local item = change.item
            local old = previous.spells[item.baseID]
            if item.entryID then
                old = previous.talents[item.scope .. ":" .. item.nodeID .. ":" .. item.entryID]
            end
            if old and item.spellID and old.spellID == item.spellID and old.rank == item.rank then
                changes[#changes + 1] = change
            end
        end
    end
    if #changes == 0 then
        char.loginComparison = nil
        if char.anchor == current.id then return patch end
        return {}
    end
    char.loginComparison = { snapshot = current.id, changes = changes }
    return changes
end

local function includes(ids, id)
    if not id then return false end
    for _, candidate in ipairs(ids or {}) do
        if id == candidate then return true end
    end
    return false
end

function Model.MeetsRequirements(snapshot, fix)
    if not (fix.requiresRace or fix.requiresTalent) then return true end
    if not snapshot or (fix.requiresRace and snapshot.race ~= fix.requiresRace) then return false end
    if fix.requiresTalent then
        for _, talent in pairs(snapshot.talents or {}) do
            if talent.spellID == fix.requiresTalent and talent.rank > 0 then return true end
        end
        return false
    end
    return true
end

function Model.Match(snapshot, fix)
    if not snapshot or snapshot.class ~= fix.class or not Model.MeetsRequirements(snapshot, fix) then return nil end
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

local favoriteFields = {
    { field = "spellIDs", prefix = "spell:" },
    { field = "talentSpellIDs", prefix = "spell:" },
    { field = "definitionIDs", prefix = "trait:" },
}

function Model.FavoriteSubjects(fixes)
    local byFix, byKey = {}, {}
    for _, fix in ipairs(fixes) do
        local subject, firstKey
        for _, field in ipairs(favoriteFields) do
            for _, id in ipairs(fix[field.field] or {}) do
                if type(id) == "number" and id > 0 and id < math.huge and id == math.floor(id) then
                    local key = field.prefix .. id
                    firstKey = firstKey or key
                    local previous = byKey[key]
                    subject = subject or previous or { key = key, aliases = {} }
                    -- IDs in a hotfix can list multiple ranks of one ability.
                    -- Keep related cards in sync even when their first IDs differ.
                    if previous and previous ~= subject then
                        for alias in pairs(previous.aliases) do
                            subject.aliases[alias], byKey[alias] = true, subject
                        end
                    end
                    subject.aliases[key], byKey[key] = true, subject
                end
            end
        end
        byFix[fix] = firstKey
    end
    for fix, key in pairs(byFix) do byFix[fix] = byKey[key] end
    return byFix, byKey
end

function Model.IsFavorite(favorites, subject)
    if not subject then return false end
    for key in pairs(subject.aliases) do
        if favorites[key] then return true end
    end
    return false
end

function Model.ToggleFavorite(favorites, subject)
    if Model.IsFavorite(favorites, subject) then
        for key in pairs(subject.aliases) do favorites[key] = nil end
    else
        favorites[subject.key] = true
    end
end

local function knownValue(value)
    return type(value) == "string" and value:find("%S")
end

local function metricKey(metric)
    if type(metric) == "table" and knownValue(metric.target) and knownValue(metric.parameter)
        and knownValue(metric.unit) then
        return metric.target .. "/" .. metric.parameter
    end
end

local function changeChain(group)
    if #group < 2 then return false end
    local unit = group[1].fix.metric.unit
    for index, entry in ipairs(group) do
        local fix = entry.fix
        if fix.metric.unit ~= unit or not knownValue(fix.before) or not knownValue(fix.after) then return false end
        local older = group[index + 1]
        if older and (fix.before ~= older.fix.after
            or (fix.release == older.fix.release and fix.date == older.fix.date)) then
            return false
        end
    end
    return true
end

function Model.RecapEntries(snapshot, releaseOrder, subjects)
    local entries, groups, ambiguous = {}, {}, {}
    for _, fix in ipairs(PL.hotfixes) do
        if releaseOrder[fix.release] and snapshot.class == fix.class then
            local match, subject = Model.Match(snapshot, fix), subjects[fix]
            local key = metricKey(fix.metric)
            if match then
                entries[#entries + 1] = { fix = fix, match = match, metricKey = key }
            end
            if not key or not match then
                -- A related note without a precise parameter or a matching ID
                -- could interrupt a chain of otherwise compatible values.
                if subject then ambiguous[subject] = true end
            end
        end
    end
    table.sort(entries, function(a, b)
        local x, y = a.fix, b.fix
        local xr, yr = releaseOrder[x.release], releaseOrder[y.release]
        if xr ~= yr then return xr < yr end
        if x.date ~= y.date then return x.date > y.date end
        return x.id < y.id
    end)

    -- IDs, parameter and unit are supplied by the data. A matching title
    -- or matching number never establishes that two changes are related.
    for _, entry in ipairs(entries) do
        local key = entry.metricKey
        if key and not ambiguous[subjects[entry.fix]] then
            local group = groups[key] or {}
            group[#group + 1] = entry
            groups[key] = group
        end
    end

    local hidden = {}
    for _, group in pairs(groups) do
        if changeChain(group) then
            local latest, oldest = group[1], group[#group]
            latest.before, latest.after = oldest.fix.before, latest.fix.after
            latest.history = {}
            for index = #group, 1, -1 do
                latest.history[#latest.history + 1] = group[index].fix
                if index > 1 then hidden[group[index]] = true end
            end
        end
    end

    local result = {}
    for _, entry in ipairs(entries) do
        if not hidden[entry] then result[#result + 1] = entry end
    end
    return result
end
