--[[
    MaskController.client.lua
    --------------------------------------------------------------------
    Клиентское управление маской Фредди:
      * E — подобрать маску (Model "Mask"), если игрок рядом с ней;
      * Q — надеть / снять маску.

    Сам клиент только присылает намерение через RemoteEvent, вся
    проверка прав и дистанций — на сервере (MaskHandler.server.lua).

    Размещение: StarterPlayer -> StarterPlayerScripts.
    --------------------------------------------------------------------
]]

local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService  = game:GetService("UserInputService")
local Workspace         = game:GetService("Workspace")

local localPlayer = Players.LocalPlayer

local maskPickup = ReplicatedStorage:WaitForChild("MaskPickup")
local maskToggle = ReplicatedStorage:WaitForChild("MaskToggle")

local MASK_NAME    = "Mask"  -- имя модели маски в Workspace
local PICKUP_RANGE = 12      -- дистанция подбора (синхронно с сервером)

-- Позиция игрока (HumanoidRootPart), либо nil, если персонажа ещё нет.
local function getCharacterPosition()
    local character = localPlayer.Character
    local root      = character and character:FindFirstChild("HumanoidRootPart")
    return root and root.Position
end

UserInputService.InputBegan:Connect(function(input, processed)
    if processed then return end

    if input.KeyCode == Enum.KeyCode.E then
        -- Подбор: маска должна всё ещё лежать в Workspace и быть рядом.
        local maskModel = Workspace:FindFirstChild(MASK_NAME)
        if not maskModel then return end

        local position = getCharacterPosition()
        if not position then return end

        if (position - maskModel:GetPivot().Position).Magnitude <= PICKUP_RANGE then
            maskPickup:FireServer()
        end

    elseif input.KeyCode == Enum.KeyCode.Q then
        -- Надеть / снять — решает сервер (надета маска или нет).
        maskToggle:FireServer()
    end
end)
