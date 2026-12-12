-- Connect a footpath specification provider to a local Studio plugin.
local RunService = game:GetService("RunService")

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
                    spec.sections = table.clone(spec.sections)
                    for index, section in ipairs(spec.sections) do spec.sections[index] = table.clone(section) end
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
