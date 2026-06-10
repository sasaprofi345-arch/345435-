--[[
    MaskHandler.server.lua
    --------------------------------------------------------------------
    Серверный скрипт, управляющий маской Фредди (Model с именем "Mask").

    Логика:
      * Маска лежит в Workspace. Игрок, подойдя к ней, жмёт E —
        клиент шлёт RemoteEvent "MaskPickup", сервер проверяет дистанцию
        и закрепляет маску за игроком (прячет в инвентарь).
      * Клавишей Q игрок надевает / снимает маску (RemoteEvent
        "MaskToggle"). Надетая маска приваривается к голове (R6),
        снятая — снова прячется в инвентарь.
      * Вся проверка прав и дистанций — на сервере, клиент только
        присылает намерение.

    Размещение: ServerScriptService.
    --------------------------------------------------------------------
]]

local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace         = game:GetService("Workspace")
local ServerStorage     = game:GetService("ServerStorage")

-- Сама модель маски в Workspace
local maskModel = Workspace:WaitForChild("Mask")

----------------------------------------------------------------------
-- Параметры
----------------------------------------------------------------------
local PICKUP_RANGE = 12              -- макс. дистанция подбора, studs
-- Смещение маски относительно головы (R6). Лицо смотрит по -Z (LookVector),
-- поэтому слегка выдвигаем маску вперёд. Если маска села криво — крутите
-- здесь позицию и/или добавьте поворот, напр.:
--   CFrame.new(0, 0, -0.6) * CFrame.Angles(0, math.rad(180), 0)
local MASK_OFFSET = CFrame.new(0, 0, -0.6)

-- Скрытое хранилище для маски, пока её не носят (вне поля зрения игроков)
local maskHolder = Instance.new("Folder")
maskHolder.Name   = "MaskHolder"
maskHolder.Parent = ServerStorage

----------------------------------------------------------------------
-- ОО-стиль: класс Mask
----------------------------------------------------------------------
local Mask = {}
Mask.__index = Mask

function Mask.new(model)
    local self = setmetatable({}, Mask)
    self.Model    = model
    self.Primary  = model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart")
    self.Owner    = nil          -- Player, который держит маску
    self.IsWorn   = false        -- надета ли прямо сейчас
    self.HeadWeld = nil          -- Weld маски к голове
    self.CharConn = nil          -- связь CharacterRemoving владельца
    self.Parts    = {}           -- все BasePart модели
    self:_prepare()
    return self
end

-- Делаем модель единым жёстким телом: все части приварены к PrimaryPart,
-- ничего не сталкивается с игроком и не весит (Massless). Пока маска лежит
-- в мире / инвентаре — ВСЕ части заякорены, поэтому физика никогда не
-- раскидывает их по сцене (главная причина "вижу части, а не модель").
function Mask:_prepare()
    assert(self.Primary, "Модель Mask должна содержать BasePart (PrimaryPart).")
    if not self.Model.PrimaryPart then
        self.Model.PrimaryPart = self.Primary
    end

    self.OriginalCFrame = self.Model:GetPivot()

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

    self:_setAnchored(true)
end

-- Заякорить / расякорить всю модель целиком.
function Mask:_setAnchored(state)
    for _, part in ipairs(self.Parts) do
        part.Anchored = state
    end
end

-- Подбор маски игроком. Дистанция уже проверена в обработчике.
function Mask:PickUp(player)
    if self.Owner then return end
    self.Owner  = player
    self.IsWorn = false
    self:_stash()
end

-- Прячем маску в серверное хранилище (инвентарь игрока).
function Mask:_stash()
    self:_removeWeld()
    self:_setAnchored(true)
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
    self:_setAnchored(false)

    -- Weld с C0 жёстко фиксирует маску у головы со смещением MASK_OFFSET.
    local weld  = Instance.new("Weld")
    weld.Name   = "MaskWeld"
    weld.Part0  = head
    weld.Part1  = self.Primary
    weld.C0     = MASK_OFFSET
    weld.Parent = self.Primary
    self.HeadWeld = weld

    self.IsWorn = true

    -- Если персонаж умрёт / исчезнет — снимаем маску, чтобы не потерять её
    -- вместе с уничтожаемой моделью персонажа.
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

-- Игрок вышел из игры — возвращаем маску в мир на исходное место,
-- чтобы её мог подобрать кто-то ещё.
function Mask:Release()
    self.IsWorn = false
    if self.CharConn then
        self.CharConn:Disconnect()
        self.CharConn = nil
    end
    self.Owner = nil
    self:_removeWeld()
    self:_setAnchored(true)
    self.Model.Parent = Workspace
    self.Model:PivotTo(self.OriginalCFrame)
end

----------------------------------------------------------------------
-- Точка входа
----------------------------------------------------------------------
-- Сначала собираем и закрепляем маску — это не зависит от RemoteEvent'ов,
-- поэтому модель не разлетится, даже если события ещё не настроены.
local mask = Mask.new(maskModel)

-- RemoteEvent: клиент -> сервер, "хочу подобрать маску"
local maskPickup = ReplicatedStorage:WaitForChild("MaskPickup")
-- RemoteEvent: клиент -> сервер, "надеть / снять маску"
local maskToggle = ReplicatedStorage:WaitForChild("MaskToggle")

maskPickup.OnServerEvent:Connect(function(player)
    if mask.Owner then return end

    local character = player.Character
    local root      = character and character:FindFirstChild("HumanoidRootPart")
    if not root then return end

    -- Серверная валидация дистанции (анти-чит на подбор через всю карту).
    local distance = (root.Position - mask.Model:GetPivot().Position).Magnitude
    if distance > PICKUP_RANGE then return end

    mask:PickUp(player)
end)

maskToggle.OnServerEvent:Connect(function(player)
    mask:Toggle(player)
end)

Players.PlayerRemoving:Connect(function(player)
    if mask.Owner == player then
        mask:Release()
    end
end)
