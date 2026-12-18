-- Runs in Studio Edit Mode through the selection router.
local maxModels = 40
local maxFindings = 6
local markerName = "StudAsset3DFolderFinding"

local function invalid(reason)
    return {status = "INVALID", reason = reason}
end

local function findingsFor(report)
    if report.route ~= "asset" then
        for _, finding in report.findings or {} do finding.status = finding.status or "ISSUE" end
        return report.findings or {}, report.findingCount or #(report.findings or {})
    end

    local structure, studs = report.structure, report.studs
    if not structure or not studs then return {}, 0 end
    local findings = {}
    for _, status in {"ISSUE", "REVIEW"} do
        for _, finding in studs.findings do
            if finding.status == status then table.insert(findings, finding) end
        end
        for _, finding in structure.findings do
            if finding.status == status then
                finding.code = finding.category
                table.insert(findings, finding)
            end
        end
    end
    local needsKind = studs.status == "INVALID" and studs.reason ~= nil
    if needsKind then
        table.insert(findings, {status = "REVIEW", code = "STUD_RULE", detail = studs.reason})
    end
    return findings, structure.issues + structure.reviews + studs.issues + studs.reviews + (if needsKind then 1 else 0)
end

local function inspectSafely(inspectModel, model)
    local ok, report, contactProof = pcall(inspectModel, model, true)
    if ok then return report, contactProof end
    return {status = "ERROR", reason = tostring(report)}
end

local function modelStillInFolder(model, folder, modelPath, folderPath)
    local parent = model.Parent
    while parent and parent ~= folder and parent:IsA("Folder") do parent = parent.Parent end
    return parent == folder and folder:IsDescendantOf(workspace)
        and folder:GetFullName() == folderPath and model:GetFullName() == modelPath
end

local function takeSeatRefresh(id)
    local refresh = _G.StudAsset3DSeatReleaseRefresh
    if not refresh or refresh.id ~= id or refresh.expires <= os.clock() then return nil end
    _G.StudAsset3DSeatReleaseRefresh = nil
    local source = refresh.source
    if not modelStillInFolder(source.model, source.folder, source.modelPath, source.folderPath) then return nil end
    return source
end

local function scan(inspectModel, options, pairedMeasurement, traversalEvidence, importVisualReviews, readRestore, wallVisual, wallRestore)
    local scanId = options.scanId
    local previous = _G.StudAsset3DFolderScan
    local folder, seatSource
    if options.seatRefreshId then
        seatSource = takeSeatRefresh(options.seatRefreshId)
        if not seatSource then return invalid("The placement's source folder changed or expired. Check the folder again.") end
        folder = seatSource.folder
    else
        local selection = game:GetService("Selection"):Get()
        folder = selection[1]
        if #selection ~= 1 or not folder:IsA("Folder") or not folder:IsDescendantOf(workspace) then
            return invalid("Select one asset Folder under Workspace in Edit Mode.")
        end
    end
    if options.retestPreviewId then
        local retest = if options.wallRetest then _G.StudAsset3DWallRetests else _G.StudAsset3DWalkwayRetests
        if not retest or retest.id ~= options.retestPreviewId or retest.folder ~= folder then
            return invalid("Select the original retest folder to refresh its release readiness.")
        end
    end

    local folders, models, ignored = {folder}, {}, 0
    while #folders > 0 do
        for _, child in table.remove(folders):GetChildren() do
            if child:IsA("Folder") then
                table.insert(folders, child)
            elseif child:IsA("Model") then
                table.insert(models, child)
                if #models > maxModels then
                    return invalid("Choose a folder with at most " .. maxModels .. " asset models per check.")
                end
            else
                ignored += 1
            end
        end
    end
    if #models == 0 then return invalid("The selected folder has no Models to check.") end
    table.sort(models, function(a, b) return a:GetFullName() < b:GetFullName() end)

    local totals = {PASS = 0, ISSUE = 0, REVIEW = 0, INVALID = 0, ERROR = 0}
    local assets, seatRevisions = {}, {}
    for index, model in ipairs(models) do
        local report, contactProof = inspectSafely(inspectModel, model)
        local findings, total = findingsFor(report)
        local shown = {}
        for findingIndex = 1, math.min(#findings, maxFindings) do
            shown[findingIndex] = findings[findingIndex]
        end
        local revision = contactProof and contactProof.revision
        if revision and revision.reason == "sampled_gap_above_support" then
            for _, finding in shown do
                if finding.code == "SUPPORT" and finding.status == "ISSUE" and finding.path == revision.mesh:GetFullName() then
                    finding.previewSeat = true
                    seatRevisions[index] = revision
                end
            end
        end
        local asset = {
            path = model:GetFullName(), name = model.Name, status = report.status, route = report.route, reason = report.reason,
            findings = shown, omittedFindings = math.max(0, total - #shown),
        }
        if report.structure then
            for _, support in report.structure.support do
                if support.method == "mesh_surface" then
                    if not asset.meshSupport then asset.meshSupport = {} end
                    table.insert(asset.meshSupport, support)
                end
            end
        end
        if pairedMeasurement then
            local kind = model:GetAttribute("StudAsset3DKind")
            if type(kind) == "string" then asset.kind = kind end
            asset.reviewCodes = {}
            for _, finding in findings do
                if finding.status == "REVIEW" then asset.reviewCodes[finding.code] = true end
            end
            asset.reviewCoverageComplete = #findings == total
            local ok, comparison, pairing = pcall(pairedMeasurement, model)
            asset.importPair = if ok then comparison else {reason = "Studio could not remeasure the paired import."}
            asset.importVisualReview = importVisualReviews.read(model, asset.importPair, pairing)
        end
        if readRestore and report.route == "asset" then
            local ok, evidence = pcall(readRestore, model)
            asset.restoreCheck = if ok then evidence
                else {status = "REVIEW", reason = "Studio could not recheck the saved GLB restoration."}
        end
        if report.route == "wall_kit" then
            asset.wallCheck = {status = report.status, reason = report.reason,
                modules = report.modules, seams = report.seams, doorways = report.doorways,
                toleranceStuds = report.toleranceStuds}
            asset.kind = "inanimate"
            if wallVisual then asset.wallVisualSnapshot = wallVisual.read(model) end
        end
        if wallRestore then asset.wallRestoreSnapshot = wallRestore.read(model) end
        if traversalEvidence and (report.route == "graded_path" or report.route == "wall_kit") then
            local ok, evidence = pcall(traversalEvidence.review, model)
            asset.traversalPath = traversalEvidence.workspacePath(model)
            asset.traversalCheck = if ok and type(evidence) == "table" and type(evidence.status) == "string" then evidence
                else {status = "INCOMPLETE", reason = "Studio could not verify the avatar traversal evidence."}
        end
        assets[index] = asset
        totals[report.status] += 1
    end

    if seatSource and (_G.StudAsset3DFolderScan ~= previous
        or not modelStillInFolder(seatSource.model, folder, seatSource.modelPath, seatSource.folderPath)) then
        return invalid("The source folder changed or a newer scan completed during the refresh. Check the folder again.")
    end
    _G.StudAsset3DFolderScan = {
        id = scanId, folder = folder, path = folder:GetFullName(),
        expires = os.clock() + 600, models = models, assets = assets, seatRevisions = seatRevisions,
    }
    local status = if totals.ISSUE > 0 then "ISSUE" elseif totals.PASS == #assets then "PASS" else "REVIEW"
    return {status = status, scanId = scanId, folder = folder:GetFullName(), totals = totals, ignored = ignored, assets = assets}
end

local function vector(values)
    return values and Vector3.new(table.unpack(values))
end

local function sameFinding(a, b)
    for _, key in {"status", "code", "path", "face", "detail", "module", "nextModule", "run", "section", "landing",
        "edge", "blocker", "distance", "available", "required", "measured", "limit",
        "gapStuds", "acrossStuds", "heightStuds"} do
        if a[key] ~= b[key] then return false end
    end
    return vector(a.position) == vector(b.position) and vector(a.normal) == vector(b.normal)
end

local function isCurrentScan(scan, scanId)
    return scan and _G.StudAsset3DFolderScan == scan and scan.id == scanId and scan.expires > os.clock()
end

local function focus(inspectModel, options, openSeat)
    local previous = _G.StudAsset3DFolderScan
    if not isCurrentScan(previous, options.scanId) then
        return invalid("The folder results expired or were replaced. Check the folder again.")
    end
    local asset = previous.assets[options.assetIndex]
    local chosen = asset and asset.findings[options.findingIndex]
    if not chosen then return invalid("Choose an asset and finding from the returned folder results.") end
    local model, folder = previous.models[options.assetIndex], previous.folder
    if not modelStillInFolder(model, folder, asset.path, previous.path) then
        return invalid("The model or folder moved. Check the folder again.")
    end
    if options.previewSeat then
        local revision = previous.seatRevisions and previous.seatRevisions[options.assetIndex]
        if not chosen.previewSeat or not revision then
            return invalid("Choose a numbered mesh floor-gap finding marked for a placement preview.")
        end
        local report = openSeat({
            model = model,
            revision = revision,
            releaseSource = {model = model, folder = folder, modelPath = asset.path, folderPath = previous.path},
            isCurrent = function()
                return isCurrentScan(previous, options.scanId)
                    and modelStillInFolder(model, folder, asset.path, previous.path)
            end,
        })
        report.scanId, report.assetIndex, report.findingIndex = options.scanId, options.assetIndex, options.findingIndex
        return report
    end

    local report = inspectSafely(inspectModel, model)
    local findings = findingsFor(report)
    local current
    if report.route == asset.route then
        for _, finding in findings do
            if sameFinding(chosen, finding) then
                current = finding
                break
            end
        end
    end
    if not current then return invalid("The finding changed. Check the folder again.") end

    local camera = workspace.CurrentCamera
    if not camera then return invalid("Studio has no active viewport camera.") end
    local position = vector(current.position)
    local center, size = model:GetBoundingBox()
    local direction = Vector3.new(2, 1.6, 3).Unit
    local normal = vector(current.normal)
    local offset = if normal then normal * 4 + direction * 2
        elseif position then direction * 7 else direction * math.max(size.Magnitude, 6)
    local target = position or center.Position
    camera.CFrame = CFrame.lookAt(target + offset, target)
    camera.Focus = CFrame.new(target)

    local core = game:GetService("CoreGui")
    local oldMarker = core:FindFirstChild(markerName)
    if oldMarker and oldMarker:GetAttribute(markerName) == true then
        oldMarker:Destroy()
        oldMarker = nil
    end
    local marked = false
    if position and not oldMarker then
        local part = model:FindFirstChildWhichIsA("BasePart", true)
        if part then
            local marker = Instance.new("SphereHandleAdornment")
            marker.Name = markerName
            marker:SetAttribute(markerName, true)
            marker.Archivable = false
            marker.Adornee = part
            marker.CFrame = CFrame.new(part.CFrame:PointToObjectSpace(position))
            marker.Radius = 0.2
            marker.Color3 = if current.status == "ISSUE" then Color3.fromRGB(251, 59, 61) else Color3.fromRGB(250, 170, 45)
            marker.AlwaysOnTop = true
            marker.ZIndex = 6
            marker.Parent = core
            marked = true
        end
    end
    return {status = "FOCUSED", model = asset.path, finding = current, exactLocation = position ~= nil, marked = marked}
end

return function(inspectModel, options, pairedMeasurement, traversalEvidence, importVisualReviews, readRestore, openSeat, wallVisual, wallRestore)
    if options.assetIndex then return focus(inspectModel, options, openSeat) end
    return scan(inspectModel, options, pairedMeasurement, traversalEvidence, importVisualReviews, readRestore, wallVisual, wallRestore)
end
