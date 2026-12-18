# Place a walkway over a slope

Use the [graded walkway helper](../scripts/preview-graded-path.luau) for level sections, ramps, and stairs. Join straight runs with flat landings where the route turns or branches. Coordinates describe the top surface along the centerline. Choose a broad collidable support under the whole route. It can be a Part, a Model, or Terrain. Leave room for the deck thickness above that support.

## Preview a straight run

~~~luau
local spec = {
    name = "Garden Ramp and Stairs",
    support = workspace.GradedSupport,
    width = 7,
    sections = {
        {kind = "Flat", from = Vector3.new(0, 1, 0), to = Vector3.new(8, 1, 0)},
        {kind = "Ramp", from = Vector3.new(8, 1, 0), to = Vector3.new(20, 3, 0)},
        {kind = "Stairs", from = Vector3.new(20, 3, 0), to = Vector3.new(31, 5, 0), steps = 5},
        {kind = "Flat", from = Vector3.new(31, 5, 0), to = Vector3.new(39, 5, 0)},
    },
}
local preview, findings = previewGradedPath(spec)
~~~

Every section in a run faces the same way. The preview marks failed checks in red. It checks horizontal gaps and excessive height at seams, ramp angle, step height and tread depth, support across the deck, and collidable parts intersecting the walkway volume. By default, risers and internal seam changes can be up to 0.6 studs, treads must be at least 1.2 studs deep, and ramps can rise at up to 25°. Use `maxSupportGap` to set the supported clearance below the walkway.

## Leave room for the avatar

The preview checks a vertical space 6 studs high above the full width of each deck, including each stair tread and landing. On ramps, the bottom and top of the checked space follow the incline. Set `clearanceHeight` to a number from 1 to 30 studs to match the avatar and its accessories. An intersection within the 0.015-stud contact tolerance passes.

A low bridge, hanging beam, or upper deck from the same layout produces a red `headroom` marker on the affected walking surface and blocks assembly. Findings for a Workspace part expose its Instance in `blocker`. Findings for a generated deck identify that deck using `otherSection`, `otherRun`, or `otherLanding`. Raise the obstruction or adjust the route and run Preview Path again.

The check includes collidable parts in the designated support model and follows the shape of block and wedge parts. It uses bounding boxes for other shapes such as meshes and unions, which can include empty space. Check Terrain overhangs separately in Play Mode. For details on the spatial query, see [Roblox WorldRoot](https://create.roblox.com/docs/reference/engine/classes/WorldRoot#GetPartBoundsInBox).

Set `clearanceCollisionGroup` to the registered collision group used by the avatar's colliding parts. The default is `"Default"`. Headroom reports parts whose groups can collide with that group, including generated decks when the avatar group collides with `Default`. Support and deck volume checks use their existing collision rules. The helper rejects unknown group names before creating a preview. [Roblox OverlapParams](https://create.roblox.com/docs/reference/engine/datatypes/OverlapParams#CollisionGroup)

## Join runs at a flat landing

For a layout with landings, supply `landings` and `runs` in place of `sections`. Each landing is a level square with the same width as the runs. The center gives the elevation of its top surface. By default East faces +X and South faces +Z. Set the landing's optional horizontal `heading` vector to rotate its East side. Each port is at its side's midpoint, half the path width from the center. Two adjacent ports form a turn. Three distinct ports form a T-junction. Four distinct ports form a four-way junction.

Supply at least one port on each run. Set `fromPort` when the first section starts at a landing and `toPort` when the final section ends at one. Run ends attached to a landing must meet its full edge, approach squarely, and meet the landing height within 0.015 studs. The grade can differ between the outer ends of the arms. A run can connect two landings by using both ports.

List landings, runs, and sections with consecutive indices starting at 1. The helper accepts up to 16 landings, 32 runs, and 32 total sections.

~~~luau
local spec = {
    name = "Garden T-Junction",
    support = workspace.GradedSupport,
    width = 6,
    maxSupportGap = 2.5,
    landings = {{center = Vector3.new(0, 1.5, 0)}},
    runs = {
        {
            toPort = {landing = 1, side = "West"},
            sections = {{kind = "Ramp", from = Vector3.new(-13, 0.8, 0), to = Vector3.new(-3, 1.5, 0)}},
        },
        {
            fromPort = {landing = 1, side = "East"},
            sections = {{kind = "Stairs", from = Vector3.new(3, 1.5, 0), to = Vector3.new(13, 2.3, 0), steps = 4}},
        },
        {
            fromPort = {landing = 1, side = "South"},
            sections = {{kind = "Ramp", from = Vector3.new(0, 1.5, 3), to = Vector3.new(0, 1.9, 13)}},
        },
    },
}
local preview, findings = previewGradedPath(spec)
~~~

Use a support with a clear footprint through the landing corners and along each arm. A broad level support with its top at Y = 0 works for this fixture. Remove the East run from the example to preview a turn.

| Finding | Meaning |
| --- | --- |
| `port_gap` | The run end misses the port in XZ. |
| `port_height` | The run surface and landing meet at different elevations. |
| `port_heading` | The run arrives at an angle or faces away from the required direction. |
| `port_duplicate` | Multiple runs claim the same side. |
| `landing_ports` | The sides fail to form the authored turn, T-junction, or four-way junction. |
| `deck_overlap` | Decks on different runs or landings overlap in both their top footprints and their 3D volumes. Surface contact at a shared edge and separate decks at different heights can pass this check. |
| `unsupported`, `buried`, `obstacle` | The run or landing fails a support or obstacle check. |
| `headroom` | An overhead obstacle intersects the avatar clearance above a section or landing. |
| `guardrail_obstacle` | A Workspace part or a different deck crosses a proposed guardrail. `edge` names the affected side. |

## Fit guardrails on exposed drops

Set `guardrails = true` on the graded path specification to preview and optionally place guardrails with the decks. To customize the brown rails, set `guardrails = {minDrop = 2, height = 3, color = Color3.fromRGB(119, 88, 61)}`. `minDrop` accepts 0.25 to 30 studs and `height` accepts 1.5 to 8 studs. Omit the option to place only the decks.

The helper checks just outside each edge. When a span has no nearby collidable floor within `minDrop` below the walking surface at a sample, the preview adds a rail. Straight seams and connected landing ports stay open. An outer endpoint remains accessible when it meets nearby walkable floor. Extend the approach with the intended floor before previewing if an entrance faces a drop.

Each guardrail uses native studded Plastic posts and rails with a continuous collision barrier inside the visible outline. Ramp rails follow the grade in short steps. To reuse the [modular fence kit](studio-fence-kit.md) look, set `guardrails.fenceKit` to the assembled Model, such as `workspace["Voxel Fence Kit"]`. The helper fits copies of its StraightPost and FenceRail meshes, including surface maps, into each span. It uses the same fitted collision barrier. Check the resized studs from both sides and underneath. In the preview, look for the translucent brown rails and the `GuardrailCount` attribute. The `Guardrails` folder lists the matched sections or landings and their `PathEdge`. Collidable obstacles in these spans are marked in red. The rails use the `Default` collision group, which must collide with the configured avatar group.

For the T-junction above, raise the landing and all run endpoints by 1 stud and set `maxSupportGap = 3`. Use broad support with its top at Y = 0.3, then add raised pads just beyond the three outside ends, level with those ends. Set `guardrails = true`. Expect side rails on the three approaches and a rail on the unused North edge of the landing. The three ports and three pad entrances stay open. Put a narrow block just outside the North edge, intersecting the brown rail without entering the deck. Apply should report `guardrail_obstacle`. Move the block, then apply and verify that one Undo removes both decks and rails. In Play Mode, walk from the pads through each port and push toward an exposed side to confirm the barrier. Drop checks sample outside the edge, so inspect narrow gaps and irregular Terrain with the intended avatar.

## Assemble and verify

Wire `previewGradedPath` to the [path toolbar](studio-path-grid.md#add-studio-toolbar-buttons), then use **Preview Path** and **Assemble Path**. Passing `"apply"` rechecks the current scene and places the walk as one Undo action when clear. A failed check returns `nil, findings, preview`. `"clearPreview"` removes the preview. The placed decks use collidable Plastic Parts with square studs on all faces.

Test the straight run with an offset stair seam, a missing support, and a riser exceeding the configured height. Test the junction by raising the West run's `to` height to 2.3 studs. Expect `port_height` and a failed apply. Restore its height, then place a collidable blocker within the landing deck volume to verify `obstacle`. Once the checks pass, assemble the route and inspect the landing and deck studs, including their sides and undersides. Verify that one Undo removes the full route.

Test the headroom check on a flat 6-stud-wide section with its surface at Y = 0.8. Center a collidable block 2 studs long, 1 stud thick, and 8 studs wide over the path. Set its underside 2.8 studs above the walking surface. Expect a red `headroom` marker and a failed Apply. Raise the underside to 7.5 studs above the surface and Apply again. A clear layout assembles with no findings.

To verify a custom collision group, keep the beam low and assign it to a registered test group that collides with `Default`. Configure the avatar's test group to collide with `Default` but pass through the beam group. Preview with that group in `clearanceCollisionGroup` and expect no `headroom` finding. Omit the option, or enable collisions between the two test groups, and expect the red marker and a failed Apply.

In Play Mode, take the intended avatar from each arm through the landing to the other arms, following the run centerlines. Confirm both directions on ramps and stairs without jumping. For the beam fixture, walk underneath in both directions with the underside 7.5 studs above the deck. The avatar should pass without getting stuck or pushed aside. In a temporary Play session, lower the beam to the original height and repeat. A standing avatar taller than 2.8 studs should be blocked.


## Check an assembled graded walkway from Codex

In Studio Edit Mode, select the whole assembled walkway Model in Explorer and run
`$studasset3d check my Studio selection` or `$studasset3d check the selected path`. With the
[local MCP server](studio-mcp-server.md), this runs `check_selection`. The CLI
fallback is `python scripts/inspect-studio-mcp.py --check-path` from the skill
directory. Add `--clearance-height 7` to the CLI check to match a taller avatar.

The check rereads the placed blocks and reports gaps, excessive rises, short or
missing stair treads, steep ramps, disconnected landing ports, collidable overhead
obstacles, and sampled exposed edges without a fitted collision barrier. It marks
findings in red and focuses the Studio camera on the first marker. The inspector
leaves the walkway and the place's saved content alone.

New walkways retain their clearance height, avatar collision group, grade limits,
drop threshold, and landing connections when assembled. Older walkways made by
the graded helper use the documented defaults and infer landing ports from nearby
run ends. Keep their original deck names and `PathSection`, `PathRun`, and
`PathLanding` attributes. Fewer decks than the recorded total produce a
`missing_deck` finding, even if the check cannot identify the exact tread.
If an earlier run was moved far from its landing, check
the intended port against the original layout. Freehand meshes and custom rails
require manual review. The drop check recognizes the helper's `Guardrails`
folder and fitted collidable `Walk Barrier` parts.

For a verification fixture, assemble the T-junction with its fitted guardrails
and approach pads as described above. Run the check before and after these
temporary changes:

1. Lift one stair tread enough to exceed the configured riser height. Expect a
   `step_high` finding at an affected seam.
2. Add a block with its underside 2.8 studs above a clear deck. Expect
   `headroom` with the obstructing part's path.
3. Remove one fitted barrier at an exposed landing edge. Expect
   `unguarded_drop` at that span. A connected port with a nearby deck should
   stay clear.

Revert the temporary changes and run the check again. Verify support, narrow or
irregular edges, Terrain overhead, and avatar movement separately in Studio
Play Mode when those checks are needed.

## Test avatar traversal in Play Mode

1. Select one assembled graded walkway Model in Studio Edit Mode. The test supports a two-ended route, one T-junction, or two T-junctions linked by a single corridor. The Edit Mode check verifies deck connections first. Resolve its findings before testing.
2. Ask Codex `$studasset3d test graded walkway traversal`, `$studasset3d test T-junction traversal`, or `$studasset3d test traversal between junctions`. The [MCP tool](studio-mcp-server.md) `test_graded_walkway` starts a temporary Play Mode session in that Studio. It copies the spawned avatar's rig and walks through the center of each deck. Jumping is disabled, and at each checkpoint the avatar must be grounded on the intended deck at its authored elevation.
3. Review crossings and missed decks for each trip. The test reports two trips for a two-ended route, six for a single T, and twelve for two connected T junctions. In the twelve-trip test, each endpoint label includes its landing and port. Trips stopped by the same object share one finding while retaining their individual results. Studio returns to Edit Mode and focuses on the Play Mode obstruction when there is a grouped finding. Other failures can show the avatar's stopping point. Each trip has up to 20 seconds of walking. A junction batch has a 55-second limit. Trips that run out of time are reported separately from physical failures.

For a runtime fault check, close a gate after Play starts. A gate on one branch of a single T should block four trips and leave two open. A gate in the corridor between two T junctions should block eight trips and leave four within the individual junctions open. The copied rig uses its walk speed and collision groups. Check player-specific controls and larger junction networks manually.

```powershell
python scripts/inspect-studio-mcp.py --test-graded-walkway
```

## Test an alternate corridor

Author two four-way landings. Connect them by two separate corridors, each with its own pair of ports. Each of the other two ports at each landing must lead to an outer endpoint. To build a rectangular detour around a straight corridor, use two turn landings and three runs. Select the entire assembled model in Edit Mode. Leave gates open in Edit Mode so the geometry passes the clearance check.

Run `$studasset3d test the alternate route between junctions` or call `test_graded_walkway`. Each of the eight inter-junction trips tries the corridor with the shortest total distance between deck centers first. If the avatar is blocked or stops making progress, the tester starts it again from the same endpoint and tries the second corridor. The four local trips walk directly through their own landing. Each attempt has up to 20 seconds of walking and the batch has up to 85 seconds. The report records both attempts when it retries. Studio groups repeated contact with the same gate and marks where the avatar hit it in Play Mode, including when the detour succeeds.

| Gate state during Play | Expected result |
| --- | --- |
| Both open | Eight trips take the shorter corridor and four local trips pass. |
| Shorter corridor shut | Eight trips reach the destination via the alternate corridor and four local trips pass. |
| Both shut | Eight trips are blocked on both attempts and four local trips pass. |

## Test three gate scenarios

Use one independent, anchored, collidable BasePart for each gate, outside the walkway Model. Set each part's open pose in Edit Mode. Add an Attachment directly under the gate and place its world position and orientation where the gate's center and axes should be when closed. Name it `StudAsset3DPrimaryClosed` for the shorter corridor and `StudAsset3DAlternateClosed` for the other corridor. The Attachments distinguish the gates regardless of selection order. Leave automated door scripts idle during the test so StudAsset3D controls these two parts.

Select the walkway Model and both gate parts in Studio Explorer. Run `$studasset3d test the automatic gates` or call `test_gate_scenarios`. The tool runs all three gate states above in order in one temporary Play session. It moves the copied gates between attempts and checks the exact parts hit. It reports the outcomes for all 36 trips, including unexpected results and timeouts. When the final scenario matches the expected blockages, Studio marks the two impact locations. The gates' open poses in Edit Mode are checked again after Play ends.

Completed graded walks and gate tests appear in the [release readiness summary](studio-asset-inspection.md#check-release-readiness). Reopening a saved place preserves locally recorded results. The summary rechecks the walkway and any tested gates before using them.

```powershell
python scripts/inspect-studio-mcp.py --test-gate-scenarios
```
