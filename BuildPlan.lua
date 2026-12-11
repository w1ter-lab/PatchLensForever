local _, PL = ...
local Plan = {}
PL.BuildPlan = Plan

Plan.goals = { "leveling", "dungeons", "raids", "pvp" }
local fields = { class = true, goal = true, client = true, release = true, date = true,
    source = true, ranks = true, order = true }
local MAX_TEXT, MAX_POINTS = 8192, 256
Plan.maxText = MAX_TEXT

local function positiveInteger(text)
    if not text or not text:match("^%d+$") then return end
    local value = tonumber(text)
    if value and value > 0 and value <= 2147483647 then return value end
end

local function validDate(text)
    local year, month, day = text:match("^(%d%d%d%d)%-(%d%d)%-(%d%d)$")
    year, month, day = tonumber(year), tonumber(month), tonumber(day)
    if not year or year == 0 or month < 1 or month > 12 then return false end
    local leap = year % 4 == 0 and (year % 100 ~= 0 or year % 400 == 0)
    local days = { 31, leap and 29 or 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 }
    return day >= 1 and day <= days[month]
end

function Plan.ValidGoal(goal)
    for _, option in ipairs(Plan.goals) do
        if option == goal then return true end
    end
end

function Plan.Parse(text)
    if type(text) ~= "string" or #text > MAX_TEXT then return nil, "buildFormatError" end
    text = text:gsub("\r\n", "\n"):gsub("^%s+", ""):gsub("%s+$", "")
    local header, body = text:match("^(PLF1)\n(.*)$")
    if not header then return nil, "buildFormatError" end
    local plan = {}
    for line in body:gmatch("[^\n]+") do
        local key, value = line:match("^([a-z]+)=(.*)$")
        if not fields[key] or plan[key] ~= nil or value:find("[%c|]") then return nil, "buildFormatError" end
        plan[key] = value
    end
    if not plan.class or not plan.class:match("^[A-Z]+$") or not Plan.ValidGoal(plan.goal) or not plan.ranks
        or (plan.client and not plan.client:match("^%d+%.%d+%.%d+/%d+$"))
        or (plan.release and not plan.release:match("^[%w:._/-]+$"))
        or (plan.date and not validDate(plan.date))
        or (plan.source and (#plan.source > 240 or not plan.source:find("%S"))) then
        return nil, "buildFormatError"
    end
    local ranks, total = {}, 0
    if plan.ranks ~= "" then
        for token in (plan.ranks .. ","):gmatch("(.-),") do
            local id, rank = token:match("^(%d+):(%d+)$")
            id, rank = positiveInteger(id), positiveInteger(rank)
            if not id or not rank or ranks[id] or total + rank > MAX_POINTS then return nil, "buildFormatError" end
            ranks[id], total = rank, total + rank
        end
    end
    plan.ranks = ranks
    if plan.order then
        local order, counts = {}, {}
        for token in (plan.order .. ","):gmatch("(.-),") do
            local id = positiveInteger(token)
            if not id or not ranks[id] then return nil, "buildOrderError" end
            local count = (counts[id] or 0) + 1
            if count > ranks[id] then return nil, "buildOrderError" end
            counts[id], order[#order + 1] = count, id
        end
        if #order ~= total then return nil, "buildOrderError" end
        plan.order = order
    end
    return plan
end

local function sortedIDs(ranks)
    local ids = {}
    for id in pairs(ranks) do ids[#ids + 1] = id end
    table.sort(ids)
    return ids
end

function Plan.Encode(plan)
    local lines = { "PLF1", "class=" .. plan.class, "goal=" .. plan.goal }
    for _, key in ipairs({ "client", "release", "date", "source" }) do
        if plan[key] then lines[#lines + 1] = key .. "=" .. plan[key] end
    end
    local assignments = {}
    for _, id in ipairs(sortedIDs(plan.ranks)) do
        assignments[#assignments + 1] = id .. ":" .. plan.ranks[id]
    end
    lines[#lines + 1] = "ranks=" .. table.concat(assignments, ",")
    if plan.order then lines[#lines + 1] = "order=" .. table.concat(plan.order, ",") end
    return table.concat(lines, "\n")
end

function Plan.Read(view)
    if not view.ready or InCombatLockdown() then return end
    local configID, config = PL.Capture.CombatConfig()
    if not config or not config.treeIDs or #config.treeIDs == 0
        or not C_Traits.ConfigHasStagedChanges or C_Traits.ConfigHasStagedChanges(configID) then return end
    local selected = PL.Capture.ClassTalentRanks(configID, config)
    if not selected then return end
    local _, class = UnitClass("player")
    local context = { configID = configID, class = class, current = {}, selected = selected, nodes = {}, entries = {} }
    for _, talent in pairs(selected) do context.current[talent.entryID] = talent.rank end

    local tiered = Enum and Enum.TraitNodeType and Enum.TraitNodeType.Tiered
    for _, treeID in ipairs(config.treeIDs) do
        local displayGroups = {}
        if C_Traits.GetGroupDisplayInfoByTreeID then
            for _, group in ipairs(C_Traits.GetGroupDisplayInfoByTreeID(treeID) or {}) do
                displayGroups[group.groupID] = true
            end
        end
        for _, nodeID in ipairs(C_Traits.GetTreeNodes(treeID) or {}) do
            local live = C_Traits.GetNodeInfo(configID, nodeID)
            if not live then return end
            if live.isVisible and live.subTreeActive ~= false then
                local node = { id = nodeID, tree = treeID, live = live, displayGroups = displayGroups,
                    entries = {}, required = {}, sufficient = {},
                    excludes = {}, tiered = tiered ~= nil and live.type == tiered }
                context.nodes[nodeID] = node
                for index, entryID in ipairs(live.entryIDs or {}) do
                    local info = C_Traits.GetEntryInfo(configID, entryID)
                    if not info or context.entries[entryID] then return end
                    local entry = { id = entryID, node = node, info = info, index = index }
                    context.entries[entryID], node.entries[index] = entry, entry
                end
            end
        end
    end
    for id in pairs(context.current) do
        if not context.entries[id] then return end
    end
    local edgeTypes = Enum and Enum.TraitEdgeType
    for _, node in pairs(context.nodes) do
        for _, edge in ipairs(node.live.visibleEdges or {}) do
            local target = context.nodes[edge.targetNode]
            if target and edgeTypes then
                if edge.type == edgeTypes.SufficientForAvailability then target.sufficient[#target.sufficient + 1] = node
                elseif edge.type == edgeTypes.RequiredForAvailability then target.required[#target.required + 1] = node
                elseif edge.type == edgeTypes.MutuallyExclusive then
                    target.excludes[#target.excludes + 1] = node
                    node.excludes[#node.excludes + 1] = target
                end
            end
        end
    end
    return context
end

local function sameRanks(a, b)
    for id, rank in pairs(a) do if b[id] ~= rank then return false end end
    for id in pairs(b) do if not a[id] then return false end end
    return true
end

local function conditions(entry, context)
    local tests, requiredLevel = {}, nil
    local types = Enum.TraitConditionType
    for _, ids in ipairs({ entry.node.live.conditionIDs or {}, entry.info.conditionIDs or {} }) do
        for _, id in ipairs(ids) do
            local condition = C_Traits.GetConditionInfo and C_Traits.GetConditionInfo(context.configID, id)
            if not condition then return end
            -- Granted, increased and display-error ranks are separate from
            -- purchase requirements. The live client handles their effects.
            if condition.type ~= types.Granted and condition.type ~= types.Increased
                and condition.type ~= types.DisplayError and not condition.isAlwaysMet then
                local currency, required = condition.traitCurrencyID, condition.spentAmountRequired
                local other = condition.questID or condition.achievementID or condition.specSetID
                    or condition.traitCondAccountElementID
                if currency and required and required > 0 and (not (other or condition.playerLevel) or condition.isMet) then
                    tests[#tests + 1] = { currency = currency, points = required }
                elseif not condition.isMet then
                    local level = condition.playerLevel
                    local maxLevel = level and GetMaxPlayerLevel and GetMaxPlayerLevel()
                    if other or currency or not maxLevel or level > maxLevel then return end
                    requiredLevel = math.max(requiredLevel or 0, level)
                end
            end
        end
    end
    return tests, requiredLevel
end

local function readCosts(entry, context)
    if not C_Traits.GetNodeCost or not C_Traits.GetMaxAvailableTraitCurrency then return end
    local costs = C_Traits.GetNodeCost(context.configID, entry.node.id)
    if not costs or #costs == 0 then return end
    for _, cost in ipairs(costs) do
        if not cost.ID or not cost.amount or cost.amount <= 0 then return end
        if context.limits[cost.ID] == nil then
            local limit = C_Traits.GetMaxAvailableTraitCurrency(cost.ID, false)
            if type(limit) ~= "number" or limit <= 0 then return end
            context.limits[cost.ID] = limit
        end
    end
    return costs
end

local function groupScope(node)
    local groups, displayGroup = node.live.groupIDs
    if not groups then return end
    for _, id in ipairs(groups) do
        if node.displayGroups[id] then
            if displayGroup then return end
            displayGroup = id
        end
    end
    if displayGroup then return "group:" .. displayGroup end
    if #groups == 1 then return "group:" .. groups[1] end
    if #groups == 0 then return "tree:" .. node.tree end
end

local function readyInPlan(entry, state)
    local node = entry.node
    for _, other in ipairs(node.excludes) do if state.nodes[other.id] then return false end end
    local function full(parent)
        local selected = state.nodes[parent.id]
        if not selected then return false end
        local last = parent.tiered and parent.entries[#parent.entries] or selected
        return (state.ranks[last.id] or 0) >= last.info.maxRanks
    end
    for _, parent in ipairs(node.required) do if not full(parent) then return false end end
    if #node.sufficient > 0 then
        local satisfied = false
        for _, parent in ipairs(node.sufficient) do if full(parent) then satisfied = true; break end end
        if not satisfied then return false end
    end
    if node.tiered and entry.index > 1 then
        local previous = node.entries[entry.index - 1]
        if state.ranks[previous.id] ~= previous.info.maxRanks then return false end
    end
    local pool = state.spent[entry.scope] or {}
    for _, test in ipairs(entry.tests) do
        if (pool[test.currency] or 0) < test.points then return false end
    end
    for _, cost in ipairs(entry.costs) do
        if (state.total[cost.ID] or 0) + cost.amount > state.limits[cost.ID] then return false end
    end
    return true
end

local function addRank(entry, state)
    local pool = state.spent[entry.scope] or {}
    state.spent[entry.scope] = pool
    state.nodes[entry.node.id] = entry
    state.ranks[entry.id] = (state.ranks[entry.id] or 0) + 1
    for _, cost in ipairs(entry.costs) do
        pool[cost.ID] = (pool[cost.ID] or 0) + cost.amount
        state.total[cost.ID] = (state.total[cost.ID] or 0) + cost.amount
    end
end

function Plan.Validate(plan, context)
    if plan.class ~= context.class then return nil, "buildClassError" end
    local nodeTotals, targets, total = {}, {}, 0
    for _, id in ipairs(sortedIDs(plan.ranks)) do
        local entry = context.entries[id]
        if not entry then return nil, "buildIDError", id end
        local node, rank = entry.node, plan.ranks[id]
        if type(entry.info.maxRanks) ~= "number" or rank > entry.info.maxRanks then
            return nil, "buildRankError", id
        end
        local count = nodeTotals[node.id]
        if count and not node.tiered then return nil, "buildRankError", id end
        local combined = (count or 0) + rank
        local cap = node.tiered and node.live.totalMaxRanks or node.live.maxRanks
        if cap and combined > cap then return nil, "buildRankError", id end
        nodeTotals[node.id], total = combined, total + rank
        targets[#targets + 1] = entry
    end
    -- The committed build was already accepted by the client.
    if #targets == 0 or (not plan.order and sameRanks(plan.ranks, context.current)) then return true end
    if not Enum or not Enum.TraitEdgeType or not Enum.TraitConditionType then
        return nil, "buildRequirementsError", targets[1] and targets[1].id or 0
    end

    context.limits = {}
    for _, entry in ipairs(targets) do
        local node = entry.node
        entry.tests, entry.requiredLevel = conditions(entry, context)
        entry.scope, entry.costs = groupScope(node), readCosts(entry, context)
        if not entry.tests or not entry.costs or not entry.scope
            or (node.live.meetsEdgeRequirements == false and #node.required + #node.sufficient == 0)
            or ((entry.info.isAvailable == false or node.live.isAvailable == false) and #entry.tests == 0
                and not entry.requiredLevel
                and node.live.meetsEdgeRequirements ~= false) then
            return nil, "buildRequirementsError", entry.id
        end
    end
    local state = { ranks = {}, nodes = {}, spent = {}, total = {}, limits = context.limits }
    for step = 1, total do
        local nextEntry
        if plan.order then
            nextEntry = context.entries[plan.order[step]]
            if not nextEntry or not readyInPlan(nextEntry, state) then return nil, "buildOrderError" end
        else
            local blocked
            for _, entry in ipairs(targets) do
                if (state.ranks[entry.id] or 0) < plan.ranks[entry.id] then
                    if readyInPlan(entry, state) then nextEntry = entry; break end
                    blocked = blocked or entry.id
                end
            end
            if not nextEntry then return nil, "buildRequirementsError", blocked end
        end
        addRank(nextEntry, state)
    end
    return true
end

function Plan.Compatibility(plan, release)
    if not plan.client then return "buildUnverified" end
    if plan.client ~= release.client or (plan.release and plan.release ~= release.id) then return "buildStale" end
    return "buildCompatible"
end

function Plan.Differences(plan, context)
    local changes, refund, ids = {}, false, {}
    for id in pairs(context.current) do ids[id] = true end
    for id in pairs(plan.ranks) do ids[id] = true end
    for _, id in ipairs(sortedIDs(ids)) do
        local current, target = context.current[id] or 0, plan.ranks[id] or 0
        if current ~= target then
            changes[#changes + 1] = { id = id, current = current, target = target }
            if current > target then refund = true end
        end
    end
    return changes, refund
end

function Plan.Next(plan, context, release)
    -- An explicitly sourced order must cover the whole plan and be pinned to
    -- this release. The validator supplies the structural check before this call.
    if not plan.order or not plan.source or plan.source == "character" or not plan.release
        or Plan.Compatibility(plan, release) ~= "buildCompatible" then return nil, "buildNoOrder" end
    local spent = 0
    for _, rank in pairs(context.current) do spent = spent + rank end
    local prefix = {}
    for index = 1, spent do
        local id = plan.order[index]
        if not id then return nil, "buildOffOrder" end
        prefix[id] = (prefix[id] or 0) + 1
    end
    if not sameRanks(prefix, context.current) then return nil, "buildOffOrder" end
    local entry = context.entries[plan.order[spent + 1]]
    if not entry then return nil, "buildMatches" end
    local node = entry.node.live
    if not node.canPurchaseRank or not node.meetsEdgeRequirements or not node.isAvailable
        or (entry.requiredLevel and UnitLevel("player") < entry.requiredLevel)
        or not entry.info.isAvailable or (node.nextEntry and node.nextEntry.entryID ~= entry.id)
        or not C_Traits.CanPurchaseRank or not C_Traits.CanPurchaseRank(context.configID, entry.node.id, entry.id) then
        return nil, "buildNextLocked"
    end
    return entry.id
end

function Plan.SaveCurrent(context, release, goal)
    return { class = context.class, goal = goal, client = release.client, release = release.id,
        date = date("%Y-%m-%d", GetServerTime()), source = "character", ranks = context.current }
end

function Plan.Name(context, id)
    local entry = context and context.entries[id]
    local definition = entry and entry.info.definitionID and C_Traits.GetDefinitionInfo(entry.info.definitionID)
    if definition then
        local name = definition.overrideName
        if name and name ~= "" then return name end
        name = definition.spellID and C_Spell.GetSpellName(definition.spellID)
        if name and name ~= "" then return name end
    end
    return PL.Text("buildTalentID", id)
end
