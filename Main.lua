local addon, PL = ...
local Model, Capture = PL.Model, PL.Capture
local events = CreateFrame("Frame")
local character, timer, retries, queued, enteredWorld, captureStatus
local RETRIES = 5
local previousLogin, compared, waitingForName

function PL.MarkReleaseVisible()
    local view = PL.view
    if view.ready and view.observed and #view.observed > 0 and not InCombatLockdown()
        and PL.UI.IsMineVisible() and character.previewOrigin and not character.previewOrigin.seen then
        character.previewOrigin.seen = true
        PL.UI.UpdateUnread()
    end
    if not view.presented and #view.pendingReleases > 0 and view.ready
        and not InCombatLockdown() and PL.UI.IsMineVisible() then
        Model.RecordPresentation(character, view.pendingReleases)
        PL.Journal.Record(view)
        view.presented = true
    end
end

local function present()
    local view = PL.view
    PL.Preview.Refresh(view)
    PL.Journal.Update(view)
    PL.Spellbook.Refresh()
    if PL.settings.autoOpen and view.ready and not view.presented and #view.pendingReleases > 0 then
        PL.UI.ShowMine()
    else
        PL.UI.Refresh()
    end
end

local run
local function schedule(delay, startNew)
    if not enteredWorld or not character then return end
    if startNew then retries = 0 end
    if InCombatLockdown() then
        queued = true
        return
    end
    if timer then timer:Cancel() end
    timer = C_Timer.NewTimer(delay, run)
end

run = function()
    timer = nil
    if InCombatLockdown() then
        queued = true
        return
    end
    queued = nil
    local snapshot, status = Capture.Read()
    captureStatus = status
    if status == "staged" then
        PL.UI.Refresh()
        return
    end
    if status == "loading" or status == "partial" then
        retries = retries + 1
        if retries <= RETRIES then
            -- Wait for the comparison before consuming the build's one auto-open.
            -- After the bounded retries below, official notes can stand alone.
            schedule(0.7)
            return
        end
    end
    if snapshot and snapshot.eraReady and snapshot.legacyReady and status == "partial" then
        -- Keep the last complete baseline even if a tooltip never loads.
        PL.view.snapshot, PL.view.ready = snapshot, true
        present()
        return
    end
    if snapshot and snapshot.eraReady and not status then
        local saved = Model.Save(character, snapshot)
        PL.view.className = UnitClass("player")
        PL.view.snapshot, PL.view.ready = saved, true
        if not compared then
            PL.Preview.Capture(PL.view, previousLogin, saved)
            previousLogin, compared = nil, true
        end
        present()
    end
end

local function init()
    local name, realm = UnitFullName("player")
    if issecretvalue then
        if issecretvalue(name) then name = nil end
        if issecretvalue(realm) then realm = nil end
    end
    name = name or UnitName("player")
    if issecretvalue and issecretvalue(name) then name = nil end
    if not name then
        waitingForName = true
        return
    end
    waitingForName = nil
    local key = UnitGUID("player") or (name .. "-" .. (realm or GetNormalizedRealmName()))
    local version, build, buildDate = GetBuildInfo()
    local className = UnitClass("player")
    character = Model.Character(PL.db, key)
    character.buildPlans = character.buildPlans or {}
    local old = character.buildPlan
    if old and PL.BuildPlan.ValidGoal(old.goal) then
        character.buildPlans[old.goal] = old
        character.planGoal = old.goal
        character.buildPlan = nil
    end
    character.planGoal = character.planGoal or PL.BuildPlan.goals[1]
    character.releaseMatches = character.releaseMatches or {}
    character.unread = character.unread or {}
    character.readFixes = character.readFixes or {}
    local favoriteSubjects, favoriteAliases = Model.FavoriteSubjects(PL.hotfixes)
    local release = Model.CurrentRelease(version, build, buildDate)
    previousLogin, compared = character.history[character.latest], false
    local pending, latestNotes, recap = Model.LoginReleases(character, release)
    local releaseOrder = {}
    for index, item in ipairs(#pending > 0 and pending or { latestNotes }) do
        releaseOrder[item.id] = index
    end
    PL.view = {
        release = release, notes = latestNotes,
        planRelease = latestNotes.kind == "bulletin" and { id = latestNotes.id, client = release.client } or release, pendingReleases = pending, releaseOrder = releaseOrder, recap = recap,
        playerName = name, className = className, ready = false,
        favorites = character.favorites,
        character = character,
        favoriteSubjects = favoriteSubjects, favoriteAliases = favoriteAliases,
    }
    PL.UI.Initialize()
    PL.Spellbook.Initialize()
    if enteredWorld then schedule(0.8, true) end
end

events:SetScript("OnEvent", function(_, event, value, success)
    if event == "ADDON_LOADED" then
        if value ~= addon then return end
        events:UnregisterEvent(event)
        PatchLensForeverDB = Model.OpenDB(PatchLensForeverDB)
        PL.db, PL.settings = PatchLensForeverDB, PatchLensForeverDB.settings
        local settings = PL.settings
        if settings.minimap == nil then settings.minimap = true end
        if settings.barMarks == nil then settings.barMarks = true end
        settings.locale = settings.locale or "auto"
        settings.scale = settings.scale or 1
        SLASH_PATCHLENSFOREVER1 = "/patchlens"
        SlashCmdList.PATCHLENSFOREVER = function()
            if character then PL.UI.Toggle() end
        end
    elseif event == "PLAYER_LOGIN" then
        init()
    elseif event == "PLAYER_ENTERING_WORLD" then
        enteredWorld = true
        if waitingForName then init() else schedule(0.8, true) end
    elseif waitingForName and event ~= "PLAYER_REGEN_ENABLED" then
        return
    elseif event == "ACTIONBAR_SLOT_CHANGED" or event == "ACTIONBAR_PAGE_CHANGED"
        or event == "UPDATE_BONUS_ACTIONBAR" or event == "UPDATE_SHAPESHIFT_FORM" then
        PL.Journal.ScheduleBars()
    elseif event == "PLAYER_REGEN_ENABLED" then
        if waitingForName then init(); return end
        PL.Journal.ScheduleBars()
        if queued then schedule(0.35) end
        PL.Spellbook.Refresh()
        PL.UI.Refresh()
    elseif event == "PLAYER_REGEN_DISABLED" then
        PL.Journal.HideMarks()
        PL.Spellbook.Refresh()
        PL.UI.Refresh()
    elseif event == "DISPLAY_SIZE_CHANGED" or event == "UI_SCALE_CHANGED" then
        PL.UI.Resize()
    elseif event == "SPELL_DATA_LOAD_RESULT" then
        if success and Capture.Hydrated(value) and captureStatus == "partial" then
            schedule(0.35)
        end
    elseif event == "PLAYER_SPECIALIZATION_CHANGED" and value ~= "player" then
        return
    else
        schedule(0.8, true)
    end
end)

for _, event in ipairs({
    "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED",
    "PLAYER_REGEN_DISABLED", "PLAYER_SPECIALIZATION_CHANGED", "ACTIVE_TALENT_GROUP_CHANGED",
    "SPELLS_CHANGED", "SPELL_DATA_LOAD_RESULT", "PLAYER_TALENT_UPDATE", "TRAIT_CONFIG_UPDATED", "TRAIT_TREE_CHANGED",
    "TRAIT_NODE_CHANGED", "TRAIT_CONFIG_CREATED", "PLAYER_LEVEL_UP", "DISPLAY_SIZE_CHANGED", "UI_SCALE_CHANGED",
    "ACTIONBAR_SLOT_CHANGED", "ACTIONBAR_PAGE_CHANGED", "UPDATE_BONUS_ACTIONBAR", "UPDATE_SHAPESHIFT_FORM",
}) do
    events:RegisterEvent(event)
end
