local _, PL = ...
local Preview, Model = {}, PL.Model
PL.Preview = Preview

-- Keep raw comparisons independent from the editorial catalog. A newer
-- bulletin can replace one field without losing other observations.
function Preview.Capture(view, previous, current)
    local char = view.character
    local changes = Model.LoginObservations(char, view.release, previous, current)
    local saved = char.previewOrigin
    local source = char.loginComparison and "login" or "build"
    if not saved or saved.snapshot ~= current.id or saved.source ~= source
        or saved.client ~= view.release.client then
        saved = { snapshot = current.id, source = source, client = view.release.client,
            known = char.lastCatalog }
        char.previewOrigin = saved
    end
    char.lastCatalog = PL.releases[1].id
    view.preview = { changes = changes, snapshot = current, known = saved.known }
end

local function contains(ids, id)
    if not id then return false end
    for _, candidate in ipairs(ids or {}) do
        if id == candidate then return true end
    end
    return false
end

local function covered(change, field, fixes)
    local item = change.item
    for _, fix in ipairs(fixes) do
        local match
        if item.entryID then
            match = contains(fix.talentSpellIDs, item.spellID)
                or contains(fix.definitionIDs, item.definitionID)
        else
            match = contains(fix.spellIDs, item.spellID) or contains(fix.spellIDs, item.baseID)
        end
        local link = fix.observation
        if match and link.field == field.key
            and (link.old == nil or link.old == field.old)
            and (link.new == nil or link.new == field.new) then return true end
    end
end

function Preview.Refresh(view)
    local batch, current = view.preview, view.snapshot
    view.observed = {}
    if not batch or not current or #batch.changes == 0 then return end
    local start = batch.snapshot
    if current.level ~= start.level or current.locale ~= start.locale
        or current.spec ~= start.spec or current.group ~= start.group then return end
    for key, talent in pairs(start.talents) do
        if not current.talents[key] or current.talents[key].rank ~= talent.rank then return end
    end
    for key in pairs(current.talents) do if not start.talents[key] then return end end

    local newer, fixes = {}, {}
    for _, release in ipairs(PL.releases) do
        if release.id == batch.known then break end
        newer[release.id] = true
    end
    for _, fix in ipairs(PL.hotfixes) do
        if fix.observation and newer[fix.release] and Model.Applies(current, fix) then
            fixes[#fixes + 1] = fix
        end
    end
    for _, change in ipairs(batch.changes) do
        local item = change.item
        local active = current.spells[item.baseID]
        if item.entryID then
            active = current.talents[item.scope .. ":" .. item.nodeID .. ":" .. item.entryID]
        end
        if active and active.spellID == item.spellID and active.rank == item.rank then
            local fields = {}
            for _, f in ipairs(change.fields or {}) do
                -- New ranks, added/removed spells and internal ID changes
                -- are not evidence of tuning.
                if f.key ~= "spellID" and f.key ~= "subtext"
                    and (f.key ~= "description" or (f.old ~= "" and f.new ~= ""))
                    and not covered(change, f, fixes) then
                    if f.key == "description" then fields[#fields + 1] = f
                    else table.insert(fields, 1, f) end
                end
            end
            if #fields > 0 then
                view.observed[#view.observed + 1] = {
                    item = item, fields = fields, reason = change.reason, kind = "changed",
                }
            end
        end
    end
end
