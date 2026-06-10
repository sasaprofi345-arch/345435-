--[[
    MaskHandler.server.lua
    --------------------------------------------------------------------
    Серверный скрипт маски Фредди (Model с именем "Mask" в Workspace).

    Что делает:
      * При старте собирает модель в единое жёсткое тело: приваривает все
        части к PrimaryPart, отключает столкновения, делает части
        невесомыми и заякоривает их — поэтому маска НИКОГДА не разлетается
        на части в мире.
      * Создаёт на маске ProximityPrompt: подойдя ближе PICKUP_RANGE,
        игрок жмёт E и подбирает маску (она прячется в "инвентарь").
      * Клавишей Q (RemoteEvent "MaskToggle") владелец надевает / снимает
        маску. Надетая маска приваривается к голове (R6) со смещением
        MASK_OFFSET, снятая — снова прячется.
      * Если владелец выходит из игры — маска возвращается в мир на
        исходное место, и её снова можно подобрать.

    Вся логика прав и дистанций — на сервере.

    Размещение: ServerScriptService.
    --------------------------------------------------------------------
]]

local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage     = game:GetService("ServerStorage")
local Workspace         = game:GetService("Workspace")

-- Модель маски в Workspace
local maskModel = Workspace:WaitForChild("Mask")

----------------------------------------------------------------------
-- Параметры
----------------------------------------------------------------------
local PICKUP_RANGE = 12   -- дистанция подбора (MaxActivationDistance), studs
-- Положение маски относительно головы (R6). Лицо смотрит по -Z, поэтому
-- маску слегка выдвигаем вперёд. Если села криво — правьте позицию или
-- добавьте поворот, напр.: CFrame.new(0,0,-0.6) * CFrame.Angles(0, math.rad(180), 0)
local MASK_OFFSET = CFrame.new(0, 0, -0.6)

-- Скрытое хранилище маски, пока её не носят
local maskHolder = Instance.new("Folder")
maskHolder.Name   = "MaskHolder"
maskHolder.Parent = ServerStorage

----------------------------------------------------------------------
-- Класс Mask
----------------------------------------------------------------------
local Mask = {}
Mask.__index = Mask

function Mask.new(model)
    local self = setmetatable({}, Mask)
    self.Model    = model
    self.Primary  = model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart")
    self.Parts    = {}       -- все BasePart модели
    self.Owner    = nil      -- Player, держащий маску
    self.IsWorn   = false    -- надета ли прямо сейчас
    self.HeadWeld = nil      -- Weld маски к голове
    self.CharConn = nil      -- связь CharacterRemoving владельца
    self.Prompt   = nil      -- ProximityPrompt подбора
    self:_build()
    return self
end

-- Сборка модели в единое тело + создание подсказки подбора.
function Mask:_build()
    assert(self.Primary, "Модель Mask должна содержать хотя бы одну BasePart.")
    if not self.Model.PrimaryPart then
        self.Model.PrimaryPart = self.Primary
    end

    self.HomeCFrame = self.Model:GetPivot()

    for _, part in ipairs(self.Model:GetDescendants()) do
        if part:IsA("BasePart") then
            part.CanCollide = false
            part.Massless   = true
            table.insert(self.Parts, part)
            if part ~= self.Primary then
                local weld = Instance.new("WeldConstraint")
                weld.Part0  = self.Primary
                weld.Part1  = part
                weld.Parent = self.Primary
            end
        end
    end

    self:_anchor(true)
    self:_createPrompt()
end

-- Заякорить / расякорить всю модель целиком.
function Mask:_anchor(state)
    for _, part in ipairs(self.Parts) do
        part.Anchored = state
    end
end

function Mask:_createPrompt()
    local prompt = Instance.new("ProximityPrompt")
    prompt.ActionText            = "Подобрать"
    prompt.ObjectText            = "Маска"
    prompt.KeyboardKeyCode       = Enum.KeyCode.E
    prompt.GamepadKeyCode        = Enum.KeyCode.ButtonX
    prompt.HoldDuration          = 0
    prompt.MaxActivationDistance = PICKUP_RANGE
    prompt.RequiresLineOfSight   = false
    prompt.Parent                = self.Primary
    self.Prompt = prompt

    prompt.Triggered:Connect(function(player)
        self:PickUp(player)
    end)
end

-- Подбор маски игроком.
function Mask:PickUp(player)
    if self.Owner then return end
    self.Owner          = player
    self.IsWorn         = false
    self.Prompt.Enabled = false   -- больше никто не подберёт
    self:_stash()
end

-- Прячем маску в серверное хранилище (инвентарь).
function Mask:_stash()
    self:_removeWeld()
    self:_anchor(true)
    self.Model.Parent = maskHolder
end

function Mask:_removeWeld()
    if self.HeadWeld then
        self.HeadWeld:Destroy()
        self.HeadWeld = nil
    end
end

-- Надеть / снять по запросу владельца.
function Mask:Toggle(player)
    if self.Owner ~= player then return end
    if self.IsWorn then
        self:Unequip()
    else
        self:Equip()
    end
end

function Mask:Equip()
    local character = self.Owner and self.Owner.Character
    local head      = character and character:FindFirstChild("Head")
    if not head then return end

    self.Model.Parent = character
    self:_anchor(false)

    -- Weld с C0 жёстко держит маску у головы со смещением MASK_OFFSET.
    local weld  = Instance.new("Weld")
    weld.Name   = "MaskWeld"
    weld.Part0  = head
    weld.Part1  = self.Primary
    weld.C0     = MASK_OFFSET
    weld.Parent = self.Primary
    self.HeadWeld = weld
    self.IsWorn   = true

    -- Персонаж умер / исчез — снимаем маску, чтобы не потерять её вместе
    -- с уничтожаемой моделью персонажа.
    self.CharConn = self.Owner.CharacterRemoving:Connect(function()
        if self.IsWorn then
            self:Unequip()
        end
    end)
end

function Mask:Unequip()
    if not self.IsWorn then return end
    self.IsWorn = false
    if self.CharConn then
        self.CharConn:Disconnect()
        self.CharConn = nil
    end
    self:_stash()
end

-- Владелец вышел — возвращаем маску в мир, снова доступна для подбора.
function Mask:Release()
    self.IsWorn = false
    self.Owner  = nil
    if self.CharConn then
        self.CharConn:Disconnect()
        self.CharConn = nil
    end
    self:_removeWeld()
    self:_anchor(true)
    self.Model.Parent = Workspace
    self.Model:PivotTo(self.HomeCFrame)
    self.Prompt.Enabled = true
end

----------------------------------------------------------------------
-- Точка входа
----------------------------------------------------------------------
-- Сборка маски не зависит от RemoteEvent — модель цела, даже если событие
-- ещё не настроено.
local mask = Mask.new(maskModel)

-- RemoteEvent: клиент -> сервер, "надеть / снять маску" (Q)
local maskToggle = ReplicatedStorage:WaitForChild("MaskToggle")
maskToggle.OnServerEvent:Connect(function(player)
    mask:Toggle(player)
end)

Players.PlayerRemoving:Connect(function(player)
    if mask.Owner == player then
        mask:Release()
    end
end)
