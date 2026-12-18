-- Studio-only adornments for the current placement preview.
local core = game:GetService("CoreGui")
local assetService = game:GetService("AssetService")
local folderName = "StudAsset3DSeatImportViewport"
local ghostColor = Color3.fromRGB(218, 159, 255)
local supportColor = Color3.fromRGB(116, 234, 163)
local blockerColor = Color3.fromRGB(255, 99, 90)

local function clear()
    local folder = _G.StudAsset3DSeatImportViewport
    if not folder then return end
    _G.StudAsset3DSeatImportViewport = nil
    if folder.Parent == core then folder:Destroy() end
end

local function outline(folder, name, part, color)
    local box = Instance.new("SelectionBox")
    box.Name = name
    box.Adornee = part
    box.Color3 = color
    box.SurfaceTransparency = 1
    box.LineThickness = 0.035
    box.Parent = folder
end

local function meshLines(mesh, scale)
    local faces = mesh:GetFaces()
    if #faces > 12000 then return nil end
    local vertices, indices, byPosition = {}, {}, {}
    for _, id in mesh:GetVertices() do
        local position = mesh:GetPosition(id) * scale
        local index = byPosition[position]
        if not index then
            table.insert(vertices, position)
            index = #vertices
            byPosition[position] = index
        end
        indices[id] = index
    end

    local edges = {}
    local function addEdge(first, second, normal)
        local a, b = math.min(first, second), math.max(first, second)
        local key = a * #vertices + b
        local edge = edges[key]
        if edge then
            edge.boundary = false
            edge.crease = edge.crease or edge.normal:Dot(normal) < 0.95
        else
            edges[key] = {a = a, b = b, normal = normal, boundary = true}
        end
    end

    for _, face in faces do
        local ids = mesh:GetFaceVertices(face)
        local a, b, c = indices[ids[1]], indices[ids[2]], indices[ids[3]]
        local normal = (vertices[b] - vertices[a]):Cross(vertices[c] - vertices[a])
        if normal.Magnitude > 0 then
            normal = normal.Unit
            addEdge(a, b, normal)
            addEdge(b, c, normal)
            addEdge(c, a, normal)
        end
    end

    local lines = {}
    for _, edge in edges do
        if edge.boundary or edge.crease then
            table.insert(lines, vertices[edge.a])
            table.insert(lines, vertices[edge.b])
        end
    end
    return if #lines > 0 then lines else nil
end

local function destinationLines(target)
    if math.min(target.meshSize.X, target.meshSize.Y, target.meshSize.Z) <= 0 then return nil end
    local opened, mesh = pcall(assetService.CreateEditableMeshAsync, assetService, target.content)
    if not opened or not mesh then return nil end
    local read, lines = pcall(meshLines, mesh, target.size / target.meshSize)
    mesh:Destroy()
    return if read then lines else nil
end

local function drawDestination(folder, target, drop)
    local lines = destinationLines(target)
    local offset = target.frame:VectorToObjectSpace(-Vector3.yAxis * drop)
    if lines and #lines <= 2000 then
        local ghost = Instance.new("Folder")
        ghost.Name = "Destination Ghost"
        ghost.Parent = folder
        for index = 1, #lines, 2 do
            local start, finish = lines[index] + offset, lines[index + 1] + offset
            local segment = Instance.new("LineHandleAdornment")
            segment.Adornee = target.mesh
            segment.CFrame = CFrame.lookAt(start, finish)
            segment.Length = (finish - start).Magnitude
            segment.Color3 = ghostColor
            segment.Transparency = 0.05
            segment.AlwaysOnTop = true
            segment.ZIndex = 1
            segment.Thickness = 3
            segment.Parent = ghost
        end
        return "MESH_OUTLINE"
    end

    local bounds = Instance.new("BoxHandleAdornment")
    bounds.Name = "Destination Bounds"
    bounds.Adornee = target.mesh
    bounds.CFrame = CFrame.new(offset)
    bounds.Size = target.size
    bounds.Color3 = ghostColor
    bounds.Transparency = 0.86
    bounds.AlwaysOnTop = true
    bounds.ZIndex = 1
    bounds.Parent = folder
    return "BOUNDS"
end

local function drawContact(folder, target, drop)
    local support = target.support
    outline(folder, "Support Outline", support, supportColor)
    for _, sample in target.points do
        local marker = Instance.new("SphereHandleAdornment")
        marker.Name = "Contact Point"
        marker.Adornee = support
        marker.CFrame = CFrame.new(support.CFrame:PointToObjectSpace(sample - Vector3.yAxis * drop))
        marker.Radius = 0.064
        marker.Color3 = supportColor
        marker.AlwaysOnTop = true
        marker.ZIndex = 2
        marker.Parent = folder
    end
end

local function frameIfOffscreen(part)
    local camera = workspace.CurrentCamera
    if not camera then return end
    local _, visible = camera:WorldToViewportPoint(part.Position)
    if visible then return end
    local center = part.Position
    local direction = Vector3.new(2, 1.5, 3).Unit
    camera.CFrame = CFrame.lookAt(center + direction * math.max(part.Size.Magnitude * 1.5, 6), center)
    camera.Focus = CFrame.new(center)
end

local function show(target, drop, blocker, isCurrent, lifetime)
    local folder = Instance.new("Folder")
    folder.Name = folderName
    folder.Archivable = false
    local ok, report = pcall(function()
        local presentation
        if blocker then
            outline(folder, "Blocking Obstacle", blocker, blockerColor)
            presentation = {status = "SHOWN", blocker = true}
        else
            local destination = drawDestination(folder, target, drop)
            drawContact(folder, target, drop)
            presentation = {status = "SHOWN", destination = destination, contactPoints = #target.points}
        end
        if not isCurrent() then return {status = "STALE"} end
        if core:FindFirstChild(folderName) then
            return {status = "UNAVAILABLE", reason = "The viewport marker name is already in use."}
        end
        folder.Parent = core
        _G.StudAsset3DSeatImportViewport = folder
        task.delay(lifetime, function()
            if _G.StudAsset3DSeatImportViewport == folder then clear() end
        end)
        frameIfOffscreen(if blocker then blocker else target.mesh)
        return presentation
    end)
    if not ok or report.status ~= "SHOWN" then
        if _G.StudAsset3DSeatImportViewport == folder then _G.StudAsset3DSeatImportViewport = nil end
        folder:Destroy()
    end
    return if ok then report else {status = "UNAVAILABLE", reason = "Studio could not display the placement markers."}
end

return {clear = clear, show = show}

