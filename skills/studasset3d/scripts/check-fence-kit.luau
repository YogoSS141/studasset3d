-- Select one StudAsset3D fence kit and run this in the Studio Command Bar in Edit Mode.
local RunService = game:GetService("RunService")
local Selection = game:GetService("Selection")
local distanceTolerance = 0.05
local angleTolerance = math.cos(math.rad(1))

local function barrier(model, name)
    local part = model:FindFirstChild(name)
    return part and part:IsA("BasePart") and part or nil
end

local function halfExtent(part, direction)
    local frame, size = part.CFrame, part.Size
    return (
        math.abs(direction:Dot(frame.RightVector)) * size.X
        + math.abs(direction:Dot(frame.UpVector)) * size.Y
        + math.abs(direction:Dot(frame.LookVector)) * size.Z
    ) / 2
end

local function inspect(kit)
    local issues, seams = 0, 0
    local function issue(model, detail)
        issues += 1
        warn("STUDASSET3D_FENCE ISSUE", model:GetFullName(), detail)
    end

    local posts, bays, names = {}, {}, {}
    for _, module in ipairs(kit:GetChildren()) do
        if not module:IsA("Model") then
            issue(module, "expected a top-level module model")
            continue
        end
        if names[module.Name] then
            issue(module, "duplicate module name")
            continue
        end
        names[module.Name] = true
        if module:GetAttribute("FenceFrom") or module:GetAttribute("FenceTo") then
            table.insert(bays, module)
        elseif module:GetAttribute("ModuleType") == "StraightPost"
            or module:GetAttribute("ModuleType") == "CornerPost" then
            posts[module.Name] = { model = module, part = barrier(module, "Walk Barrier"), links = {} }
        else
            issue(module, "unrecognized module or missing bay endpoints")
        end
    end

    local gridBays = kit:GetAttribute("GridBayCount")
    local straightBays = kit:GetAttribute("StraightBays")
    local gateBay = kit:GetAttribute("GridGateBay")
    local postCount, expectedGateCount
    if gridBays ~= nil then
        if typeof(gridBays) ~= "number" or gridBays % 1 ~= 0 or gridBays < 1 or gridBays > 64
            or typeof(gateBay) ~= "number" or gateBay % 1 ~= 0 or gateBay < 0 or gateBay > gridBays then
            issue(kit, "invalid grid bay count or gate bay")
            return false, issues, seams
        end
        postCount = gridBays + 1
        expectedGateCount = gateBay == 0 and 0 or 1
    else
        if straightBays ~= 1 and straightBays ~= 2 then
            issue(kit, "expected StraightBays to be 1 or 2")
            return false, issues, seams
        end
        postCount = straightBays + 3
        expectedGateCount = 1
    end
    if #bays ~= postCount - 1 then
        issue(kit, string.format("expected %d bays, found %d", postCount - 1, #bays))
    end

    local function checkCollider(model, part)
        if not part or not part.Anchored or not part.CanCollide or not part.CanQuery then
            issue(model, "missing, unanchored, or disabled walk barrier")
            return false
        end
        if part.CFrame.UpVector:Dot(Vector3.yAxis) < angleTolerance then
            issue(model, "walk barrier is tilted")
        end
        return true
    end

    local gateCount = 0
    for _, bay in ipairs(bays) do
        local from = posts[bay:GetAttribute("FenceFrom")]
        local to = posts[bay:GetAttribute("FenceTo")]
        if not from or not to or from == to then
            issue(bay, "bay must link two distinct posts in this kit")
            continue
        end
        table.insert(from.links, to)
        table.insert(to.links, from)

        local isGate = bay:GetAttribute("GardenGateInstalled") == true
        local part = barrier(bay, isGate and "Closed Barrier" or "Walk Barrier")
        if isGate then
            gateCount += 1
            if gridBays and gateBay > 0 then
                local first = posts[string.format("Post %02d", gateBay)]
                local second = posts[string.format("Post %02d", gateBay + 1)]
                if not ((from == first and to == second) or (from == second and to == first)) then
                    issue(bay, "gate is connected to the wrong grid bay")
                end
            end
            local openBarrier = barrier(bay, "Open Barrier")
            if bay:GetAttribute("GateState") ~= "Closed" or not openBarrier or openBarrier.CanCollide then
                issue(bay, "use the closed gate pose with the open barrier disabled")
            end
        elseif bay:GetAttribute("ModuleType") ~= "FenceRail" then
            issue(bay, "expected a fence rail or installed garden gate")
        end
        if not checkCollider(bay, part) or not from.part or not to.part then
            continue
        end

        local span = to.part.Position - from.part.Position
        local horizontal = Vector3.new(span.X, 0, span.Z)
        if math.abs(horizontal.Magnitude - 6) > distanceTolerance then
            issue(bay, string.format("post centers %.3f studs apart, expected 6", horizontal.Magnitude))
            if horizontal.Magnitude <= distanceTolerance then
                continue
            end
        end
        local axis = horizontal.Unit
        local side = Vector3.yAxis:Cross(axis)
        local kitFrame = kit:GetPivot()
        if math.max(math.abs(axis:Dot(kitFrame.RightVector)), math.abs(axis:Dot(kitFrame.LookVector)))
            < angleTolerance then
            issue(bay, "post centers leave the kit grid axes")
        end
        if math.abs(axis:Dot(part.CFrame.RightVector)) < angleTolerance then
            issue(bay, "barrier points in the wrong direction")
        end
        if isGate and axis:Dot(bay:GetPivot().RightVector) < angleTolerance then
            issue(bay, "gate hinge points away from the latch")
        end
        local drift = math.abs((part.Position - (from.part.Position + to.part.Position) / 2):Dot(side))
        if drift > distanceTolerance then
            issue(bay, string.format("barrier is %.3f studs off the post centerline", drift))
        end
        if math.abs(part.Position.Y - halfExtent(part, Vector3.yAxis) - kitFrame.Position.Y) > distanceTolerance then
            issue(bay, "walk barrier base is off the kit floor")
        end

        for _, endpoint in ipairs({{ post = from, direction = axis }, { post = to, direction = -axis }}) do
            local postPart, direction = endpoint.post.part, endpoint.direction
            local clearance = (part.Position - postPart.Position):Dot(direction)
                - halfExtent(part, direction) - halfExtent(postPart, direction)
            seams += 1
            if math.abs(clearance) > distanceTolerance then
                local problem = clearance > 0 and "gap" or "overlap"
                issue(bay, string.format("%s at %s: %.3f studs", problem, endpoint.post.model.Name,
                    math.abs(clearance)))
            end
        end
    end

    if gateCount ~= expectedGateCount then
        issue(kit, string.format("expected %d gate(s), found %d", expectedGateCount, gateCount))
    end
    local knownPosts = 0
    for _, post in pairs(posts) do
        knownPosts += 1
        if checkCollider(post.model, post.part) then
            if math.abs(post.part.Position.Y - halfExtent(post.part, Vector3.yAxis) - kit:GetPivot().Position.Y)
                > distanceTolerance then
                issue(post.model, "post base is off the kit floor")
            end
        end
    end
    if knownPosts ~= postCount then
        issue(kit, string.format("expected %d posts, found %d", postCount, knownPosts))
    end
    for index = 1, postCount do
        local post = posts[string.format("Post %02d", index)]
        local expected = index == 1 or index == postCount
        local expectedLinks = expected and 1 or 2
        if not post then
            issue(kit, string.format("missing Post %02d", index))
        else
            local seenNeighbors = {}
            if #post.links ~= expectedLinks then
                issue(post.model, string.format("expected %d connected bays", expectedLinks))
            end
            for _, neighbor in ipairs(post.links) do
                if seenNeighbors[neighbor] or (neighbor ~= posts[string.format("Post %02d", index - 1)]
                    and neighbor ~= posts[string.format("Post %02d", index + 1)]) then
                    issue(post.model, "unexpected or repeated link between posts")
                end
                seenNeighbors[neighbor] = true
            end
            local expectedCorner = not gridBays and index == straightBays + 1
            local isCorner = post.model:GetAttribute("ModuleType") == "CornerPost"
            local neighbors = post.links
            if #neighbors == 2 and post.part and neighbors[1].part and neighbors[2].part then
                local first = neighbors[1].part.Position - post.part.Position
                local second = neighbors[2].part.Position - post.part.Position
                local angleDot = first.Magnitude > distanceTolerance and second.Magnitude > distanceTolerance
                    and first.Unit:Dot(second.Unit) or 1
                local rightAngle = math.abs(angleDot) <= math.sin(math.rad(1))
                if gridBays then
                    expectedCorner = rightAngle
                    if rightAngle and isCorner then
                        local pivot = post.model:GetPivot()
                        local west, south = -pivot.RightVector, -pivot.LookVector
                        local left, right = first.Unit, second.Unit
                        local aligned = (west:Dot(left) >= angleTolerance and south:Dot(right) >= angleTolerance)
                            or (south:Dot(left) >= angleTolerance and west:Dot(right) >= angleTolerance)
                        if not aligned then
                            issue(post.model, "corner openings face away from the connected bays")
                        end
                    elseif not rightAngle and angleDot > -angleTolerance then
                        issue(post.model, "expected straight or 90-degree grid neighbors")
                    end
                elseif isCorner and not rightAngle then
                    issue(post.model, "expected a 90-degree turn")
                end
            end
            if isCorner ~= expectedCorner then
                issue(post.model, "wrong post type for this slot")
            end
        end
    end
    print(string.format("STUDASSET3D_FENCE RESULT %s: %s, %d seams, %d issues", kit:GetFullName(),
        issues == 0 and "PASS" or "ISSUE", seams, issues))
    return issues == 0, issues, seams
end

local selected = Selection:Get()
local kit = selected[1]
if RunService:IsRunning() or #selected ~= 1 or not kit:IsA("Model")
    or not kit:IsDescendantOf(workspace) or kit:GetAttribute("StudAsset3DFenceKit") ~= 1 then
    warn("STUDASSET3D_FENCE INVALID Select one fence kit model in Workspace in Edit Mode.")
    return false
end
return inspect(kit)
