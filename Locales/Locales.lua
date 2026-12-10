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
