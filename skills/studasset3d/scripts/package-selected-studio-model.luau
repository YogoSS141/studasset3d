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

local state = _G.StudAsset3DPackageMcp
if not state then
    state = {transfers = {}}
    _G.StudAsset3DPackageMcp = state
end

local path = model:GetFullName()
local function reportResult(status, report, reason)
    return {
        status = status, model = path, name = model.Name, counts = report and report.counts,
        issues = report and report.issues, hosted = report and report.hosted, reason = reason,
    }
end
local packageModule = loadAssetPackage()
if not approvedPreview then
    state.preview = nil
    local report = packageModule.inspect(model, {allowHosted = allowHosted})
    if not report.ok then
        return encode(reportResult("BLOCKED", report, "Review the package findings before exporting."))
    end
    local preview = {
        id = http:GenerateGUID(false):lower(), model = model, path = path,
        pivot = model:GetPivot(), digest = report.digest, allowHosted = allowHosted,
    }
    state.preview = preview
    local result = reportResult("PACKAGE_PREVIEW", report)
    result.previewId = preview.id
    return encode(result)
end

local preview = state.preview
if not preview or preview.id ~= approvedPreview then
    return encode(reportResult("BLOCKED", nil, "This export preview is no longer active. Preview the model again."))
end
if preview.model ~= model or preview.path ~= path or preview.pivot ~= model:GetPivot() then
    state.preview = nil
    return encode(reportResult("BLOCKED", nil, "The selected model or its placement changed. Preview it again."))
end

local wrapper, report = packageModule.prepare(model, {allowHosted = preview.allowHosted})
if not wrapper or report.digest ~= preview.digest then
    if wrapper then wrapper:Destroy() end
    state.preview = nil
    return encode(reportResult("BLOCKED", report, "The package contents changed. Preview the model again."))
end

local serializer = game:GetService("SerializationService")
local encoder = game:GetService("EncodingService")
local serialized, bytes = pcall(serializer.SerializeInstancesAsync, serializer, {wrapper})
wrapper:Destroy()
if not serialized then
    return encode(reportResult("BLOCKED", report, "Studio could not serialize the package: " .. tostring(bytes)))
end
local opened, instances = pcall(serializer.DeserializeInstancesAsync, serializer, bytes)
if not opened then
    return encode(reportResult("BLOCKED", report, "Studio could not reopen the package: " .. tostring(instances)))
end
local imported, reopened
if #instances == 1 then
    imported, reopened = packageModule.verify(instances[1])
end
for _, instance in instances do instance:Destroy() end
if not imported or reopened.digest ~= preview.digest then
    return encode(reportResult("BLOCKED", reopened or report, "The serialized package did not pass Studio's reimport check."))
end

local current = game:GetService("Selection"):Get()
if state.preview ~= preview or #current ~= 1 or current[1] ~= model then
    return encode(reportResult("BLOCKED", report, "The export preview or selection changed during verification."))
end

local encoded = buffer.tostring(encoder:Base64Encode(bytes))
state.transfers[transferId] = encoded
-- Normally the client clears the bytes immediately. Release them if it disconnects.
task.delay(300, function()
    if state.transfers[transferId] == encoded then
        state.transfers[transferId] = nil
    end
end)
local digest = buffer.tostring(encoder:ComputeBufferHash(bytes, Enum.HashAlgorithm.Sha256))
local sha256 = string.gsub(digest, ".", function(byte)
    return string.format("%02x", string.byte(byte))
end)
local result = reportResult("PACKAGE_READY", report)
result.bytes = buffer.len(bytes)
result.encodedLength = #encoded
result.sha256 = sha256
return encode(result)
