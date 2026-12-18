-- Route one Studio selection using the existing MCP checkers.
local http = game:GetService("HttpService")

local function invalid(reason)
    return http:JSONEncode({status = "INVALID", reason = reason})
end

local function isGridPath(model)
    if model:GetAttribute("StudAsset3DPathPreview") or model:GetAttribute("PathGridX") ~= nil
        or model:GetAttribute("PathGridZ") ~= nil then
        return true
    end
    if model:GetAttribute("ModuleCount") == nil then return false end
    for _, child in model:GetChildren() do
        if child:GetAttribute("PathModule") ~= nil then return true end
    end
    return false
end

local function isGradedPath(model)
    if model:GetAttribute("StudAsset3DGradedPath") or model:GetAttribute("StudAsset3DGradedPreview") then
        return true
    end
    if model:GetAttribute("SectionCount") == nil or model:GetAttribute("IssueCount") == nil then return false end
    for _, child in model:GetChildren() do
        if child:GetAttribute("PathSection") ~= nil or child:GetAttribute("PathLanding") ~= nil then return true end
    end
    return false
end

local run = game:GetService("RunService")
if not run:IsStudio() or not run:IsEdit() then return invalid("Run in Studio Edit Mode.") end

local function inspectModel(model, quiet)
    local route, check = "asset", checkAsset
    if isGradedPath(model) then
        route, check = "graded_path", checkGradedPath
    elseif isGridPath(model) then
        route, check = "path", checkPath
    elseif pathOnly then
        return {status = "INVALID", reason = "Select a walkway assembled by the grid or graded path helper."}
    elseif wallKit.isWallKit(model) then
        return wallKit.inspectModel(model, quiet)
    end
    local encoded, contactProof = check(model, quiet)
    local report = http:JSONDecode(encoded)
    report.route = route
    return report, contactProof
end

if checkFolder then return http:JSONEncode(checkFolder(inspectModel)) end

local selected = game:GetService("Selection"):Get()
local model, clip
for _, item in selected do
    if item:IsA("Model") and not model then
        model = item
    elseif not pathOnly and item:IsA("KeyframeSequence") and not clip then
        clip = item
    else
        return invalid(if pathOnly then "Select one assembled walkway Model under Workspace."
            else "Select one Workspace Model or one editable KeyframeSequence with or without its Model.")
    end
end

if clip then
    local report = http:JSONDecode(prepareMotion())
    report.route = "motion"
    return http:JSONEncode(report)
end
if not model or not model:IsDescendantOf(workspace) then
    return invalid(if pathOnly then "Select one assembled walkway Model under Workspace."
        else "Select one Workspace Model or one editable KeyframeSequence under an animal Model.")
end
local report = inspectModel(model)
return http:JSONEncode(report)
