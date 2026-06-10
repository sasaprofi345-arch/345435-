--[[
    MaskController.client.lua
    --------------------------------------------------------------------
    Клиентское управление маской Фредди.

      * Подбор (E) обрабатывает ProximityPrompt на самой маске — его
        создаёт серверный скрипт MaskHandler.server.lua, отдельный код
        здесь не нужен.
      * Этот скрипт ловит только клавишу Q и просит сервер надеть / снять
        маску. Сервер сам решает, есть ли у игрока маска.

    Размещение: StarterPlayer -> StarterPlayerScripts.
    --------------------------------------------------------------------
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService  = game:GetService("UserInputService")

local maskToggle = ReplicatedStorage:WaitForChild("MaskToggle")

UserInputService.InputBegan:Connect(function(input, processed)
    if processed then return end
    if input.KeyCode == Enum.KeyCode.Q then
        maskToggle:FireServer()
    end
end)
