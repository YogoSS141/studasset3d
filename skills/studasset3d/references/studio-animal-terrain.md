# Walk an animal over a ramp and around an obstacle in Studio

Use the [terrain motion module](../scripts/animal-terrain-motion.luau) with the [animal motion controller](studio-animal-motion-controller.md) and an existing anchored Motor6D rig. The terrain controller follows static walking routes over flat ground and continuous moderate slopes. It pitches and rolls with the support surface, advances the walking cycle by distance traveled along that surface, and checks traversability as the rig moves.

## Configure the rig and route

1. Add the Lua sources as `AnimalMotion` and `AnimalTerrainMotion` ModuleScripts. Place a copy of the rig over a collidable surface in Workspace. Disable its other motion writers and verify the pose's foot contact on the starting surface. The terrain controller derives the root's ground offset from this starting placement.
2. Use a procedural pose in the same Play Mode context as the controller. Follow the [squirrel keyframe example](studio-animal-motion-controller.md#reuse-the-upright-squirrel-poses) to construct `pose` and `restore`. A client preview uses a client-created copy with `context = "ClientPreview"`. For a shared rig, the server can own the root motion and the clients need their own visual pose replication.
3. Set the goal at the desired support surface in world space. Use a ramp with continuous entry and exit and leave room on either side of each blocker. Set `agentRadius` and `agentHeight` for the rig's clearance in its poses and turns. The pathfinder uses the radius of a circle enclosing the square runtime sweep, plus one stud of margin, rounded up. The height rounds up to whole studs. The runtime sweep uses the supplied clearance sizes and the rig root's collision group by default.

~~~luau
local Motion = require(game.ReplicatedStorage.AnimalMotion)
local Terrain = require(game.ReplicatedStorage.AnimalTerrainMotion)

local controller = Terrain.new(Motion, {
    model = rig,
    context = "ClientPreview",
    pose = pose,
    onDestroy = restore,
    forwardYaw = math.pi,
    stride = 0.95,
    locomotionDuration = 1.12,
    idleDuration = 1.70,
    startDelay = 0.76,
    blendTime = 0.76,
    agentRadius = 2,
    agentHeight = 5,
    maxSlope = 35,
    maxReplans = 3,
})

local found, reason = controller:SetGoal(rampExit.Position)
if not found then warn(reason) end
~~~

`SetGoal(worldPosition)` yields while Roblox computes a walking path. It can be replaced or canceled while planning. A route request holds the root in place during planning. The result indicates that a route was accepted. Check `GetState().routeStatus` for the actual outcome. An authored layout can supply `SetWaypoints({point1, point2, ...})` to use the same support and clearance checks with explicit waypoints. Intermediate waypoints guide XZ travel. For either method, pass a destination within one stud vertically of the intended support. `ClearGoal()` brakes along the current heading with support checks still active. `Destroy()` releases the controller and calls the supplied `onDestroy` callback.

`maxSlope` defaults to 35 degrees. `groundSearchDepth` defaults to 4 studs below the initial root. Optional `groundOffset` sets the distance from the root to the support plane and defaults to the initial distance. `collisionGroup` can override the root's group for runtime support and clearance casts. Keep the root on static collidable ground and size the clearance for the rig's widest walking pose. The swept volume is an axis-aligned box. Its bottom clears the maximum slope underneath the footprint. Use tall blockers that intersect this volume. Navigation uses the root's center to sample support. Walk over broad continuous surfaces large enough for all the paws.

Set `maxReplans` to a positive whole number to recover from new obstructions on a route made by `SetGoal`. The animal stops before the obstruction. It waits `replanDelay` seconds, 0.5 by default, then asks Roblox for a route to the same destination. The budget is shared across the route and resets on a new goal. The default `maxReplans = 0` keeps the stop-and-report behavior. After exhausting the budget, the state stays `Blocked`. `SetWaypoints` keeps the authored route and reports `Blocked` if it cannot continue. Calling `SetGoal`, `SetWaypoints`, `ClearGoal`, or `Destroy` supersedes pending retries. Use static walkable support for this workflow.

## Read the route and paw measurements

`GetState()` retains the controller motion values and adds `routeStatus`, `routeReason`, `routeGoal`, `waypointIndex`, `waypointCount`, `groundPosition`, `groundNormal`, and `replans`. `arrived` describes the whole route. `goal` and `remainingDistance` describe the active waypoint. Route statuses are `Idle`, `Planning`, `Following`, `Replanning`, `Arrived`, `Blocked`, `NoPath`, and `Destroyed`. `distance` accumulates travel along the surface. `speed` remains horizontal so acceleration and braking settings have the same units as the flat controller.

To sample contact in the frame where the procedural pose is evaluated, pass `pawProbes = {{name = "FrontLeft", part = frontLeftMotor.Part1, offset = localSoleCenter}}`. `offset` is measured in the part's local coordinates. Use one entry per paw and put each probe on a part connected to the root through Motor6Ds. The controller calculates probe positions from the current joint transforms. Set `onSample = function(state) ... end` to collect samples after each pose update. Each `state.paws[name]` gives the probe's world `position`, the sampled `groundPosition`, vertical `height` above the support, and `horizontalDrift` since the previous sample. A position outside the probe's one-stud vertical search range has no ground or height measurement. Inspect height and XZ displacement across an authored planted window. Swinging paws are expected to move and lift. For corrections before the sample is taken, supply a [paw-lock callback](studio-paw-lock.md).

## Play Mode checks

1. Drive the squirrel from level ground over a broad ramp and onto an upper landing. The [QA arena](studio-qa-arena.md#level-travel-incline-and-detour) provides a ramp of about 11°. Sample its ground normal and root position during the climb, then confirm `Arrived` at the expected support height. Inspect foot contact at ramp entry, on the incline, and at the exit.
2. Place a tall collidable block between the squirrel and a goal with open walking space around it. Use `SetGoal` and check that the route leaves the direct line, clears the block, and arrives. Check the swept clearance against the actual body and tail bounds in the viewport.
3. Use explicit waypoints aimed into that block and across an open edge. Confirm the route reports `Blocked`, the root stops, and its position holds. Request a target with no walkable support and check `NoPath`. Then issue a valid new route and verify the controller resumes.
4. Record the paw metrics over flat and incline plant windows using the same stride. Compare height above support, maximum drift from each plant position, and transition behavior. Tune the rig's pose or stride against the observations.
5. For automatic rerouting, start toward the goal while the route is clear, then lower a collidable block into the route. Check `Replanning`, zero speed and position hold, then `Arrived` after a clear detour. Run again and cancel during `Replanning`. Confirm the queued retry cannot restart the canceled route. Cover all detours in another run to check that `Blocked` holds after the retry budget is exhausted.
