-- Keep explicit viewport verdicts with the checked model revision for this Studio session.
return function(packageModule, importer)
    local http = game:GetService("HttpService")
    local reviews = _G.StudAsset3DImportVisualReviews
    if not reviews then
        reviews = setmetatable({}, {__mode = "k"})
        _G.StudAsset3DImportVisualReviews = reviews
    end

    local function pending(reason)
        return {status = "PENDING", reason = reason}
    end

    local function revision(model)
        if not model:IsA("Model") then
            return nil, "Select the single-mesh Model to record a release review."
        end
        -- The digest includes the geometry and texture references. This inspection writes no package.
        local package = packageModule.inspect(model, {allowHosted = true})
        if not package.digest then
            return nil, package.issues[1] or "Studio could not verify the model revision."
        end
        return package.digest
    end

    local function start(model, pairing, report)
        _G.StudAsset3DImportVisualReviewTarget = nil
        local digest, reason = revision(model)
        if not digest then
            report.reviewAvailability = pending(reason)
            return
        end
        local id = http:GenerateGUID(false):lower()
        _G.StudAsset3DImportVisualReviewTarget = {id = id, model = model, pairing = pairing, digest = digest}
        report.reviewId = id
    end

    local function blocked(reason)
        return {status = "BLOCKED", reason = reason}
    end

    local function record(options)
        if not game:GetService("RunService"):IsEdit() then
            return blocked("Record the visual review in Studio Edit Mode.")
        end
        local target = _G.StudAsset3DImportVisualReviewTarget
        local selected = game:GetService("Selection"):Get()
        if not target or target.id ~= options.reviewId or #selected ~= 1 or selected[1] ~= target.model then
            return blocked("Focus the same paired import again before recording its visual result.")
        end
        local verdict = options.verdict
        if verdict ~= "pass" and verdict ~= "fail" and verdict ~= "pending" then
            return blocked("Choose pass, fail, or pending.")
        end
        local reason = string.match(options.reason or "", "^%s*(.-)%s*$")
        if (utf8.len(reason) or math.huge) > 200 then return blocked("Use a reason with at most 200 characters.") end
        if verdict == "fail" and reason == "" then return blocked("Describe the observed visual defect.") end
        local model = target.model
        local comparison, pairing = importer.pairedMeasurement(model)
        local digest = comparison and comparison.target and comparison.target.status == "MEASURED" and revision(model)
        if not digest or digest ~= target.digest or pairing ~= target.pairing then
            _G.StudAsset3DImportVisualReviewTarget = nil
            return blocked("The model or its Blender pairing changed after focusing. Review the current revision.")
        end

        local defaults = {pass = "All required visual checks passed.", pending = "Complete the remaining visual checks."}
        local review = {
            status = string.upper(verdict), reason = if reason == "" then defaults[verdict] else reason,
            recordedAt = os.time(),
        }
        reviews[model] = {digest = digest, pairing = pairing, review = review}
        _G.StudAsset3DImportVisualReviewTarget = nil
        return {status = "RECORDED", model = model:GetFullName(), importVisualReview = review}
    end

    local function read(model, comparison, pairing)
        local entry = reviews[model]
        if not entry then
            if not comparison then return nil end
            return pending("Review the current Blender import in the viewport and record the result.")
        end
        if not comparison or not comparison.target or comparison.target.status ~= "MEASURED"
            or pairing ~= entry.pairing or revision(model) ~= entry.digest then
            local result = pending("The model or its Blender pairing changed. Repeat the visual review.")
            result.stale = true
            return result
        end
        return entry.review
    end

    return {start = start, record = record, read = read}
end
