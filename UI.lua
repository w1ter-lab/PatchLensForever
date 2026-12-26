local _, PL = ...
local T, Model, Book, Plan, shortDate = PL.Text, PL.Model, PL.Spellbook, PL.BuildPlan, PL.ShortDate
local UI = {}
PL.UI = UI

local ICON = "Interface\\Icons\\INV_Misc_Spyglass_03"
local FAVORITE_TEXTURE = "Interface\\AddOns\\PatchLensForever\\Media\\FavoriteStar"
local FAVORITE_SIZE, FAVORITE_RIGHT, FAVORITE_TOP = 28, 9, 7
local FAVORITE_TEXT_INSET = FAVORITE_RIGHT + FAVORITE_SIZE + 5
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
local tabs, filters = { "mine", "hotfixes", "favorites", "history", "settings" }, { "all", "buff", "nerf", "changed" }
local Journal = PL.Journal
local historyRelease, unreadOnly
local classFilter, classOpen, selectedClass, markList, listedUnread
local scales = { .75, .9, 1, 1.15, 1.3 }
local frame, mini, scroll, content, scrollbar, search, filter, heading, metadata
local tabButtons, rowPool = {}, {}
local currentTab, currentFilter, currentQuery = "mine", "all", ""
local filterOpen, languagesOpen, adjusting, expanded, failedJump
local rowsUsed, cursor, scrollWidth, maxHeight = 0, 0, 478, 590
local render, selectTab
local buildRelease, buildEditorOpen, buildText, buildStatus, buildErrorID, buildGoal, goalsOpen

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
    if widget.underline then widget.underline:SetShown(active) end
end

local function favoriteControl(row, subject)
    if not subject then return end
    local star = row.star
    if not star then
        star = CreateFrame("Button", nil, row)
        row.star = star
        star:SetSize(FAVORITE_SIZE, FAVORITE_SIZE)
        star:SetPoint("TOPRIGHT", -FAVORITE_RIGHT, -FAVORITE_TOP)
        star.icon = star:CreateTexture(nil, "ARTWORK")
        star.icon:SetSize(22, 22)
        star.icon:SetPoint("CENTER")
        star.icon:SetTexture(FAVORITE_TEXTURE)
        star.glow = star:CreateTexture(nil, "HIGHLIGHT")
        star.glow:SetAllPoints(star.icon)
        star.glow:SetTexture(FAVORITE_TEXTURE)
        star.glow:SetVertexColor(.95, .82, .60)
        star.glow:SetAlpha(.28)
        star:SetHighlightTexture(star.glow, "ADD")
        star:SetScript("OnClick", function(self)
            if not InCombatLockdown() then
                Model.ToggleFavorite(PL.view.favorites, self.subject)
                render()
            end
        end)
    end
    local active = Model.IsFavorite(PL.view.favorites, subject)
    star.subject = subject
    -- Both states use the same silhouette and differ by fill as well as color.
    local left = active and .5 or 0
    star.icon:SetTexCoord(left, left + .5, 0, 1)
    star.glow:SetTexCoord(left, left + .5, 0, 1)
    star.icon:SetVertexColor(unpack(active and color.gold or color.muted))
    star:Show()
end

local function setIcon(texture, icon, kind)
    local fallback = categoryIcon[kind] or ICON
    if not icon or icon == 0 or texture:SetTexture(icon) == false then
        if texture:SetTexture(fallback) == false then texture:SetTexture(ICON) end
    end
end

local function hideSources(row, used)
    for index = (used or 0) + 1, #(row.sources or {}) do
        local box = row.sources[index]
        box:ClearFocus()
        box:Hide()
    end
end

local function sourceText(row, index, url, y)
    row.sources = row.sources or {}
    local box = row.sources[index]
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
        row.sources[index] = box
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

local function nextRow(keepBuildEditor)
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
    if row.jump then row.jump:Hide() end
    if row.star then row.star:Hide() end
    if row.impact then row.impact:Hide() end
    for _, control in ipairs(row.overview or {}) do control:Hide() end
    if row.accent then row.accent:Hide() end
    if row.buildAction then row.buildAction:Hide() end
    if row.buildEditor then
        if not keepBuildEditor then
            row.buildEditor.box:ClearFocus()
            row.buildEditor:Hide()
        end
    end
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
    hideSources(row)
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
    local unread = false
    for _, fix in ipairs(data.changes or {}) do
        if PL.view.character.unread[fix.id] then
            unread = true
            listedUnread[#listedUnread + 1] = fix
        end
    end
    if data.changes then
        row.accent = row.accent or row:CreateTexture(nil, "ARTWORK")
        row.accent:SetPoint("TOPLEFT", 0, -3)
        row.accent:SetPoint("BOTTOMLEFT", 0, 3)
        row.accent:SetWidth(unread and 3 or 1)
        row.accent:SetColorTexture(unpack(unread and color.gold or color.bronze))
        row.accent:Show()
    end
    row.icon:Show()
    setIcon(row.icon, data.icon, data.kind)
    local left, top = 56, 11
    local right = math.min(139, math.floor(scrollWidth * .30))
    local main = scrollWidth - left - right - 22
    row.title:Show()
    row.body:Show()
    row.badge:Show()
    row.badge:SetTextColor(unpack(tone))
    favoriteControl(row, data.favorite)
    local badgeWidth = right + 12 - (data.favorite and FAVORITE_TEXT_INSET or 12)
    local badgeHeight = placeText(row.badge, scrollWidth - right - 12, top, badgeWidth, T(data.kind))
    local bodyTop = top + placeText(row.title, left, top, main, data.title) + 4
    local bodyEnd = bodyTop + placeText(row.body, left, bodyTop, main, data.summary)
    if data.impact then
        row.impact = row.impact or label(row, "GameFontHighlightSmall", color.gold)
        row.impact:Show()
        bodyEnd = bodyEnd + 5
        bodyEnd = bodyEnd + placeText(row.impact, left, bodyEnd, main, T(data.impact))
    end
    local rightEnd = math.max(top + badgeHeight, data.favorite and FAVORITE_TOP + FAVORITE_SIZE or 0)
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
        local details = data.details()
        if failedJump == data.key then details = details .. "\n" .. T("jumpUnavailable") end
        height = height + placeText(row.details, 12, height, scrollWidth - 24, details) + 10
        if data.target then
            row.jump = row.jump or button(row, function(self)
                if Book.OpenTarget(self.target, self.release) then
                    frame:Hide()
                else
                    failedJump = expanded
                    if frame:IsShown() then render() else frame:Show() end
                end
            end)
            row.jump.target, row.jump.release = data.target, data.release
            row.jump:ClearAllPoints()
            row.jump:SetPoint("TOPLEFT", 12, -height)
            row.jump:SetSize(math.min(220, scrollWidth - 24), 28)
            buttonText(row.jump, T(data.target.kind == "spell" and "openSpell" or "openTalent"))
            row.jump:Show()
            height = height + 34
        end
        if data.checkBuild then
            row.buildAction = row.buildAction or button(row, function(self) selectTab("build", self.release) end)
            row.buildAction.release = data.release
            row.buildAction:ClearAllPoints()
            row.buildAction:SetPoint("TOPLEFT", 12, -height)
            row.buildAction:SetSize(scrollWidth - 24, 28)
            buttonText(row.buildAction, T("buildCheck"))
            row.buildAction:Show()
            height = height + 34
        end
        local sources = data.sources or (data.url and { data.url }) or {}
        for index, url in ipairs(sources) do
            sourceText(row, index, url, height)
            height = height + 30
        end
        hideSources(row, #sources)
    else
        hideSources(row)
    end
    endRow(row, height, nil, function()
        expanded = expanded ~= data.key and data.key or nil
        if expanded and unread then Journal.Read(PL.view, data.changes) end
        failedJump = nil
        render()
    end)
end

local function className(fix)
    if fix.class == "ALL" then return T("all") end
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
    local name = spellName(fix.displaySpellID) or spellName(matchedID) or (match and match.name) or spellName(id)
    if not name or name == "" then
        name = fix.titleKey and T(fix.titleKey) or T("englishText", fix.title)
    end
    local icon = C_Spell and ((fix.displaySpellID and C_Spell.GetSpellTexture(fix.displaySpellID))
        or (matchedID and C_Spell.GetSpellTexture(matchedID))
        or (id and C_Spell.GetSpellTexture(id))) or (match and match.icon)
    return name, icon, PL.HotfixSummary(fix)
end

local function officialCard(fix, match, showClass, name, icon, summary, favorite)
    local footer = shortDate(fix.date) .. " / Blizzard"
    if showClass then footer = footer .. " / " .. className(fix) end
    local _, impact = Journal.Priority(PL.view, match, fix)
    card({
        changes = { fix }, impact = not showClass and impact or nil,
        key = fix.id, title = name, icon = icon, kind = fix.kind, summary = summary,
        footer = footer, value = fix.after, url = fix.source,
        target = Book.CardTarget(fix, match), release = fix.release, favorite = favorite,
        checkBuild = match and currentTab ~= "build",
        details = function()
            local lines = {}
            if fix.npcNames then lines[#lines + 1] = T("englishText", fix.npcNames) end
            if fix.before then lines[#lines + 1] = T("field", T("before"), fix.before) end
            if fix.before and fix.after then lines[#lines + 1] = T("field", T("after"), fix.after) end
            lines[#lines + 1] = T("source")
            return table.concat(lines, "\n")
        end,
    })
end

local function dateRange(first, last, full)
    local start, finish = shortDate(first, full), shortDate(last, full)
    if start and finish and first ~= last then return start .. " - " .. finish end
    return finish or start
end

local function recapCard(entry, name, icon)
    local fix, history = entry.fix, entry.history
    local summary, value = T(fix.metric.parameter)
    if entry.before == entry.after then
        summary = summary .. "\n" .. T("valueReturned", entry.after)
    else
        value = entry.before .. " -> " .. entry.after
    end

    local sources, linked = {}, {}
    for _, step in ipairs(history) do
        if not linked[step.source] then
            sources[#sources + 1] = step.source
            linked[step.source] = true
        end
    end
    local _, impact = Journal.Priority(PL.view, entry.match, fix)
    card({
        changes = history, impact = impact,
        key = "recap:" .. fix.id, title = name, icon = icon, kind = "changed", summary = summary,
        footer = dateRange(history[1].date, fix.date) .. " / Blizzard", value = value, sources = sources,
        target = Book.CardTarget(fix, entry.match), release = fix.release,
        checkBuild = currentTab ~= "build",
        details = function()
            local lines = { T("recapHistory") }
            for _, step in ipairs(history) do
                lines[#lines + 1] = shortDate(step.date, true) .. " / " .. step.before .. " -> " .. step.after
                lines[#lines + 1] = PL.HotfixSummary(step)
            end
            lines[#lines + 1] = T("source")
            return table.concat(lines, "\n")
        end,
    })
end

local function changeValue(key, value)
    if key == "castTime" then return PL.CastDuration(value) end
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
            local key = "observed:" .. (item.entryID and "talent:" or "spell:") .. tostring(item.entryID or item.baseID)
            local reason = change.reason
            local field = change.fields and change.fields[1]
            local summary = field and T(field.key) or T(reason)
            if field and field.key == "castTime" then
                local before, after = PL.CastDuration(field.old), PL.CastDuration(field.new)
                if before and after then summary = T("castTransition", before, after) end
            elseif field and field.key == "description" then
                summary = T(reason)
            elseif field then
                local a, b = changeValue(field.key, field.old), changeValue(field.key, field.new)
                if a and b and #a + #b < 90 then
                    summary = summary .. "\n" .. T("field", T("before"), a)
                        .. "\n" .. T("field", T("after"), b)
                end
            end
            local icon = (item.spellID and C_Spell and C_Spell.GetSpellTexture(item.spellID)) or item.icon
            cards[#cards + 1] = {
                kind = "changed", title = name, key = key, icon = icon,
                summary = summary,
                footer = T("characterData") .. " / " .. view.release.client,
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

selectTab = function(tab, release)
    classOpen = false
    currentTab, filterOpen, languagesOpen, expanded, failedJump = tab, false, false, nil, nil
    if currentTab == "build" then
        -- A card outside the current journal can open its own historical release.
        local order = PL.view.releaseOrder
        buildRelease = release and not order[release] and release or nil
        buildGoal = PL.view.character.planGoal
        buildText, buildStatus, buildErrorID, buildEditorOpen, goalsOpen = nil, nil, nil, false, false
    end
    if search then search:ClearFocus() end
    render(true)
end

local function openHistory(unread)
    historyRelease, unreadOnly = nil, unread
    selectTab("history")
end

local function overview(view)
    local row = nextRow()
    hideSources(row)
    row.overview = row.overview or {}
    local count = view.unreadCount or 0
    local width = count > 0 and (scrollWidth - 6) / 2 or scrollWidth
    local function action(index, caption, handler, active)
        local control = row.overview[index] or button(row, function(self) self.callback() end)
        row.overview[index] = control
        control.callback = handler
        control:ClearAllPoints()
        control:SetPoint("TOPLEFT", (index - 1) * (width + 6), 0)
        control:SetSize(width, 35)
        buttonText(control, caption, active)
        control:Show()
    end
    action(1, T("buildCheck"), function() selectTab("build") end, true)
    if count > 0 then
        action(2, T("unreadCount", count), function() openHistory(true) end)
    end
    endRow(row, 35, color.slate)
end

local function resetFilters()
    currentFilter, currentQuery, selectedClass, classOpen, filterOpen = "all", "", nil, false, false
    search:SetText("")
    selectTab("hotfixes")
end

local function browseChanges()
    line(T("hotfixes"), resetFilters, true)
end

local function displayMine(view)
    if not view.ready then line(T("loading")); return end
    overview(view)
    if view.recap then line(T("sinceLastLogin"), nil, false, true) end
    local entries = Model.RecapEntries(view.snapshot, view.releaseOrder, view.favoriteSubjects)
    if #entries > 0 then
        local counts = Journal.Impact(entries)
        local parts = {}
        for _, kind in ipairs({ "buff", "nerf", "changed" }) do
            parts[#parts + 1] = T("field", T(kind), tostring(counts[kind]))
        end
        line(T("impactSummary", #entries) .. "\n" .. table.concat(parts, "  /  "), nil, false, true)
    end
    for index, entry in ipairs(entries) do
        entry.order = index
        entry.priority = Journal.Priority(view, entry.match, entry.fix)
    end
    table.sort(entries, function(a, b)
        if a.priority ~= b.priority then return a.priority < b.priority end
        return a.order < b.order
    end)
    for _, entry in ipairs(entries) do
        local name, icon, summary = hotfixText(entry.fix, entry.match)
        if entry.history then
            recapCard(entry, name, icon)
        else
            officialCard(entry.fix, entry.match, false, name, icon, summary)
        end
    end
    if #entries == 0 and not (view.observed and #view.observed > 0) then
        line(T("noRelevant"))
        browseChanges()
    end
    if view.observed and #view.observed > 0 then
        line(T("observed"), nil, false, true)
        line(T("previewHint"))
        observations(view)
    end
end

local function displayHistory(view)
    if not view.ready then line(T("loading")); return end
    local char = view.character
    line(unreadOnly and T("patchHistory") or T("unreadCount", view.unreadCount),
        function() openHistory(not unreadOnly) end, unreadOnly)
    if view.unreadCount > 0 then
        line(T("markAllRead"), function()
            Journal.Read(view, PL.hotfixes)
            openHistory(false)
        end)
    end
    local groups = {}
    for _, fix in ipairs(PL.hotfixes) do
        local saved = char.releaseMatches[fix.release]
        local match = Model.Match(view.snapshot, fix)
        local unread = char.unread[fix.id]
        if unread or expanded == fix.id or (not unreadOnly and ((saved and saved[fix.id]) or (not saved and match))) then
            local group = groups[fix.release] or {}
            group[#group + 1] = { fix = fix, match = match }
            groups[fix.release] = group
        end
    end
    local found = false
    for _, release in ipairs(PL.releases) do
        local id = release.id
        local group = groups[id]
        if group then
            found = true
            local selected = historyRelease == id
            local caption = shortDate(release.date, true) .. "  /  " .. #group
            if not char.releaseMatches[id] then caption = caption .. "  /  " .. T("currentBuild") end
            local function toggleRelease()
                historyRelease = not selected and id or nil
                expanded = nil
                render()
            end
            line(caption, not unreadOnly and toggleRelease or nil, selected, true)
            if selected or unreadOnly then
                for _, item in ipairs(group) do
                    local name, icon, summary = hotfixText(item.fix, item.match)
                    officialCard(item.fix, item.match, true, name, icon, summary)
                end
            end
        end
    end
    if not found then
        line(T(unreadOnly and "noUnread" or "noRelevant"))
        browseChanges()
    end
end

local goalLabels = { leveling = "buildLeveling", dungeons = "buildDungeons", raids = "buildRaids", pvp = "buildPVP" }

local function displayBuildEditor(plan)
    if not buildEditorOpen then return end
    local row = nextRow(true)
    hideSources(row)
    if not row.buildEditor then
        local editor = CreateFrame("ScrollFrame", nil, row)
        panel(editor, color.header, color.bronze)
        local box = CreateFrame("EditBox", nil, editor)
        box:SetMultiLine(true)
        box:SetAutoFocus(false)
        box:SetFontObject(GameFontHighlightSmall)
        box:SetTextInsets(7, 7, 5, 5)
        box:SetMaxLetters(Plan.maxText)
        box:SetHeight(100)
        box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
        box:SetScript("OnTextChanged", function(self, user)
            if user then buildText = self:GetText() end
        end)
        box:SetScript("OnCursorChanged", function(_, _, y, _, h)
            local offset, position = editor:GetVerticalScroll(), -y
            if position < offset then editor:SetVerticalScroll(position)
            elseif position + h > offset + editor:GetHeight() then
                editor:SetVerticalScroll(position + h - editor:GetHeight())
            end
        end)
        editor:SetScrollChild(box)
        editor:EnableMouseWheel(true)
        editor:SetScript("OnMouseWheel", function(self, delta)
            local offset = self:GetVerticalScroll() - delta * 24
            self:SetVerticalScroll(math.max(0, math.min(offset, self:GetVerticalScrollRange())))
        end)
        editor.box, row.buildEditor = box, editor
    end
    if buildText == nil then
        buildText = plan and Plan.Encode(plan) or "PLF1\nclass=" .. select(2, UnitClass("player"))
            .. "\ngoal=" .. buildGoal .. "\nranks="
    end
    local editor = row.buildEditor
    editor:SetPoint("TOPLEFT", 6, -5)
    editor:SetSize(scrollWidth - 12, 100)
    editor.box:SetWidth(scrollWidth - 12)
    if editor.box:GetText() ~= buildText then
        editor.box:SetText(buildText)
        editor.box:SetCursorPosition(0)
        editor:SetVerticalScroll(0)
    end
    editor:Show()
    endRow(row, 110)
end

local function storeBuildPlan(view, imported)
    local context = Plan.Read(view)
    local plan, err, id
    if not context then
        err = "buildTreeUnavailable"
    elseif imported then
        plan, err = Plan.Parse(buildText)
        if plan then
            local valid
            valid, err, id = Plan.Validate(plan, context)
            if not valid then plan = nil end
        end
    else
        plan = Plan.SaveCurrent(context, view.planRelease, buildGoal)
    end
    if plan then
        view.character.buildPlans[plan.goal] = plan
        view.character.planGoal = plan.goal
        buildGoal, buildText = plan.goal, Plan.Encode(plan)
    end
    buildStatus, buildErrorID = plan and "buildSaved" or err, id
    render()
end

local function displayBuild(view)
    line(T("buildBack"), function() selectTab("mine") end)
    line(T("buildAffected"), nil, false, true)
    if view.ready then
        local order = buildRelease and { [buildRelease] = 1 } or view.releaseOrder
        local affected = Model.RecapEntries(view.snapshot, order, view.favoriteSubjects)
        if #affected == 0 then line(T("buildUnaffected")) end
        for _, entry in ipairs(affected) do
            local name, icon, summary = hotfixText(entry.fix, entry.match)
            if entry.history then recapCard(entry, name, icon)
            else officialCard(entry.fix, entry.match, false, name, icon, summary) end
        end
    else
        line(T("loading"))
    end

    local plan, context = view.character.buildPlans[buildGoal], Plan.Read(view)
    line(T("field", T("buildGoal"), T(goalLabels[buildGoal])), function()
        goalsOpen = not goalsOpen
        render()
    end, true)
    if goalsOpen then
        for _, goal in ipairs(Plan.goals) do
            local option = goal
            line(T(goalLabels[option]), function()
                view.character.planGoal = option
                buildGoal, goalsOpen = option, false
                buildText, buildStatus, buildErrorID, buildEditorOpen = nil, nil, nil, false
                render()
            end, option == buildGoal)
        end
    end
    local valid, status, id, changes, refund
    line(T("buildDifferent"), nil, false, true)
    if not plan then
        line(T("buildNoPlan"))
    elseif not context then
        line(T("buildTreeUnavailable"))
    else
        valid, status, id = Plan.Validate(plan, context)
        changes, refund = Plan.Differences(plan, context)
        if #changes == 0 then line(T("buildMatches")) end
        for _, change in ipairs(changes) do
            line(Plan.Name(context, change.id) .. " / " .. change.current .. " -> " .. change.target)
        end
    end

    line(T("buildActions"), nil, false, true)
    if not plan then
        line(T("buildCreate"))
    elseif not context then
        line(T("buildTreeUnavailable"))
    else
        if not valid then
            line(T(status, id))
        elseif #changes == 0 then
            line(T("buildNoAction"))
        else
            if refund then line(T("buildRefund")) end
            if Plan.Compatibility(plan, view.planRelease) ~= "buildCompatible" then
                line(T("buildReview"))
            elseif not refund then
                local nextID, reason = Plan.Next(plan, context, view.planRelease)
                if nextID then
                    line(T("buildNext", Plan.Name(context, nextID), (context.current[nextID] or 0) + 1))
                else
                    line(T(reason))
                end
            end
        end
    end

    line(T("buildPlan"), nil, false, true)
    if plan then
        local compatibility = Plan.Compatibility(plan, view.planRelease)
        if compatibility == "buildCompatible" and not valid then compatibility = "buildUnverified" end
        line(T(compatibility, plan.client))
        local provenance = {}
        if plan.date then provenance[#provenance + 1] = shortDate(plan.date, true) or plan.date end
        if plan.source then
            local source = plan.source == "character" and T("buildLocalSource") or plan.source
            provenance[#provenance + 1] = T("field", T("buildSource"), source)
        end
        if #provenance > 0 then line(table.concat(provenance, " / ")) end
    end
    if context then
        line(T(plan and "buildReplaceCurrent" or "buildSaveCurrent"), function() storeBuildPlan(view, false) end)
    end
    line(T("buildEdit"), function()
        buildEditorOpen = not buildEditorOpen
        render()
    end, buildEditorOpen)
    displayBuildEditor(plan)
    if buildEditorOpen and context then line(T("buildImport"), function() storeBuildPlan(view, true) end) end
    if buildStatus then line(T(buildStatus, buildErrorID)) end
end

local function matches(fix, name, summary)
    if selectedClass and selectedClass ~= fix.class and fix.class ~= "ALL" then return false end
    if currentFilter ~= "all" and currentFilter ~= fix.kind then return false end
    if currentQuery == "" then return true end
    local needle = PL.Fold(currentQuery)
    local haystack = PL.Fold(table.concat({ name, fix.title, summary, className(fix), fix.id }, " "))
    return haystack:find(needle, 1, true) ~= nil
end

local function displayAll(view)
    if classOpen then
        local classes, seen = {}, {}
        for _, fix in ipairs(PL.hotfixes) do
            if fix.class ~= "ALL" and not seen[fix.class] then
                seen[fix.class] = true
                classes[#classes + 1] = fix
            end
        end
        table.sort(classes, function(a, b) return className(a) < className(b) end)
        local function choose(token)
            selectedClass, classOpen, expanded = token, false, nil
            render(true)
        end
        line(T("all"), function() choose(nil) end, not selectedClass)
        for _, item in ipairs(classes) do
            local token = item.class
            line(className(item), function() choose(token) end, selectedClass == token)
        end
    end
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
            group[#group + 1] = { fix = fix, match = match, name = name, icon = icon, summary = summary }
            total = total + 1
        end
    end
    for _, release in ipairs(PL.releases) do
        local group = selected[release.id]
        if group then
            local releaseID = release.id
            local active = releaseID == Book.ReleaseID()
            line(T(active and "markedRelease" or "markRelease", shortDate(release.date, true)), function()
                Book.SelectRelease(releaseID)
                render()
            end, active, true)
            for _, row in ipairs(group) do
                officialCard(row.fix, row.match, true, row.name, row.icon, row.summary, view.favoriteSubjects[row.fix])
            end
        end
    end
    if total == 0 then
        line(T("noResults"))
        line(T("resetFilters"), resetFilters, true)
    end
end

local function favoriteReference(title, hint, subject)
    local row = nextRow()
    hideSources(row)
    favoriteControl(row, subject)
    row.title:Show()
    row.footer:Show()
    local width = scrollWidth - 12 - FAVORITE_TEXT_INSET
    local y = 9 + placeText(row.title, 12, 9, width, title) + 3
    local height = y + placeText(row.footer, 12, y, width, hint) + 8
    endRow(row, math.max(40, height))
end

local function displayFavorites(view)
    local found, shown, seen = false, {}, {}
    local inMine = {}
    for _, fix in ipairs(PL.hotfixes) do
        local subject = view.favoriteSubjects[fix]
        if Model.IsFavorite(view.favorites, subject) then
            found = true
            local match = Model.Match(view.snapshot, fix)
            if view.ready and match and view.releaseOrder[fix.release] then
                if not seen[subject] then
                    inMine[#inMine + 1] = { fix = fix, match = match, subject = subject }
                    seen[subject] = true
                end
            else
                local name, icon, summary = hotfixText(fix, match)
                officialCard(fix, match, true, name, icon, summary, subject)
                shown[subject] = true
            end
        end
    end
    for _, item in ipairs(inMine) do
        if not shown[item.subject] then
            local name = hotfixText(item.fix, item.match)
            favoriteReference(name, T("favoriteInMine"), item.subject)
        end
    end
    local missing = {}
    for key, active in pairs(view.favorites) do
        if active and type(key) == "string" and not view.favoriteAliases[key] then
            missing[#missing + 1] = key
        end
    end
    table.sort(missing)
    for _, key in ipairs(missing) do
        found = true
        local id = key:match(":(%d+)$") or key
        local spellID = key:match("^spell:(%d+)$")
        local name = spellName(spellID and tonumber(spellID)) or T("favoriteID", id)
        favoriteReference(name, T("favoriteNoData"), { key = key, aliases = { [key] = true } })
    end
    if not found then
        line(T("favoritesEmpty"))
        browseChanges()
    end
end

local function displaySettings()
    line(T("barMarks"), function()
        PL.settings.barMarks = not PL.settings.barMarks
        Journal.Refresh(PL.view)
        render()
    end, false, false, "barMarks")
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
    hideSources(row)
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
    listedUnread = {}
    local view = PL.view
    heading:SetText(T(currentTab == "build" and "buildCheck" or "heading"))
    local release = shortDate((view.notes or view.release).date, true) or view.release.build
    if currentTab == "mine" and view.observed and #view.observed > 0 and not view.recap then
        release = view.release.client
    end
    if currentTab == "mine" and view.recap then
        local pending = view.pendingReleases
        if #pending > 1 and pending[#pending].date and pending[1].date then
            local a, b = pending[#pending].date, pending[1].date
            release = dateRange(a < b and a or b, a < b and b or a, true) or release
        end
    elseif currentTab == "build" and buildRelease then
        for _, item in ipairs(PL.releases) do
            if item.id == buildRelease then
                release = shortDate(item.date, true) or release
                break
            end
        end
    end
    local meta = { view.playerName }
    if view.className then meta[#meta + 1] = view.className end
    if release then meta[#meta + 1] = release end
    metadata:SetText(visibleText(table.concat(meta, " / ")))
    local counts = Journal.TabCounts(view)
    for index, key in ipairs(tabs) do
        local active = key == currentTab or (key == "mine" and currentTab == "build")
        buttonText(tabButtons[index], T(key), active)
        local badge = tabButtons[index].counter
        local count = counts[key] or 0
        badge.text:SetText(count > 99 and "99+" or tostring(count))
        badge:SetShown(count > 0)
    end
    local all = currentTab == "hotfixes"
    search:SetShown(all)
    filter:SetShown(all)
    classFilter:SetShown(all)
    buttonText(classFilter, selectedClass and className({ class = selectedClass }) or T("allClasses"),
        selectedClass or classOpen)
    search.hint:SetText(T("search"))
    search.hint:SetShown(currentQuery == "" and not search:HasFocus())
    buttonText(filter, T("field", T("filter"), T(currentFilter)), filterOpen)
    local top = all and 178 or 106
    scroll:SetPoint("TOPLEFT", 13, -top)

    if currentTab == "mine" then displayMine(view)
    elseif all then displayAll(view)
    elseif currentTab == "favorites" then displayFavorites(view)
    elseif currentTab == "history" then displayHistory(view)
    elseif currentTab == "build" then displayBuild(view)
    else displaySettings() end

    for index = rowsUsed + 1, #rowPool do
        local row = rowPool[index]
        hideSources(row)
        if row.buildEditor then row.buildEditor.box:ClearFocus(); row.buildEditor:Hide() end
        row:Hide()
    end
    local contentHeight = math.max(1, cursor - 6)
    content:SetSize(scrollWidth, contentHeight)
    local mark = #listedUnread > 0 and not filterOpen and not classOpen and currentTab ~= "build"
    markList:SetShown(mark)
    if mark then buttonText(markList, T("markList", #listedUnread), true) end
    local bottom = mark and 49 or 13
    scroll:SetPoint("BOTTOMRIGHT", -26, bottom)
    frame:SetHeight(math.min(maxHeight, top + contentHeight + bottom))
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
    local width = math.min(582, math.floor((screenW - 20) / scale))
    maxHeight = math.min(580, math.floor((screenH - 20) / scale))
    frame:SetScale(scale)
    frame:SetWidth(width)
    frame:ClearAllPoints()
    frame:SetPoint("CENTER", UIParent, "CENTER", (PL.settings.x or 0) / scale, (PL.settings.y or 0) / scale)
    scrollWidth = width - 39
    local tabWidth = (width - 26 - (#tabs - 1) * 6) / #tabs
    for index, tab in ipairs(tabButtons) do
        tab:SetSize(tabWidth, 30)
        tab:ClearAllPoints()
        tab:SetPoint("TOPLEFT", 13 + (index - 1) * (tabWidth + 6), -65)
    end
    search:SetWidth(width - 26)
    filter:SetWidth((width - 32) / 2)
    classFilter:SetWidth((width - 32) / 2)
    render()
end

local function layoutMini()
    local radians = math.rad(PL.settings.angle or 222)
    local radius = Minimap:GetWidth() / 2 + 3
    mini:ClearAllPoints()
    mini:SetPoint("CENTER", Minimap, "CENTER", math.cos(radians) * radius, math.sin(radians) * radius)
end

function UI.UpdateUnread()
    if not mini then return end
    local count = PL.view.unreadCount or 0
    local origin = PL.view.character.previewOrigin
    local preview = origin and not origin.seen and PL.view.observed and #PL.view.observed > 0
    mini.counter.text:SetText(count == 0 and preview and "?" or (count > 99 and "99+" or tostring(count)))
    mini.counter:SetShown(count > 0 or not not preview)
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
    mini.counter = CreateFrame("Frame", nil, mini)
    mini.counter:SetSize(25, 16)
    mini.counter:SetPoint("BOTTOMRIGHT", 7, -3)
    panel(mini.counter, color.slate, color.checkedBorder)
    mini.counter.text = label(mini.counter, "GameFontHighlightSmall", color.gold)
    mini.counter.text:SetAllPoints()
    mini.counter.text:SetJustifyH("CENTER")
    mini.counter.text:SetJustifyV("MIDDLE")
    UI.UpdateUnread()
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
        if (PL.view.unreadCount or 0) > 0 then GameTooltip:AddLine(T("unreadCount", PL.view.unreadCount)) end
        local previews = PL.view.observed
        if previews and #previews > 0 then
            GameTooltip:AddLine(T("field", T("observed"), #previews), unpack(color.gold))
        end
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
        tabButtons[index] = button(frame, function()
            if tab == "history" then openHistory(false) else selectTab(tab) end
        end)
        local underline = solid(tabButtons[index], "ARTWORK", color.gold)
        underline:SetPoint("BOTTOMLEFT", 1, 0)
        underline:SetPoint("BOTTOMRIGHT", -1, 0)
        underline:SetHeight(2)
        tabButtons[index].underline = underline
        local badge = CreateFrame("Frame", nil, tabButtons[index])
        badge:SetSize(28, 16)
        badge:SetPoint("TOPRIGHT", 1, 10)
        panel(badge, color.header, color.bronze)
        badge.text = label(badge, "GameFontHighlightSmall", color.gold)
        badge.text:SetAllPoints()
        badge.text:SetJustifyH("CENTER")
        tabButtons[index].counter = badge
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
    filter = button(frame, function() filterOpen, classOpen = not filterOpen, false; render(true) end)
    filter:SetPoint("TOPRIGHT", -13, -139)
    filter:SetHeight(28)
    classFilter = button(frame, function() classOpen, filterOpen = not classOpen, false; render(true) end)
    classFilter:SetPoint("TOPLEFT", 13, -139)
    classFilter:SetHeight(28)
    markList = button(frame, function()
        Journal.Read(PL.view, listedUnread)
        expanded = nil
        render()
    end)
    markList:SetPoint("BOTTOMLEFT", 13, 13)
    markList:SetPoint("BOTTOMRIGHT", -13, 13)
    markList:SetHeight(30)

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
        for _, row in ipairs(rowPool) do
            for _, box in ipairs(row.sources or {}) do box:ClearFocus() end
            if row.buildEditor then row.buildEditor.box:ClearFocus() end
        end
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
