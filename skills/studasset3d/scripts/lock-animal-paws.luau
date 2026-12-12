local PawLock = {}
local EPSILON = 0.00001

local function partFrame(parent, joint)
    return parent * joint.C0 * joint.Transform * joint.C1:Inverse()
end

local function perpendicular(direction)
    local axis = math.abs(direction.X) < 0.8 and Vector3.xAxis or Vector3.yAxis
    return direction:Cross(axis).Unit
end

local function rotateBetween(from, to)
    local a, b = from.Unit, to.Unit
    local cross = a:Cross(b)
    local dot = math.clamp(a:Dot(b), -1, 1)
    if cross.Magnitude > EPSILON then
        return CFrame.fromAxisAngle(cross.Unit, math.atan2(cross.Magnitude, dot))
    end
    return dot >= 0 and CFrame.identity or CFrame.fromAxisAngle(perpendicular(a), math.pi)
end

local function readLeg(root, leg)
    local parent = root.CFrame
    for _, joint in leg.parents do parent = partFrame(parent, joint) end
    local upperBase = parent * leg.upper.C0
    local hip = upperBase * leg.upper.Transform
    local knee = hip * leg.upper.C1:Inverse() * leg.lower.C0 * leg.lower.Transform
    local ankle = knee * leg.lower.C1:Inverse() * leg.foot.C0 * leg.foot.Transform
    return upperBase, hip, knee, ankle
end

local function solveLeg(leg, upperBase, hip, knee, ankle, goal, orientation)
    local upper = knee.Position - hip.Position
    local lower = ankle.Position - knee.Position
    local lengthA, lengthB = upper.Magnitude, lower.Magnitude
    if math.min(lengthA, lengthB) <= EPSILON then return end

    local c1 = leg.foot.C1
    local soleFromAnkle = c1:PointToObjectSpace(leg.sole)
    local ankleRotation = orientation * c1.Rotation
    local ankleGoal = goal - ankleRotation:VectorToWorldSpace(soleFromAnkle)
    local span = ankleGoal - hip.Position
    local direction = span.Magnitude > EPSILON and span.Unit or upper.Unit
    local length = math.clamp(span.Magnitude, math.abs(lengthA - lengthB) + EPSILON, lengthA + lengthB - EPSILON)
    local bend = upper - direction * upper:Dot(direction)
    bend = bend.Magnitude > EPSILON and bend.Unit or perpendicular(direction)
    local along = (lengthA * lengthA - lengthB * lengthB + length * length) / (2 * length)
    local rise = math.sqrt(math.max(0, lengthA * lengthA - along * along))
    local kneeGoal = hip.Position + direction * along + bend * rise
    local reachableAnkle = hip.Position + direction * length
    local newHip = CFrame.new(hip.Position) * rotateBetween(upper, kneeGoal - hip.Position) * hip.Rotation
    local newKnee = CFrame.new(kneeGoal) * rotateBetween(lower, reachableAnkle - kneeGoal) * knee.Rotation
    local newAnkle = CFrame.new(reachableAnkle) * ankleRotation

    leg.upper.Transform = upperBase:ToObjectSpace(newHip)
    leg.lower.Transform = (newHip * leg.upper.C1:Inverse() * leg.lower.C0):ToObjectSpace(newKnee)
    leg.foot.Transform = (newKnee * leg.lower.C1:Inverse() * leg.foot.C0):ToObjectSpace(newAnkle)
    return (reachableAnkle - ankleGoal).Magnitude
end

function PawLock.new(model, paws, isPlanted)
    assert(typeof(model) == "Instance" and model:IsA("Model") and model.PrimaryPart, "Supply a rig with a PrimaryPart")
    assert(type(paws) == "table" and #paws > 0 and type(isPlanted) == "function", "Supply paw probes and a contact rule")
    local root = model.PrimaryPart
    local incoming, legs, occupied = {}, {}, {}
    for _, joint in model:GetDescendants() do
        if joint:IsA("Motor6D") and joint.Part0 and joint.Part1 then
            assert(not incoming[joint.Part1], "Each driven part needs a single parent Motor6D")
            incoming[joint.Part1] = joint
        end
    end
    for _, paw in ipairs(paws) do
        assert(type(paw.name) == "string" and not legs[paw.name], "Use unique paw names")
        assert(typeof(paw.offset) == "Vector3", "Supply each paw's local sole offset")
        local chain, visited = {}, {}
        local part = paw.part
        while part ~= root do
            local joint = incoming[part]
            assert(joint and not visited[part], "Paw needs a Motor6D chain to the root: " .. paw.name)
            visited[part] = true
            table.insert(chain, 1, joint)
            part = joint.Part0
        end
        assert(#chain >= 3, "Paw needs hip, knee, and foot joints: " .. paw.name)
        local foot, lower, upper = table.remove(chain), table.remove(chain), table.remove(chain)
        for _, joint in {upper, lower, foot} do
            assert(not occupied[joint], "Working leg joints may belong to only one paw")
            occupied[joint] = true
        end
        legs[paw.name] = {upper = upper, lower = lower, foot = foot, parents = chain, sole = paw.offset}
    end
    for _, leg in pairs(legs) do
        for _, joint in ipairs(leg.parents) do
            assert(not occupied[joint], "A driven leg cannot be an ancestor of another paw")
        end
    end

    return function(state, groundAt, suppliedLocks)
        local locks = {}
        local active = state.locomotionWeight >= 0.995 and (state.mode == "Moving" or state.mode == "Braking")
        for name, leg in pairs(legs) do
            local upperBase, hip, knee, ankle = readLeg(root, leg)
            local frame = ankle * leg.foot.C1:Inverse()
            local sole = frame:PointToWorldSpace(leg.sole)
            local supplied = suppliedLocks and suppliedLocks[name]
            local contact = supplied ~= nil or (suppliedLocks == nil and active and isPlanted(name, state))
            if contact then
                if supplied then
                    leg.target, leg.rotation = supplied.target, supplied.orientation
                elseif not leg.target then
                    local ground = groundAt(sole)
                    if ground and math.abs(ground.Position.Y - sole.Y) <= 0.18 then
                        leg.target = ground.Position
                        leg.rotation = frame.Rotation
                    end
                end
                if leg.target then
                    local errorDistance = solveLeg(leg, upperBase, hip, knee, ankle, leg.target, leg.rotation)
                    if errorDistance then
                        locks[name] = table.freeze({target = leg.target, orientation = leg.rotation, error = errorDistance})
                        leg.releaseOffset = leg.target - sole
                        leg.releaseRotation = frame.Rotation:ToObjectSpace(leg.rotation)
                        leg.releaseTime = 0.075
                    end
                end
            else
                leg.target = nil
                if leg.releaseTime and leg.releaseTime > 0 then
                    leg.releaseTime = math.max(0, leg.releaseTime - state.dt)
                    local weight = leg.releaseTime / 0.075
                    solveLeg(leg, upperBase, hip, knee, ankle, sole + leg.releaseOffset * weight,
                        frame.Rotation * CFrame.identity:Lerp(leg.releaseRotation, weight))
                end
            end
        end
        return locks
    end
end

return PawLock
