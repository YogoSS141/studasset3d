# Keep planted paws steady during turns

Use the [paw-lock module](../scripts/lock-animal-paws.luau) with a [terrain motion controller](studio-animal-terrain.md) and a procedural pose. The model's PrimaryPart must be the movement root. Each paw needs three independent Motor6D joints at the hip or shoulder, knee or elbow, and ankle or wrist. The module places the sole at the first grounded point in its contact window and bends the upper and lower joints to hold that point. It preserves the captured paw angle in the stance and fades the correction into the swing over 0.075 seconds.

1. Map the soles with the same `{name, part, offset}` entries used by `pawProbes`. Place each offset at the center of the sole in the paw Part's local space.
2. Find the planted interval for each paw in the authored walk. Express its start and duration as fractions of a cycle. Inspect the keyframes on level ground and include only frames when that paw bears weight. If calibrating by height, sample the authored pose with the root stationary and review each paw's near-floor frames against the visible gait.
3. Supply the lock callback and use `turnStepRadius` to advance the same gait while the root rotates. This option converts yaw change into an equivalent walking distance for animation. `distance` still reports actual root travel. Tune `turnRate` and `turnStepRadius` together so the animal steps during the turn without overreaching or cycling too quickly.

~~~luau
local PawLock = require(game.ReplicatedStorage.LockAnimalPaws)

-- Reuse your terrain controller options, the paw probes, and the authored intervals.
options.lockPaws = PawLock.new(rig, paws, function(name, state)
    local window = contacts[name]
    return (state.locomotionPhase - window.start) % 1 < window.duration
end)
options.pawProbes = paws
options.turnRate = math.rad(55)
options.turnStepRadius = 3.5

local controller = Terrain.new(Motion, options)
~~~

The turn settings in this example were tested with the gallery squirrel's `FourPawWalk` at a 0.95-stud stride. The lock engages during full locomotion and seeks support within 0.18 studs of the authored sole. The solver respects each leg's current segment lengths. When a held point is out of reach, `state.pawLocks[name].error` reports the remaining distance. Measure `state.paws[name]` to see the actual ground height and horizontal displacement. Narrow the stance window or adjust turn pace if the animal repeatedly reaches too far.

Run each turn with and without locking, using the same contact windows. Measure maximum horizontal displacement from the first planted frame, vertical distance to the ground, and the number of planted samples that captured a lock. Test a 90° turn, a 180° reversal, a turn on a broad ramp, and straight travel on level ground and on the incline. Use 0.10 studs for the gallery squirrel's initial drift target and inspect transitions and paw swing in the viewport.
