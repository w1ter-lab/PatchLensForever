local _, PL = ...
local T, Model = PL.Text, PL.Model
local UI = {}
PL.UI = UI

local ICON = "Interface\\Icons\\INV_Misc_Spyglass_03"
local categoryIcon = {
    buff = "Interface\\Icons\\Spell_Holy_GreaterHeal",
    nerf = "Interface\\Icons\\Ability_Warrior_Sunder",
    changed = "Interface\\Icons\\INV_Misc_Book_09",
}
local color = {
    slate = { .071, .078, .086, .98 }, header = { .109, .119, .132, 1 },
    card = { .128, .141, .154, 1 }, selected = { .25, .20, .14, 1 },
    bronze = { .44, .34, .23, 1 }, gold = { .95, .82, .60, 1 },
    controlHover = { .95, .82, .60, .14 }, checkedBorder = { .66, .52, .33, 1 },
    text = { .94, .94, .92, 1 }, muted = { .75, .78, .81, 1 },
    buff = { .56, .87, .60, 1 }, nerf = { .99, .61, .57, 1 },
}
local tabs, filters = { "mine", "hotfixes", "settings" }, { "all", "buff", "nerf", "changed" }
local scales = { .75, .9, 1, 1.15, 1.3 }
local frame, mini, scroll, content, scrollbar, search, filter, heading, metadata
local tabButtons, rowPool = {}, {}
local currentTab, currentFilter, currentQuery = "mine", "all", ""
local filterOpen, languagesOpen, adjusting, expanded
local rowsUsed, cursor, scrollWidth, maxHeight = 0, 0, 478, 590
local render

local replacements = {
    ["·"] = " / ", ["•"] = " / ", ["→"] = " / ", ["▸"] = "", ["▾"] = "",
    ["×"] = "x", ["–"] = "-", ["—"] = "-", ["−"] = "-", ["…"] = "...",
    [" "] = " ", [" "] = " ", ["□"] = "",
}
local function visibleText(text)
    return (tostring(text or ""):gsub("[\194-\244][\128-\191]*", replacements))
end

local function solid(parent, layer, tint)
    local texture = parent:CreateTexture(nil, layer)
    texture:SetColorTexture(unpack(tint))
    return texture
end

local function panel(widget, tint, border)
    if border then solid(widget, "BACKGROUND", border):SetAllPoints() end
    local body = solid(widget, border and "BORDER" or "BACKGROUND", tint)
    if border then
        body:SetPoint("TOPLEFT", 1, -1)
        body:SetPoint("BOTTOMRIGHT", -1, 1)
    else
        body:SetAllPoints()
    end
    return body
end

local function controlFace(widget, size)
    local border = solid(widget, "BACKGROUND", color.bronze)
    border:SetSize(size, size)
    border:SetPoint("CENTER")
    local face = solid(widget, "BORDER", color.slate)
    face:SetPoint("TOPLEFT", border, "TOPLEFT", 1, -1)
    face:SetPoint("BOTTOMRIGHT", border, "BOTTOMRIGHT", -1, 1)
    local hover = solid(widget, "HIGHLIGHT", color.controlHover)
    hover:SetAllPoints(face)
    widget:SetHighlightTexture(hover, "BLEND")
    return face, border
end

local function stroke(widget, x1, y1, x2, y2)
    local line = widget:CreateLine(nil, "ARTWORK")
    line:SetThickness(2)
    line:SetStartPoint("CENTER", widget, x1, y1)
    line:SetEndPoint("CENTER", widget, x2, y2)
    line:SetColorTexture(unpack(color.gold))
    return line
end

local function label(parent, template, tint)
    local text = parent:CreateFontString(nil, "ARTWORK", template or "GameFontHighlight")
    text:SetJustifyH("LEFT")
    text:SetJustifyV("TOP")
    text:SetNonSpaceWrap(true)
    text:SetWordWrap(true)
    text:SetTextColor(unpack(tint or color.text))
    return text
end

local function placeText(text, x, y, width, value)
    text:ClearAllPoints()
    text:SetPoint("TOPLEFT", x, -y)
    text:SetWidth(math.max(20, width))
    text:SetText(visibleText(value))
    return math.ceil(text:GetStringHeight())
end

local function button(parent, handler)
    local widget = CreateFrame("Button", nil, parent)
    widget.background = panel(widget, color.card, color.bronze)
    widget.text = label(widget, "GameFontHighlightSmall")
    widget.text:SetPoint("TOPLEFT", 6, -2)
    widget.text:SetPoint("BOTTOMRIGHT", -6, 2)
    widget.text:SetJustifyH("CENTER")
    widget.text:SetJustifyV("MIDDLE")
    widget:SetHighlightTexture("Interface\\Buttons\\UI-Listbox-Highlight2", "ADD")
    widget:SetScript("OnClick", function(self)
        if not InCombatLockdown() then handler(self) end
    end)
    return widget
end

local function buttonText(widget, text, active)
    widget.text:SetText(visibleText(text))
    widget.text:SetTextColor(unpack(active and color.gold or color.text))
    widget.background:SetColorTexture(unpack(active and color.selected or color.card))
end

local function setIcon(texture, icon, kind)
    local fallback = categoryIcon[kind] or ICON
    if not icon or icon == 0 or texture:SetTexture(icon) == false then
        if texture:SetTexture(fallback) == false then texture:SetTexture(ICON) end
    end
end

local function sourceText(row, url, y)
    local box = row.source
    if not url then
        if box then box:ClearFocus(); box:Hide() end
        return
    end
    if not box then
        box = CreateFrame("EditBox", nil, row)
        box:SetAutoFocus(false)
        box:SetFontObject(GameFontHighlightSmall)
        box:SetTextColor(unpack(color.gold))
        box:SetHeight(22)
        box:SetTextInsets(6, 6, 0, 0)
        panel(box, color.slate, color.bronze)
        box:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
        box:SetScript("OnMouseUp", function(self) self:HighlightText() end)
        box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
        box:SetScript("OnTextChanged", function(self, user)
            if user then self:SetText(self.url); self:HighlightText() end
        end)
        row.source = box
    end
    if box.url ~= url then
        box:ClearFocus()
        box.url = url
        box:SetText(url)
        box:SetCursorPosition(0)
    end
    box:ClearAllPoints()
    box:SetPoint("TOPLEFT", 12, -y)
    box:SetPoint("TOPRIGHT", -12, -y)
    box:Show()
end

local function nextRow()
    rowsUsed = rowsUsed + 1
    local row = rowPool[rowsUsed]
    if not row then
        row = CreateFrame("Button", nil, content)
        row.background = panel(row, color.card)
        row.title = label(row, "GameFontNormal", color.gold)
        row.body = label(row)
        row.footer = label(row, "GameFontHighlightSmall", color.muted)
        row.badge = label(row, "GameFontHighlightSmall")
        row.badge:SetJustifyH("RIGHT")
        row.value = label(row, "GameFontNormalLarge")
        row.value:SetJustifyH("RIGHT")
        row.details = label(row)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetPoint("TOPLEFT", 12, -12)
        row.icon:SetSize(34, 34)
        row.icon:SetTexCoord(.07, .93, .07, .93)
        row:SetHighlightTexture("Interface\\Buttons\\UI-Listbox-Highlight2", "ADD")
        row:SetScript("OnClick", function(self)
            if self.action and not InCombatLockdown() then self.action() end
        end)
        rowPool[rowsUsed] = row
    end
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", 0, -cursor)
    row:SetWidth(scrollWidth)
    row.action = nil
    for _, field in ipairs({ "title", "body", "footer", "badge", "value", "details", "icon" }) do row[field]:Hide() end
    if row.check then row.check:Hide() end
    for _, preset in ipairs(row.presets or {}) do preset:Hide() end
    row:Show()
    return row
end

local function endRow(row, height, tint, handler)
    row:SetHeight(height)
    row.background:SetColorTexture(unpack(tint or color.card))
    row.action = handler
    row:EnableMouse(handler ~= nil)
    cursor = cursor + height + 6
end

local function line(text, handler, active, isHeader, checkbox)
    local row = nextRow()
    sourceText(row)
    local x = 12
    if checkbox then
        x = 39
        if not row.check then
            row.check = CreateFrame("CheckButton", nil, row)
            row.check:SetSize(23, 23)
            row.check:SetPoint("LEFT", 9, 0)
            row.check.face, row.check.border = controlFace(row.check, 18)
            row.check.shortStroke = stroke(row.check, -4, 0, -1.5, -2.5)
            row.check.longStroke = stroke(row.check, -1.5, -2.5, 4, 3.5)
            row.check:SetScript("OnClick", function(self)
                if not InCombatLockdown() and row.action then
                    row.action()
                else
                    self:SetChecked(self.shortStroke:IsShown())
                end
            end)
        end
        local checked = PL.settings[checkbox]
        row.check:SetChecked(checked)
        row.check.face:SetColorTexture(unpack(checked and color.selected or color.slate))
        row.check.border:SetColorTexture(unpack(checked and color.checkedBorder or color.bronze))
        row.check.shortStroke:SetShown(checked)
        row.check.longStroke:SetShown(checked)
        row.check:Show()
    end
    local textField = (handler or isHeader) and row.title or row.body
    textField:Show()
    local height = placeText(textField, x, 9, scrollWidth - x - 12, text)
    endRow(row, math.max(checkbox and 35 or 31, height + 18),
        active and color.selected or (isHeader and color.header), handler)
end

local function colorOf(kind)
    return color[kind] or color.muted
end

local function card(data)
    local row = nextRow()
    local tone = colorOf(data.kind)
    row.icon:Show()
    setIcon(row.icon, data.icon, data.kind)
    local left, top = 56, 11
    local right = math.min(139, math.floor(scrollWidth * .30))
    local main = scrollWidth - left - right - 22
    row.title:Show()
    row.body:Show()
    row.badge:Show()
    row.badge:SetTextColor(unpack(tone))
    local badgeHeight = placeText(row.badge, scrollWidth - right - 12, top, right, T(data.kind))
    local bodyTop = top + placeText(row.title, left, top, main, data.title) + 4
    local bodyEnd = bodyTop + placeText(row.body, left, bodyTop, main, data.summary)
    local rightEnd = top + badgeHeight
    if data.value then
        row.value:Show()
        row.value:SetTextColor(unpack(data.kind == "changed" and color.text or tone))
        rightEnd = rightEnd + 5
        rightEnd = rightEnd + placeText(row.value, scrollWidth - right - 12, rightEnd, right, data.value)
    end
    local footerTop = math.max(bodyEnd + 8, 48, rightEnd + 6)
    row.footer:Show()
    local height = footerTop + placeText(row.footer, left, footerTop, scrollWidth - left - 12, data.footer) + 12
    if expanded == data.key then
        row.details:Show()
        height = height + placeText(row.details, 12, height, scrollWidth - 24, data.details()) + 10
        sourceText(row, data.url, height)
        if data.url then height = height + 30 end
    else
        sourceText(row)
    end
    endRow(row, height, nil, function()
        expanded = expanded ~= data.key and data.key or nil
        render()
    end)
end

local function className(fix)
    local display = LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[fix.class]
    return display or fix.class
end

local function spellName(id)
    local name = id and C_Spell and C_Spell.GetSpellName(id)
    if name and name ~= "" then return name end
end

local function hotfixText(fix, match)
    local id = (fix.talentSpellIDs and fix.talentSpellIDs[1]) or (fix.spellIDs and fix.spellIDs[1])
    local matchedID = match and match.spellID
    local name = spellName(matchedID) or (match and match.name) or spellName(id)
    if not name or name == "" then
        name = fix.titleKey and T(fix.titleKey) or T("englishText", fix.title)
    end
    local icon = C_Spell and ((matchedID and C_Spell.GetSpellTexture(matchedID))
        or (id and C_Spell.GetSpellTexture(id))) or (match and match.icon)
    local summary = fix.summaryKey and PL.Translate(fix.summaryKey)
    return name, icon, summary or T("englishText", fix.summary)
end

local function shortDate(isoDate, full)
    if not isoDate then return nil end
    local year, month, day = isoDate:match("^(%d%d%d%d)%-(%d%d)%-(%d%d)$")
    if not year then return nil end
    month, day = T("month" .. month), tostring(tonumber(day))
    local short = T("dateOrder") == "md" and T("dateFormat", month, day) or T("dateFormat", day, month)
    return full and T("dateYear", short, year) or short
end

local function officialCard(fix, showClass, name, icon, summary)
    local footer = shortDate(fix.date) .. " / Blizzard"
    if showClass then footer = footer .. " / " .. className(fix) end
    card({
        key = fix.id, title = name, icon = icon, kind = fix.kind, summary = summary,
        footer = footer, value = fix.after, url = fix.source,
        details = function()
            local lines = {}
            if fix.before then lines[#lines + 1] = T("field", T("before"), fix.before) end
            if fix.before and fix.after then lines[#lines + 1] = T("field", T("after"), fix.after) end
            lines[#lines + 1] = T("source")
            return table.concat(lines, "\n")
        end,
    })
end

local function changeValue(key, value)
    if key == "castTime" then return T("milliseconds", value) end
    if key == "minRange" or key == "maxRange" then return T("yards", value) end
    if key == "description" and value == "" then return nil end
    if key == "costs" then
        local parts = {}
        local powerNames = { [0] = "MANA", [1] = "RAGE", [2] = "FOCUS", [3] = "ENERGY", [4] = "COMBO_POINTS" }
        for _, cost in pairs(value) do
            local resource = _G[powerNames[cost.power] or ""] or T("resource", cost.power)
            local amount = tostring(cost.amount)
            if cost.minimum ~= cost.amount then amount = cost.minimum .. "-" .. amount end
            if cost.percent ~= 0 then amount = amount .. " / " .. cost.percent .. "%" end
            if cost.perSecond ~= 0 then amount = amount .. " / " .. cost.perSecond .. "%/s" end
            if cost.aura ~= 0 then amount = amount .. " (" .. (spellName(cost.aura) or cost.aura) .. ")" end
            parts[#parts + 1] = T("field", resource, amount)
        end
        table.sort(parts)
        return #parts > 0 and table.concat(parts, "\n") or T("noCost")
    end
    return value ~= nil and tostring(value) or nil
end

local function observationDetails(change)
    local lines = {}
    for _, field in ipairs(change.fields or {}) do
        local before, after = changeValue(field.key, field.old), changeValue(field.key, field.new)
        if before or after then
            lines[#lines + 1] = T(field.key)
            if before then lines[#lines + 1] = T("field", T("before"), before) end
            if after then lines[#lines + 1] = T("field", T("after"), after) end
        end
    end
    lines[#lines + 1] = T("snapshotSource")
    return table.concat(lines, "\n")
end

local function observations(view)
    local cards = {}
    for _, change in ipairs(view.observed or {}) do
        local item = change.item
        if item then
            local name = spellName(item.spellID) or item.name or T("spell")
            local key = "observed:" .. tostring(item.entryID or item.baseID)
            local reason = change.reason
            local icon = (item.spellID and C_Spell and C_Spell.GetSpellTexture(item.spellID)) or item.icon
            cards[#cards + 1] = {
                kind = "changed", title = name, key = key, icon = icon,
                summary = T(reason), footer = T("characterData"),
                details = function() return observationDetails(change) end,
            }
        end
    end
    table.sort(cards, function(a, b)
        if a.title == b.title then return a.key < b.key end
        return a.title < b.title
    end)
    for _, data in ipairs(cards) do card(data) end
end

local function selectTab(tab)
    currentTab, filterOpen, languagesOpen, expanded = tab, false, false, nil
    if search then search:ClearFocus() end
    render(true)
end

local function displayMine(view)
    if not view.ready then line(T("loading")); return end
    local found = false
    for _, fix in ipairs(PL.hotfixes) do
        local match = fix.release == view.release.id and Model.Match(view.snapshot, fix)
        if match then
            local name, icon, summary = hotfixText(fix, match)
            officialCard(fix, false, name, icon, summary)
            found = true
        end
    end
    if not found then
        line(T("noRelevant"))
        line(T("hotfixes"), function() selectTab("hotfixes") end, true)
    end
    if view.observed and #view.observed > 0 then
        line(T("observed"), nil, false, true)
        observations(view)
    end
end

local function matches(fix, name, summary)
    if currentFilter ~= "all" and currentFilter ~= fix.kind then return false end
    if currentQuery == "" then return true end
    local needle = PL.Fold(currentQuery)
    local haystack = PL.Fold(table.concat({ name, fix.title, summary, className(fix), fix.id }, " "))
    return haystack:find(needle, 1, true) ~= nil
end

local function displayAll(view)
    if filterOpen then
        for _, name in ipairs(filters) do
            local kind = name
            line(T(kind), function() currentFilter, filterOpen = kind, false; render(true) end, kind == currentFilter)
        end
    end
    local selected, total = {}, 0
    for _, fix in ipairs(PL.hotfixes) do
        local match = Model.Match(view.snapshot, fix)
        local name, icon, summary = hotfixText(fix, match)
        if matches(fix, name, summary) then
            selected[fix.release] = selected[fix.release] or {}
            local group = selected[fix.release]
            group[#group + 1] = { fix = fix, name = name, icon = icon, summary = summary }
            total = total + 1
        end
    end
    for _, release in ipairs(PL.releases) do
        local group = selected[release.id]
        if group then
            line(shortDate(release.date, true), nil, false, true)
            for _, row in ipairs(group) do officialCard(row.fix, true, row.name, row.icon, row.summary) end
        end
    end
    if total == 0 then line(T("noResults")) end
end

local function displaySettings()
    line(T("autoOpen"), function()
        PL.settings.autoOpen = not PL.settings.autoOpen
        render()
    end, false, false, "autoOpen")
    line(T("minimap"), function()
        PL.settings.minimap = not PL.settings.minimap
        UI.UpdateMinimap()
        render()
    end, false, false, "minimap")
    line(T("scale"), nil, false, true)
    local row = nextRow()
    sourceText(row)
    row.presets = row.presets or {}
    local width = (scrollWidth - 14 - 5 * (#scales - 1)) / #scales
    for index, scale in ipairs(scales) do
        local size = scale
        local option = row.presets[index] or button(row, function()
            PL.settings.scale = size
            UI.Resize()
        end)
        row.presets[index] = option
        option:ClearAllPoints()
        option:SetPoint("TOPLEFT", 7 + (index - 1) * (width + 5), -6)
        option:SetSize(width, 25)
        buttonText(option, T("percent", math.floor(size * 100 + .5)), size == PL.settings.scale)
        option:Show()
    end
    endRow(row, 37)
    local selected = PL.settings.locale
    line(T("field", T("language"), PL.localeNames[selected] or T("clientLanguage")), function()
        languagesOpen = not languagesOpen
        render()
    end)
    if languagesOpen then
        line(T("clientLanguage"), function() PL.settings.locale = "auto"; languagesOpen = false; render() end,
            selected == "auto")
        for _, code in ipairs(PL.localeOrder) do
            local locale = code
            line(PL.localeNames[locale], function()
                PL.settings.locale = locale
                languagesOpen = false
                render()
            end, locale == selected)
        end
    end
end

local function updateScroll(value)
    local maximum = math.max(0, content:GetHeight() - scroll:GetHeight())
    adjusting = true
    scroll:SetVerticalScroll(math.max(0, math.min(value, maximum)))
    scrollbar:SetMinMaxValues(0, math.max(maximum, 1))
    scrollbar:SetValue(scroll:GetVerticalScroll())
    scrollbar:SetShown(maximum > 0)
    adjusting = false
end

render = function(resetScroll)
    if not frame or not frame:IsShown() then return end
    local offset = resetScroll and 0 or scroll:GetVerticalScroll()
    rowsUsed, cursor = 0, 0
    local view = PL.view
    heading:SetText(T("heading"))
    local release = shortDate(view.release.date, true) or view.release.build
    local meta = { view.playerName }
    if view.className then meta[#meta + 1] = view.className end
    if release then meta[#meta + 1] = release end
    metadata:SetText(visibleText(table.concat(meta, " / ")))
    for index, key in ipairs(tabs) do buttonText(tabButtons[index], T(key), key == currentTab) end
    local all = currentTab == "hotfixes"
    search:SetShown(all)
    filter:SetShown(all)
    search.hint:SetText(T("search"))
    search.hint:SetShown(currentQuery == "" and not search:HasFocus())
    buttonText(filter, T("field", T("filter"), T(currentFilter)), filterOpen)
    local top = all and 144 or 106
    scroll:SetPoint("TOPLEFT", 13, -top)

    if currentTab == "mine" then displayMine(view)
    elseif all then displayAll(view)
    else displaySettings() end

    for index = rowsUsed + 1, #rowPool do
        local row = rowPool[index]
        sourceText(row)
        row:Hide()
    end
    local contentHeight = math.max(1, cursor - 6)
    content:SetSize(scrollWidth, contentHeight)
    frame:SetHeight(math.min(maxHeight, top + contentHeight + 13))
    updateScroll(offset)
    if currentTab == "mine" then PL.MarkReleaseVisible() end
end

function UI.IsMineVisible()
    return frame and frame:IsVisible() and currentTab == "mine"
end

function UI.Refresh()
    render()
end

function UI.Resize()
    if not frame then return end
    local screenW, screenH = UIParent:GetSize()
    local scale = math.min(PL.settings.scale, (screenW - 20) / 410, (screenH - 20) / 340)
    local width = math.min(520, math.floor((screenW - 20) / scale))
    maxHeight = math.min(580, math.floor((screenH - 20) / scale))
    frame:SetScale(scale)
    frame:SetWidth(width)
    frame:ClearAllPoints()
    frame:SetPoint("CENTER", UIParent, "CENTER", (PL.settings.x or 0) / scale, (PL.settings.y or 0) / scale)
    scrollWidth = width - 39
    local tabWidth = (width - 38) / #tabs
    for index, tab in ipairs(tabButtons) do
        tab:SetSize(tabWidth, 30)
        tab:ClearAllPoints()
        tab:SetPoint("TOPLEFT", 13 + (index - 1) * (tabWidth + 6), -65)
    end
    search:SetWidth(width - 180)
    filter:SetWidth(148)
    render()
end

local function layoutMini()
    local radians = math.rad(PL.settings.angle or 222)
    local radius = Minimap:GetWidth() / 2 + 3
    mini:ClearAllPoints()
    mini:SetPoint("CENTER", Minimap, "CENTER", math.cos(radians) * radius, math.sin(radians) * radius)
end

function UI.UpdateMinimap()
    if mini then mini:SetShown(PL.settings.minimap); layoutMini() end
end

function UI.Initialize()
    if not Minimap then return end
    mini = CreateFrame("Button", "PatchLensForeverMinimapButton", Minimap)
    mini:SetSize(30, 30)
    mini:SetFrameStrata("MEDIUM")
    mini:SetFrameLevel(Minimap:GetFrameLevel() + 8)
    local icon = mini:CreateTexture(nil, "BACKGROUND")
    icon:SetTexture(ICON)
    icon:SetSize(18, 18)
    icon:SetPoint("CENTER", 0, 0)
    icon:SetTexCoord(.07, .93, .07, .93)
    local ring = mini:CreateTexture(nil, "OVERLAY")
    ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    ring:SetSize(51, 51)
    ring:SetPoint("TOPLEFT", 0, 0)
    mini:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    mini:RegisterForDrag("LeftButton")
    mini:SetScript("OnClick", function() UI.Toggle() end)
    mini:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", function()
            local cx, cy = Minimap:GetCenter()
            local x, y = GetCursorPosition()
            local scale = Minimap:GetEffectiveScale()
            PL.settings.angle = math.deg(math.atan2(y / scale - cy, x / scale - cx))
            layoutMini()
        end)
    end)
    mini:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    mini:SetScript("OnHide", function(self) self:SetScript("OnUpdate", nil) end)
    mini:SetScript("OnEnter", function(self)
        if InCombatLockdown() then return end
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine(T("addon"))
        GameTooltip:AddLine(T("minimapHint"), unpack(color.muted))
        GameTooltip:Show()
    end)
    mini:SetScript("OnLeave", function() GameTooltip:Hide() end)
    UI.UpdateMinimap()
end

local function createWindow()
    frame = CreateFrame("Frame", "PatchLensForeverWindow", UIParent)
    frame:SetFrameStrata("DIALOG")
    frame:SetMovable(true)
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    frame:SetHeight(160)
    frame:Hide()
    panel(frame, color.slate, color.bronze)
    tinsert(UISpecialFrames, "PatchLensForeverWindow")

    local drag = CreateFrame("Frame", nil, frame)
    drag:SetPoint("TOPLEFT", 1, -1)
    drag:SetPoint("TOPRIGHT", -1, -1)
    drag:SetHeight(55)
    panel(drag, color.header)
    drag:EnableMouse(true)
    drag:RegisterForDrag("LeftButton")
    drag:SetScript("OnDragStart", function() frame:StartMoving() end)
    drag:SetScript("OnDragStop", function()
        frame:StopMovingOrSizing()
        local x, y = frame:GetCenter()
        local parentX, parentY = UIParent:GetCenter()
        local scale = frame:GetScale()
        PL.settings.x, PL.settings.y = x * scale - parentX, y * scale - parentY
    end)
    local icon = drag:CreateTexture(nil, "ARTWORK")
    icon:SetTexture(ICON)
    icon:SetPoint("TOPLEFT", 13, -13)
    icon:SetSize(29, 29)
    local close = CreateFrame("Button", nil, drag)
    close:SetSize(24, 24)
    close:SetPoint("TOPRIGHT", -6, -6)
    controlFace(close, 22)
    stroke(close, -3.5, -3.5, 3.5, 3.5)
    stroke(close, -3.5, 3.5, 3.5, -3.5)
    close:SetScript("OnClick", function() frame:Hide() end)
    heading = label(drag, "GameFontNormalLarge", color.gold)
    heading:SetPoint("TOPLEFT", 52, -10)
    heading:SetPoint("TOPRIGHT", -34, -10)
    metadata = label(drag, "GameFontHighlightSmall", color.muted)
    metadata:SetPoint("TOPLEFT", 52, -33)
    metadata:SetPoint("TOPRIGHT", -21, -33)
    metadata:SetMaxLines(2)

    for index, key in ipairs(tabs) do
        local tab = key
        tabButtons[index] = button(frame, function() selectTab(tab) end)
    end
    search = CreateFrame("EditBox", nil, frame)
    search:SetPoint("TOPLEFT", 13, -105)
    search:SetHeight(28)
    search:SetFontObject(GameFontHighlight)
    search:SetTextInsets(8, 8, 0, 0)
    search:SetAutoFocus(false)
    search:SetMaxLetters(80)
    panel(search, color.header, color.bronze)
    search.hint = label(search, "GameFontHighlightSmall", color.muted)
    search.hint:SetPoint("LEFT", 8, 0)
    search.hint:SetPoint("RIGHT", -8, 0)
    search.hint:SetMaxLines(1)
    search:SetScript("OnEditFocusGained", function() search.hint:Hide() end)
    search:SetScript("OnEditFocusLost", function() search.hint:SetShown(currentQuery == "") end)
    search:SetScript("OnEscapePressed", function(self) self:SetText(""); self:ClearFocus() end)
    search:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    search:SetScript("OnTextChanged", function(self)
        currentQuery = self:GetText():match("^%s*(.-)%s*$")
        render(true)
    end)
    filter = button(frame, function() filterOpen = not filterOpen; render(true) end)
    filter:SetPoint("TOPRIGHT", -13, -105)
    filter:SetHeight(28)

    scroll = CreateFrame("ScrollFrame", nil, frame)
    scroll:SetPoint("TOPLEFT", 13, -106)
    scroll:SetPoint("BOTTOMRIGHT", -26, 13)
    scroll:SetClipsChildren(true)
    content = CreateFrame("Frame", nil, scroll)
    scroll:SetScrollChild(content)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(self, delta)
        updateScroll(self:GetVerticalScroll() - delta * 54)
    end)
    scrollbar = CreateFrame("Slider", nil, frame)
    scrollbar:SetOrientation("VERTICAL")
    scrollbar:SetPoint("TOPLEFT", scroll, "TOPRIGHT", 3, 0)
    scrollbar:SetPoint("BOTTOMLEFT", scroll, "BOTTOMRIGHT", 3, 0)
    scrollbar:SetWidth(9)
    scrollbar:EnableMouse(true)
    panel(scrollbar, color.header)
    scrollbar:SetThumbTexture("Interface\\Buttons\\UI-ScrollBar-Knob")
    local thumb = scrollbar:GetThumbTexture()
    if thumb then thumb:SetSize(9, 28); thumb:SetVertexColor(unpack(color.gold)) end
    scrollbar:SetScript("OnValueChanged", function(_, value)
        if not adjusting then scroll:SetVerticalScroll(value) end
    end)

    frame:SetScript("OnShow", function() render(true) end)
    frame:SetScript("OnHide", function()
        search:ClearFocus()
        for _, row in ipairs(rowPool) do if row.source then row.source:ClearFocus() end end
    end)
    UI.Resize()
end

function UI.ShowMine()
    if InCombatLockdown() then return end
    if not frame then createWindow() end
    selectTab("mine")
    if not frame:IsShown() then frame:Show() end
end

function UI.Toggle()
    if frame and frame:IsShown() then frame:Hide(); return end
    UI.ShowMine()
end
