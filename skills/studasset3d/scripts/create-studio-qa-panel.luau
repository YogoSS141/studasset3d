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

local function focus(target, position, normal)
    if target then Selection:Set({target}) end
    local camera = workspace.CurrentCamera
    if not camera then return end
    local offset = Vector3.new(5, 4, 7)
    if normal then
        local tangent = math.abs(normal.Y) < 0.9 and normal:Cross(Vector3.yAxis) or normal:Cross(Vector3.xAxis)
        offset = normal * 4 + tangent.Unit * 2
    end
    camera.Focus = CFrame.new(position)
    camera.CFrame = CFrame.lookAt(position + offset, position)
end

local function addStudControls(list, widget, studChecker)
    local inspectButton = makeText("TextButton", list, "Inspect Selected Studs")
    inspectButton.Name = "InspectStuds"
    inspectButton.LayoutOrder = -5
    local previewButton = makeText("TextButton", list, "Preview Stud Repair")
    previewButton.Name = "PreviewStudRepair"
    previewButton.LayoutOrder = -4
    local applyButton = makeText("TextButton", list, "Apply Stud Repair")
    applyButton.Name = "ApplyStudRepair"
    applyButton.LayoutOrder = -3
    local status = makeText("TextLabel", list, "Select one asset model in Workspace")
    status.Name = "StudStatus"
    status.LayoutOrder = -2
    status.Size = UDim2.new(1, -12, 0, 58)

    local rows, plan, overlays = {}, nil, nil
    local function setApplyEnabled(enabled)
        applyButton.Interactable = enabled
        applyButton.BackgroundColor3 = enabled and Color3.fromRGB(41, 83, 62) or Color3.fromRGB(45, 49, 53)
    end
    local function clearPreview()
        if overlays then overlays:Destroy() end
        overlays = nil
        plan = nil
        setApplyEnabled(false)
    end
    local function clearRows()
        for _, row in rows do row:Destroy() end
        table.clear(rows)
    end
    local function addRow(name, text, position, normal, target)
        local row = makeText("TextButton", list, text)
        row.Name = name
        row.LayoutOrder = 3 + #rows
        table.insert(rows, row)
        row.Activated:Connect(function()
            if RunService:IsEdit() and target:IsDescendantOf(workspace) then focus(nil, position, normal) end
        end)
    end
    local function showReport(report)
        clearRows()
        status.Text = report.reason or string.format("%s • %d issues • %d reviews%s",
            report.status, report.issues, report.reviews,
            if #report.findings > 200 then "\nFirst 200 shown. Run the Command Bar checker for all findings." else "")
        for index = 1, math.min(#report.findings, 200) do
            local finding = report.findings[index]
            local at = finding.worldPosition
            addRow(finding.code, string.format("%s%s\n%s (%.2f, %.2f, %.2f)", finding.code,
                if finding.face then " • " .. finding.face else "", finding.subject.Name, at.X, at.Y, at.Z),
                finding.worldPosition, finding.worldNormal, finding.subject)
        end
    end
    local function selectedModel()
        local selected = Selection:Get()
        return if #selected == 1 then selected[1] else nil
    end
    local function showPlan(operationPlan)
        local previews = Instance.new("Folder")
        previews.Name = "StudAsset3DRepairPreview"
        previews.Archivable = false
        overlays = previews
        clearRows()
        local updated, added = 0, 0
        for _, operation in operationPlan.operations do
            local color = if operation.part then Color3.fromRGB(255, 169, 56) else Color3.fromRGB(65, 219, 168)
            local box = Instance.new("BoxHandleAdornment")
            box.Name = operation.name
            box.Archivable = false
            box.Adornee = operation.host
            box.CFrame = operation.host.CFrame:ToObjectSpace(operation.cframe)
            box.Size = operation.size
            box.Color3 = color
            box.Transparency = 0.55
            box.AlwaysOnTop = true
            box.ZIndex = 2
            box.Parent = previews
            if operation.part then updated += 1 else added += 1 end
            addRow("StudRepairOperation", string.format("%s %s • %s\nColumn %d, row %d",
                if operation.part then "Adjust" else "Add", operation.host.Name, operation.face,
                operation.column, operation.row), operation.cframe.Position, operation.normal, operation.host)
            rows[#rows].TextColor3 = color
        end
        previews.Parent = game:GetService("CoreGui")
        status.Text = string.format("Preview • %d to adjust • %d to add\nApply to record one Studio Undo.", updated, added)
        plan = operationPlan
        setApplyEnabled(true)
    end

    clearPreview()
    inspectButton.Activated:Connect(function()
        clearPreview()
        showReport(studChecker.inspect(selectedModel()))
    end)
    previewButton.Activated:Connect(function()
        clearPreview()
        local operationPlan = studChecker.planRepair(selectedModel())
        if operationPlan.blocked or #operationPlan.operations == 0 then
            showReport(operationPlan.report)
            status.Text = operationPlan.reason
            return
        end
        local ok = pcall(showPlan, operationPlan)
        if not ok then
            clearPreview()
            showReport(operationPlan.report)
            status.Text = "Studio could not display the preview."
        end
    end)
    applyButton.Activated:Connect(function()
        if not plan then return end
        local approved = plan
        clearPreview()
        if selectedModel() ~= approved.model then
            showReport(studChecker.inspect(selectedModel()))
            status.Text = "The selection changed. Preview again before applying."
            return
        end
        local applied, result = studChecker.applyRepair(approved)
        if applied then
            showReport(result)
            status.Text = "Repair applied and rechecked.\n" .. status.Text
        else
            showReport(studChecker.inspect(approved.model))
            status.Text = result
        end
    end)
    widget:GetPropertyChangedSignal("Enabled"):Connect(function()
        if not widget.Enabled and plan then
            showReport(plan.report)
            clearPreview()
        end
    end)
    return clearPreview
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
    local studChecker = dependencies.studChecker
    assert(studChecker == nil or (type(studChecker) == "table" and type(studChecker.inspect) == "function"
        and type(studChecker.planRepair) == "function" and type(studChecker.applyRepair) == "function"),
        "Supply a stud checker with inspect, planRepair, and applyRepair")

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

    local clearStudPreview
    if studChecker then
        clearStudPreview = addStudControls(list, widget, studChecker)
    end

    local runButton = makeText("TextButton", list, "Run Release Checks")
    local status = makeText("TextLabel", list, "Run in Studio Edit Mode")
    runButton.Name = "RunReleaseChecks"
    status.Name = "ReleaseStatus"
    runButton.LayoutOrder = -7
    status.LayoutOrder = -6
    local green = Color3.fromRGB(41, 83, 62)
    local red = Color3.fromRGB(116, 55, 52)
    local arena, rows = nil, {}

    local function addResult(label, passed, detail, show)
        local text = string.format("%s  %s\n%s", passed and "PASS" or "FAIL", label, detail)
        local row = makeText("TextButton", list, text)
        row.Name = label
        row.BackgroundColor3 = passed and green or red
        row.LayoutOrder = #rows + 1000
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
            if studChecker and arena.studs then
                for _, entry in ipairs({
                    {"Complete stud coverage", arena.studs.clean},
                    {"Missing underside stud", arena.studs.missing},
                }) do
                    local fixture = entry[2]
                    local report = studChecker.inspect(fixture.model)
                    local expected = fixture.slot and fixture.shell.CFrame:PointToWorldSpace(fixture.slot)
                    local finding
                    for _, item in ipairs(report.findings) do
                        if item.status == "ISSUE" then finding = item; break end
                    end
                    local passed
                    if expected then
                        passed = report.issues == 1 and finding ~= nil and finding.code == "MISSING_STUD"
                            and finding.subject == fixture.shell and finding.face == "Bottom"
                            and (finding.worldPosition - expected).Magnitude < 0.01
                    else
                        passed = report.issues == 0 and report.faces == 6
                    end
                    local detail = finding and string.format("%s on %s", finding.code, finding.face or finding.subject.Name)
                        or string.format("%d faces, %d issues, %d visual reviews", report.faces, report.issues, report.reviews)
                    if expected and not passed then
                        detail = "Expected one issue at the missing underside slot. " .. detail
                    end
                    addResult(entry[1], passed, detail, function()
                        focus(finding and finding.subject or (expected and fixture.shell) or fixture.model,
                            finding and finding.worldPosition or expected or fixture.shell.Position,
                            finding and finding.worldNormal or (expected and -fixture.shell.CFrame.UpVector))
                    end)
                end
            end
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
    plugin.Unloading:Connect(function()
        if clearStudPreview then clearStudPreview() end
        if arena then arena.destroy() end
    end)
    return widget
end

return createStudioQAPanel
