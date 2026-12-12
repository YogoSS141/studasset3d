# Build a voxel animal rig in Studio

Use the [animal rig builder](../scripts/build-animal-rig.luau) to prepare a static grouped animal for the `Hop` or `CrabScuttle` [motion template](animal-motion-templates.md). Copy the builder into a ModuleScript named `AnimalRigBuilder` in `ReplicatedStorage`. Work in the current place in Edit Mode and pass the animal's Workspace Model. Planning reads the source, preview adds a removable set of markers, and building creates a separate rig.

## Prepare the source and inspect the plan

Put each anatomical group in a uniquely named direct child Model, Folder, or BasePart. A group may contain nested visual parts. Bind each leg as one rigid moving group. Case, spaces, underscores and hyphens are ignored when matching group names.

| Preset | Groups |
| --- | --- |
| `Hop` | `body`, `frontLeft`, `frontRight`, `hindLeft`, `hindRight`. A paw group can add `Paw` or `Leg` to the end of its name. |
| `CrabScuttle` | `body`, `left1` to `left4` and `right1` to `right4`. `LeftLeg1` and `RightLeg1` work as well. Number each side from front to back. |

`Torso` and `Shell` are aliases for `body`. The plan reports missing and ambiguous roles, duplicate assignments, stray geometry, and content that already uses another rig. Put features such as the head, claws that stay still relative to the shell, eyes, and studs inside the group they should follow. Alternatively, assign an extra direct-child branch with `options.decorations`. Existing internal `WeldConstraint`s are kept when they connect two parts assigned to the same role. Use an archivable static model with no scripts, motors, other constraints, or external joints.

The source model pivot defines the root frame. The default local up and forward directions are `+Y` and `−Z`. Supply perpendicular `options.up` and `options.forward` vectors in that frame if needed. The suggested body pivot is the center of the body group's bounds. Hop uses the top center of each paw for the joint and the bottom center for contact. Crab uses the inside edge of each leg for the joint and the bottom outside edge for contact. Separate branches assigned through `options.decorations` are excluded from those bounds. Check the cyan contacts against the actual foot surfaces, especially on stepped or rotated legs. The suggested joints approximate whole-limb motion and each contact represents one point.

~~~luau
local Rig = require(game.ReplicatedStorage.AnimalRigBuilder)
local source = assert(workspace:FindFirstChild("VoxelRabbit"))
local plan = Rig.plan(source, "Hop")
local preview = Rig.preview(plan, workspace)
print(preview:GetFullName(), plan.groups.frontLeft, plan.pivots.frontLeft, plan.contacts.frontLeft)
~~~

Inspect the amber joints and cyan contacts in the viewport. Select a marker in Explorer and use Move or Rotate to reposition a pivot. Move cyan contact markers to the foot's contact point. Then read those markers with the same module instance in Edit Mode. Use the adjusted plan to build the rig.

~~~luau
local Rig = require(game.ReplicatedStorage.AnimalRigBuilder)
local preview = assert(workspace:FindFirstChild("VoxelRabbit_RigPreview"))
local adjusted = Rig.replanFromPreview(preview)
local result, config = Rig.build(adjusted, workspace, "VoxelRabbit_Rig")
preview:Destroy()
~~~

This uses the existing preview and the original source groups. Create a fresh plan if the source changes or the preview is removed. For a scripted adjustment, the next example shares the variables from the first example. Set a role override to an exact source child Instance, a pivot override to a world `CFrame`, and a contact override to a world `Vector3`. For a translation-only pivot adjustment, add a vector to the suggested pivot. Replan and preview any overrides before building. Replan if you rename, add, remove, or move geometry after planning.

~~~luau
preview:Destroy()
local adjusted = Rig.plan(source, "Hop", {
    roles = { frontLeft = source:FindFirstChild("LeftForefoot") or plan.groups.frontLeft },
    pivots = { frontLeft = plan.pivots.frontLeft + Vector3.new(0, 0.15, 0) },
    contacts = { frontLeft = plan.contacts.frontLeft + Vector3.new(0, 0, -0.1) },
})
local revisedPreview = Rig.preview(adjusted, workspace)
~~~

If a model has multiple candidates for a role, choose one with `roles` and either assign the other branch in `decorations` or group it in Explorer, then start with those options on the first plan. A separate branch can belong to a role only once.

## Build the rig and generate a clip

~~~luau
revisedPreview:Destroy()
local rig, config = Rig.build(adjusted, workspace)
local Motion = require(game.ReplicatedStorage.AnimalMotionTemplates)
local clip = Motion.build(rig, adjusted.preset, config)
clip.Parent = rig
~~~

Both builder actions accept Workspace or a Folder under Workspace outside the source. `Rig.build` accepts an optional third argument for the output name and appends `_2`, `_3` and so on when a name is occupied. The result initially overlaps the source to reproduce its rest layout. Use `rig:PivotTo(...)` for an isolated animation preview, or move the rig to a separate test area in Studio. The source keeps its hierarchy and properties. The clone keeps the source visuals, including part names, surfaces, colors and pivot offsets. The rig adds transparent joint drivers, an AnimationController and Animator, and an anchored primary `AnimalRoot` at the source pivot. Visual parts in the clone are unanchored, massless and noncolliding so the motors can move them. Supply a gameplay collision setup separately if needed.

`Rig.config(rig)` reads the persisted configuration and returns `config, preset`. Use `Rig.config(rig, "left")` or `Rig.config(rig, "right")` to generate the corresponding scuttle direction, including after reopening the place or starting Play Mode. Set `options.direction` during crab planning to choose the persisted default. Under `AnimalRigDrivers`, each leg stores `Contact` in the driver part's local space and `SwingAxis` in its joint frame. A crab driver also stores `Phase`. Studio can edit the motors and these attributes. After changing a joint frame, verify the associated contact and swing axis again. Use the [motion checker](animal-motion-checker.md) to assess floor contact and tune the clip before applying it to a deliverable animal.

## Verify both presets and decorative grouping

Run this fixture in Edit Mode after installing both modules. It uses its own folder and requires that name to be free. Choose an empty test area by adjusting `origin`.

~~~luau
local Rig = require(game.ReplicatedStorage.AnimalRigBuilder)
local Motion = require(game.ReplicatedStorage.AnimalMotionTemplates)
assert(not workspace:FindFirstChild("AnimalRigFixture"))
local fixture = Instance.new("Folder", workspace)
fixture.Name = "AnimalRigFixture"
local origin = Vector3.new(0, 7, 0)

local function part(parent, name, position, size)
    local result = Instance.new("Part")
    result.Name, result.Anchored, result.CanCollide = name, true, false
    result.Size, result.CFrame = size, CFrame.new(position)
    result.Color = Color3.fromRGB(152, 95, 59)
    result.TopSurface = Enum.SurfaceType.Studs
    result.Parent = parent
    return result
end

for _, preset in ipairs({ "Hop", "CrabScuttle" }) do
    local source = Instance.new("Model", fixture)
    source.Name = preset .. "Source"
    local body = part(source, "Body", origin, Vector3.new(2.4, 1.2, 3.2))
    source.PrimaryPart = body
    for _, side in ipairs({ "Left", "Right" }) do
        local sign = if side == "Left" then -1 else 1
        local count = if preset == "Hop" then 2 else 4
        for i = 1, count do
            local name = if preset == "Hop" then (if i == 1 then "Front" else "Hind") .. side else side .. "Leg" .. i
            local x = if preset == "Hop" then 0.95 else 1.8
            local z = if preset == "Hop" then i * 2 - 3 else i * 0.8 - 2
            part(source, name, origin + Vector3.new(sign * x, -0.82, z),
                Vector3.new(if preset == "Hop" then 0.7 else 1.4, 0.5, 0.55))
        end
    end
    local baseline = Rig.plan(source, preset)
    local limb = if preset == "Hop" then "frontLeft" else "left1"
    local limbGroup = baseline.groups[limb]
    local initialName = limbGroup.Name
    limbGroup.Name = "UnnamedFoot"
    assert(not pcall(Rig.plan, source, preset), "Missing role must fail")
    local overridePivot = baseline.pivots[limb] + Vector3.new(0, 0.1, 0)
    local overrideContact = baseline.contacts[limb] + Vector3.new(0, 0, 0.1)
    local overridden = Rig.plan(source, preset, {
        roles = { [limb] = limbGroup }, pivots = { [limb] = overridePivot }, contacts = { [limb] = overrideContact },
    })
    assert(overridden.pivots[limb] == overridePivot and overridden.contacts[limb] == overrideContact)
    assert(not pcall(Rig.plan, source, preset, { roles = { [limb] = body } }), "Duplicate role group must fail")
    limbGroup.Name = initialName
    local noise = part(source, "Shell", origin + Vector3.new(0, 0.7, 0), Vector3.one * 0.3)
    local welded = Instance.new("WeldConstraint")
    welded.Part0, welded.Part1, welded.Parent = body, noise, noise
    assert(not pcall(Rig.plan, source, preset), "Ambiguous body must fail")
    assert(not pcall(Rig.preview, baseline, fixture), "Stale plan must fail")
    local plan = Rig.plan(source, preset, { decorations = { [noise] = "body" } })
    for role, pivot in pairs(plan.pivots) do
        assert(pivot == baseline.pivots[role] and plan.contacts[role] == baseline.contacts[role])
    end
    local preview = Rig.preview(plan, fixture)
    for _, marker in preview:GetChildren() do
        assert(marker.Anchored and not marker.CanCollide and not marker.CanQuery and not marker.CanTouch)
    end
    preview:Destroy()
    local rootFrame = source:GetPivot()
    local rig, config = Rig.build(plan, fixture, preset .. "Rig")
    assert(rig:GetPivot() == rootFrame and source.PrimaryPart == body and body.Anchored and noise.Anchored)
    assert(rig.Body.Color == body.Color and rig.Body.TopSurface == body.TopSurface and rig.Shell.CFrame == noise.CFrame)
    assert(rig.Shell:FindFirstChildOfClass("WeldConstraint").Part0 == rig.Body)
    assert(not pcall(Rig.plan, rig, preset), "Already-rigged input must fail")
    local second = Rig.build(plan, fixture, preset .. "Rig")
    assert(second.Name == preset .. "Rig_2")
    second:Destroy()
    local clip = Motion.build(rig, preset, config)
    clip.Parent = rig
    if preset == "CrabScuttle" then
        local left = Motion.build(rig, preset, Rig.config(rig, "left"))
        left.Parent = rig
    end
    rig:PivotTo(rootFrame + Vector3.new(8, 0, 0))
    origin += Vector3.new(0, 0, 8)
end
~~~

In Play Mode, run the following in the server Command Bar. Watch both rigs and the welded shell decorations for at least two cycles. The movement assertion samples a paw or leg against the root, and the weld assertion checks that the decoration stays attached while the clip plays.

~~~luau
local Rig = require(game.ReplicatedStorage.AnimalRigBuilder)
for _, name in ipairs({ "HopRig", "CrabScuttleRig" }) do
    local rig = workspace.AnimalRigFixture[name]
    local config, preset = Rig.config(rig)
    local foot = if preset == "Hop" then config.paws.frontLeft else config.legs[1]
    local animator = rig:FindFirstChildOfClass("AnimationController"):FindFirstChildOfClass("Animator")
    local clip = rig:FindFirstChildOfClass("KeyframeSequence")
    local animation = Instance.new("Animation")
    animation.AnimationId = game:GetService("AnimationClipProvider"):RegisterAnimationClip(clip)
    local footRest = config.root.CFrame:PointToObjectSpace(foot.motor.Part1.Position)
    local shellRest = rig.Body.CFrame:PointToObjectSpace(rig.Shell.Position)
    local track = animator:LoadAnimation(animation)
    track:Play(0)
    local moved = false
    local started = os.clock()
    repeat
        task.wait()
        local current = config.root.CFrame:PointToObjectSpace(foot.motor.Part1.Position)
        moved = moved or (current - footRest).Magnitude > 0.02
        assert((rig.Body.CFrame:PointToObjectSpace(rig.Shell.Position) - shellRest).Magnitude < 0.01)
    until os.clock() - started >= 2
    assert(moved, name .. " limb did not move")
    track:Stop()
    track:Destroy()
    animation:Destroy()
end
~~~

Stop Play Mode and remove `workspace.AnimalRigFixture` in Edit Mode when finished.
