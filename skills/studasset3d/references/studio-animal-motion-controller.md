# Drive an animal toward a point in Studio

Use [the animal motion controller](../scripts/control-animal-motion.luau) on an existing rig that walks, bounds, or otherwise travels forward. It moves one anchored assembly on a flat XZ plane, steers toward the latest goal, slows as it approaches, and blends to idle. The root keeps its initial world Y. Pick reachable points on clear ground. Pathfinding, obstacle avoidance, surface placement, and slope following are outside this controller's scope.

## Set up the rig and animation

1. Add the source as a ModuleScript named `AnimalMotion`. Place the rig in Workspace before creating the controller. Set the assembly root to an anchored BasePart and join every other rig part to that assembly. The script can pass the root directly or use the model's PrimaryPart. Use one controller per root.
Connect only parts belonging to this model and keep the assembly topology stable while the controller runs.

2. For a shared NPC, use a server Script to create the controller. Load the two dedicated, stopped AnimationTracks on the rig's server-created Animator. Both tracks must share a priority and should animate the same joints for a consistent crossfade. Use in-place animation and pass the locomotion clip's cycle duration and the travel distance it was authored for. The server owns the anchored assembly and starts NPC tracks for replication. [Roblox network ownership](https://create.roblox.com/docs/physics/network-ownership) · [Roblox Animation replication](https://create.roblox.com/docs/reference/engine/classes/Animation)
3. For a procedural Play Mode preview, run the controller in the client on a copy created by that client and pass `context = "ClientPreview"`. For a procedural shared NPC, the server may own movement while each client poses its view of the rig from animation state delivered by the game. A server-side `Motor6D.Transform` write is local to that context. The callback runs in `PreSimulation`, where you can set `Motor6D.Transform` before joints apply. Give the callback sole control of the driven joints. [Roblox Motor6D timing and replication](https://create.roblox.com/docs/reference/engine/classes/Motor6D#Transform)

~~~luau
local Motion = require(game.ReplicatedStorage.AnimalMotion)
local controller = Motion.new({
    model = rig,
    root = rig.PrimaryPart,
    idleTrack = idleTrack,
    locomotionTrack = walkTrack,
    stride = 2.4,
    locomotionDuration = 0.8,
})

controller:SetGoal(Vector3.new(12, 0, -8))
-- Call SetGoal again whenever the latest world-space target changes.
-- ClearGoal brakes along the current heading and settles into idle.
-- Call Destroy when removing or handing off the rig.
~~~

To use procedural poses, supply `pose = function(state) ... end` in place of the two tracks. Evaluate your idle and locomotion offsets at their respective phases and blend them with `locomotionWeight`. Apply the blended joint offsets in the callback without yielding. Provide an `onDestroy` callback if you need to restore transforms or release resources the pose owns. For an upright squirrel, use the weight for the chest and forepaw transition and set `startDelay` to give the forepaws time to land before the root moves. Use the signed `yawRate` for a turn pose when travel is too slow to advance the locomotion cycle.

| Setting | Default | Meaning |
| --- | --- | --- |
| `maxSpeed`, `acceleration`, `deceleration` | 5, 8, 12 | Studs per second and studs per second squared. |
| `turnRate`, `turnResponse` | 240°/s, 0.10 s | Maximum yaw rate in radians per second and response time in seconds. |
| `forwardYaw` | 0 | Authored forward angle in radians from root-local −Z. Local +X uses `-math.pi / 2`. |
| `arrivalRadius` | 0.025 | Stops within this many horizontal studs of the goal. Goal Y is ignored. |
| `blendTime`, `startDelay` | 0.22 s, 0 s | Crossfade time and optional pose lead-in from idle before steering and travel. |
| `stride`, `locomotionDuration`, `idleDuration` | 1 stud, 1 s, 3 s | Distance per locomotion cycle and durations at normal playback. Idle tracks play at normal rate. |
| `manual` | `false` | Pass `true` with a pose callback to advance simulation explicitly with `Step(dt)`. |

Tracks start together and crossfade. The playback rate follows the latest simulation step. Use a pose callback for exact distance-driven phase. Tune stride against floor contact on the actual rig. Each steer step limits distance traveled to the closest point on its current heading, so a stationary goal stays equally close or gets closer. A target that jumps near or behind the rig can force an early stop. The controller limits a single update to 0.25 seconds of simulated motion.

`GetState()` returns a fresh snapshot with the same fields passed to `pose`. `mode` reports `Idle`, `Starting`, `Moving`, `Braking`, or `Settling`. Use `goal`, `position`, `remainingDistance`, and `arrived` to observe travel. `speed` is the current horizontal speed, `yaw` and `yawRate` describe facing, `distance` is cumulative ground travel, and `dt` is the simulated frame time. `idlePhase` and `locomotionPhase` wrap from 0 up to 1. The walking phase advances by distance divided by stride. `locomotionRate` is the playback multiplier for distance traveled in the frame, and the two weights sum to 1.

`ClearGoal()` keeps the controller running as it brakes and returns to idle. `Destroy()` disconnects the update immediately and fades out controller-driven tracks over 0.1 seconds. The caller owns the rig and track instances. The controller also destroys itself on an update if the root loses its anchor or the model or root leaves its expected hierarchy. [Roblox AnimationTrack stop behavior](https://create.roblox.com/docs/reference/engine/classes/AnimationTrack#Stop)

## Reuse the upright squirrel poses

Use a copy of the squirrel from the [animal motion gallery](animal-motion-gallery.md). Disable its other movement scripts, keep its anchored root and Motor6D tree, and run the example in the local Play Mode context. The copy must be in Workspace and its authored forward axis is local positive Z.

~~~luau
local Motion = require(game.ReplicatedStorage.AnimalMotion)
local pose, restore = Motion.keyframePose(rig, {
    idle = assert(rig:FindFirstChild("IdleUpright", true)),
    locomotion = assert(rig:FindFirstChild("FourPawWalk", true)),
    lower = assert(rig:FindFirstChild("ReturnToWalk", true)),
    rise = assert(rig:FindFirstChild("StandUp", true)),
})
local controller = Motion.new({
    model = rig, context = "ClientPreview", pose = pose, onDestroy = restore,
    forwardYaw = math.pi, stride = 0.95, locomotionDuration = 1.12,
    idleDuration = 1.70, startDelay = 0.76, blendTime = 0.76,
})
controller:SetGoal(rig.PrimaryPart.Position + Vector3.new(0, 0, 9))
-- Update the goal during travel with another SetGoal(worldPosition) call.
~~~

The optional `lower` and `rise` sequences follow the blend during start and stop. The sampler reads the matching local Motor6D poses and interpolates them linearly. Use dedicated Animator tracks for the published clip workflow and authored easing. Tune root speed and turn rate to the animal's step size and shape.

## Studio Play Mode QA

Use a copy of the squirrel on a Baseplate. Disable other motion writers for the copy. Use the existing squirrel poses and select a lead-in long enough to complete its return to four paws. If sampling foot contact, use the [Play Mode motion checker](animal-motion-checker.md) in the same context after the pose has applied.

1. Start idle and hold for a full idle cycle. Send a point 12 studs straight ahead. Check that the forepaws touch down before travel, travel speeds up, and the gait rate rises with speed. Watch the root Y and floor contact.
2. While moving, call `SetGoal` several times with points moving left, then move the target 90° from the current heading. Confirm the root turns over multiple frames. Repeat with a target behind it and check that it brakes and takes the new heading.
3. Leave the final point stationary. Sample `remainingDistance` each update and confirm it decreases or holds within measurement tolerance. Confirm it settles within `arrivalRadius` at zero speed and full idle weight. For a straight approach, also check the root never crosses the goal's perpendicular plane. Repeat with a goal under one stride away and from below full speed.
4. Start a new route and call `ClearGoal()` at speed. Check that speed falls to zero, the idle pose returns, and the root holds. Then call `Destroy()`, confirm pose updates stop or both tracks stop, and create a fresh controller on the same root. For the server track route, use Studio's server and two clients and check that both see the moving, turning, and settled NPC.
