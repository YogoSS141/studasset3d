local function invalid(reason)
    return {status = "INVALID", reason = reason}
end

local function uniqueChild(parent, name)
    local found
    for _, child in parent:GetChildren() do
        if child.Name ~= name then continue end
        if found then return nil end
        found = child
    end
    return found
end

local function describeStep(deck)
    local part = deck.part
    local top, up = deck.top, part.CFrame.UpVector
    local legacyTread = tonumber(part.Name:match("^Stairs %d+%.(%d+)$"))
    return {
        name = part.Name,
        position = {top.X, top.Y, top.Z},
        up = {up.X, up.Y, up.Z},
        section = deck.target.section,
        landing = deck.target.landing,
        tread = if part:GetAttribute("PathKind") == "Stairs" then part:GetAttribute("PathTread") or legacyTread
            else legacyTread,
    }
end

local function trace(current, previous, visited)
    local route = {}
    while current do
        if visited[current] then return nil end
        visited[current] = true
        table.insert(route, current)
        local nextDeck
        for neighbor in current.seams do
            if neighbor ~= previous then
                nextDeck = neighbor
                break
            end
        end
        previous, current = current, nextDeck
    end
    return route
end

local function indexDecks(decks)
    local steps, indices = {}, {}
    for index, deck in ipairs(decks) do
        steps[index] = describeStep(deck)
        indices[deck] = index
    end
    return steps, indices
end

local function junctionPlan(path, decks, hubs, endpoints)
    local hubSet = {}
    for _, hub in ipairs(hubs) do
        hubSet[hub] = true
        local usedPorts = {}
        for _, port in hub.seams do
            if type(port) ~= "string" or usedPorts[port] then
                return invalid("Each T landing needs three distinct inspected ports.")
            end
            usedPorts[port] = true
        end
    end

    local root = hubs[1]
    local parent, pending = {[root] = false}, {root}
    local visitedCount = 0
    while #pending > 0 do
        local deck = table.remove(pending)
        visitedCount += 1
        for neighbor in deck.seams do
            if neighbor == parent[deck] then continue end
            if parent[neighbor] ~= nil then return invalid("A junction route must not contain a loop.") end
            parent[neighbor] = deck
            table.insert(pending, neighbor)
        end
    end
    if visitedCount ~= #decks then return invalid("Part of the graded walkway is disconnected from the junction route.") end

    local twoJunctions = #hubs == 2
    local ends = {}
    for _, endpoint in ipairs(endpoints) do
        local branch = endpoint
        while not hubSet[parent[branch]] do branch = parent[branch] end
        local landing = parent[branch]
        local port = landing.seams[branch]
        table.insert(ends, {
            deck = endpoint,
            port = if twoJunctions then "Landing " .. landing.target.landing .. " " .. port else port,
            landing = if twoJunctions then landing.target.landing else nil,
        })
    end
    table.sort(ends, function(a, b) return a.port < b.port end)

    local steps, indices = indexDecks(decks)
    local trips = {}
    for _, origin in ipairs(ends) do
        local originPath, originDepth = {}, {}
        local deck = origin.deck
        while deck do
            table.insert(originPath, indices[deck])
            originDepth[deck] = #originPath
            deck = parent[deck]
        end
        for _, destination in ipairs(ends) do
            if origin == destination then continue end
            local returnPath = {}
            local shared = destination.deck
            while not originDepth[shared] do
                table.insert(returnPath, indices[shared])
                shared = parent[shared]
            end
            local route = table.move(originPath, 1, originDepth[shared], 1, {})
            for index = #returnPath, 1, -1 do
                table.insert(route, returnPath[index])
            end
            table.insert(trips, {
                fromPort = origin.port, toPort = destination.port,
                fromLanding = origin.landing, toLanding = destination.landing, steps = route,
            })
        end
    end
    return {
        status = "READY", path = path, steps = steps, junction = "T",
        junctionCount = if twoJunctions then 2 else nil, trips = trips,
    }
end

local function portLabel(hub, neighbor)
    return "Landing " .. hub.target.landing .. " " .. hub.seams[neighbor]
end

local function redundantCorridorPlan(path, decks, hubs)
    table.sort(hubs, function(a, b) return a.target.landing < b.target.landing end)
    local hubSet = {[hubs[1]] = true, [hubs[2]] = true}
    local claimed, visitedCount = {}, 2
    local ends, corridors, returnEdges = {}, {}, {}
    for _, hub in ipairs(hubs) do
        for neighbor in hub.seams do
            -- A corridor has already been traced from the first landing.
            if hub == hubs[2] and returnEdges[neighbor] then continue end
            local chain, distance = {hub}, 0
            local previous, current = hub, neighbor
            while current do
                table.insert(chain, current)
                distance += (current.top - previous.top).Magnitude
                if hubSet[current] then
                    if current == hub or returnEdges[previous] then
                        return invalid("Each corridor must connect the two Cross landings on its own path.")
                    end
                    returnEdges[previous] = true
                    table.insert(corridors, {
                        chain = chain, distance = distance,
                        label = portLabel(hub, neighbor) .. " / " .. portLabel(current, previous),
                    })
                    break
                end
                if claimed[current] then
                    return invalid("The corridor or outer branch revisits a walking surface.")
                end
                claimed[current] = true
                visitedCount += 1
                local nextDeck
                for connected in current.seams do
                    if connected ~= previous then nextDeck = connected end
                end
                if not nextDeck then
                    table.insert(ends, {hub = hub, chain = chain, port = portLabel(hub, neighbor)})
                end
                previous, current = current, nextDeck
            end
        end
    end
    if #corridors ~= 2 or #ends ~= 4 or visitedCount ~= #decks then
        return invalid("Use two separate corridors between the Cross landings and four outer branches in one connected walkway.")
    end
    table.sort(ends, function(a, b) return a.port < b.port end)
    table.sort(corridors, function(a, b)
        if a.distance ~= b.distance then return a.distance < b.distance end
        return a.label < b.label
    end)

    local steps, indices = indexDecks(decks)
    local function tripSteps(origin, destination, corridor)
        local route = {}
        for index = #origin.chain, 1, -1 do table.insert(route, indices[origin.chain[index]]) end
        if corridor then
            local chain = corridor.chain
            local forward = origin.hub == chain[1]
            local first, last, stride = 2, #chain, 1
            if not forward then first, last, stride = #chain - 1, 1, -1 end
            for index = first, last, stride do table.insert(route, indices[chain[index]]) end
        end
        for index = 2, #destination.chain do table.insert(route, indices[destination.chain[index]]) end
        return route
    end

    local trips = {}
    for _, origin in ipairs(ends) do
        for _, destination in ipairs(ends) do
            if origin == destination then continue end
            local crosses = origin.hub ~= destination.hub
            table.insert(trips, {
                fromPort = origin.port, toPort = destination.port,
                fromLanding = origin.hub.target.landing, toLanding = destination.hub.target.landing,
                steps = tripSteps(origin, destination, if crosses then corridors[1] else nil),
                alternateSteps = if crosses then tripSteps(origin, destination, corridors[2]) else nil,
                corridor = if crosses then corridors[1].label else nil,
                alternateCorridor = if crosses then corridors[2].label else nil,
            })
        end
    end
    return {status = "READY", path = path, steps = steps, junction = "Cross", junctionCount = 2, trips = trips}
end

local function prepare(gradedChecker, model)
    if not model then
        local selected = game:GetService("Selection"):Get()
        if #selected ~= 1 then return invalid("Select one assembled graded walkway Model.") end
        model = selected[1]
    end
    local inspection, decks = gradedChecker(model, "inspectTraversalRoute")
    if inspection.status == "INVALID" then return inspection end
    if inspection.status ~= "PASS" then
        return {status = "BLOCKED", reason = "Resolve the Edit Mode walkway findings before the Play Mode walk.",
            findingCount = inspection.findingCount, finding = inspection.findings[1]}
    end

    local path, ancestor = {}, model
    while ancestor ~= workspace do
        if not ancestor.Archivable or uniqueChild(ancestor.Parent, ancestor.Name) ~= ancestor then
            return invalid("The walkway and its containers need unique names among siblings and must copy into Play Mode.")
        end
        table.insert(path, 1, ancestor.Name)
        ancestor = ancestor.Parent
    end

    local endpoints, hubs, crosses = {}, {}, {}
    for _, deck in decks do
        local part = deck.part
        if not part.Archivable or uniqueChild(model, part.Name) ~= part then
            return invalid("Each walkway deck needs a unique name and must copy into Play Mode: " .. part.Name)
        end
        local degree = 0
        for _ in deck.seams do degree += 1 end
        local landingKind = part:GetAttribute("LandingKind")
        if degree == 1 then
            table.insert(endpoints, deck)
        elseif degree == 3 and #hubs < 2 and deck.target.landing and landingKind == "T" then
            table.insert(hubs, deck)
        elseif degree == 4 and #crosses < 2 and deck.target.landing and landingKind == "Cross" then
            table.insert(crosses, deck)
        elseif degree ~= 2 then
            return invalid("Select a connected walkway with at most two T landings or two Cross landings.")
        end
    end
    if #crosses > 0 then
        if #crosses ~= 2 or #hubs > 0 or #endpoints ~= 4 then
            return invalid("A redundant corridor route needs two Cross landings and four outer ends.")
        end
        return redundantCorridorPlan(path, decks, crosses)
    end
    if #hubs > 0 then
        if #endpoints ~= #hubs + 2 then
            return invalid("Use three outer ends for one T landing or four for two connected T landings.")
        end
        return junctionPlan(path, decks, hubs, endpoints)
    end
    if #endpoints ~= 2 then return invalid("The graded route must have exactly two outer ends.") end
    table.sort(endpoints, function(a, b)
        local first, second = a.target.section or math.huge, b.target.section or math.huge
        if first ~= second then return first < second end
        local aTread = a.part:GetAttribute("PathTread") or tonumber(a.part.Name:match("%.(%d+)$")) or 1
        local bTread = b.part:GetAttribute("PathTread") or tonumber(b.part.Name:match("%.(%d+)$")) or 1
        return aTread < bTread
    end)

    local route = trace(endpoints[1], nil, {})
    if not route then return invalid("The graded route revisits a walking surface.") end
    if #route ~= #decks then return invalid("Part of the graded walkway is disconnected from the tested route.") end
    local steps = {}
    for index, deck in ipairs(route) do steps[index] = describeStep(deck) end
    return {status = "READY", path = path, steps = steps}
end

-- Keep Edit Mode checkpoints fixed so a deck that moves in Play must still
-- support the avatar at the intended elevation.
local function resolve(prepared, model)
    if not model or not model:IsA("Model") then return invalid("The graded walkway is missing from Play Mode.") end
    local route = {}
    for _, step in prepared.steps do
        local part = uniqueChild(model, step.name)
        if not part or not part:IsA("BasePart") then
            return invalid("The walking surface is missing from Play Mode: " .. step.name)
        end
        table.insert(route, {
            deck = part,
            point = Vector3.new(table.unpack(step.position)),
            normal = Vector3.new(table.unpack(step.up)),
            section = step.section,
            landing = step.landing,
            tread = step.tread,
        })
    end
    if prepared.trips then
        local function checkpointsFor(steps)
            local checkpoints = {}
            for index, step in ipairs(steps) do checkpoints[index] = route[step] end
            return checkpoints
        end
        local trips = {}
        for _, trip in ipairs(prepared.trips) do
            table.insert(trips, {
                fromPort = trip.fromPort, toPort = trip.toPort,
                fromLanding = trip.fromLanding, toLanding = trip.toLanding, route = checkpointsFor(trip.steps),
                alternateRoute = if trip.alternateSteps then checkpointsFor(trip.alternateSteps) else nil,
                corridor = trip.corridor, alternateCorridor = trip.alternateCorridor,
            })
        end
        return {status = "READY", junction = prepared.junction, junctionCount = prepared.junctionCount, trips = trips}
    end
    return {status = "READY", route = route}
end

return function(phase, prepared, target)
    if phase == "prepare" then return prepare(target, prepared) end
    return resolve(prepared, target)
end
