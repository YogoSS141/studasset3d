-- Clone the avatar spawned by Studio without carrying its character scripts into a walk test.
local players = game:GetService("Players")

return function(testDeadline)
    local deadline = math.min(os.clock() + 10, testDeadline)
    repeat
        local player = players:GetPlayers()[1]
        local character = player and player.Character
        local humanoid = character and character:FindFirstChildOfClass("Humanoid")
        if character and humanoid and humanoid.RootPart and humanoid.Health > 0 then
            local archivable = character.Archivable
            character.Archivable = true
            local ok, clone = pcall(character.Clone, character)
            character.Archivable = archivable
            if not ok or not clone then return nil end
            for _, item in clone:GetDescendants() do
                if item:IsA("BaseScript") then item:Destroy() end
            end
            return clone
        end
        task.wait(0.1)
    until os.clock() >= deadline
end
