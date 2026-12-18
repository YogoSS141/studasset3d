-- Executed by inspect-studio-mcp.py with the packaged AssetPackage module in scope.
local http = game:GetService("HttpService")
local function encode(report)
    return http:JSONEncode(report)
end

local runService = game:GetService("RunService")
if not runService:IsStudio() or not runService:IsEdit() then
    return encode({status = "INVALID", reason = "Run in Studio Edit Mode."})
end
local selected = game:GetService("Selection"):Get()
local model = selected[1]
if #selected ~= 1 or not model:IsA("Model") or not model:IsDescendantOf(workspace) then
    return encode({status = "INVALID", reason = "Select exactly one Model under Workspace."})
end

local transfer = loadPackageTransfer()
local state = transfer.state()
local path = model:GetFullName()
local packageModule = loadAssetPackage()
if not approvedPreview then
    state.preview = nil
    local report = packageModule.inspect(model, {allowHosted = allowHosted})
    report.portability.glbImport = loadGlbImport().read(model, report.portability)
    if not report.ok then
        return encode(transfer.result(model, "BLOCKED", report, "Review the package findings before exporting."))
    end
    local preview = {
        id = http:GenerateGUID(false):lower(), model = model, path = path,
        pivot = model:GetPivot(), digest = report.digest, allowHosted = allowHosted,
    }
    state.preview = preview
    local result = transfer.result(model, "PACKAGE_PREVIEW", report)
    result.previewId = preview.id
    return encode(result)
end

local preview = state.preview
if not preview or preview.id ~= approvedPreview then
    return encode(transfer.result(model, "BLOCKED", nil, "This export preview is no longer active. Preview the model again."))
end
if preview.model ~= model or preview.path ~= path or preview.pivot ~= model:GetPivot() then
    state.preview = nil
    return encode(transfer.result(model, "BLOCKED", nil, "The selected model or its placement changed. Preview it again."))
end

local function stillSelected()
    local current = game:GetService("Selection"):Get()
    return state.preview == preview and #current == 1 and current[1] == model
end

local result = transfer.prepare(packageModule, preview, transferId, stillSelected)
if result.contentsChanged then state.preview = nil end
result.contentsChanged = nil
return encode(result)
