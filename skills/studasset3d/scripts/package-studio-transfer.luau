local serializer = game:GetService("SerializationService")
local encoder = game:GetService("EncodingService")

local function state()
    local value = _G.StudAsset3DPackageMcp
    if not value then
        value = {transfers = {}}
        _G.StudAsset3DPackageMcp = value
    end
    return value
end

local function result(model, status, report, reason)
    return {
        status = status, model = model:GetFullName(), name = model.Name, counts = report and report.counts,
        issues = report and report.issues, hosted = report and report.hosted,
        portability = report and report.portability, reason = reason,
    }
end

local function prepare(packageModule, preview, transferId, isCurrent)
    local model = preview.model
    local wrapper, report = packageModule.prepare(model, {allowHosted = preview.allowHosted})
    if not wrapper or report.digest ~= preview.digest then
        if wrapper then wrapper:Destroy() end
        local blocked = result(model, "BLOCKED", report, "The package contents changed. Preview the model again.")
        blocked.contentsChanged = true
        return blocked
    end

    local serialized, bytes = pcall(serializer.SerializeInstancesAsync, serializer, {wrapper})
    wrapper:Destroy()
    if not serialized then
        return result(model, "BLOCKED", report, "Studio could not serialize the package: " .. tostring(bytes))
    end
    local opened, instances = pcall(serializer.DeserializeInstancesAsync, serializer, bytes)
    if not opened then
        return result(model, "BLOCKED", report, "Studio could not reopen the package: " .. tostring(instances))
    end
    local imported, reopened
    if #instances == 1 then
        imported, reopened = packageModule.verify(instances[1])
    end
    for _, instance in instances do instance:Destroy() end
    if not imported or reopened.digest ~= preview.digest then
        return result(model, "BLOCKED", reopened or report, "The serialized package did not pass Studio's reimport check.")
    end
    if not isCurrent() then
        return result(model, "BLOCKED", report, "The export targets or selection changed during verification.")
    end

    local encoded = buffer.tostring(encoder:Base64Encode(bytes))
    local transfers = state().transfers
    transfers[transferId] = encoded
    -- Normally the client clears the bytes immediately. Release them if it disconnects.
    task.delay(300, function()
        if transfers[transferId] == encoded then transfers[transferId] = nil end
    end)
    local digest = buffer.tostring(encoder:ComputeBufferHash(bytes, Enum.HashAlgorithm.Sha256))
    local reply = result(model, "PACKAGE_READY", report)
    reply.bytes = buffer.len(bytes)
    reply.encodedLength = #encoded
    reply.sha256 = string.gsub(digest, ".", function(byte)
        return string.format("%02x", string.byte(byte))
    end)
    return reply
end

return {state = state, result = result, prepare = prepare}
