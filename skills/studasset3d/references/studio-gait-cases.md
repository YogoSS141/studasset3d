# Check a bulldog turn and a rabbit landing

The [gait cases module](../scripts/animal-gait-cases.luau) uses two editable model variants from the gallery. The bulldog case expects the native Part model with `Torso` and four separate `Leg`, `Sock`, and `Paw` groups. Its curved walk shares the three-joint solver across planted and swinging feet. The rabbit case uses the Motor6D `VoxelWhiteRabbit` with `AlertIdle` and `BoundHop`. It follows the authored hop through flight and tests the forepaw and hind-paw landing order on the ground.

Supply a provider named `gaitCases` to the [Studio QA panel](studio-qa-arena.md#run-the-arena-checks-from-a-studio-panel). Use a clear patch of level floor outside the existing fixtures. The panel owns the fixture copies and cleans them with the arena. For example, after requiring the gait module, motion controller, and paw lock:

~~~luau
dependencies.gaitCases = function(parent, origin)
    return {
        {label = "Bulldog turning walk", check = GaitCases.checkTurn,
            case = GaitCases.bulldog(nativeBulldog, parent, origin + Vector3.new(10, 0, 40), PawLock)},
        {label = "Rabbit landings", check = GaitCases.checkLanding,
            case = GaitCases.rabbit(galleryRabbit, parent, origin + Vector3.new(25, 0, 40), Motion)},
    }
end
~~~

With that provider installed, **Run Release Checks** reports paw drift and height on the bulldog's 90° walking turn, then tests three rabbit hops. A rabbit hop needs a clear flight phase, both forepaws down before both hind paws, and stable planted frames. Both cases use 0.10 studs as the drift and height limit. Select a result to inspect the sampled pose and paw. The panel evaluates the rig's joint transforms at fixed intervals. In Play Mode, advance each fixture with `case.show(t)` for `0 <= t < case.duration` to watch the real motion on the test floor.
