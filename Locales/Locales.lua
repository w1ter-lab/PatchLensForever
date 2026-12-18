local _, PL = ...
local locales = {}
PL.locales = locales
PL.localeOrder = {
    "enUS", "ruRU", "deDE", "frFR", "esES", "esMX", "itIT", "ptBR", "koKR", "zhCN", "zhTW",
}
PL.localeNames = {
    enUS = "English", ruRU = "Русский", deDE = "Deutsch", frFR = "Français",
    esES = "Español (España)", esMX = "Español (México)", itIT = "Italiano",
    ptBR = "Português (Brasil)", koKR = "한국어", zhCN = "简体中文", zhTW = "繁體中文",
}

function PL.Translate(key)
    local locale = PL.settings and PL.settings.locale
    if not locale or locale == "auto" then locale = GetLocale() end
    local active = locales[locale] or locales.enUS
    return active[key]
end

function PL.Text(key, ...)
    local value = PL.Translate(key) or locales.enUS[key] or key
    if select("#", ...) > 0 then return value:format(...) end
    return value
end

function PL.CastDuration(ms)
    local ticks = PL.Model.CastHundredths(ms)
    if not ticks then return nil end
    if ticks == 0 then return PL.Text("instantCast") end
    local whole, fraction = math.floor(ticks / 100), ticks % 100
    local number = tostring(whole)
    if fraction ~= 0 then
        number = number .. PL.Text("decimalMark") .. (("%02d"):format(fraction):gsub("0$", ""))
    end
    return PL.Text("castSeconds", number)
end

function PL.ShortDate(isoDate, full)
    if not isoDate then return nil end
    local year, month, day = isoDate:match("^(%d%d%d%d)%-(%d%d)%-(%d%d)$")
    if not year then return nil end
    local T = PL.Text
    month, day = T("month" .. month), tostring(tonumber(day))
    local short = T("dateOrder") == "md" and T("dateFormat", month, day) or T("dateFormat", day, month)
    return full and T("dateYear", short, year) or short
end

function PL.HotfixValues(fix)
    local before = fix.before ~= "" and fix.before or nil
    local after = fix.after ~= "" and fix.after or nil
    if before and after then return before .. " -> " .. after end
    if after then return PL.Text("field", PL.Text("after"), after) end
    if before then return PL.Text("field", PL.Text("before"), before) end
end

function PL.HotfixSummary(fix)
    local text = (fix.summaryKey and PL.Translate(fix.summaryKey)) or PL.Text("englishText", fix.summary)
    local related = fix.requiresTalent or fix.racialSpellID
    if related and C_Spell and C_Spell.GetSpellName then
        local name = C_Spell.GetSpellName(related)
        if not (issecretvalue and issecretvalue(name)) and name and name ~= "" then
            text = PL.Text("field", name, text)
        end
    end
    return text .. (fix.breakdown or "")
end

-- Lua 5.1's lower() only handles ASCII. The remaining scripts in the UI have no case.
local capitals = "ÀÁÂÃÄÅÆÇÈÉÊËÌÍÎÏÐÑÒÓÔÕÖØÙÚÛÜÝŸŒĀČĒĪŠŪŽАБВГДЕЁЖЗИЙКЛМНОПРСТУФХЦЧШЩЪЫЬЭЮЯ"
local lower =    "àáâãäåæçèéêëìíîïðñòóôõöøùúûüýÿœāčēīšūžабвгдеёжзийклмнопрстуфхцчшщъыьэюя"
local fold, offset = {}, 1
for char in capitals:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
    fold[char] = lower:sub(offset, offset + #char - 1)
    offset = offset + #char
end

function PL.Fold(text)
    return (tostring(text or ""):lower():gsub("[\194-\244][\128-\191]*", fold))
end
