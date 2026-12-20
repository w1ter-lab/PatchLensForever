local script = (arg[0] or ""):gsub("\\", "/")
local root = script:match("^(.*)tools/validate%-hotfixes%.lua$") or ""
local data = {}

local function loadData(path)
    assert(loadfile(root .. path))("PatchLensForever", data)
end

loadData("Locales/Locales.lua")
for _, locale in ipairs(data.localeOrder) do loadData("Locales/" .. locale .. ".lua") end
loadData("Data/Hotfixes.lua")

local errors, releaseIDs, hotfixIDs = {}, {}, {}

local function checkID(label, id, seen)
    if type(id) ~= "string" or not id:find("%S") then
        errors[#errors + 1] = label .. ": missing ID"
    elseif seen[id] then
        errors[#errors + 1] = label .. ": duplicate ID " .. id
    else
        seen[id] = true
    end
end

local function checkKey(label, field, key)
    if type(key) ~= "string" or not key:find("%S") then
        errors[#errors + 1] = label .. ": missing " .. field
        return
    end
    for _, locale in ipairs(data.localeOrder) do
        local text = data.locales[locale] and data.locales[locale][key]
        if type(text) ~= "string" or not text:find("%S") then
            errors[#errors + 1] = ("%s: missing localization %s in %s"):format(label, key, locale)
        end
    end
end

local function officialSource(url)
    local host = type(url) == "string" and url:match("^https://([%w%.%-]+)/[^%s]+$")
    return host and (host == "blizzard.com" or host:match("%.blizzard%.com$"))
end

local function hasID(ids, id)
    for _, candidate in ipairs(ids or {}) do
        if candidate == id then return true end
    end
end

local function checkMetric(label, fix)
    local metric = fix.metric
    if type(metric) ~= "table" then
        errors[#errors + 1] = label .. ": invalid metric"
        return
    end
    checkKey(label, "metric.parameter", metric.parameter)
    if type(metric.unit) ~= "string" or not metric.unit:match("^%a[%w]*$") then
        errors[#errors + 1] = label .. ": missing or invalid metric.unit"
    end
    local prefix, id
    if type(metric.target) == "string" then prefix, id = metric.target:match("^(%a+):([1-9]%d*)$") end
    id = tonumber(id)
    if not ((prefix == "spell" and (hasID(fix.spellIDs, id) or hasID(fix.talentSpellIDs, id)))
        or (prefix == "trait" and hasID(fix.definitionIDs, id))) then
        errors[#errors + 1] = label .. ": metric.target must reference an ID in the hotfix"
    end
end

for _, key in ipairs({ "sinceLastLogin", "valueReturned", "recapHistory" }) do
    checkKey("recap", key, key)
end

for index, release in ipairs(data.releases) do
    checkID("release #" .. index, release.id, releaseIDs)
end

for index, fix in ipairs(data.hotfixes) do
    local label = ("hotfix #%d (%s)"):format(index, tostring(fix.id))
    checkID(label, fix.id, hotfixIDs)
    if not releaseIDs[fix.release] then
        errors[#errors + 1] = label .. ": unknown release " .. tostring(fix.release)
    end
    checkKey(label, "summaryKey", fix.summaryKey)
    if fix.titleKey ~= nil then checkKey(label, "titleKey", fix.titleKey) end
    if fix.metric ~= nil then checkMetric(label, fix) end
    if fix.observation then
        local link = fix.observation
        local fields = { castTime=true, minRange=true, maxRange=true, learnLevel=true,
            description=true, costs=true }
        if type(link) ~= "table" or not fields[link.field]
            or not (fix.spellIDs or fix.definitionIDs or fix.talentSpellIDs)
            or (link.field ~= "description" and link.field ~= "costs" and
                (type(link.new) ~= "number" or link.new < 0 or
                (link.old ~= nil and (type(link.old) ~= "number" or link.old < 0)))) then
            errors[#errors + 1] = label .. ": invalid observation link"
        end
    end
    if fix.requiresTalent ~= nil and (type(fix.requiresTalent) ~= "number"
        or fix.requiresTalent <= 0 or fix.requiresTalent % 1 ~= 0) then
        errors[#errors + 1] = label .. ": invalid required talent spell ID"
    end
    if fix.requiresRace ~= nil and (type(fix.requiresRace) ~= "string" or not fix.requiresRace:match("^%a+$")) then
        errors[#errors + 1] = label .. ": invalid race token"
    end
    if fix.racialSpellID ~= nil and (not fix.requiresRace or type(fix.racialSpellID) ~= "number"
        or fix.racialSpellID <= 0 or fix.racialSpellID % 1 ~= 0) then
        errors[#errors + 1] = label .. ": invalid racial spell ID or missing race"
    end
    if fix.displaySpellID and not hasID(fix.spellIDs, fix.displaySpellID) then
        errors[#errors + 1] = label .. ": display spell must belong to this change"
    end
    if not officialSource(fix.source) then
        errors[#errors + 1] = label .. ": missing official Blizzard HTTPS source"
    end
end

if #errors > 0 then
    io.stderr:write(table.concat(errors, "\n"), "\n")
    os.exit(1)
end

print(("OK: %d releases, %d hotfixes, %d locales"):format(#data.releases, #data.hotfixes, #data.localeOrder))
