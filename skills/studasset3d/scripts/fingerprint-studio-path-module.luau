local http = game:GetService("HttpService")
local encoding = game:GetService("EncodingService")

return function(root)
    local entries = {}
    local pivot = root:GetPivot()
    local parts = if root:IsA("BasePart") then {root} else root:GetDescendants()
    for _, part in parts do
        if not part:IsA("BasePart") then continue end
        local path = {}
        local child = part
        while child ~= root do
            table.insert(path, 1, child.Name)
            child = child.Parent
        end
        local frame = {pivot:ToObjectSpace(part.CFrame):GetComponents()}
        for index, component in frame do
            frame[index] = math.round(component * 10000)
        end
        table.insert(entries, http:JSONEncode({
            path, part.ClassName, frame, {part.Size.X, part.Size.Y, part.Size.Z}, part.Anchored,
            part.CanCollide, part.CanQuery, part.CanTouch, part.CollisionGroup,
            if part:IsA("Part") then part.Shape.Name else "",
            if part:IsA("MeshPart") then part.MeshId else "",
            if part:IsA("MeshPart") or part:IsA("PartOperation") then part.CollisionFidelity.Name else "",
        }))
    end
    table.sort(entries)
    local digest = encoding:ComputeStringHash(table.concat(entries, "\n"), Enum.HashAlgorithm.Sha256)
    return (string.gsub(digest, ".", function(byte)
        return string.format("%02x", string.byte(byte))
    end))
end
