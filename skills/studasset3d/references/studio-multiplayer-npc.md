# Drive an animal NPC from the server

Use the [motion replication module](../scripts/replicate-animal-motion.luau) with the [terrain movement controller](studio-animal-terrain.md). The server owns the rig's anchored root, goals, route decisions, and planted paw targets. Each client renders a noncolliding local copy with the same server snapshots. A late joiner reads the latest retained frame when the rig becomes available. [Roblox Motor6D.Transform](https://create.roblox.com/docs/reference/engine/classes/Motor6D#Transform)

1. Keep the rig in Workspace. Use the same clips, sole offsets, and [paw contact rules](studio-paw-lock.md) on both ends. Stop other scripts and Animator tracks that write those same joints.
2. Put the runtime modules and shared pose setup in ReplicatedStorage. Create the terrain controller in a server Script. With streaming enabled, set the test NPC model to `Persistent`, or bind its renderer each time the complete rig streams in. Give each visible rig one renderer per client.
3. Start the client renderer from a LocalScript after the root, joints, and keyframes have arrived. The rig must be Archivable. The renderer hides the replicated parts locally while the visual copy is active. It sets the visual root and animation pose together, using the same server timestamp for both. Gameplay queries and movement continue to use the server-owned rig.

~~~luau
-- Server, after creating the shared pose and optional paw lock.
local publish, close = Replication.publisher(rig, {idleDuration = 1.7, locomotionDuration = 1.12})
options.pose = pose
options.lockPaws = lockPaws
options.onSample = publish
options.onDestroy = function()
    close()
    restore()
end
local controller = Terrain.new(Motion, options)
controller:SetGoal(destination)
~~~

~~~luau
-- Client, with the same pose factory used by the server.
local stop, visual = Replication.renderer(rig, {
    bind = function(visualRig)
        return createSharedPose(visualRig) -- returns pose, restore, optional paw lock
    end,
})
-- Call stop() when replacing the renderer or handing the rig to another system.
~~~

The publisher sends approximately 12 snapshots per second by default and can send important state or contact changes sooner. It batches the root frame, phases, weights, route status, and planted targets in a single attribute update. Clients interpolate across three snapshot intervals of history on the synchronized server clock, which gives a 0.25-second display delay at 12 Hz. If the next update is late, they hold the last root and predict the pose for up to one more interval. Enable `maxReplans` on the server controller to handle new obstacles.

## Verify in Studio

Start a local multiplayer test with one client, wait for the squirrel to move, and add the second client. Confirm its first pose matches the moving NPC. Put a block in the route and check that both clients observe the stop, replan, detour, and arrival. Compare the root and gait phase on each client for the same snapshot numbers. Test the interval and error budget again with your game's network conditions and crowded scenes. [Roblox Studio testing modes](https://create.roblox.com/docs/studio/testing-modes)
