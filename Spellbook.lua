local _, PL = ...
local T = PL.Text
local Book = {}
PL.Spellbook = Book

local selectedRelease, focus, focusTimer, hookedBook, hookedFlyout
local marks, hookedTooltips = {}, {}

local function number(value)
    if issecretvalue and issecretvalue(value) then return nil end
    return type(value) == "number" and value > 0 and value or nil
end

function Book.ReleaseID()
    return selectedRelease or (PL.view and (PL.view.notes or PL.view.release).id)
end

local function playerSpell(info)
    return info and info.itemType == Enum.SpellBookItemType.Spell and not info.isOffSpec
end

local function matchesID(ids, spellID, baseID)
    for _, id in ipairs(ids or {}) do
        if id == spellID or id == baseID then return true end
    end
    return false
end

local function forSpell(spellID, baseID, action)
    if not (spellID or baseID) or not PL.view then return false end
    local release = Book.ReleaseID()
    local _, class = UnitClass("player")
    local matched = false
    for _, fix in ipairs(PL.hotfixes) do
        if fix.release == release and fix.class == class
            and PL.Model.MeetsRequirements(PL.view.snapshot, fix) then
            local talent = fix.definitionIDs and PL.Model.Match(PL.view.snapshot, fix)
            if matchesID(fix.spellIDs, spellID, baseID)
                or matchesID(fix.talentSpellIDs, spellID, baseID)
                or (talent and talent.spellID and (talent.spellID == spellID or talent.spellID == baseID)) then
                if not action then return true end
                matched = true
                action(fix)
            end
        end
    end
    return matched
end

local function itemIDs(item)
    local info = item.spellBookItemInfo
    if item.spellBank == Enum.SpellBookSpellBank.Player and not (item.isUnlearned or item.isOffSpec)
        and playerSpell(info) then
        return number(info.spellID), number(info.actionID)
    end
end

local function flyoutIDs(button)
    if SpellFlyout and SpellFlyout:IsVisible() and SpellFlyout.isActionBar == false
        and button.isActionBar == false and not button.offSpec then
        local id = number(button.spellID)
        local override = id and C_SpellBook.FindSpellOverrideByID and C_SpellBook.FindSpellOverrideByID(id)
        return number(override), id
    end
end

local tones = { buff = { .56, .87, .60 }, nerf = { .99, .61, .57 }, changed = { .94, .94, .92 } }

local function appendTooltip(owner, spellID, baseID)
    if not GameTooltip or GameTooltip:GetOwner() ~= owner or not owner:IsVisible()
        or InCombatLockdown() then return end
    local shown = forSpell(spellID, baseID, function(fix)
        local date = PL.ShortDate(fix.date, true)
        GameTooltip:AddLine(date and T("addon") .. " / " .. date or T("addon"), .95, .82, .60, true)
        local value = PL.HotfixValues(fix) or PL.HotfixSummary(fix)
        local tone = tones[fix.kind] or tones.changed
        GameTooltip:AddLine(value, tone[1], tone[2], tone[3], true)
    end)
    if shown then GameTooltip:Show() end
end

local function showMark(button, visible)
    local mark = marks[button]
    if not mark and visible then
        -- Addon-owned art on the icon. It receives no clicks and replaces no Blizzard art.
        local border = button:CreateTexture(nil, "OVERLAY", 6)
        border:SetPoint("TOPRIGHT", button, "TOPRIGHT", -1, -1)
        border:SetSize(8, 8)
        border:SetColorTexture(.08, .07, .06, 1)
        local dot = button:CreateTexture(nil, "OVERLAY", 7)
        dot:SetPoint("CENTER", border)
        dot:SetSize(6, 6)
        dot:SetColorTexture(.94, .72, .34, 1)
        mark = { border, dot }
        marks[button] = mark
    end
    if mark then
        mark[1]:SetShown(visible)
        mark[2]:SetShown(visible)
    end
end

local function clearFocus()
    if focusTimer then focusTimer:Cancel(); focusTimer = nil end
    if focus then focus:Hide() end
end

local function refreshAndClearFocus()
    clearFocus()
    Book.Refresh()
end

function Book.Refresh()
    for button in pairs(marks) do showMark(button, false) end
    if InCombatLockdown() then clearFocus(); return end
    local book = PlayerSpellsFrame and PlayerSpellsFrame.SpellBookFrame
    if not book then return end
    if hookedBook ~= book and hooksecurefunc and book.UpdateDisplayedSpells then
        hookedBook = book
        hooksecurefunc(book, "UpdateDisplayedSpells", Book.Refresh)
    end
    if SpellFlyout and hookedFlyout ~= SpellFlyout and hooksecurefunc and SpellFlyout.Toggle then
        hookedFlyout = SpellFlyout
        hooksecurefunc(SpellFlyout, "Toggle", refreshAndClearFocus)
        SpellFlyout:HookScript("OnHide", refreshAndClearFocus)
    end
    if not book:IsVisible() or not book.ForEachDisplayedSpell then return end
    book:ForEachDisplayedSpell(function(item)
        local button = item.Button
        if not button then return end
        if not hookedTooltips[item] and hooksecurefunc and item.ShowSpellBookTooltip then
            hookedTooltips[item] = true
            hooksecurefunc(item, "ShowSpellBookTooltip", function(self)
                if not self.inClickBindMode then appendTooltip(self.Button, itemIDs(self)) end
            end)
        end
        showMark(button, forSpell(itemIDs(item)))
    end)
    if SpellFlyout and SpellFlyout:IsVisible() and SpellFlyout.isActionBar == false then
        for _, button in ipairs(SpellFlyout.buttons or {}) do
            if not hookedTooltips[button] and hooksecurefunc and button.SetTooltip then
                hookedTooltips[button] = true
                hooksecurefunc(button, "SetTooltip", function(self) appendTooltip(self, flyoutIDs(self)) end)
            end
            showMark(button, forSpell(flyoutIDs(button)))
        end
    end
end

function Book.Initialize()
    if EventRegistry then
        EventRegistry:RegisterCallback("PlayerSpellsFrame.SpellBookFrame.Show", Book.Refresh, Book)
        EventRegistry:RegisterCallback("PlayerSpellsFrame.SpellBookFrame.Hide", refreshAndClearFocus, Book)
        EventRegistry:RegisterCallback("PlayerSpellsFrame.SpellBookFrame.DisplayedSpellsChanged", refreshAndClearFocus, Book)
        EventRegistry:RegisterCallback("PlayerSpellsFrame.TabSet", clearFocus, Book)
        EventRegistry:RegisterCallback("PlayerSpellsFrame.CloseFrame", refreshAndClearFocus, Book)
    end
    Book.Refresh()
end

function Book.SelectRelease(releaseID)
    clearFocus()
    selectedRelease = releaseID
    Book.Refresh()
end

local function spellSlot(spellID)
    if not C_SpellBook.FindSpellBookSlotForSpell then return nil end
    local slot, bank = C_SpellBook.FindSpellBookSlotForSpell(spellID, false, true, false, false)
    if not number(slot) or bank ~= Enum.SpellBookSpellBank.Player then return nil end
    local info = C_SpellBook.GetSpellBookItemInfo(slot, bank)
    if playerSpell(info) and (info.spellID == spellID or info.actionID == spellID) then
        return true
    elseif info and not info.isOffSpec and info.itemType == Enum.SpellBookItemType.Flyout and C_Flyout then
        local flyout = C_Flyout.GetFlyoutInfo(info.actionID)
        if flyout and flyout.isKnown then
            for index = 1, flyout.numSlots do
                local child = C_Flyout.GetFlyoutSlotInfo(info.actionID, index)
                if child and child.isKnown and (child.spellID == spellID or child.overrideSpellID == spellID) then
                    return true
                end
            end
        end
    end
end

function Book.CardTarget(fix, match)
    if not match or not PlayerSpellsUtil then return nil end
    if match.scope == "era" and match.nodeID and PlayerSpellsUtil.OpenToClassTalentsTab then
        return { kind = "talent", nodeID = match.nodeID, entryID = match.entryID }
    elseif not match.scope and PlayerSpellsUtil.OpenToSpellBookTab then
        return { kind = "spell", spellID = match.spellID, baseID = match.baseID, ids = fix.spellIDs }
    end
end

local function goToSpell(book, spellID)
    local item, container = book:GoToSpell(spellID, true, false)
    if container then
        local flyout = SpellFlyout
        if not flyout or not flyout.IsAttachedToButton or not container.ToggleFlyout then return nil end
        if not flyout:IsVisible() or not flyout:IsAttachedToButton(container.Button) then container:ToggleFlyout() end
        if not flyout:IsAttachedToButton(container.Button) then return nil end
        for _, button in ipairs(flyout.buttons or {}) do
            local id, base = flyoutIDs(button)
            if (id == spellID or base == spellID) and button:IsVisible() then return button end
        end
    elseif item then
        local id, base = itemIDs(item)
        if id == spellID or base == spellID then return item.Button end
    end
end

local function findBookButton(target)
    if not C_SpellBook then return nil end
    local ids, added = {}, {}
    local function include(id)
        if id and not added[id] and spellSlot(id) then
            ids[#ids + 1], added[id] = id, true
        end
    end
    include(target.spellID)
    include(target.baseID)
    -- If the first rank is filtered in the native book, try the other exact IDs.
    for _, id in ipairs(target.ids or {}) do include(id) end
    if #ids == 0 then return nil end
    PlayerSpellsUtil.OpenToSpellBookTab()
    local book = PlayerSpellsFrame and PlayerSpellsFrame.SpellBookFrame
    if not book or not book:IsVisible() or not book.GoToSpell then return nil end
    for _, spellID in ipairs(ids) do
        local button = goToSpell(book, spellID)
        if button and button:IsVisible() then return button end
    end
end

local function inside(button, pane)
    local x, y = button:GetCenter()
    local left, bottom, width, height = pane:GetRect()
    if not (x and y and left and bottom and width and height) then return false end
    local scale = button:GetEffectiveScale() / pane:GetEffectiveScale()
    x, y = x * scale, y * scale
    return x >= left and x <= left + width and y >= bottom and y <= bottom + height
end

local function findTalentButton(target)
    PlayerSpellsUtil.OpenToClassTalentsTab()
    local talents = PlayerSpellsFrame and PlayerSpellsFrame.TalentsFrame
    if not talents or not talents:IsVisible() or not talents.GetTalentButtonByNodeID
        or not talents.GetConfigID or not C_Traits or (talents.IsInspecting and talents:IsInspecting()) then return nil end
    local config = talents:GetConfigID()
    local spec = C_SpecializationInfo
    local group = spec and spec.GetActiveSpecGroup and spec.GetActiveSpecGroup()
    local active = group and spec.GetCombatConfigIDForSpecGroup and spec.GetCombatConfigIDForSpecGroup(group)
    if not config or config ~= active then return nil end
    local node = C_Traits.GetNodeInfo(config, target.nodeID)
    if not node or not node.activeEntry or node.activeEntry.entryID ~= target.entryID
        or not number(node.activeEntry.rank) then return nil end
    local button = talents:GetTalentButtonByNodeID(target.nodeID)
    if button and button:IsVisible() and inside(button, talents) then return button end
end

local function showFocus(button)
    clearFocus()
    if not focus then
        focus = CreateFrame("Frame", nil, UIParent)
        focus:SetFrameStrata("TOOLTIP")
        focus:EnableMouse(false)
        for _, edge in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
            local line = focus:CreateTexture(nil, "ARTWORK")
            line:SetColorTexture(.95, .75, .43, 1)
            if edge == "TOP" or edge == "BOTTOM" then
                line:SetPoint(edge .. "LEFT"); line:SetPoint(edge .. "RIGHT"); line:SetHeight(2)
            else
                line:SetPoint("TOP" .. edge); line:SetPoint("BOTTOM" .. edge); line:SetWidth(2)
            end
        end
    end
    focus:ClearAllPoints()
    focus:SetPoint("TOPLEFT", button, "TOPLEFT", -3, 3)
    focus:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", 3, -3)
    focus:Show()
    focusTimer = C_Timer.NewTimer(2, clearFocus)
end

function Book.OpenTarget(target, releaseID)
    if InCombatLockdown() then return false end
    local ok, button = pcall(target.kind == "spell" and findBookButton or findTalentButton, target)
    if not ok or not button or not button:IsVisible() then return false end
    Book.SelectRelease(releaseID)
    showFocus(button)
    return true
end
