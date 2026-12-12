-- Connect a footpath specification provider to a local Studio plugin.
local RunService = game:GetService("RunService")

local function copyEntries(entries)
    local copy = table.clone(entries)
    for index, entry in ipairs(entries) do copy[index] = table.clone(entry) end
    return copy
end

local function createPathGridToolbar(plugin, previewPathGrid, getSpec)
    assert(typeof(plugin) == "Instance" and plugin:IsA("Plugin"), "Supply a Studio Plugin")
    assert(type(previewPathGrid) == "function" and type(getSpec) == "function",
        "Supply a path helper and a function returning the specification")

    local toolbar = plugin:CreateToolbar("StudAsset3D Path")
    local preview = toolbar:CreateButton("StudAsset3DPreviewPath", "Check the footpath layout", "", "Preview Path")
    local assemble = toolbar:CreateButton("StudAsset3DAssemblePath", "Place the previewed footpath", "", "Assemble Path")
    preview.ClickableWhenViewportHidden = false
    assemble.ClickableWhenViewportHidden = false

    local currentSpec
    local function run(action)
        if not RunService:IsEdit() then
            warn("Use the path toolbar in Studio Edit Mode")
            return
        end

        local ok, result, issues = pcall(function()
            if action == "preview" then
                currentSpec = nil
                local spec = table.clone(getSpec())
                if spec.sections then
                    spec.sections = copyEntries(spec.sections)
                elseif spec.runs or spec.landings then
                    if spec.landings then spec.landings = copyEntries(spec.landings) end
                    if spec.runs then
                        spec.runs = copyEntries(spec.runs)
                        for _, run in ipairs(spec.runs) do
                            if run.sections then run.sections = copyEntries(run.sections) end
                            if run.fromPort then run.fromPort = table.clone(run.fromPort) end
                            if run.toPort then run.toPort = table.clone(run.toPort) end
                        end
                    end
                else
                    spec.path = table.clone(spec.path)
                end
                local model, problems = previewPathGrid(spec, "preview")
                currentSpec = spec
                return model, problems
            end
            assert(currentSpec, "Preview the path before assembling it")
            local model, problems = previewPathGrid(currentSpec, "apply")
            if model then currentSpec = nil end
            return model, problems
        end)
        if not ok then
            warn(result)
            return
        end
        for _, issue in ipairs(issues) do
            warn(issue.code, issue.message)
        end
    end

    preview.Click:Connect(function() run("preview") end)
    assemble.Click:Connect(function() run("apply") end)
    return toolbar
end

return createPathGridToolbar
