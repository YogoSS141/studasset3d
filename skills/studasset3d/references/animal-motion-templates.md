# Reusable animal motion templates

Build a local `KeyframeSequence` for a new voxel animal with [the motion template module](../scripts/build-animal-motion-template.luau). Choose a preset after studying the contacts and timing in the [animal motion gallery](animal-motion-gallery.md). The module works with Roblox Studio rigs assembled from BaseParts and Motor6Ds.

## Map the rig and generate a clip

1. Copy the Luau source into a ModuleScript named `AnimalMotionTemplates` in `ReplicatedStorage`. Use an isolated copy of the target rig for preview.
2. Set `root` to the rig's structural root part. Supply the joint instances listed below. A mapped joint must connect back to this root through a directed Motor6D tree. Give parts that share a motor parent distinct names, since Roblox matches poses to the attached parts by name. [Roblox Pose reference](https://create.roblox.com/docs/reference/engine/classes/Pose)
3. Call `local clip, travel = Motion.build(rig, preset, config)`. The returned clip is unparented, loops at `Movement` priority, and includes the same pose at both ends. Parent it under a folder on the working copy for storage. Save a local draft in Animation Editor on that rig, then copy the generated sequence into the editor's local save folder to open it for editing. [Roblox Animation Editor](https://create.roblox.com/docs/animation/editor#save-an-animation)
4. For a temporary Play Mode preview, run the registration and playback calls in the same Studio context. The rig must be in Workspace with an Animator, usually in an AnimationController. Temporary IDs are Studio-only. [Roblox AnimationClipProvider](https://create.roblox.com/docs/reference/engine/classes/AnimationClipProvider#RegisterAnimationClip)

~~~luau
local animation = Instance.new("Animation")
animation.AnimationId = game:GetService("AnimationClipProvider"):RegisterAnimationClip(clip)
local track = animator:LoadAnimation(animation)
track:Play()
~~~

The clip animates local joint poses with a stationary root. The returned `travel` contains `direction` in root-local coordinates, `stride` in studs per cycle, `duration` in seconds, and `speed` in studs per second. A movement controller can use `root.CFrame:VectorToWorldSpace(travel.direction) * travel.speed` as its world velocity at 1× playback. Keep the commanded movement along the floor and scale the speed when changing playback rate. Use the stride as a starting point for segmented movement and tune it against the rig's body contact. The clip and metadata can be generated repeatedly without modifying the input rig.

## Preset settings

| Preset | Required mapping | Motion and timing |
| --- | --- | --- |
| `FourPawWalk` | `paws` table with `hindLeft`, `frontLeft`, `hindRight` and `frontRight` | The four paws touch down in the listed order. Use optional `body` for torso bob and roll. |
| `Hop` | Same `paws` table and `body` Motor6D | The torso crouches and rises through the push and flight. Forepaws reach and receive the landing before the hind paws gather. |
| `CrabScuttle` | `legs` array of eight foot mappings, four with `phase = 0` and four with `phase = 0.5`, plus `direction = "left"` or `"right"` | Alternate neighboring legs between phases on each side. Generate both directions from the same rig while keeping its shell facing forward. Use optional `body` for torso bob and tilt. |
| `SegmentedMove` | `segments` array of at least two consecutive Motor6Ds from the root or head toward the tail. Space adjacent joint pivots apart. | A sinusoidal bend passes down the joints. Use a separate procedural sampler when following a curved route. |

A foot mapping has `motor` (the terminal foot or whole-leg Motor6D), `point` (the contact point in `motor.Part1` local space), and `axis` (the foot's swing axis in the joint frame established by `motor.C0` and `motor.C1`). Reverse a mirrored foot's axis when its positive rotation would otherwise oppose its partner's. Feet must be on separate branches. The optional `body` connects the root directly to the body part above all mapped feet.

Set `up` and `forward` as perpendicular directions expressed in root part space. They default to Y and −Z, with +X as right. Rotate these directions to match a differently oriented asset.

| Option | Four-paw walk | Hop | Crab scuttle | Segmented move |
| --- | ---: | ---: | ---: | ---: |
| `duration` (seconds) | 1.0 | 0.75 | 0.70 | 1.20 |
| `stride` (studs per cycle) | 1.0 | 1.3 | 0.8 | 0.75 |
| `lift` (studs of foot clearance scale) | 0.20 | 0.42 | 0.18 | |
| `swingDegrees` (foot rotation scale) | 18 | 24 | 13 | |
| `bodyHeight` (studs of torso height change scale) | 0.04 | 0.40 | 0.03 | |
| `bodyDegrees` (torso rotation scale) | 3 | 14 | 2 | |
| `support` (fraction of cycle) | 0.75 | | 0.60 | |
| `bendDegrees` (segment bend amplitude) | | | | 12 |
| `phaseLag` (cycles per successive joint) | | | | 0.16 |

Each preset accepts `samples`, the number of uniform time intervals (default 32, range 8–120). The walk and scuttle also key contact changes, and the hop keys each stage. The rotation and translation in each foot pose fit a single contact point. Use this setup for block rigs that tolerate small shifts at limb joints. Reduce stride or lift if a limb separates from the body. A multi-joint rig that needs rigid joint spacing needs a rig-specific IK pass.

## Turn a segmented animal along a route

`Motion.prepareSegmentedTurn(rig, config)` returns a sampler for the same `root`, `segments`, and axis settings. The chain's rest pivot spacing gives each segment its distance behind the head. Feed a smooth path heading function that accepts distance in studs and returns a yaw in radians around the rig's configured up axis. It must handle distances back to the tail. The sampler returns the current head heading and a table keyed by each mapped Motor6D. It computes angular differences between consecutive path samples and keeps the existing joint pivots connected. The resulting body follows the curvature approximately. Verify tighter turns for clipping.

~~~luau
local sampleTurn = Motion.prepareSegmentedTurn(rig, segmentConfig)
local function headingAtDistance(distance)
    local approach = math.clamp(distance / 12, 0, 1)
    return math.rad(90) * approach
end
local heading, transforms = sampleTurn(6, headingAtDistance)
~~~

The game controller moves and turns the root using the route position and `heading`, then assigns each returned offset to its `motor.Transform` in `RunService.PreSimulation`. Use cumulative route distance, including any straight lead-in, so head, middle and tail enter the bend in order. Supply a third argument from `0` to `1` only when you want the looping traveling wave added to the curve. Own those joints in one runtime controller during the turn and restore the prior animation or transforms when leaving it. Motor6D transforms are applied after PreSimulation and are local to the simulation context. [Roblox Motor6D reference](https://create.roblox.com/docs/reference/engine/classes/Motor6D#Transform)

## Minimal Studio fixture

Run this in the Studio Command Bar with the module installed. The fixture generates walk and hop clips for four 1-stud paws. Reuse the `part` and `joint` helpers for a crab with eight limbs or an elongated head-to-tail chain. Clean up the fixture after testing.

~~~luau
local Motion = require(game.ReplicatedStorage.AnimalMotionTemplates)
assert(not workspace:FindFirstChild("MotionTemplateFixture"))
local rig = Instance.new("Model")
rig.Name = "MotionTemplateFixture"

local function part(name, position, size)
    local result = Instance.new("Part")
    result.Name = name
    result.Size = size
    result.CFrame = CFrame.new(position)
    result.CanCollide = false
    result.Parent = rig
    return result
end

local function joint(parent, child, pivot)
    local motor = Instance.new("Motor6D")
    motor.Part0, motor.Part1 = parent, child
    motor.C0 = parent.CFrame:ToObjectSpace(CFrame.new(pivot))
    motor.C1 = child.CFrame:ToObjectSpace(CFrame.new(pivot))
    motor.Parent = parent
    return motor
end

local root = part("Root", Vector3.new(0, 1.5, 0), Vector3.one)
root.Anchored, root.Transparency = true, 1
rig.PrimaryPart = root
local body = part("Torso", root.CFrame.Position, Vector3.new(2.5, 1, 3))
local config = { root = root, body = joint(root, body, body.CFrame.Position), paws = {} }
for name, position in pairs({
    frontLeft = Vector3.new(-0.9, 0.5, -1),
    frontRight = Vector3.new(0.9, 0.5, -1),
    hindLeft = Vector3.new(-0.9, 0.5, 1),
    hindRight = Vector3.new(0.9, 0.5, 1),
}) do
    local paw = part(name, position, Vector3.one)
    config.paws[name] = {
        motor = joint(body, paw, position + Vector3.new(0, 0.5, 0)),
        point = Vector3.new(0, -0.5, 0),
        axis = Vector3.xAxis,
    }
end
local controller = Instance.new("AnimationController")
controller.Parent = rig
Instance.new("Animator").Parent = controller
local walk = Motion.build(rig, "FourPawWalk", config)
local hop = Motion.build(rig, "Hop", config)
walk.Parent = rig
hop.Parent = rig
rig.Parent = workspace
~~~

Play at least two cycles for each clip. View the walk and crab from the front and side and compare planted contact against the root's travel speed. Watch the hop from the side through the hind push, flight, forepaw touchdown, and reset. Preview left and right crab clips with the same shell heading. View the segment wave and the curved-route sampler from above and watch the head enter the bend before the middle and tail. Inspect the joints and floor clearance on the final animal before delivery.
