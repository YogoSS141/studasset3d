-- Build temporary, self-contained fixtures for Studio QA.
local arenaName = "__StudAsset3DQAArena"
local studs = Enum.SurfaceType.Studs
local floorColor = Color3.fromRGB(68, 92, 101)
local deckColor = Color3.fromRGB(159, 172, 151)
local rampColor = Color3.fromRGB(89, 131, 151)
local blockerColor = Color3.fromRGB(193, 114, 69)

local function block(parent, name, size, frame, color, collidable)
    local part = Instance.new("Part")
    part.Name = name
    part.Size = size
    part.CFrame = frame
    part.Material = Enum.Material.Plastic
    part.Color = color
    part.Anchored = true
    part.CanCollide = collidable
    part.CanTouch = false
    part.CanQuery = collidable
    part.TopSurface = studs
    part.BottomSurface = studs
    part.LeftSurface = studs
    part.RightSurface = studs
    part.FrontSurface = studs
    part.BackSurface = studs
    part.Parent = parent
    return part
end

local function folder(parent, name)
    local group = Instance.new("Folder")
    group.Name = name
    group.Parent = parent
    return group
end

local function buildCourse(arena, origin)
    local course = folder(arena, "Level, Ramp, and Detour")
    local level = block(course, "Level Floor", Vector3.new(26, 2, 22),
        CFrame.new(origin + Vector3.new(7, -1, 0)), floorColor, true)
    local slopeAngle = math.atan2(2, 10)
    local rampFrame = CFrame.new(origin + Vector3.new(25, 1, 0))
        * CFrame.Angles(0, 0, slopeAngle) * CFrame.new(0, -0.5, 0)
    local ramp = block(course, "Ramp", Vector3.new(math.sqrt(104), 1, 18), rampFrame, rampColor, true)
    local landing = block(course, "Upper Landing", Vector3.new(10, 2, 18),
        CFrame.new(origin + Vector3.new(35, 1, 0)), floorColor, true)
    local blocker = block(course, "Detour Block", Vector3.new(4, 4, 4),
        CFrame.new(origin + Vector3.new(7, 2, 0)), blockerColor, true)
    return {
        floor = level,
        ramp = ramp,
        landing = landing,
        blocker = blocker,
        start = origin + Vector3.new(0, 0, 6),
        levelGoal = origin + Vector3.new(16, 0, 6),
        rampGoal = origin + Vector3.new(36, 2, 6),
        detourStart = origin + Vector3.new(-2, 0, 0),
        detourGoal = origin + Vector3.new(16, 0, 0),
    }
end

local function buildPathFixtures(arena, origin)
    local paths = folder(arena, "Path Seam Fixtures")
    local floor = block(paths, "Path Preview Floor", Vector3.new(26, 1, 12),
        CFrame.new(origin + Vector3.new(8, -0.5, 18)), floorColor, true)
    local function spec(label, length, displayX)
        local template = block(paths, label, Vector3.new(length, 1, 6),
            CFrame.new(origin + Vector3.new(displayX, 0.5, 30)), deckColor, true)
        template.PivotOffset = CFrame.new(0, -template.Size.Y / 2, 0)
        return {
            name = "__StudAsset3DQAPath",
            previewParent = arena,
            straight = template,
            floor = floor,
            originXZ = Vector2.new(origin.X, origin.Z + 18),
            cellSize = 8,
            path = {Vector2.zero, Vector2.new(2, 0)},
        }
    end
    return {
        clean = spec("Clean Panel", 8, 0),
        gap = spec("Short Panel", 7, 12),
        overlap = spec("Long Panel", 9, 24),
    }
end

local function buildStudFixtures(arena, origin)
    local group = folder(arena, "Stud Coverage Fixtures")
    local function crate(name, offset, missingSlot)
        local model = Instance.new("Model")
        model.Name = name
        model:SetAttribute("StudAsset3DKind", "inanimate")
        model.Parent = group
        local shell = block(model, "Shell", Vector3.new(2, 2, 2),
            CFrame.new(origin + Vector3.new(offset, 2.5, 23)), blockerColor, true)
        shell.BottomSurface = Enum.SurfaceType.Smooth
        shell:SetAttribute("StudAsset3DGridBottom", Vector3.new(1, 0.6, 0.15))
        for _, slot in ipairs({
            Vector3.new(-0.5, -1.075, -0.5), Vector3.new(0.5, -1.075, -0.5),
            Vector3.new(-0.5, -1.075, 0.5), Vector3.new(0.5, -1.075, 0.5),
        }) do
            if slot ~= missingSlot then
                local stud = block(shell, "Bottom Stud", Vector3.new(0.6, 0.15, 0.6),
                    shell.CFrame * CFrame.new(slot), blockerColor, false)
                for _, face in ipairs(Enum.NormalId:GetEnumItems()) do
                    stud[face.Name .. "Surface"] = Enum.SurfaceType.Smooth
                end
                stud:SetAttribute("StudAsset3DStudFace", "Bottom")
            end
        end
        return model, shell
    end
    local missingSlot = Vector3.new(0.5, -1.075, 0.5)
    local clean, cleanShell = crate("Complete Stud Coverage", 27)
    local missing, missingShell = crate("Missing Underside Stud", 33, missingSlot)
    return {
        clean = {model = clean, shell = cleanShell},
        missing = {model = missing, shell = missingShell, slot = missingSlot},
    }
end

local function buildMotionFixture(group, label, start, bodyColor)
    local rig = Instance.new("Model")
    rig.Name = label
    rig.Parent = group
    local body = block(rig, "Body", Vector3.new(2, 1, 2),
        CFrame.new(start + Vector3.new(0, 1, 0)), bodyColor, false)
    local footSize = Vector3.new(1, 0.5, 1)
    local plantCenter = start + Vector3.new(-0.25, 0.25, -0.5)
    local swingCenter = start + Vector3.new(0.25, 0.25, 0.5)
    local plantedFoot = block(rig, "PlantedFoot", footSize, CFrame.new(plantCenter), deckColor, false)
    local swingFoot = block(rig, "SwingFoot", footSize, CFrame.new(swingCenter), deckColor, false)
    local markers = folder(group, label .. " Markers")

    local function run(checker, sliding)
        local check = checker.new(rig, {contacts = {{
            part = plantedFoot,
            name = plantedFoot.Name,
            offset = Vector3.new(0, -footSize.Y / 2, 0),
            groundY = start.Y,
        }}})
        local planted = {[plantedFoot.Name] = true}
        for frame = 0, 3 do
            local travel = frame * 0.2
            local lift = (frame == 1 or frame == 2) and 0.2 or 0
            local slide = sliding and frame >= 2 and 0.25 or 0
            body.Position = start + Vector3.new(travel, 1, 0)
            plantedFoot.Position = plantCenter + Vector3.new(slide, 0, 0)
            swingFoot.Position = swingCenter + Vector3.new(travel, lift, 0)
            check:sample(frame / 10, planted)
        end
        return check:finish()
    end

    return {rig = rig, markers = markers}, run
end

local function buildStudioQAArena(origin)
    assert(game:GetService("RunService"):IsStudio(), "Build the QA arena in Roblox Studio")
    assert(typeof(origin) == "Vector3" and math.abs(origin.X) <= 100000
        and math.abs(origin.Y) <= 100000 and math.abs(origin.Z) <= 100000,
        "Supply a Vector3 origin within 100000 studs on each axis")
    assert(not workspace:FindFirstChild(arenaName), arenaName .. " is already in use")

    local model = Instance.new("Model")
    model.Name = arenaName
    model.WorldPivot = CFrame.new(origin)
    local course = buildCourse(model, origin)
    local paths = buildPathFixtures(model, origin)
    local studFixtures = buildStudFixtures(model, origin)
    local motionGroup = folder(model, "Planted Foot Fixtures")
    block(motionGroup, "Contact Floor", Vector3.new(14, 1, 8),
        CFrame.new(origin + Vector3.new(3, -0.5, -17)), floorColor, true)
    local planted, runPlanted = buildMotionFixture(motionGroup, "Stable Plant",
        origin + Vector3.new(0, 0, -17), rampColor)
    local slide, runSlide = buildMotionFixture(motionGroup, "Sliding Plant",
        origin + Vector3.new(7, 0, -17), blockerColor)
    model.Parent = workspace

    return {
        model = model,
        course = course,
        path = paths,
        studs = studFixtures,
        motion = {planted = planted, slide = slide},
        runMotion = function(checker, scenario)
            assert(model.Parent == workspace, "Build an active Studio QA arena first")
            assert(type(checker) == "table" and type(checker.new) == "function", "Supply the motion checker module")
            if scenario == "planted" then
                return runPlanted(checker, false)
            end
            assert(scenario == "slide", "Choose planted or slide")
            return runSlide(checker, true)
        end,
        destroy = function()
            model:Destroy()
        end,
    }
end

return buildStudioQAArena
