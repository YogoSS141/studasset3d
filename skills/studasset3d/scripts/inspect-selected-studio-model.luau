-- Executed by inspect-studio-mcp.py with the two packaged checkers in scope.
local function encode(report)
    return game:GetService("HttpService"):JSONEncode(report)
end

local runService = game:GetService("RunService")
if not runService:IsStudio() or not runService:IsEdit() then
    return encode({status = "INVALID", reason = "Run in Studio Edit Mode."})
end

local model = checkedModel
if model == nil then
    local selected = game:GetService("Selection"):Get()
    if #selected == 1 then model = selected[1] end
end
if typeof(model) ~= "Instance" or not model:IsA("Model") or not model:IsDescendantOf(workspace) then
    return encode({status = "INVALID", reason = "Select exactly one Model under Workspace."})
end

local function focus(position, normal)
    local camera = workspace.CurrentCamera
    if not camera then return false end
    local offset = normal * 4 + Vector3.new(2, 0.8, 1.5)
    camera.CFrame = CFrame.lookAt(position + offset, position)
    camera.Focus = CFrame.new(position)
    return true
end

local checker = loadStudChecker("module")
if previewRepair or approvedPreview then
    return encode(repairSelected(checker, model, focus, approvedPreview))
end

local structure, contactProof = inspectStructure(model, quiet)
local options = {kind = kind}
if not quiet then options.showMarkers = true end
local studs = checker.inspect(model, options)
local findings = {}
local firstIssue
for _, status in {"ISSUE", "REVIEW"} do
    for _, finding in studs.findings do
        if finding.status == status then
            local position = finding.worldPosition
            if status == "ISSUE" and position and finding.worldNormal and not firstIssue then
                firstIssue = finding
            end
            if #findings < 24 then
                local normal = finding.worldNormal
                table.insert(findings, {
                    status = status, code = finding.code, path = finding.path, face = finding.face,
                    detail = finding.detail, position = position and {position.X, position.Y, position.Z},
                    normal = normal and {normal.X, normal.Y, normal.Z},
                })
            end
        end
    end
end

local focused = firstIssue ~= nil and studs.markers > 0 and focus(firstIssue.worldPosition, firstIssue.worldNormal)

local status = if structure.issues + studs.issues > 0 then "ISSUE"
    elseif structure.status ~= "PASS" or studs.status ~= "PASS" then "REVIEW" else "PASS"

local report = encode({
    model = model:GetFullName(), status = status, structure = structure,
    studs = {
        status = studs.status, reason = studs.reason, faces = studs.faces, issues = studs.issues,
        reviews = studs.reviews, markers = studs.markers, findings = findings, focused = focused,
        omittedFindings = studs.issues + studs.reviews - #findings,
    },
})
if quiet then return report, contactProof end
return report
