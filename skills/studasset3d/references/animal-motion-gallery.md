# Animal motion gallery

Use this library when making or revising animal animation. Choose the example that matches the animal's support and propulsion at the intended speed. Adapt its contact order, weight transfer, idle posture, and turn to the target rig. For an unmatched animal or a different gait, use the [species motion references](animal-motion.md).

## Open the examples

If Workspace already contains StudAsset3D Pet Motion Test, open that gallery. Otherwise, insert the [17-animal Studio gallery](../assets/animal-motion-gallery.rbxm) into Workspace of a test place in Edit Mode. Use a flat Baseplate with its top at Y = 0 and enough room for the gallery. The Square Studs rabbit and bulldog use four existing mesh asset references in total. The account opening the place needs access to those assets.

Click Play and view the client. The preview scripts start automatically. Most animals advance, pause, turn, and return. The crab moves side to side with its shell facing the same way. The swim and flight examples demonstrate poses and paths in the gallery. Verify water surfaces, perches, and game replication separately when the brief needs them.

For a native clip, inspect the KeyframeSequence in the rig's StudAsset3D Clips folder or, for the two Square Studs animals, its Preview Clips folder. For the path-driven poses of the squirrel, viper, and sandworm, inspect Pet Motion Paths. The sandworm also uses the SandwormSlither module inside its rig. The crab's complete pose and travel reference is in Square Studs and Red Crab > Play Rabbit Bulldog and Crab. Use the live preview to study how the placed feet or body segments behave when the root moves. [Roblox Studio clip export and import](https://github.com/Roblox/creator-docs/blob/main/content/en-us/education/build-it-play-it-island-of-move/sharing-animations.md)

## Choose an animal by how it moves

| Example rig | Idle and movement | What to carry over |
| --- | --- | --- |
| VoxelCapybara | CalmIdle / FourBeatWalk | Use head and ear motion for a relaxed idle. Stagger four grounded contacts and move the torso at the pace set by the stride. |
| Voxel Bulldog Square Studs | Idle / Walk | Keep all four paws planted during idle. Use a four-beat walk with a low body and carry the stepping rhythm through the turn. |
| VoxelSquirrel | IdleUpright / FourPawWalk, with StandUp and ReturnToWalk | Keep the walking body low and plant the paws independently. When stopping, load the hind feet, lift the chest, and tuck the forepaws. During upright idle, let the head scan and the tail settle. Lower and plant the forepaws before taking the first step. |
| VoxelWhiteRabbit | AlertIdle / BoundHop | Use small head, ear, and tail motion in idle. Keep the gather, push, airborne, and landing poses distinct in a repeated bound. |
| Voxel Rabbit Square Studs | Idle / Hop | Keep the feet planted during idle. Time forward travel and changes of heading to the bound. Watch the forefeet catch the landing before the hind feet come forward. |
| VoxelFrog | CrouchedIdle / FrogLeap | Start from a crouch. Separate the hind-leg push from the front-leg reach and compression on landing. |
| VoxelRoadrunner | ScanningIdle / QuickStep | Let the head and crest move while the legs rest. Alternate the two feet quickly and keep the head relatively steady during travel. |
| VoxelMallardDuck | WaddleIdle / Waddle | Use neck and tail motion at rest. Shift the body's weight from side to side over each supporting foot during the waddle. |
| VoxelCrocodile | BaskingIdle / LowWalk | Keep the head and jaw motion restrained at rest. Walk close to the ground with a wide stance and let the tail respond to the hips. |
| VoxelFireSalamander | RestingIdle / TailCrawl | Keep the torso low. Start each bend near the legs and continue it through the tail with a delay. |
| RedVoxelCrab | Procedural idle / ScuttleRight and ScuttleLeft | Open and close the claws at rest. Stagger the eight legs in alternating groups during lateral steps. Keep the same facing direction when reversing. |
| VoxelDesertViper | WatchfulIdle / Slither plus path-driven turns | Send a lateral wave down the body. Turn the head into an arc and pass the same route to each successive segment according to its distance behind the head. |
| VoxelDesertSandworm | MawIdle / PulseCrawl plus path-driven turns | Use a wave along the rings for the crawl. Let the maw enter the bend first, then pass it down the rings to the tail while keeping the joint pivots connected. |
| VoxelCatfish | DriftIdle / TailSwim | Move the fins and barbels gently at rest. Build the thrust toward the caudal fin along the posterior body. |
| VoxelPlesiosaurus | BuoyantIdle / PaddleSwim | Use a quiet neck and fin motion at rest. Offset the strokes of the front and rear flippers. |
| VoxelSwan | FloatingIdle / SurfacePaddle | Keep the neck and head relaxed in idle. Alternate left and right foot strokes with a small torso roll. |
| VoxelHornedOwl | PerchIdle / Wingbeat | Let the head scan over a stable perch pose. During flight, pair the wing strokes and check the timing of the wing, tail, and tucked legs from the front and side. |

## Transfer and verify the motion

1. Map the support points, driving joints, and follow-through on the new rig. For four-legged gaits, set the contact phases first. For swimmers and fliers, set the thrust stroke first. Match the first and last poses of each repeating clip.
2. Preview idle, start, travel, stop, turn, and return. Match root speed to the step, hop, paddle, or wing cycle. For grounded steps, check that each planted foot stays in place relative to the floor during support. Check touchdown, clearance, and shifts in weight from the side and front.
3. Check special transitions on the target rig. The squirrel's reference timings are 0.88 s to rise, 1.70 s upright, and 0.76 s to lower. Both hind feet stay planted until the forepaws are back on the floor. For the snake and sandworm, watch the head, middle, and tail enter the same curve at different times. For the crab, check foot contact in both lateral directions.
4. Test automatic playback and at least two repeated cycles in Play Mode. Use controlled camera angles to check planted contacts, connected segments, and the change of facing. Keep editable clips or the procedural pose source with the working rig.
