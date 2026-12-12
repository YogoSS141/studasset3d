# Pass animals through a narrow path in Studio

Use [coordinate-animal-passing.luau](../scripts/coordinate-animal-passing.luau) with the [terrain motion controller](studio-animal-terrain.md) to run one coordinated crossing. Author an alcove with a walkable approach from the yielding animal's side. The priority animal waits at its starting position while the other enters the alcove. Once the priority animal reaches its original destination, the yielding animal leaves the alcove and continues to its own original destination. The `priority` and `yielding` roles give the same order on every run.

## Lay out the crossing

1. Place the two rigs on opposing sides of a narrow section. Keep the yielding route into the bay clear of the waiting priority rig. Keep the priority destination clear of the yielding rig's route back through the section.
2. Size each `agentRadius` for the maximum XZ extent of the whole animal from its root during locomotion, idle, and turns. Include the tail and other moving parts. Set `agentHeight` to cover the model. The minimum horizontal root separation is `sqrt(2) * (priorityRadius + yieldingRadius) + clearance`. Allow extra room for the waypoint arrival tolerance, turns, and the terrain sweep. Ensure support under the whole animated footprint along each route and in the bay.
3. Make static support and blockers collidable. The [terrain controller](studio-animal-terrain.md) checks support and wall clearance. Noncollidable animal rigs still keep the configured separation. For collidable rigs, their parts also participate in terrain sweeps where the collision settings permit it.
4. Supply three authored waypoint lists. Use the priority animal's route from its starting position, the yielding animal's route into the bay, and its resumed route from the bay to its original destination. The last waypoint of each list must be at its intended support surface. Keep both rigs under the coordinator's sole control during the crossing.

The coordinator owns one pair of terrain controllers and runs a single crossing for one authored narrow section. For another crossing, release the controllers with `Destroy()` and start a new coordinator from the rigs' updated positions. The same waypoint approach works with a continuous walkable incline when the layout still meets the horizontal separation and support requirements.

## Run the crossing

Place the module sources in ReplicatedStorage as `AnimalMotion`, `AnimalTerrainMotion`, and `AnimalPassing`. Build one procedural pose and restore callback per rig using the [motion controller's squirrel example](studio-animal-motion-controller.md#reuse-the-upright-squirrel-poses). This local Play Mode example uses client-created rigs. The coordinates assume support top at Y = 0. Place the priority root over (-25, 0, 0) and the yielding root over (17, 0, 0), at their correct standing heights. A 66 ? 9-stud trail centered at (0, 0, 0) and a 15 ? 19-stud bay centered at (4, 0, 14) provide continuous support. Adjust the dimensions for your rigs and allow room to turn. Place the end destinations beyond the opposite starting positions.

~~~luau
local modules = game:GetService("ReplicatedStorage")
local Motion = require(modules.AnimalMotion)
local Terrain = require(modules.AnimalTerrainMotion)
local Passing = require(modules.AnimalPassing)

local function controllerOptions(rig, pose, restore)
    return {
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
        maxSpeed = 5.3,
        turnRate = math.rad(95),
        agentRadius = 4,
        agentHeight = 6,
    }
end

local crossing = Passing.new(Terrain, Motion, {
    priority = {
        controllerOptions = controllerOptions(prioritySquirrel, priorityPose, restorePriority),
        waypoints = {Vector3.new(27, 0, 0)},
    },
    yielding = {
        controllerOptions = controllerOptions(yieldingSquirrel, yieldingPose, restoreYielding),
        bayWaypoints = {Vector3.new(4, 0, 0), Vector3.new(4, 0, 16)},
        waypoints = {Vector3.new(4, 0, 0), Vector3.new(-27, 0, 0)},
    },
})
~~~

`GetState()` gives the crossing `status` and `phase`, per-animal terrain states, both original destinations, current `separation`, `minimumSeparation` over accepted motion segments, and `requiredSeparation`. A successful run progresses through `YieldToBay`, `PriorityCrossing`, `YieldingResumes`, and `Complete`. At completion, both terrain states and the crossing report `Arrived`.

Set `manual = true` on the crossing options to advance the pair with `crossing:Step(dt)`. In automatic mode the coordinator steps the pair in PreSimulation. `clearance` defaults to 0.1 stud. `phaseTimeout` defaults to 30 simulation seconds per phase. A failed route reports `Blocked`, the phase, the `blockedAnimal` role, and a `reason`. Both roots then hold their positions. Destroy the crossing when the preview ends to release both roots and restore their poses.

## Verify in Play Mode

1. Follow each change of phase while stepping at 60 Hz. Verify that the priority animal waits during `YieldToBay` and that the yielding animal stays in the bay during `PriorityCrossing`. Watch the body, tail, and paws during turns and while the other animal walks by.
2. Confirm that both animals reach their specified final support points and that `minimumSeparation >= requiredSeparation` during the whole crossing. Repeat with the roles and routes mirrored.
3. On a separate run, place a collidable wall across the bay entrance. Verify `Blocked` in `YieldToBay`, with both roots holding after additional steps. On another run move the bay endpoint close to the through route, such as (4, 0, 8) with the example radii. Verify that the priority animal stops at the required separation and the yielding animal holds in the bay.

## Queue three animals through the same crossing

Use `Passing.newQueue()` for two animals starting on the same side and one starting on the opposite side. List the lead animal first in `sameSide` and the follower second. The opposing animal enters the bay and waits while the lead and follower cross in order. Each of them stops at its own original destination. The opposing animal then leaves the bay and continues to its own destination. One animal moves at a time.

Use a separate destination for each same-side animal. Put the lead animal's destination far enough beyond the follower's so the follower can approach and arrive with full clearance. Keep the opposing animal's bay approach clear of both waiting animals and its exit route clear of both destinations. Size every pair's space using `sqrt(2) * (firstRadius + secondRadius) + clearance`. Leave extra room for arrival tolerance and the actual turns.

For example, use a 90 by 9 stud trail centered at XZ (0, 0) and a 15 by 19 stud bay centered at XZ (4, 14), both with support at Y = 0. With `agentRadius = 4`, place the lead, follower, and opposing roots above XZ (-20, 0), (-34, 0), and (20, 0), respectively. Use the `controllerOptions` helper from the two-animal example to supply each rig's own pose and restore callbacks.

~~~luau
local crossing = Passing.newQueue(Terrain, Motion, {
    sameSide = {
        {
            controllerOptions = controllerOptions(leadSquirrel, leadPose, restoreLead),
            waypoints = {Vector3.new(37, 0, 0)},
        },
        {
            controllerOptions = controllerOptions(followerSquirrel, followerPose, restoreFollower),
            waypoints = {Vector3.new(24, 0, 0)},
        },
    },
    opposing = {
        controllerOptions = controllerOptions(opposingSquirrel, opposingPose, restoreOpposing),
        bayWaypoints = {Vector3.new(4, 0, 0), Vector3.new(4, 0, 16)},
        waypoints = {Vector3.new(4, 0, 0), Vector3.new(-39, 0, 0)},
    },
})
~~~

In `GetState()`, `sameSide[1]`, `sameSide[2]`, and `opposing` hold the terrain states. `sameSideDestinations` and `opposingDestination` give the original goal points. Use `phase` and `activeAnimal` together to observe the order. The opposing animal takes `YieldToBay`, then the lead and follower each take `SameSideCrossing`, and the opposing animal takes `OpposingResumes`. The run ends at `Complete` with status `Arrived`. Each entry in `pairs` identifies its `first` and `second` animals and reports `separation`, `minimumSeparation` over accepted movement, and `requiredSeparation`.

The queue uses the same `manual`, `clearance`, and per-phase `phaseTimeout` options as the pair. A blocked route or a phase timeout stops the entire run and reports `Blocked`, `blockedAnimal`, and `reason`. Call `Destroy()` to release all three controllers.

Step at 60 Hz in Play Mode. Verify the lead waits with the follower until the bay is occupied, the follower waits until the lead reaches its goal, and the opposing animal waits for both crossings. Check that each terrain state ends at `Arrived` near its original final waypoint and that all three pairs meet their required minimum separation. On a separate run, put the lead destination less than the required separation from the follower destination. Verify the follower stops in `SameSideCrossing`, the opposing animal remains in the bay, and all three roots hold across subsequent steps.

## Pass four animals at two bays

Use `Passing.newTraffic()` for two animals in each direction. List the lead first in `sameSide` and `opposing`. Assign the opposing lead to the farther bay and the opposing follower to the nearer bay. The opposite pair enter their bays in that order. Then the same-side pair cross one at a time while both bays are occupied. Finally, the opposing lead returns to the trail and reaches its destination before the opposing follower leaves the second bay.

Author both bay approaches and their exits. Each bay holds one rig and needs enough side clearance for rigs walking past it. Keep a bay entrance separate from either pair's start and finish positions. Set every final waypoint on walkable support. Use collidable geometry for a dynamic obstruction in a bay, such as a temporarily parked cart or a movable gate. The controller checks the approaching animal's walking clearance, so size the obstruction to enter that clearance. Give the test rigs separate models, and keep external movement controllers off the four rigs while the crossing owns them.

For a level test with `agentRadius = 4`, place the trail top at Y = 0 with a size of 180 by 10 studs in XZ, centered at (0, 0). Add two bay decks, each 16 by 22 studs, centered at XZ (-15, 15) and (15, 15). Their tops meet the trail. Put the same-side roots over XZ (-45, 0) and (-60, 0). Put the opposing roots over XZ (45, 0) and (60, 0). Use the earlier `controllerOptions` helper with one pose and restore callback per rig.

~~~luau
local function point(x, z)
    return Vector3.new(x, 0, z or 0)
end

local traffic = Passing.newTraffic(Terrain, Motion, {
    phaseTimeout = 45,
    retryInterval = 0.5,
    sameSide = {
        {
            controllerOptions = controllerOptions(westLead, westLeadPose, restoreWestLead),
            waypoints = {point(75)},
        },
        {
            controllerOptions = controllerOptions(westFollower, westFollowerPose, restoreWestFollower),
            waypoints = {point(61)},
        },
    },
    opposing = {
        {
            controllerOptions = controllerOptions(eastLead, eastLeadPose, restoreEastLead),
            bayWaypoints = {point(-15), point(-15, 16)},
            waypoints = {point(-15), point(-75)},
        },
        {
            controllerOptions = controllerOptions(eastFollower, eastFollowerPose, restoreEastFollower),
            bayWaypoints = {point(15), point(15, 16)},
            waypoints = {point(15), point(-61)},
        },
    },
})
~~~

`GetState()` reports the current `phase`, its `phaseIndex`, and `activeAnimal`. `sameSide` and `opposing` each contain two terrain states. `sameSideDestinations` and `opposingDestinations` contain the original goal points in the same order. `pairs` contains the separation measurements for all six combinations, including pairs on the same side. A successful run ends with status `Arrived` and phase `Complete`.

On a blocked attempt, `status` becomes `Waiting` and `reason` gives the obstruction. The other three wait where their phases left them. Retries can move the active rig closer to the obstacle while its walking clearance remains free. The four-animal controller checks the bounds of collidable parts as well as sweeping between positions. Keep decorative colliders clear of the route and test with the intended rigs. The coordinator retries the unfinished route at intervals set by `retryInterval` (0.5 simulation seconds by default). When the active rig moves again, `status` returns to `Passing` and `reason` clears. The existing pose and sample callbacks keep running during the hold and after movement resumes. `phaseTimeout` covers movement and waiting together. If it expires, `status` becomes `Blocked`, `blockedAnimal` identifies the held phase's rig, and the coordinator keeps all four roots stopped. Call `Destroy()` to release the controllers and run the supplied restore callbacks. Use `manual = true` and `Step(1 / 60)` for a repeatable test.

Test the two waiting points separately. First, block the entrance to the far bay with a collidable object. Check for `Waiting` in `YieldToFarBay` with `activeAnimal == "opposing[1]"`. Both same-side rigs and `opposing[2]` should remain at their starting positions. Remove the blocker and confirm all four rigs arrive. Next, block the near bay. Check `Waiting` in `YieldToNearBay` with `activeAnimal == "opposing[2]"`. Both same-side rigs should hold at their starts and `opposing[1]` should stay in the far bay. Remove the blocker and verify the remaining phase order and all six `minimumSeparation >= requiredSeparation` checks. Leave an obstruction in place on a separate run to confirm the timeout keeps the queue stopped.
