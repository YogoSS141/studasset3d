local RunService = game:GetService("RunService")
local Selection = game:GetService("Selection")

local function makeText(className, parent, content)
    local item = Instance.new(className)
    item.Text = content
    item.TextSize = 14
    item.Font = Enum.Font.GothamMedium
    item.TextColor3 = Color3.fromRGB(229, 233, 238)
    item.BackgroundColor3 = Color3.fromRGB(52, 61, 70)
    item.BorderSizePixel = 0
    item.Size = UDim2.new(1, -12, 0, 44)
    item.TextWrapped = true
    item.Parent = parent
    return item
end

local function focus(target, position)
    if target then Selection:Set({target}) end
    local camera = workspace.CurrentCamera
    camera.Focus = CFrame.new(position)
    camera.CFrame = CFrame.lookAt(position + Vector3.new(5, 4, 7), position)
end

local function measurePath(previewPath, spec, expected)
    local preview, issues = previewPath(spec)
    local counts = table.clone(expected)
    local passed = preview:GetAttribute("ModuleCount") == 3
    for _, issue in ipairs(issues) do
        local remaining = counts[issue.code]
        if not remaining or remaining == 0
            or ((issue.code == "seam_gap" or issue.code == "seam_overlap") and math.abs(issue.distance - 1) > 0.01) then
            passed = false
        else
            counts[issue.code] -= 1
        end
    end
    for _, count in pairs(counts) do passed = passed and count == 0 end
    return passed, string.format("%d findings", #issues)
end

local function measureMotion(arena, checker, key, expectedSlide)
    local result = arena.runMotion(checker, key)
    local passed = result.samples == 4 and result.contactWindows == 1
    if expectedSlide then
        local issue = result.issues[1]
        passed = passed and #result.issues == 1 and issue.code == "foot_slide"
            and issue.bodyPart == "PlantedFoot" and math.abs(issue.time - 0.2) <= 0.001
    else
        passed = passed and #result.issues == 0
    end
    return result, passed
end

local function createStudioQAPanel(plugin, dependencies, origin)
    assert(typeof(plugin) == "Instance" and plugin:IsA("Plugin"), "Supply a Studio Plugin")
    local build, preview, checker = dependencies.build, dependencies.preview, dependencies.checker
    assert(type(build) == "function" and type(preview) == "function" and type(checker) == "table",
        "Supply the arena builder, path helper, and motion checker")
    assert(dependencies.gaitCases == nil or type(dependencies.gaitCases) == "function",
        "gaitCases must provide repeatable gait fixtures")

    local toolbar = plugin:CreateToolbar("StudAsset3D QA")
    local toggle = toolbar:CreateButton("StudAsset3DQA", "Open the Studio QA panel", "", "Asset QA")
    local widget = plugin:CreateDockWidgetPluginGuiAsync("StudAsset3DQAResults",
        DockWidgetPluginGuiInfo.new(Enum.InitialDockState.Right, false, true, 330, 430, 260, 270))
    widget.Title = "StudAsset3D QA"

    local list = Instance.new("ScrollingFrame")
    list.BackgroundColor3 = Color3.fromRGB(32, 37, 42)
    list.BorderSizePixel = 0
    list.Size = UDim2.fromScale(1, 1)
    list.CanvasSize = UDim2.fromOffset(0, 0)
    list.AutomaticCanvasSize = Enum.AutomaticSize.Y
    list.ScrollBarThickness = 5
    list.Parent = widget
    local layout = Instance.new("UIListLayout")
    layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
    layout.SortOrder = Enum.SortOrder.LayoutOrder
    layout.Padding = UDim.new(0, 5)
    layout.Parent = list

    local runButton = makeText("TextButton", list, "Run Arena Checks")
    local status = makeText("TextLabel", list, "Run in Studio Edit Mode")
    runButton.LayoutOrder = 1
    status.LayoutOrder = 2
    local green = Color3.fromRGB(41, 83, 62)
    local red = Color3.fromRGB(116, 55, 52)
    local arena, rows = nil, {}

    local function addResult(label, passed, detail, show)
        local text = string.format("%s  %s\n%s", passed and "PASS" or "FAIL", label, detail)
        local row = makeText("TextButton", list, text)
        row.BackgroundColor3 = passed and green or red
        row.LayoutOrder = #rows + 3
        table.insert(rows, {button = row, passed = passed})
        row.Activated:Connect(function()
            if not RunService:IsEdit() or not arena or arena.model.Parent ~= workspace then return end
            local ok, reason = pcall(show)
            if not ok then status.Text = tostring(reason) end
        end)
    end

    local function run()
        if not RunService:IsEdit() then
            status.Text = "Run in Studio Edit Mode"
            return
        end
        for _, row in ipairs(rows) do row.button:Destroy() end
        rows = {}
        if arena then arena.destroy() end
        arena = nil
        local ok, reason = pcall(function()
            arena = build(origin)
            for _, path in ipairs({
                {"Clear walkway", "clean", {}},
                {"Gap between panels", "gap", {seam_gap = 2}},
                {"Overlapping panels", "overlap", {seam_overlap = 2, module_overlap = 2}},
            }) do
                local spec = arena.path[path[2]]
                local passed, detail = measurePath(preview, spec, path[3])
                addResult(path[1], passed, detail, function()
                    local model, issues = preview(spec)
                    local issue = issues[1]
                    local target = issue and model:FindFirstChild(issue.label) or model
                    focus(target, issue and issue.frame.Position or model:GetBoundingBox().Position)
                end)
            end
            for _, movement in ipairs({{"Stable paw", "planted", false}, {"Sliding paw", "slide", true}}) do
                local key = movement[2]
                local fixture = arena.motion[key]
                local result, passed = measureMotion(arena, checker, key, movement[3])
                local issue = result.issues[1]
                if issue then checker.mark(result, fixture.markers) end
                addResult(movement[1], passed,
                    issue and string.format("%s at %.2f s", issue.detail, issue.time) or "No contact errors",
                    function()
                        local target = issue and fixture.rig:FindFirstChild(issue.bodyPart, true) or fixture.rig
                        focus(target, issue and issue.position or fixture.rig:GetPivot().Position)
                    end)
            end
            if dependencies.gaitCases then
                for _, gait in ipairs(dependencies.gaitCases(arena.model, origin)) do
                    local case = gait.case
                    local result = gait.check(case)
                    addResult(gait.label, result.passed, result.detail, function()
                        case.present(result.focusTime)
                        focus(result.target, case.sole(result.target.Name))
                    end)
                end
            end
            preview(arena.path.gap)
            local count = 0
            for _, row in ipairs(rows) do if row.passed then count += 1 end end
            status.Text = string.format("%d of %d checks passed. Select a result to inspect it.", count, #rows)
        end)
        if not ok then status.Text = tostring(reason) end
    end

    runButton.Activated:Connect(run)
    toggle.Click:Connect(function() widget.Enabled = not widget.Enabled end)
    widget:GetPropertyChangedSignal("Enabled"):Connect(function() toggle:SetActive(widget.Enabled) end)
    plugin.Unloading:Connect(function() if arena then arena.destroy() end end)
    return widget
end

return createStudioQAPanel
