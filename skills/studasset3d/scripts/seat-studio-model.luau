-- Return a floor-placement repair for an explicitly selected model.
local tolerance = 0.002

local function lowestY(part)
    local frame, size = part.CFrame, part.Size
    local projectedHeight = math.abs(frame.RightVector.Y) * size.X
        + math.abs(frame.UpVector.Y) * size.Y + math.abs(frame.LookVector.Y) * size.Z
    return frame.Position.Y - projectedHeight / 2
end

local function isLevel(part)
    return (part.CFrame.UpVector - Vector3.yAxis).Magnitude <= 0.00001
end

local function isBlock(part)
    return part:IsA("Part") and part.Shape == Enum.PartType.Block
end

local function seatModel(model, base, support, expectedGap)
    local runService = game:GetService("RunService")
    assert(runService:IsStudio() and runService:IsEdit(), "Run in Studio Edit Mode")
    local selection = game:GetService("Selection"):Get()
    assert(#selection == 1 and selection[1] == model and model:IsA("Model")
        and model:IsDescendantOf(workspace), "Select the intended Workspace model")
    assert(base:IsA("BasePart") and base:IsDescendantOf(model) and base.Transparency < 1
        and (isBlock(base) or base:IsA("MeshPart")) and isLevel(base), "Expected a verified level visible base in the model")
    assert(isBlock(support) and support:IsDescendantOf(workspace) and not support:IsDescendantOf(model)
        and support.Anchored and support.CanCollide and isLevel(support), "Expected the verified flat anchored support outside the model")
    assert(type(expectedGap) == "number" and expectedGap > 0.05 and expectedGap <= 12, "Enter the measured positive gap in studs")

    local supportY = support.Position.Y + support.Size.Y / 2
    local baseY = lowestY(base)
    local gap = baseY - supportY
    assert(gap > 0.05 and math.abs(gap - expectedGap) <= tolerance, "Gap changed. Inspect the model again")
    for _, item in model:GetDescendants() do
        if item:IsA("BasePart") then
            assert(item.Anchored, "The repair expects anchored parts")
            if item ~= base and (item.Transparency < 1 or item.CanCollide) then
                assert(lowestY(item) > baseY + tolerance, "Confirm placement manually when multiple parts form the base")
            end
        elseif item:IsA("JointInstance") or item:IsA("WeldConstraint") or item:IsA("Constraint") then
            error("Use manual placement for a model with joints or constraints")
        end
    end

    local query = RaycastParams.new()
    query.FilterType = Enum.RaycastFilterType.Exclude
    query.FilterDescendantsInstances = {model}
    query.RespectCanCollide = true
    query.CollisionGroup = base.CollisionGroup
    query.IgnoreWater = true
    local x, y, z = base.Size.X * 0.45, -base.Size.Y / 2, base.Size.Z * 0.45
    for _, offset in {Vector3.new(0, y, 0), Vector3.new(-x, y, -z), Vector3.new(-x, y, z),
        Vector3.new(x, y, -z), Vector3.new(x, y, z)} do
        local point = base.CFrame:PointToWorldSpace(offset) + Vector3.yAxis * tolerance
        local hit = workspace:Raycast(point, -Vector3.yAxis * (gap + 2 * tolerance), query)
        assert(hit and hit.Instance == support, "The selected support is not clear below the entire sampled base")
    end

    local original = model:GetPivot()
    local destination = original - Vector3.yAxis * gap
    -- The Studio Command Bar records the edit for Undo.
    local ok, result = pcall(function()
        model:PivotTo(destination)
        local remainingGap = lowestY(base) - supportY
        local pivot = model:GetPivot()
        assert(math.abs(remainingGap) <= tolerance and (pivot.Position - destination.Position).Magnitude <= tolerance
            and (pivot.LookVector - original.LookVector).Magnitude <= tolerance
            and (pivot.UpVector - original.UpVector).Magnitude <= tolerance, "Placement readback did not match the requested move")
        return remainingGap
    end)
    if not ok then
        model:PivotTo(original)
        error(result)
    end

    print(string.format("STUDASSET3D_SEAT PASS model=%q base=%q support=%q before=%.3f after=%.3f",
        model:GetFullName(), base:GetFullName(), support:GetFullName(), gap, result))
    return result
end

return seatModel
