local _, PL = ...
local Journal = {}
PL.Journal = Journal

local bars = { "MainActionBar", "MainMenuBar", "MultiBarBottomLeft", "MultiBarBottomRight",
    "MultiBarRight", "MultiBarLeft", "MultiBar5", "MultiBar6", "MultiBar7" }
local marks, hooked, timer = {}, {}, nil
local colors = { buff = { .46, .95, .53 }, nerf = { 1, .34, .29 }, changed = { 1, .78, .32 } }

local function actionSpell(button)
    if InCombatLockdown() or not GetActionInfo or not button:IsVisible() then return end
    local slot = button.action
    if issecretvalue and issecretvalue(slot) then return end
    if type(slot) ~= "number" or slot <= 0 then return end
    local kind, id = GetActionInfo(slot)
    if issecretvalue and (issecretvalue(kind) or issecretvalue(id)) then return end
    if kind == "spell" and type(id) == "number" and id > 0 then return id end
end

local function tooltip(button)
    if not PL.settings.barMarks or InCombatLockdown() or not GameTooltip or GameTooltip:GetOwner() ~= button then return end
    local changes = PL.view.barChanges[actionSpell(button)]
    if not changes then return end
    for _, fix in ipairs(changes) do
        local tint = colors[fix.kind] or colors.changed
        GameTooltip:AddLine(PL.Text(fix.kind) .. " / " .. PL.ShortDate(fix.date, true), unpack(tint))
        local description = PL.HotfixSummary(fix)
        local value = PL.HotfixValues(fix)
        GameTooltip:AddLine(value and description .. "  " .. value or description, .93, .93, .92, true)
    end
    GameTooltip:Show()
end

function Journal.HideMarks()
    for _, mark in pairs(marks) do
        mark.edge:Hide()
        mark.dot:Hide()
    end
end

local function markButton(button, changes)
    local mark = marks[button]
    if not mark then
        local edge = button:CreateTexture(nil, "OVERLAY", nil, 6)
        edge:SetPoint("TOPLEFT", button, "TOPLEFT", 2, -2)
        edge:SetSize(10, 10)
        edge:SetColorTexture(.06, .05, .04, 1)
        local dot = button:CreateTexture(nil, "OVERLAY", nil, 7)
        dot:SetPoint("CENTER", edge)
        dot:SetSize(6, 6)
        mark = { edge = edge, dot = dot }
        marks[button] = mark
    end
    local kind = changes[1].kind
    for _, fix in ipairs(changes) do
        if fix.kind ~= kind then kind = "changed" end
    end
    mark.dot:SetColorTexture(unpack(colors[kind] or colors.changed))
    mark.edge:Show()
    mark.dot:Show()
    if not hooked[button] and hooksecurefunc and button.SetTooltip then
        hooksecurefunc(button, "SetTooltip", tooltip)
        hooked[button] = true
    end
end

local function visitButtons(callback)
    local seen = {}
    for _, name in ipairs(bars) do
        local bar = _G[name]
        local prefix = (name == "MainActionBar" or name == "MainMenuBar") and "ActionButton" or name .. "Button"
        for index = 1, 12 do
            local button = (bar and bar.actionButtons and bar.actionButtons[index]) or _G[prefix .. index]
            if button and not seen[button] then
                seen[button] = true
                local spell = actionSpell(button)
                if spell then callback(button, spell) end
            end
        end
    end
end

local function indexSpell(view, id, fix)
    if not id then return end
    local list = view.barChanges[id] or {}
    if list[#list] ~= fix then list[#list + 1] = fix end
    view.barChanges[id] = list
end

function Journal.Refresh(view)
    Journal.HideMarks()
    view.barChanges, view.unreadCount = {}, 0
    if not InCombatLockdown() then view.onBar = {} end
    for _, fix in ipairs(PL.hotfixes) do
        if view.character.unread[fix.id] then
            view.unreadCount = view.unreadCount + 1
            local match = PL.Model.Match(view.snapshot, fix)
            if match then
                indexSpell(view, match.spellID, fix)
                indexSpell(view, match.baseID, fix)
                for _, id in ipairs(fix.spellIDs or {}) do indexSpell(view, id, fix) end
            end
        end
    end
    if not InCombatLockdown() then
        visitButtons(function(button, spell)
            view.onBar[spell] = true
            local changes = view.barChanges[spell]
            if PL.settings.barMarks and changes then markButton(button, changes) end
        end)
    end
    PL.UI.UpdateUnread()
end

function Journal.ScheduleBars()
    if timer or not PL.view or not PL.view.ready or InCombatLockdown() then return end
    timer = C_Timer.NewTimer(.1, function()
        timer = nil
        if InCombatLockdown() then return end
        Journal.Refresh(PL.view)
        PL.UI.Refresh()
    end)
end

function Journal.Update(view)
    local char = view.character
    for _, fix in ipairs(PL.hotfixes) do
        if view.releaseOrder[fix.release] and not char.readFixes[fix.id]
            and #view.pendingReleases > 0 and not char.viewedReleases[fix.release]
            and PL.Model.Applies(view.snapshot, fix) then
            char.unread[fix.id] = true
        end
    end
    Journal.Refresh(view)
end

function Journal.Record(view)
    local saved = view.character.releaseMatches
    for _, release in ipairs(view.pendingReleases) do saved[release.id] = {} end
    for _, fix in ipairs(PL.hotfixes) do
        if view.releaseOrder[fix.release] and PL.Model.Applies(view.snapshot, fix) then
            saved[fix.release][fix.id] = true
        end
    end
end

function Journal.Read(view, changes)
    for _, fix in ipairs(changes) do
        if view.character.unread[fix.id] then
            view.character.unread[fix.id] = nil
            view.character.readFixes[fix.id] = true
        end
    end
    Journal.Refresh(view)
end

function Journal.TabCounts(view)
    local counts = { mine = 0, favorites = 0, history = 0, hotfixes = 0 }
    for _, fix in ipairs(PL.hotfixes) do
        if view.character.unread[fix.id] then
            counts.history = counts.history + 1
            counts.hotfixes = counts.hotfixes + 1
            if view.releaseOrder[fix.release] and PL.Model.Applies(view.snapshot, fix) then
                counts.mine = counts.mine + 1
            end
            if PL.Model.IsFavorite(view.favorites, view.favoriteSubjects[fix]) then
                counts.favorites = counts.favorites + 1
            end
        end
    end
    return counts
end

function Journal.Impact(entries)
    local counts = { buff = 0, nerf = 0, changed = 0 }
    for _, entry in ipairs(entries) do
        local kind = entry.history and "changed" or entry.fix.kind
        counts[kind] = counts[kind] + 1
    end
    return counts
end

function Journal.Priority(view, match, fix)
    if not match then return end
    if match.entryID then return 1, "impactTalent" end
    if fix.talentSpellIDs or fix.definitionIDs then
        local talentsOnly = { class = view.snapshot.class, spells = {}, talents = view.snapshot.talents }
        if PL.Model.Match(talentsOnly, fix) then return 1, "impactTalent" end
    end
    local slots = view.onBar or {}
    if slots[match.spellID] or slots[match.baseID] then return 2, "impactBar" end
    for _, id in ipairs(fix.spellIDs or {}) do
        if slots[id] then return 2, "impactBar" end
    end
    return 3, "impactLearned"
end
