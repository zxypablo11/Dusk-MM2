if not game:IsLoaded() then 
    game.Loaded:Wait()
end

local module = loadstring(game:HttpGet("https://raw.smokingscripts.org/module"))()

local OASIS_URL = "https://raw.githubusercontent.com/Mold53/OasisUI/v1.14.1/dist/OasisUI.lua"
local OasisUI = loadstring(game:HttpGet(OASIS_URL))()

local UIS = game:GetService("UserInputService")
local platform = UIS:GetPlatform()
local isPCPlatform = platform == Enum.Platform.Windows or platform == Enum.Platform.OSX
local isPCInput = UIS.KeyboardEnabled and UIS.MouseEnabled and not UIS.TouchEnabled

if not isPCPlatform and not isPCInput then
    size = UDim2.fromOffset(530, 395)
else 
    size = UDim2.fromOffset(580, 460)
end

if not getgenv().Services then
    getgenv().Services = setmetatable({}, {
        __index = function(self, index)
            local service = game:GetService(index)
            self[index] = service
            return service
        end
    })
end
local Services = getgenv().Services

local Players = Services.Players
local LocalPlayer = Players.LocalPlayer
local HttpService = Services.HttpService
local TeleportService = Services.TeleportService
local UserInputService = Services.UserInputService
local ReplicatedStorage = Services.ReplicatedStorage
local RunService = Services.RunService
local Murderer, Sheriff = nil, nil
local highlightedPlayers = {}
local currentTween, lastTeleportedCoin = nil, nil
local GunHook, speed = nil, nil
local VOID_Y = workspace.FallenPartsDestroyHeight
local MAX_Y = 5000
local LIMIT_TIME = 5
local outOfBoundsStart = nil
local lastPlatformCFrame = nil

-- Winter palette + glass styling. ThemeOverrides is reapplied on every load.
local WINTER_THEME = {
    Accent = Color3.fromRGB(125, 211, 252),
    AccentAlt = Color3.fromRGB(167, 139, 250),
    Background = Color3.fromRGB(9, 17, 31),
    BackgroundAlt = Color3.fromRGB(22, 44, 74),
    Surface = Color3.fromRGB(16, 30, 52),
    SurfaceHover = Color3.fromRGB(24, 44, 72),
    Elevated = Color3.fromRGB(23, 43, 70),
    ElevatedHover = Color3.fromRGB(34, 60, 94),
    Stroke = Color3.fromRGB(118, 170, 216),
    Divider = Color3.fromRGB(44, 72, 106),
    Text = Color3.fromRGB(238, 247, 255),
    TextDim = Color3.fromRGB(182, 209, 234),
    TextMuted = Color3.fromRGB(124, 154, 186),
    OnAccent = Color3.fromRGB(7, 19, 36),
    Success = Color3.fromRGB(110, 231, 183),
    Warning = Color3.fromRGB(253, 224, 160),
    Danger = Color3.fromRGB(251, 113, 133),
    WindowTransparency = 0.06,
    SurfaceTransparency = 0.22,
    ElevatedTransparency = 0.12,
    StrokeTransparency = 0.5,
    Radius = 14,
    ElementRadius = 10,
    Font = "Nunito",
    AnimSpeed = 1,
    Gradient = true,
    GradientRotation = 135,
    AnimatedTitle = true,
}

local Window = OasisUI:CreateWindow({
    Title = "Dusk",
    Icon = "sparkles",
    Folder = "Dusk/MM2",
    Size = size,
    MinSize = Vector2.new(500, 350),
    Theme = "Midnight",
    ThemeOverrides = WINTER_THEME,
    ToggleKey = Enum.KeyCode.LeftControl,
    DefaultConfig = tostring(game.PlaceId),
    AutoSave = true,
    AutoLoad = true,
})

-- Card descriptions stay off even if an older ui.json saved them as enabled.
Window:SetInterface("Descriptions", false)
do
    local function findSetting(container, title)
        for _, list in ipairs({ container.Modules or {}, container.Children or {} }) do
            for _, child in ipairs(list) do
                if child.Title == title and type(child.Set) == "function" then
                    return child
                end
                local found = findSetting(child, title)
                if found then
                    return found
                end
            end
        end
    end

    local toggle = Window.SettingsTab and findSetting(Window.SettingsTab, "Card descriptions")
    if toggle then
        toggle:Set(false, true)
    end
    for _, module in ipairs(Window:Modules()) do
        module.StateChanged:Fire("Description")
    end
end

-- Snowfall drifting down through the header.
do
    local SnowFall = 84
    local snowLayer = Instance.new("Frame")
    snowLayer.Name = "Snowfall"
    snowLayer.BackgroundTransparency = 1
    snowLayer.Size = UDim2.fromScale(1, 1)
    snowLayer.ZIndex = 5
    snowLayer.Active = false
    snowLayer.Parent = Window.Topbar

    local rng = Random.new()
    local flakes = {}
    for _ = 1, 36 do
        local flake = Instance.new("Frame")
        flake.Name = "Snowflake"
        flake.AnchorPoint = Vector2.new(0.5, 0.5)
        flake.BackgroundColor3 = Color3.fromRGB(241, 249, 255)
        flake.BorderSizePixel = 0
        flake.ZIndex = 5
        flake.Active = false
        local flakeSize = rng:NextNumber(2, 5)
        flake.Size = UDim2.fromOffset(flakeSize, flakeSize)
        local corner = Instance.new("UICorner")
        corner.CornerRadius = UDim.new(1, 0)
        corner.Parent = flake
        flake.Parent = snowLayer
        table.insert(flakes, {
            frame = flake,
            x = rng:NextNumber(0, 1),
            y = rng:NextNumber(-0.8, 1),
            speed = rng:NextNumber(14, 34),
            sway = rng:NextNumber(4, 13),
            phase = rng:NextNumber(0, math.pi * 2),
            drift = rng:NextNumber(0.5, 1.2),
            alpha = rng:NextNumber(0.35, 0.8),
        })
    end

    local elapsed = 0
    RunService.RenderStepped:Connect(function(dt)
        if not Window.Visible or not Window.Root.Visible then return end
        elapsed = elapsed + dt
        local width = Window.Topbar.AbsoluteSize.X / math.max(Window:GetScale(), 0.01)
        if width <= 0 then width = 580 end
        for _, f in ipairs(flakes) do
            f.y = f.y + f.speed * dt / SnowFall
            if f.y > 1.1 then
                f.y = -0.12
                f.x = rng:NextNumber(0, 1)
            end
            local fade = math.clamp(1 - math.max(f.y, 0), 0, 1)
            local px = f.x * width + math.sin(elapsed * f.drift + f.phase) * f.sway
            local py = f.y * SnowFall
            f.frame.Position = UDim2.fromOffset(px, py)
            f.frame.BackgroundTransparency = 1 - f.alpha * fade
        end
    end)
end

local Tabs = {
    Main = Window:Tab({ Title = "Main", Icon = "house" }),
    Target = Window:Tab({ Title = "Target", Icon = "crosshair" }),
    Visual = Window:Tab({ Title = "Misc", Icon = "eye" }),
    Roles = Window:Tab({ Title = "Roles", Icon = "swords" }),
    Tracker = Window:Tab({ Title = "Webhook", Icon = "send" }),
    Player = Window:Tab({ Title = "Player", Icon = "user" }),
    Skinchanger = Window:Tab({ Title = "Skinchanger", Icon = "paintbrush" }),
    Settings = Window.SettingsTab,
}

shared.tabs = Tabs
shared.loaded = true
shared.VertexLoaded = true

-- Game code reads Options.<flag>:GetValue() / SetValue(); map that onto OasisUI flags.
local rawOptions = {}
local optionProxies = {}

local function getOptionProxy(key)
    local proxy = optionProxies[key]
    if not proxy then
        proxy = {
            GetValue = function()
                local element = OasisUI.Flags[key]
                return element and element:Get()
            end,
            SetValue = function(_, value)
                local element = OasisUI.Flags[key]
                if element then
                    element:Set(value)
                end
            end,
        }
        optionProxies[key] = proxy
    end
    return proxy
end

Options = setmetatable({}, {
    __index = function(_, key)
        if OasisUI.Flags[key] ~= nil then
            return getOptionProxy(key)
        end
        return rawOptions[key]
    end,
    __newindex = function(_, key, value)
        rawOptions[key] = value
    end,
})
getgenv().Options = Options

local function isMobileDevice()
    return UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
end

local function Equip(toolName)
    local humanoid = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
    local tool = LocalPlayer.Backpack:FindFirstChild(toolName)

    if humanoid and tool then
        humanoid:EquipTool(tool)
    end
end

local function TargetModel(target)
    for _, model in pairs(workspace:GetChildren()) do
        if model:IsA("Model") and not string.find(string.lower(model.Name), "lobby") then
        
            local coinContainer = model:FindFirstChild("CoinContainer")
            local spawnsFolder = model:FindFirstChild("Spawns")

            if target == "CoinContainer" and coinContainer then
                return coinContainer
            elseif target == "Spawns" and spawnsFolder then

                return spawnsFolder
            end
        end
    end
    return nil
end

local function findGunDrop()
    if TargetModel("Spawns") then 
        return TargetModel("Spawns").Parent:FindFirstChild("GunDrop") or false
    end
end

local function IsAlive(Player, roles)
    local role = roles and roles[Player.Name]
    local char = Player.Character

    if not role then
        return false
    end

    if not role.Killed and not role.Dead then
        return true
    end

    if char and char:FindFirstChild("HumanoidCloned") then
        return true 
    end

    return false 
end

local function Fetch(itemName)
    for _, player in ipairs(game.Players:GetPlayers()) do 
        if player.Backpack:FindFirstChild(itemName) or (player.Character and player.Character:FindFirstChild(itemName)) then
            return player.Name
        end
    end   
    return nil 
end

local function setCharacterAttributes(walkSpeed, jumpPower)
    local humanoid = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("Humanoid")
    if humanoid then
        if walkSpeed then
            humanoid.WalkSpeed = walkSpeed
        end
        if jumpPower then
            humanoid.JumpPower = jumpPower
        end
    end
end

function CoinAttribute(part, CheckCoin)
    local humanoid = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("Humanoid")
    local partPosition = part.Position
    local humanoidPosition = humanoid.Parent.PrimaryPart.Position
    
    if (partPosition - humanoidPosition).Magnitude <= 4 and shared.Premium then wait()
        firetouchinterest(part, LocalPlayer.Character:FindFirstChild("HumanoidRootPart"), 1)
        wait(.1)
        firetouchinterest(part, LocalPlayer.Character:FindFirstChild("HumanoidRootPart"), 0)
        part:Destroy()
    end
    if (partPosition - humanoidPosition).Magnitude <= 2 then wait(.1)
        part.Name = "vertex_collected"
    end

    if part:GetAttribute("Collected") ~= true and CheckCoin then 
        return true
    end
    return false 
end

local function TrackCoinBag()

    local elite = LocalPlayer:GetAttribute("Elite")
    local role = roles[LocalPlayer.Name]

    if role then
        local coins = tonumber(role.Coins) or 0
        
        if elite ~= nil and coins == 50 then
            return true
        elseif elite == nil and coins == 40 then
            return true
        end
    end

    return false
end

local function tween_teleport(TargetFrame, Time, SlowDown, fullywait, coin)
    local character = LocalPlayer.Character
    local humanoidRootPart = character and character:FindFirstChild("HumanoidRootPart")
        
    if humanoidRootPart then
        if currentTween then
            currentTween:Cancel()
        end

        humanoidRootPart.AssemblyLinearVelocity = Vector3.zero
        humanoidRootPart.AssemblyAngularVelocity = Vector3.zero

        local distance = (humanoidRootPart.Position - TargetFrame.Position).Magnitude
        local speed = Time 
        local tweenDuration = math.clamp(distance / speed, 0.15, 5)

        local tweenInfo = TweenInfo.new(
            tweenDuration,
            SlowDown and Enum.EasingStyle.Quad or Enum.EasingStyle.Linear,
            SlowDown and Enum.EasingDirection.Out or Enum.EasingDirection.In
        )

        local move = Services.TweenService:Create(
            humanoidRootPart,
            tweenInfo,
            { CFrame = TargetFrame }
        )

        currentTween = move
        move:Play()

        if fullywait == true then 
            repeat
                task.wait()
                CoinAttribute(coin, true)
            until not CoinAttribute(coin, true)
               or TrackCoinBag()
               or not IsAlive(LocalPlayer, roles)
        end

        currentTween = nil
    end
end

function ShootMurderer()
    local murdererName = Murderer
    local player = game.Players.LocalPlayer
    if not player then return end

    local Gun = nil
    if player:FindFirstChild("Backpack") then
        Gun = player.Backpack:FindFirstChild("Gun")
    end
    if not Gun and player.Character then
        Gun = player.Character:FindFirstChild("Gun")
    end
    if not Gun then return end

    if not murdererName then return end
    local murderer = game.Players:FindFirstChild(murdererName)
    if not murderer or not murderer.Character then return end

    local murdererHRP = murderer.Character:FindFirstChild("HumanoidRootPart")
    local murdererHum = murderer.Character:FindFirstChild("Humanoid")
    if not murdererHRP or not murdererHum then return end

    local velocity = murdererHRP.AssemblyLinearVelocity or Vector3.new(0,0,0)
    local moveDir = murdererHum.MoveDirection or Vector3.new(0,0,0)
    local predictedPos = murdererHRP.Position + (velocity * Vector3.new(0, 0.5, 0)) * (2.8 / 15) + moveDir * 2.8
    local ohCFrame1
    local ohCFrame2 = CFrame.new(predictedPos)

    local hrp = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
    if not hrp then return end

    if Options.KillM:GetValue() then
        local rootAttachment = murdererHRP:FindFirstChild("RootAttachment")
        if rootAttachment then
            ohCFrame1 = rootAttachment.WorldCFrame * CFrame.new(0, 2, 0)
        else
            ohCFrame1 = murdererHRP.CFrame
        end
    else
        local gunShoulder = hrp:FindFirstChild("GunShoulderAttachment")
        if gunShoulder then
            ohCFrame1 = gunShoulder.WorldCFrame
        else
            ohCFrame1 = hrp.CFrame
        end
    end

    if Gun and Gun:FindFirstChild("Handle") then
        local handle = Gun.Handle
        if handle:FindFirstChild("Reload") and not handle.Reload.Playing then
            local shootEvent = workspace:FindFirstChild(player.Name) and workspace[player.Name]:FindFirstChild("Gun") and workspace[player.Name].Gun:FindFirstChild("Shoot")
            if shootEvent then
                shootEvent:FireServer(ohCFrame1, ohCFrame2)
            end
        end
    end
end

local function isPlayerVisible(player)
    local character = LocalPlayer.Character or LocalPlayer.CharacterAdded:Wait()
    local rootPart = character:FindFirstChild("HumanoidRootPart")
    
    if player ~= LocalPlayer and player.Character and player.Character:FindFirstChild("HumanoidRootPart") then
        local targetHRP = player.Character.HumanoidRootPart
        local rayDirection = (targetHRP.Position - rootPart.Position).Unit * 50
        
        local raycastParams = RaycastParams.new()
        raycastParams.FilterType = Enum.RaycastFilterType.Exclude
        raycastParams.FilterDescendantsInstances = {LocalPlayer.Character}
        
        local hit = workspace:Raycast(rootPart.Position, rayDirection, raycastParams)
        return not hit or hit.Instance.Parent == player.Character
    end
    
    return false
end

local function BodyVelocity()
    if not LocalPlayer.Character.HumanoidRootPart:FindFirstChild("BodyVelocity") then
        local bodyVelocity = Instance.new('BodyVelocity')
        bodyVelocity.Name = "BodyVelocity"
        bodyVelocity.velocity = Vector3.new(0, 0, 0)
        bodyVelocity.maxForce = Vector3.new(math.huge, math.huge, math.huge)
        bodyVelocity.Parent = LocalPlayer.Character.HumanoidRootPart
    end
end 

local function DestroyBody() 
    if LocalPlayer.Character.HumanoidRootPart:FindFirstChild("BodyVelocity") then 
        LocalPlayer.Character.HumanoidRootPart:FindFirstChild("BodyVelocity"):Destroy()
    end
end

local function resetCharacter()
    pcall(function()
    if Options.Mode:GetValue() == "Nearest"  then 
        LocalPlayer.Character.Humanoid.Health = 0
    else 
        local character = LocalPlayer.Character
        if not character then return end

        local hrp = character:FindFirstChild("HumanoidRootPart")
        if not hrp then return end

        for _, folder in pairs(workspace:GetChildren()) do
            if folder:IsA("Model") or folder:IsA("Folder") then
                if string.find(string.lower(folder.Name), "lobby") then
                    for _, object in pairs(folder:GetDescendants()) do
                        if object:IsA("SpawnLocation") then
                            tween_teleport(
                                CFrame.new(object.Position + Vector3.new(0, 5, 0)),
                                5000
                            )
                            return
                        end
                    end
                end
            end
        end
    end
    end)
end

local function findCoin(humanoidRootPart, mode)
    local closestCoin = nil
    local minimum_distance = math.huge
    local validCoins = {}
    local allCoins = {}
    local farCoins = {}  

    local murderer = game.Players:FindFirstChild(Murderer)
    local MurdererHumanoid = murderer.Character and murderer.Character:FindFirstChild("HumanoidRootPart")
    local murdererPosition = MurdererHumanoid and MurdererHumanoid.Position or nil

    for _, v in pairs(TargetModel("CoinContainer"):GetChildren()) do
        if CoinAttribute(v, true) and v.Name == "Coin_Server" and v:FindFirstChild("TouchInterest") and IsAlive(LocalPlayer, roles) then
            local partPosition = v.CoinVisual.Position
            local distance = (humanoidRootPart.Position - partPosition).Magnitude

            if murdererPosition then
                local murdererDistance = (partPosition - murdererPosition).Magnitude

                if murdererDistance >= 25 then
                    table.insert(farCoins, v)
                end

                if distance <= 50 then
                    table.insert(validCoins, v)
                end

                if distance < minimum_distance then
                    minimum_distance = distance
                    closestCoin = v
                end
            end
        end
    end

    if mode == "closest" then
        return closestCoin
    elseif mode == "random" then
        if #validCoins == 0 then
            if #farCoins > 0 then
                return farCoins[math.random(1, #farCoins)]
            end
        else
            if #validCoins > 0 then
                return validCoins[math.random(1, #validCoins)]
            end
        end
    end

    return nil
end

local speed 

local function teleportToCoin(targetCoin, humanoidRootPart)
    local targetPosition = targetCoin.CoinVisual.Position
    local distanceToTarget = (humanoidRootPart.Position - targetPosition).Magnitude
    local humanoid = LocalPlayer.Character:FindFirstChild('Humanoid')


    speed = 21

    
    if not TrackCoinBag() and CoinAttribute(targetCoin, true) then 
        local targetCFrame = CFrame.new(targetPosition.X, targetPosition.Y, targetPosition.Z)

        if Options.Mode:GetValue() == "Randomize" then 
            if distanceToTarget > 200 then 
                humanoidRootPart.CFrame = targetCFrame * CFrame.new(0, 10, 0)
                wait(2)
                tween_teleport(targetCFrame * CFrame.new(0, 1.5, 0), distanceToTarget > 200 and speed or speed, false)
            else 
            tween_teleport(targetCFrame * CFrame.new(0, 1.5, 0), 20, true, true, targetCoin)
            end
        else
            if distanceToTarget > 200 then 
                humanoidRootPart.CFrame = targetCFrame * CFrame.new(0, 10, 0)
                wait(2)
                tween_teleport(targetCFrame * CFrame.new(0, 1.5, 0), distanceToTarget > 200 and 5000 or speed, false)
            else
                tween_teleport(targetCFrame * CFrame.new(0, 1.5, 0), distanceToTarget > 20 and speed or speed, false)

            end
        end
    end
end

local function AutoFarm()
    local success, result = pcall(function()
        local character = LocalPlayer.Character
        local humanoid = character:FindFirstChild('Humanoid')
        local humanoidRootPart = character:FindFirstChild("HumanoidRootPart")
        
        if not Murderer then 
            DestroyBody() 
            return
        end

        if TrackCoinBag() and humanoidRootPart and humanoid.Health > 0 and IsAlive(LocalPlayer, roles) and ((not Options.KillAll:GetValue() and not Options.KillM:GetValue() and not Options.AutoShoot:GetValue()) or (Murderer ~= LocalPlayer.Name and Sheriff ~= LocalPlayer.Name)) then
            resetCharacter()
            return 
        end 

        if Options.AutoFarm:GetValue() and IsAlive(LocalPlayer, roles) then 
            local targetCoin
            if Options.Mode:GetValue() == "Nearest" or Options.Mode:GetValue() == "Nearest + XP Farm" then 
                targetCoin = findCoin(humanoidRootPart, "closest")
            else
                targetCoin = findCoin(humanoidRootPart, "random")
            end

            if targetCoin then

                if not humanoidRootPart then return end 

                if lastTeleportedCoin ~= targetCoin then
                    BodyVelocity()
                    teleportToCoin(targetCoin, humanoidRootPart)
                    lastTeleportedCoin = targetCoin  
                end
            end
        end
    end)
end

local function ManageHighlights()
    for _, player in pairs(Services.Players:GetPlayers()) do
        if player ~= LocalPlayer then
            if player.Character then
                local highlight = player.Character:FindFirstChild("Highlight")

                if not highlight then
                    highlight = Instance.new("Highlight", player.Character)
                    highlightedPlayers[player] = highlight
                end

                if IsAlive(player, roles) then
                    local role = roles[player.Name]
                    if role then
                        if role.Role == "Murderer" then
                            highlight.FillColor = Color3.fromRGB(225, 0, 0)
                        elseif role.Role == "Sheriff" or role.Role == "Hero" then
                            highlight.FillColor = Color3.fromRGB(0, 0, 225)
                        else
                            highlight.FillColor = Color3.fromRGB(76, 215, 134)
                        end
                    else
                        highlight.FillColor = Color3.fromRGB(76, 215, 134)
                    end
                else
                    highlight.FillColor = Color3.fromRGB(255, 255, 255)
                end
            else
                local highlight = highlightedPlayers[player]
                if highlight then
                    highlight:Destroy()
                    highlightedPlayers[player] = nil
                end
            end
        end
    end
end

local function createUsernameTag(player)
    if player == game.Players.LocalPlayer then
        return
    end

    local character = player.Character
    if character and character:FindFirstChild("Head") then
        local head = character.Head
        
        if not head:FindFirstChild("UsernameTag") then
            local billboard = Instance.new("BillboardGui")
            billboard.Name = "UsernameTag"  
            billboard.Adornee = head
            billboard.Parent = head
            billboard.Size = UDim2.new(0, 200, 0, 50)
            billboard.StudsOffset = Vector3.new(0, 2.5, 0) 
            billboard.AlwaysOnTop = true 

            local textLabel = Instance.new("TextLabel")
            textLabel.Parent = billboard
            textLabel.Text = player.Name
            textLabel.TextSize = 20
            textLabel.BackgroundTransparency = 1
            textLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
            textLabel.TextStrokeColor3 = Color3.fromRGB(0, 0, 0)
            textLabel.TextStrokeTransparency = 0.5
            textLabel.Size = UDim2.new(1, 0, 1, 0)
            textLabel.Font = Enum.Font.SourceSansBold
        end
    end
end

local function DestroyHighlights()
    for player, highlight in pairs(highlightedPlayers) do
        if highlight then
            highlight:Destroy()
            highlightedPlayers[player] = nil
        end
    end

    for _, player in pairs(game.Players:GetPlayers()) do
        if player ~= game.Players.LocalPlayer then
            local character = player.Character
            if character and character:FindFirstChild("Head") then
                local head = character.Head
                if head:FindFirstChild("UsernameTag") then
                    head:FindFirstChild("UsernameTag"):Destroy()
                end
            end
        end
    end
end

local function NoclipLoop()
    if LocalPlayer.Character ~= nil then
        for _, child in pairs(LocalPlayer.Character:GetDescendants()) do
            if child:IsA("BasePart") and child.CanCollide == true and IsAlive(LocalPlayer, roles) then
                child.CanCollide = false
            end
        end
    end
end

local AutoFarmModule = Tabs.Main:Module({
    Title = "Auto Farm",
    Description = "Automatically collects coins and farms XP.",
    Icon = "repeat",
    Flag = "AutoFarm",
    Default = false,
    Callback = function(enabled)
        if not enabled then return end
        task.spawn(function()
            Noclipping = RunService.Stepped:Connect(NoclipLoop)
            repeat task.wait()
                AutoFarm()
            until not Options.AutoFarm:GetValue()
            if Noclipping then
                Noclipping:Disconnect()
                Noclipping = nil
            end
            DestroyBody()
        end)
    end,
})

AutoFarmModule:Dropdown({
    Title = "Farm Mode",
    Flag = "Mode",
    Values = { "Nearest + XP Farm", "Nearest", "Randomize" },
    Multi = false,
    Default = "Nearest",
    Callback = function(Value)
        DestroyBody()
    end,
})

Tabs.Main:Module({
    Title = "Automatically Grab Gun",
    Description = "Pulls the dropped gun straight to you.",
    Icon = "magnet",
    Flag = "AutoGrab",
    Default = false,
    Callback = function(enabled)
        if not enabled then return end
        task.spawn(function()
            repeat task.wait()
                pcall(function()
                    if Murderer then
                        local murderer = game.Players:FindFirstChild(Murderer)
                        local MurdererHumanoid = murderer.Character and murderer.Character:FindFirstChild("HumanoidRootPart")
                        local Humanoid = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")

                        if IsAlive(LocalPlayer, roles) and Murderer ~= LocalPlayer.Name and Humanoid and findGunDrop() and (TrackCoinBag() or not Options.AutoFarm:GetValue()) then
                            local distance = (MurdererHumanoid.Position - findGunDrop().Position).magnitude
                            local gunDrop = findGunDrop()

                            if gunDrop then
                                gunDrop.CFrame = Humanoid.CFrame
                            end
                        end
                    end
                end)
            until not Options.AutoGrab:GetValue()
        end)
    end,
})

local TargetSection = Tabs.Target:Section({
    Title = "Target",
    Description = "Choose the player the target features act on.",
    Icon = "user-search",
})

local Target = TargetSection:Dropdown({
    Title = "Player Target",
    Flag = "Target",
    Values = {},
    Multi = false,
    Search = true,
    AllowNone = true,
    Placeholder = "Select a player",
    Callback = function(Value)
    end,
})

local FLING_COOLDOWN = 4
local FLING_POWER = 10000
local FLING_MAX_DY = 140
local FLING_MAX_RISE = 320
local SHERIFF_ROLES = { Sheriff = true, Hero = true }
local MURDERER_ROLES = { Murderer = true }
local flingBusy = false
local flingHome, flingCharacter, flingClaimedPart = nil, nil, nil
local flingLastAt = setmetatable({}, { __mode = "k" })

local function badVector(v)
    return v.X ~= v.X or v.Y ~= v.Y or v.Z ~= v.Z
        or math.abs(v.X) == math.huge or math.abs(v.Y) == math.huge or math.abs(v.Z) == math.huge
end

local function releaseFlingPart(part)
    if part and typeof(sethiddenproperty) == "function" then
        pcall(function() sethiddenproperty(part, "PhysicsRepRootPart", nil) end)
    end
end

local function canFling(player)
    if not player or player == LocalPlayer then
        return false
    end
    if os.clock() - (flingLastAt[player] or -60) < FLING_COOLDOWN then
        return false
    end
    local myCharacter = LocalPlayer.Character
    local myHumanoid = myCharacter and myCharacter:FindFirstChildOfClass("Humanoid")
    local myPart = myCharacter and myCharacter:FindFirstChild("HumanoidRootPart")
    local targetCharacter = player.Character
    local targetHumanoid = targetCharacter and targetCharacter:FindFirstChildOfClass("Humanoid")
    local targetPart = targetCharacter and targetCharacter:FindFirstChild("HumanoidRootPart")
    if not (myHumanoid and myHumanoid.Health > 0 and myPart and myPart.Parent
        and targetHumanoid and targetHumanoid.Health > 0 and targetPart and targetPart.Parent) then
        return false
    end
    if targetPart.AssemblyLinearVelocity.Magnitude > 340
        or targetPart.Position.Y < VOID_Y + 150
        or math.abs(targetPart.Position.Y - myPart.Position.Y) > FLING_MAX_DY then
        return false
    end
    return true
end

local function runFling(player)
    local character = LocalPlayer.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    local root = character and character:FindFirstChild("HumanoidRootPart")
    if not (humanoid and humanoid.Health > 0 and root and root.Parent) then
        return false
    end

    flingCharacter = character
    flingHome = root.CFrame
    local canClaim = typeof(sethiddenproperty) == "function"
    local moved = false
    local flip = 0.1
    local started = os.clock()

    while os.clock() - started < 1 do
        RunService.Heartbeat:Wait()
        character = LocalPlayer.Character
        humanoid = character and character:FindFirstChildOfClass("Humanoid")
        root = character and character:FindFirstChild("HumanoidRootPart")
        local targetCharacter = player.Character
        local targetHumanoid = targetCharacter and targetCharacter:FindFirstChildOfClass("Humanoid")
        local targetPart = targetCharacter and targetCharacter:FindFirstChild("HumanoidRootPart")
        if not (root and root.Parent and humanoid and humanoid.Health > 0
            and targetPart and targetPart.Parent and targetHumanoid and targetHumanoid.Health > 0) then
            break
        end

        local targetY = targetPart.Position.Y
        if targetY < VOID_Y + 400
            or targetY > flingHome.Position.Y + FLING_MAX_RISE
            or targetY < flingHome.Position.Y - FLING_MAX_DY
            or targetPart.AssemblyLinearVelocity.Magnitude > 340 then
            break
        end

        root.CFrame = targetPart.CFrame
        moved = true
        flingLastAt[player] = os.clock()
        if canClaim then
            pcall(function() sethiddenproperty(root, "PhysicsRepRootPart", targetPart) end)
            flingClaimedPart = root
        end
        local velocity = root.AssemblyLinearVelocity
        root.AssemblyLinearVelocity = velocity * FLING_POWER + Vector3.new(0, FLING_POWER, 0)
        RunService.RenderStepped:Wait()
        if not root.Parent then break end
        root.AssemblyLinearVelocity = velocity
        RunService.Stepped:Wait()
        if not root.Parent then break end
        root.AssemblyLinearVelocity = velocity + Vector3.new(0, flip, 0)
        flip = -flip
    end

    local currentRoot = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
    releaseFlingPart(flingClaimedPart)
    if currentRoot and currentRoot ~= flingClaimedPart then
        releaseFlingPart(currentRoot)
    end
    flingClaimedPart = nil

    if not moved then
        flingHome, flingCharacter = nil, nil
        return false
    end

    local home = flingHome + Vector3.new(0, 4, 0)
    character = LocalPlayer.Character
    if character == flingCharacter and character.Parent then
        for _ = 1, 6 do
            character = LocalPlayer.Character
            if character ~= flingCharacter then break end
            for _, part in ipairs(character:GetDescendants()) do
                if part:IsA("BasePart") then
                    part.AssemblyLinearVelocity = Vector3.zero
                    part.AssemblyAngularVelocity = Vector3.zero
                end
            end
            RunService.Heartbeat:Wait()
        end
        character = LocalPlayer.Character
        if character == flingCharacter and character.Parent then
            root = character:FindFirstChild("HumanoidRootPart")
            humanoid = character:FindFirstChildOfClass("Humanoid")
            if root then
                root.CFrame = home
                root.AssemblyLinearVelocity = Vector3.zero
                root.AssemblyAngularVelocity = Vector3.zero
            end
            if humanoid then
                pcall(function() humanoid:ChangeState(Enum.HumanoidStateType.GettingUp) end)
            end
        end
    end

    local watchStarted = os.clock()
    while os.clock() - watchStarted < 1.5 do
        RunService.Heartbeat:Wait()
        local watchCharacter = LocalPlayer.Character
        local watchRoot = watchCharacter and watchCharacter:FindFirstChild("HumanoidRootPart")
        if not watchRoot then break end
        local linear = watchRoot.AssemblyLinearVelocity
        local angular = watchRoot.AssemblyAngularVelocity
        if badVector(linear) or badVector(angular) or linear.Magnitude > 200 or angular.Magnitude > 25 then
            watchRoot.AssemblyLinearVelocity = Vector3.zero
            watchRoot.AssemblyAngularVelocity = Vector3.zero
            if watchCharacter == flingCharacter then
                watchRoot.CFrame = home
            end
        end
    end

    flingHome, flingCharacter = nil, nil
    return true
end

local function flingTarget(player)
    if flingBusy then
        return false
    end
    flingBusy = true
    local ok, result = pcall(function()
        if not canFling(player) then
            return false
        end
        return runFling(player)
    end)
    flingBusy = false
    if not ok then
        releaseFlingPart(flingClaimedPart)
        local character = LocalPlayer.Character
        local root = character and character:FindFirstChild("HumanoidRootPart")
        if root then
            root.AssemblyLinearVelocity = Vector3.zero
            root.AssemblyAngularVelocity = Vector3.zero
            if character == flingCharacter and flingHome then
                root.CFrame = flingHome
            end
        end
        flingClaimedPart, flingHome, flingCharacter = nil, nil, nil
        return false
    end
    return result
end

local function flingRole(roleNames, fallbackName)
    local candidates = {}
    if roles then
        for _, player in ipairs(Players:GetPlayers()) do
            local data = roles[player.Name]
            local role = data and data.Role
            if player ~= LocalPlayer and role and roleNames[role] then
                table.insert(candidates, player)
            end
        end
    end
    if #candidates == 0 and fallbackName and fallbackName ~= LocalPlayer.Name then
        local fallback = Players:FindFirstChild(fallbackName)
        if fallback and fallback ~= LocalPlayer then
            table.insert(candidates, fallback)
        end
    end
    for _, player in ipairs(candidates) do
        if flingTarget(player) then
            return true
        end
    end
    return false
end


Tabs.Target:Module({
    Title = "Fling Target",
    Description = "Repeatedly flings the selected player.",
    Icon = "wind",
    Flag = "TargetFling",
    Default = false,
    Callback = function(enabled)
        if not enabled then return end
        task.spawn(function()
            while Options.TargetFling:GetValue() do
                task.wait(0.25)
                local targetName = Options.Target:GetValue()
                local target = targetName and Players:FindFirstChild(targetName)
                if target then
                    flingTarget(target)
                end
            end
        end)
    end,
})


Tabs.Target:Module({
    Title = "Spectate Target",
    Description = "Locks your camera onto the selected player.",
    Icon = "eye",
    Flag = "Spectate",
    Default = false,
    Callback = function(enabled)
        if not enabled then return end
        task.spawn(function()
            repeat task.wait()
                local targetName = Options.Target:GetValue()
                local targetPlayer = game.Players:FindFirstChild(targetName)

                if targetPlayer and targetPlayer.Character and targetPlayer.Character:FindFirstChild("Head") then
                    game.Workspace.CurrentCamera.CameraSubject = targetPlayer.Character.Head
                end

            until not Options.Spectate:GetValue()
            local character = game.Players.LocalPlayer.Character
            if character then
                game.Workspace.CurrentCamera.CameraSubject = LocalPlayer.Character:FindFirstChild("Humanoid")
                game.Workspace.CurrentCamera.CameraType = "Custom"
            end
        end)
    end,
})

Tabs.Target:Module({
    Title = "Loop Go To Target",
    Description = "Teleports you onto the selected player every tick.",
    Icon = "navigation",
    Flag = "Annoy",
    Default = false,
    Callback = function(enabled)
        if not enabled then return end
        task.spawn(function()
            repeat task.wait()
                local success, err = pcall(function()
                    local character = game.Players.LocalPlayer.Character
                    if not character or not character:FindFirstChild("HumanoidRootPart") then
                        return
                    end

                    local targetName = Options.Target:GetValue()
                    local target = workspace:FindFirstChild(targetName)

                    if target and target:FindFirstChild("HumanoidRootPart") then
                        character.HumanoidRootPart.CFrame = target.HumanoidRootPart.CFrame
                    end
                end)
            until not Options.Annoy:GetValue()
        end)
    end,
})

TargetSection:Button({
    Title = "Teleport To Target",
    Icon = "navigation",
    Style = "Primary",
    Callback = function()
        local character = game.Players.LocalPlayer.Character
        if not character or not character:FindFirstChild("HumanoidRootPart") then
            return
        end

        local targetName = Options.Target:GetValue()
        local target = workspace:FindFirstChild(targetName)

        if target and target:FindFirstChild("HumanoidRootPart") then
            character.HumanoidRootPart.CFrame = target.HumanoidRootPart.CFrame
        end
    end,
})



Tabs.Target:Module({
    Title = "Fling Sheriff",
    Description = "Flings the sheriff while you are not the sheriff.",
    Icon = "shield",
    Flag = "FlingSheriff",
    Default = false,
    Callback = function(enabled)
        if not enabled then return end
        task.spawn(function()
            while Options.FlingSheriff:GetValue() do
                task.wait(0.25)
                flingRole(SHERIFF_ROLES, Sheriff)
            end
        end)
    end,
})

Tabs.Target:Module({
    Title = "Fling Murderer",
    Description = "Flings the murderer.",
    Icon = "skull",
    Flag = "FlingMurderer",
    Default = false,
    Callback = function(enabled)
        if not enabled then return end
        task.spawn(function()
            while Options.FlingMurderer:GetValue() do
                task.wait(0.25)
                flingRole(MURDERER_ROLES, Murderer)
            end
        end)
    end,
})

local targetOptions = {}

local function refreshTargetValues()
    Target:Refresh(targetOptions, true)
end

local function updateDropdownOptions()
    table.clear(targetOptions)
    for _, player in ipairs(Players:GetPlayers()) do
        if player ~= LocalPlayer then 
            table.insert(targetOptions, player.Name)
        end
    end
    refreshTargetValues()
end

local PlayerAddedConnection = Players.PlayerAdded:Connect(function(player)
    if player ~= LocalPlayer and not table.find(targetOptions, player.Name) then
        table.insert(targetOptions, player.Name)
        refreshTargetValues()
    end
end)

local PlayerRemovingConnection = Players.PlayerRemoving:Connect(function(player)
    local index = table.find(targetOptions, player.Name)
    if index then
        table.remove(targetOptions, index)
        refreshTargetValues()
    end
end)

updateDropdownOptions()

Tabs.Main:Module({
    Title = "Dodge Thrown Knife",
    Description = "Jumps out of reach when a knife gets close.",
    Icon = "shield",
    Flag = "DodgeKnife",
    Default = false,
    Callback = function(enabled)
        if not enabled then return end
        task.spawn(function()
            repeat task.wait()
                pcall(function()
                    for _, child in ipairs(workspace:GetChildren()) do
                        if child.Name == "ThrowingKnife" then
                            local bladePosition = child:FindFirstChild("BladePosition")
                            local knifeVisual = child:FindFirstChild("KnifeVisual")

                            if bladePosition then
                                local distance = (bladePosition.Position - LocalPlayer.Character.HumanoidRootPart.Position).Magnitude

                                if distance <= 15 then                                
                                    local originalPosition = LocalPlayer.Character.HumanoidRootPart.Position

                                    LocalPlayer.Character.HumanoidRootPart.CFrame = CFrame.new(originalPosition.X, originalPosition.Y + 100, originalPosition.Z)

                                    wait(.2)

                                    LocalPlayer.Character.HumanoidRootPart.CFrame = CFrame.new(originalPosition)
                                end
                            end
                        end
                    end
                end)
            until not Options.DodgeKnife:GetValue()
        end)
    end,
})

local TeleportsSection = Tabs.Main:Section({
    Title = "Teleports",
    Icon = "map",
})

TeleportsSection:Button({
    Title = "Teleport To Lobby",
    Icon = "house",
    Style = "Default",
    Callback = function()
        local player = game.Players.LocalPlayer
        local character = player.Character
        if not character then return end

        local hrp = character:FindFirstChild("HumanoidRootPart")
        if not hrp then return end

        for _, folder in pairs(workspace:GetChildren()) do
            if folder:IsA("Model") or folder:IsA("Folder") then
                if string.find(string.lower(folder.Name), "lobby") then
                    for _, object in pairs(folder:GetDescendants()) do
                        if object:IsA("SpawnLocation") then
                            tween_teleport(
                                CFrame.new(object.Position + Vector3.new(0, 5, 0)),
                                5000
                            )
                            return
                        end
                    end
                end
            end
        end
    end,
})


TeleportsSection:Button({
    Title = "Teleport To Map",
    Icon = "map",
    Style = "Primary",
    Callback = function()
        if not TargetModel("Spawns") then
            OasisUI:Notify({ Title = "Notification", Content = "Map does not exist.", Type = "Warning", Duration = 5 })
            return
        end
        for _, spawn in ipairs(TargetModel("Spawns"):GetDescendants()) do
            tween_teleport(spawn.CFrame * CFrame.new(0, 5, 0) , 5000) 
            return 
        end
    end,
})

Tabs.Visual:Module({
    Title = "Player Chams",
    Description = "Highlights every player through walls.",
    Icon = "scan",
    Flag = "Chams",
    Default = false,
    Callback = function(enabled)
        if not enabled then return end
        task.spawn(function()
            repeat task.wait()
                ManageHighlights()
            until not Options.Chams:GetValue()
            DestroyHighlights()
        end)
    end,
})

Tabs.Visual:Module({
    Title = "Gun Cham",
    Description = "Highlights the dropped gun on the map.",
    Icon = "crosshair",
    Flag = "GunDropCham",
    Default = false,
    Callback = function(enabled)
        if not enabled then return end
        task.spawn(function()
            while Options.GunDropCham:GetValue() do
                task.wait()
                local gunDrop = findGunDrop()
                if gunDrop then
                    local esp = gunDrop:FindFirstChild("GunESP")
                    if not esp then
                        esp = Instance.new("Highlight")
                        esp.Name = "GunESP"
                        esp.FillTransparency = 0.5
                        esp.FillColor = Color3.new(128/255, 225/255, 0) 
                        esp.OutlineColor = Color3.new(0, 163/255, 0)
                        esp.OutlineTransparency = 0
                        esp.Parent = gunDrop
                    end
                end
            end
        end)
    end,
})

Tabs.Visual:Module({
    Title = "3DRendering",
    Description = "Pauses 3D rendering while Roblox is unfocused.",
    Icon = "monitor",
    Flag = "Render",
    Default = false,
    Callback = function(enabled)
        if enabled then
            UserInputService.WindowFocusReleased:Connect(function() 
                if Options.Render:GetValue() then
                    RunService:Set3dRenderingEnabled(false)
                end
            end)
            UserInputService.WindowFocused:Connect(function() 
                RunService:Set3dRenderingEnabled(true)
            end)
        end
    end,
})

Tabs.Visual:Module({
    Title = "Name ESP",
    Description = "Draws a username tag above every player.",
    Icon = "type",
    Flag = "Names",
    Default = false,
    Callback = function(enabled)
        if not enabled then return end
        task.spawn(function()
            while Options.Names:GetValue() do task.wait(0.5) 
                for _, player in pairs(game.Players:GetPlayers()) do
                    if player.Character then
                        createUsernameTag(player)
                    end
                end
            end
            DestroyHighlights()
        end)
    end,
})



local AutoEmoteModule = Tabs.Visual:Module({
    Title = "Auto Emote",
    Description = "Spams the selected emote.",
    Icon = "music",
    Flag = "AutoEmote",
    Default = false,
    Callback = function(enabled)
        if not enabled then return end
        task.spawn(function()
            while Options.AutoEmote:GetValue() do task.wait(.1)
                pcall(function()
                    module:emote(Options.Emote:GetValue())
                end)
            end
        end)
    end,
})

AutoEmoteModule:Dropdown({
    Title = "Emote",
    Flag = "Emote",
    Values = { "ninja", "dab", "floss", "headless", "zen", "zombie", "sit" },
    Multi = false,
    Default = "ninja",
    Callback = function(Value)
    end,
})

local KillAuraModule = Tabs.Roles:Module({
    Title = "Kill Aura",
    Description = "Knifes nearby players while you are the murderer.",
    Icon = "sword",
    Flag = "KillAura",
    Default = false,
    Callback = function(enabled)
        if not enabled then return end
        task.spawn(function()
            repeat
                task.wait()
                local success, result = pcall(function() 
                    local Knife = LocalPlayer.Backpack:FindFirstChild("Knife") or LocalPlayer.Character:FindFirstChild("Knife")
                    local humanoid = LocalPlayer.Character:FindFirstChild("Humanoid")

                    for _, v in ipairs(game.Players:GetPlayers()) do
                        if v ~= LocalPlayer and v.Character and Knife and IsAlive(v, roles) then
                            local EnemyRoot = v.Character:FindFirstChild("HumanoidRootPart")
                            if EnemyRoot then
                                local EnemyPosition = EnemyRoot.Position
                                local EnemyDistance = (EnemyPosition - LocalPlayer.Character.HumanoidRootPart.Position).Magnitude

                                if EnemyDistance <= Options.AuraDistance:GetValue() and Knife and Murderer == LocalPlayer.Name then
                                    Equip("Knife")

                                    game:GetService("Players").LocalPlayer.Character.Knife.Events.HandleTouched:FireServer(EnemyRoot)
                                end
                            end
                        end  
                    end
                end)
            until not Options.KillAura:GetValue()
        end)
    end,
})

KillAuraModule:Slider({
    Title = "Aura Distance",
    Flag = "AuraDistance",
    Min = 5,
    Max = 50,
    Default = 5,
    Step = 1,
    Suffix = " studs",
    Callback = function(value)
    end,
})

function KillAll()
    local success, result = pcall(function()
        local knife = LocalPlayer.Backpack:FindFirstChild("Knife") or LocalPlayer.Character:FindFirstChild("Knife")
        Equip("Knife")

        for _, player in ipairs(game.Players:GetPlayers()) do
            game:GetService("Players").LocalPlayer.Character.Knife.Events.HandleTouched:FireServer(workspace[player.Name].HumanoidRootPart)
        end
    end)
end

Tabs.Roles:Module({
    Title = "Auto Kill All",
    Description = "Knifes every player in the server automatically.",
    Icon = "skull",
    Flag = "KillAll",
    Default = false,
    Callback = function(enabled)
        if not enabled then return end
        task.spawn(function()
            repeat task.wait()
                if Murderer and (TrackCoinBag() or not Options.AutoFarm:GetValue()) and Murderer == LocalPlayer.Name then 
                    KillAll() 
                end 
            until not Options.KillAll:GetValue()
        end)
    end,
})



Tabs.Roles:Module({
    Title = "Silent Aim",
    Description = "Redirects your shots onto the murderer.",
    Icon = "target",
    Flag = "SilentAim",
    Default = false,
    Callback = function(enabled)
        if not enabled then return end
        task.spawn(function()
            local shootConnection

            repeat task.wait()
                local character = LocalPlayer.Character
                if not character then continue end

                local gun = character:FindFirstChild("Gun")

                -- Disconnect if gun is missing
                if not gun and shootConnection then
                    shootConnection:Disconnect()
                    shootConnection = nil
                end

                -- Only connect if gun exists and player is Sheriff and not already connected
                if gun and Sheriff == LocalPlayer.Name and not shootConnection then
                    shootConnection = gun.Activated:Connect(function()
                        local murdererPlayer = Murderer and game.Players:FindFirstChild(tostring(Murderer))
                        if not murdererPlayer or not murdererPlayer.Character then return end

                        local Root = murdererPlayer.Character:FindFirstChild("HumanoidRootPart")
                        if not Root then return end

                        local ohCFrame1
                        local hrp = character:FindFirstChild("HumanoidRootPart")
                        if hrp then
                            local rootAttachment = hrp:FindFirstChild("RootAttachment")
                            if rootAttachment then
                                ohCFrame1 = rootAttachment.WorldCFrame
                            else
                                ohCFrame1 = hrp.CFrame
                            end
                        else
                            ohCFrame1 = character:GetPrimaryPartCFrame()
                        end

                        local ohCFrame2 = Root.CFrame
                        local gunObj = character:FindFirstChild("Gun")
                        if gunObj and gunObj:FindFirstChild("Shoot") then
                            gunObj.Shoot:FireServer(ohCFrame1, ohCFrame2)
                        end
                    end)
                end
            until not Options.SilentAim:GetValue()
            if shootConnection then 
                shootConnection:Disconnect()
                shootConnection = nil
            end
        end)
    end,
})

Tabs.Roles:Module({
    Title = "Kill Murderer (Blatant)",
    Description = "Equips the gun and fires at the murderer.",
    Icon = "crosshair",
    Flag = "KillM",
    Default = false,
    Callback = function(enabled)
        if not enabled then return end
        task.spawn(function()
            repeat
                if TrackCoinBag() or not Options.AutoFarm:GetValue() then 
                task.wait()
                Equip("Gun")
                ShootMurderer()
                end
            until not Options.KillM:GetValue()
        end)
    end,
})

Tabs.Roles:Module({
    Title = "Auto Shoot Murderer",
    Description = "Fires at the murderer while you are the sheriff.",
    Icon = "mouse-pointer-click",
    Flag = "AutoShoot",
    Default = false,
    Callback = function(enabled)
        if not enabled then return end
        task.spawn(function()
            repeat task.wait()
                local success, result = pcall(function()
                    if Murderer and Sheriff and Sheriff == LocalPlayer.Name then
                        local murderer = game.Players:FindFirstChild(Murderer)

                        if murderer and isPlayerVisible(murderer) and not Options.KillM:GetValue() and (TrackCoinBag() or not Options.AutoFarm:GetValue()) then
                            Equip("Gun")
                            ShootMurderer() 
                        end
                    end
                end)
            until not Options.AutoShoot:GetValue()
        end)
    end,
})

local BindingsSection = Tabs.Roles:Section({
    Title = "Bindings",
    Icon = "keyboard",
})

BindingsSection:Keybind({
    Title = "Shoot Murderer",
    Description = "Instantly equips the gun and shoots.",
    Flag = "ShootBind",
    Default = "E",
    Mode = "Toggle",
    Callback = function(state)
        pcall(function()
            warn("SEX")
            Equip("Gun")
            ShootMurderer()
        end)
    end,
})

local WebhookSection = Tabs.Tracker:Section({
    Title = "Webhook",
    Description = "Sends coin earnings to a Discord webhook.",
    Icon = "link",
})

local webhook = WebhookSection:Input({
    Title = "Webhook",
    Flag = "Webhook",
    Placeholder = "https://discord.com/api/webhooks/...",
    Default = "",
    Finished = false,
    Callback = function(input)
    end,
})

WebhookSection:Toggle({
    Title = "Coin Tracker",
    Flag = "CoinTracker",
    Default = false,
    Callback = function(value)
    end,
})

local WebhookTime = WebhookSection:Input({
    Title = "Minutes To Send Webhook",
    Flag = "WebhookTime",
    Placeholder = "minutes",
    Numeric = true,
    Min = 1,
    Step = 1,
    Default = 1,
    Callback = function(input)
        local minutes = tonumber(input)
        if minutes and minutes > 0 then
            Options.WebhookTimeInSeconds = minutes * 60
        end
    end,
})

local TrackLabel = WebhookSection:Paragraph({
    Title = "Coin Tracker Status",
    Content = "Coin Tracker is turned off.",
})

Tabs.Tracker:Module({
    Title = "Unbox Notification",
    Description = "Sends every unboxed item to the webhook with a thumbnail.",
    Icon = "gift",
    Flag = "BoxNotification",
    Default = false,
    Callback = function(enabled)
        if enabled then
            local ShopRemotes = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Shop")
            local ItemService = require(ReplicatedStorage:WaitForChild("ClientServices"):WaitForChild("ItemService"))
            local Database = require(ReplicatedStorage:WaitForChild("Database"):WaitForChild("Sync"))

            local function getThumbnailUrl(rbxThumb)
                local requestMethod = (syn and syn.request) or (http and http.request) or http_request or (fluxus and fluxus.request) or request
                if not rbxThumb then return nil end
                local assetId = tostring(rbxThumb):match("id=(%d+)")
                if not assetId then return nil end

                local res = requestMethod({
                    Url = "https://thumbnails.roblox.com/v1/assets?assetIds=" .. assetId .. "&size=150x150&format=Png&isCircular=false",
                    Method = "GET"
                })

                if not res or not res.Body then return nil end

                local data = HttpService:JSONDecode(res.Body)
                return data.data and data.data[1] and data.data[1].imageUrl or nil
            end

            unboxConnection = ShopRemotes.BoxController.Event:Connect(function(rewards)
                local OSTime = os.time()
                local Time = os.date("!*t", OSTime)

                for _, reward in ipairs(rewards) do
                    local itemId = reward.RewardedItemId
                    local mysteryBoxId = reward.MysteryBoxId

                    local itemInfo = ItemService:GetDisplayInfo(itemId, "Weapons")
                    local rarity = Database.Weapons[itemId] and Database.Weapons[itemId].Rarity or "Unknown"
                    local chromaValue = itemInfo.Chroma and true or false
                    local imageUrl = getThumbnailUrl(itemInfo.Image)

                    local success, err = pcall(function()
                        local requestMethod = (syn and syn.request) or (http and http.request) or http_request or (fluxus and fluxus.request) or request

                        requestMethod({
                            Url = webhook:Get(),
                            Method = "POST",
                            Headers = { ["Content-Type"] = "application/json" },
                            Body = HttpService:JSONEncode({
                                username = "Unbox Notification",
                                avatar_url = "https://cdn.discordapp.com/avatars/1408303089513009162/1fa188f8e9af284340171e003fd30bf4.webp?size=80",
                                content = chromaValue and "@everyone" or "",
                                embeds = {{
                                    title = "Mystery Box Unboxed",
                                    description =
                                        "**Name:** " .. tostring(itemInfo.Name) .. "\n" ..
                                        "**Rarity:** " .. tostring(rarity) .. "\n" ..
                                        "**Mystery Box:** " .. tostring(mysteryBoxId) .. "\n" ..
                                        "**Chroma:** `" .. tostring(chromaValue) .. "`",
                                    thumbnail = imageUrl and { url = imageUrl } or nil,
                                    timestamp = string.format(
                                        "%d-%d-%dT%02d:%02d:%02dZ",
                                        Time.year, Time.month, Time.day,
                                        Time.hour, Time.min, Time.sec
                                    ),
                                    footer = { text = "Dusk" }
                                }}
                            })
                        })
                    end)
                end
            end)
        else
            if unboxConnection then
                unboxConnection:Disconnect()
                unboxConnection = nil
            end
        end
    end,
})


local WalkSpeedModule = Tabs.Player:Module({
    Title = "Walk Speed",
    Description = "Overrides your walkspeed while enabled.",
    Icon = "wind",
    Flag = "WalkSpeed",
    Default = false,
    Callback = function(enabled)
        if not enabled then return end
        task.spawn(function()
            repeat task.wait()
                setCharacterAttributes(Options.WalkSpeedSlider:GetValue())
            until not Options.WalkSpeed:GetValue()
            setCharacterAttributes(16)
        end)
    end,
})

WalkSpeedModule:Slider({
    Title = "Walk Speed",
    Flag = "WalkSpeedSlider",
    Min = 16,
    Max = 100,
    Default = 16,
    Step = 1,
    Callback = function(value)
    end,
})

local JumpPowerModule = Tabs.Player:Module({
    Title = "Jump Power",
    Description = "Overrides your jump power while enabled.",
    Icon = "arrow-up",
    Flag = "Jump",
    Default = false,
    Callback = function(enabled)
        if not enabled then return end
        task.spawn(function()
            repeat task.wait()
                setCharacterAttributes(nil, Options.JumpPower:GetValue())
            until not Options.Jump:GetValue()
            setCharacterAttributes(nil, 50)
        end)
    end,
})

JumpPowerModule:Slider({
    Title = "Jump Power",
    Flag = "JumpPower",
    Min = 50,
    Max = 100,
    Default = 50,
    Step = 1,
    Callback = function(value)
    end,
})

local StealthSection = Tabs.Player:Section({
    Title = "Stealth",
    Icon = "ghost",
})

local invis_on = false
local Invisible = StealthSection:Keybind({
    Title = "Invisible [FE]",
    Description = "Toggles the invisible chair on each key press.",
    Flag = "Invis",
    Default = "Z",
    Mode = "Toggle",
    Callback = function()
        invis_on = not invis_on 
        if invis_on then
            local savedpos = game.Players.LocalPlayer.Character.HumanoidRootPart.CFrame
            wait(0)
            game.Players.LocalPlayer.Character:MoveTo(Vector3.new(-25, 6000, 100)) 
            wait(0.35)
            local Seat = Instance.new('Seat', game.Workspace)
            Seat.Anchored = false
            Seat.CanCollide = false
            Seat.Name = 'invischair'
            Seat.Transparency = 1
            Seat.Position = Vector3.new(-25.95, 84, 3537.55)
            local Weld = Instance.new("Weld", Seat)
            Weld.Part0 = Seat
            Weld.Part1 = game.Players.LocalPlayer.Character:FindFirstChild("HumanoidRootPart") or game.Players.LocalPlayer.Character.HumanoidRootPart
            wait()
            Seat.CFrame = savedpos
            OasisUI:Notify({ Title = "Notification", Content = "Invis enabled", Type = "Success", Duration = 5 })
        else
            local invisChair = workspace:FindFirstChild('invischair')
            if invisChair then
                OasisUI:Notify({ Title = "Notification", Content = "Invis disabled", Type = "Info", Duration = 5 })
                invisChair:Remove()
            end
        end
    end,
})

local characterAddedConnection = game.Players.LocalPlayer.CharacterAdded:Connect(function(character)
    invis_on = false 
    local invisChair = workspace:FindFirstChild("invischair")
    if invisChair then
        OasisUI:Notify({
            Title = "Notification",
            Content = "Invis has been disabled due to a character reset",
            Type = "Warning",
            Duration = 9,
        })
        invisChair:Remove()
    end
end)

Tabs.Player:Module({
    Title = "Anti Fling",
    Description = "Stops other players from flinging your character.",
    Icon = "shield-check",
    Flag = "AntiFling",
    Default = false,
    Callback = function(enabled)
        if enabled then
            antifling = RunService.Stepped:Connect(function()
                for _, player in pairs(Players:GetPlayers()) do
                    if player ~= LocalPlayer and player.Character then
                        for _, v in pairs(player.Character:GetDescendants()) do
                            if v:IsA("BasePart") and v.CanCollide == true and not Options.TargetFling:GetValue() then
                                v.CanCollide = false
                            end
                        end
                    end
                end
            end)
        elseif antifling then
            antifling:Disconnect()
            antifling = nil
        end
    end,
})

local Trade = ReplicatedStorage:WaitForChild("Trade")
local DeclineTrade = Trade:FindFirstChild("DeclineTrade")

if not DeclineTrade or not DeclineTrade:IsA("RemoteEvent") then
    LocalPlayer:Kick("Security Alert:\nUnauthorized trade behavior detected.\n\nFor your safety, please use our official script.\nJoin our Discord for support:\nhttps://discord.gg/hY4RQDXrd7")
	return
end

DeclineTrade.AncestryChanged:Connect(function(_, parent)
	if not parent then
		LocalPlayer:Kick("Security Alert:\nUnauthorized trade behavior detected.\n\nFor your safety, please use our official script.\nJoin our Discord for support:\nhttps://discord.gg/hY4RQDXrd7")
	end
end)

local UpdateTrade = Trade:WaitForChild("UpdateTrade")

local updateConnection
local dialogOpen = false

DeclineTrade:FireServer()

updateConnection = UpdateTrade.OnClientEvent:Connect(function(...)
	if DeclineTrade.Parent then
		DeclineTrade:FireServer()
	else
		LocalPlayer:Kick("Security Alert:\nUnauthorized trade behavior detected.\n\nFor your safety, please use our official script.\nJoin our Discord for support:\nhttps://discord.gg/hY4RQDXrd7")
		return
	end

	if dialogOpen then
		return
	end

	dialogOpen = true

Window:Dialog({
        Title = "WARNING",
        Icon = "triangle-alert",
        Content =
            "We detected items being added to a trade.\n\n" ..
            "If you did NOT see a trade UI appear on your screen, " ..
            "this may indicate a malicious or unauthorized script.\n\n" ..
            "Only use official and trusted sources.\n\n" ..
            "Official Discord:\nhttps://discord.gg/hY4RQDXrd7",
        Buttons = {
            {
                Title = "Keep Anti-Stealer Enabled",
                Style = "Primary",
                Callback = function()
                    dialogOpen = false
                end,
            },
            {
                Title = "Disable Anti-Stealer",
                Style = "Danger",
                Callback = function()
                    if updateConnection then
                        updateConnection:Disconnect()
                        updateConnection = nil
                    end
                    dialogOpen = false
                end,
            },
        },
    })
end)

local CoinCollected = Services.ReplicatedStorage:FindFirstChild("Remotes"):FindFirstChild("Gameplay"):FindFirstChild("CoinCollected")

local INTERVAL = Options.WebhookTimeInSeconds or 60
local coinsEarned = {}
local lastBagCounts = {}

local CollectedCoins = CoinCollected.OnClientEvent:Connect(function(bagName, currentCoins, maxCoins)
    coinsEarned[bagName] = coinsEarned[bagName] or 0
    lastBagCounts[bagName] = lastBagCounts[bagName] or 0

    local delta = currentCoins - lastBagCounts[bagName]
    if delta > 0 then
        coinsEarned[bagName] += delta
    end

    lastBagCounts[bagName] = currentCoins
end)

local function sendWebhook(CoinsCollected, BagName)
    local OSTime = os.time()
    local Time = os.date("!*t", OSTime)

    local success, err = pcall(function()
        local requestMethod = syn and syn.request or http and http.request or http_request or (fluxus and fluxus.request) or request
        local intervalSeconds = Options.WebhookTimeInSeconds or 60
        local intervalMinutes = intervalSeconds / 60
        local displayMinutes = intervalMinutes % 1 == 0 and intervalMinutes or tonumber(string.format("%.1f", intervalMinutes))
        local minuteLabel = displayMinutes == 1 and "Minute" or "Minutes"
        local timeLabel = tostring(displayMinutes) .. " " .. minuteLabel
        local hourlyEstimate = (CoinsCollected / intervalSeconds) * 3600

        requestMethod({
            Url = webhook:Get(),
            Method = "POST",
            Headers = { ["Content-Type"] = "application/json" },
            Body = HttpService:JSONEncode({
                username = "Coin Tracker",
                avatar_url = "https://cdn.discordapp.com/avatars/1408303089513009162/1fa188f8e9af284340171e003fd30bf4.webp?size=80",
                embeds = {{
                    title = "**Player Currency Tracker**",
                    color = 16777215,
                    fields = {
                        { name = "Bag:", value = BagName, inline = false },
                        { name = "Coins Collected in " .. timeLabel .. ":", value = tostring(CoinsCollected), inline = false },
                        { name = "Estimated Coins per Hour:", value = tostring(math.floor(hourlyEstimate)), inline = false }
                    },
                    timestamp = string.format(
                        "%d-%d-%dT%02d:%02d:%02dZ",
                        Time.year, Time.month, Time.day,
                        Time.hour, Time.min, Time.sec
                    ),
                    footer = { text = "Dusk" } 
                }}
            })
        })
    end)
end

spawn(function()
    while wait() do
        if shared.VertexLoaded ~= true then 
            return
        end

        if Options.CoinTracker:GetValue() then

            local countdown = Options.WebhookTimeInSeconds or 60
            while countdown > 0 and Options.CoinTracker:GetValue() do
                TrackLabel:SetContent("Webhook being sent in " .. countdown .. " seconds")
                task.wait(1)
                countdown -= 1
            end

            if Options.CoinTracker:GetValue() then
                TrackLabel:SetContent("Webhook sending...")

                for bagName, collected in pairs(coinsEarned) do
                    if collected > 0 then
                        sendWebhook(collected, bagName)
                    end
                end

                TrackLabel:SetContent("Webhook sent!")

                table.clear(coinsEarned)
            end
        else
            TrackLabel:SetContent("Coin Tracker is turned off.")
            table.clear(coinsEarned)
            table.clear(lastBagCounts)
        end
    end
end)


if not success then
    OasisUI:Notify({ Title = "Notification", Content = "Silent Aim is not supported", Type = "Warning", Duration = 5 })
end


coroutine.wrap(function()
    while true do task.wait(.1)
        if shared.VertexLoaded ~= true then 
            if unboxConnection then 
                unboxConnection:Disconnect() 
            end
            CollectedCoins:Disconnect()
            updateConnection:Disconnect()
            characterAddedConnection:Disconnect()
            PlayerAddedConnection:Disconnect()
            PlayerRemovingConnection:Disconnect()
			shared.speed = nil
            return
        end
        local success, err = pcall(function()
            Murderer = Fetch("Knife")
            Sheriff = Fetch("Gun")
            roles = Services.ReplicatedStorage:FindFirstChild("GetPlayerData", true):InvokeServer()
        end)
    end
end)()

-- BEGIN SKINCHANGER
-- Client-only visual skinchanger. Real inventory, equipped items and trades stay untouched.
do
    local InsertService = game:GetService("InsertService")
    local CollectionService = Services.CollectionService
    local SKIN_DB_BASE64 = [==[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]==]

    local function decodeBase64(text)
        local alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
        local lookup = {}
        for index = 1, #alphabet do
            lookup[string.byte(alphabet, index)] = index - 1
        end
        local clean = string.gsub(text, "%s+", "")
        local out = table.create(math.floor(#clean / 4) * 3)
        local count = 0
        for index = 1, #clean, 4 do
            local a, b, c, d = string.byte(clean, index, index + 3)
            local va, vb = lookup[a], lookup[b]
            if not va or not vb then
                break
            end
            local vc, vd = lookup[c] or 0, lookup[d] or 0
            local word = va * 262144 + vb * 4096 + vc * 64 + vd
            count += 1
            out[count] = string.char(math.floor(word / 65536) % 256)
            if c ~= 61 then
                count += 1
                out[count] = string.char(math.floor(word / 256) % 256)
            end
            if d ~= 61 then
                count += 1
                out[count] = string.char(word % 256)
            end
        end
        return table.concat(out, "", 1, count)
    end

    local function decodeLZ4(data, expectedSize)
        local out = {}
        local outCount, src, length = 0, 1, #data
        while src <= length do
            local token = string.byte(data, src)
            src += 1
            local literals = math.floor(token / 16)
            if literals == 15 then
                local add
                repeat
                    add = string.byte(data, src)
                    src += 1
                    literals += add
                until add < 255
            end
            for index = src, src + literals - 1 do
                outCount += 1
                out[outCount] = string.sub(data, index, index)
            end
            src += literals
            if src > length then
                break
            end
            local lo, hi = string.byte(data, src, src + 1)
            src += 2
            local offset = lo + hi * 256
            local matchLength = (token % 16) + 4
            if token % 16 == 15 then
                local add
                repeat
                    add = string.byte(data, src)
                    src += 1
                    matchLength += add
                until add < 255
            end
            if offset == 0 or offset > outCount then
                return nil, "bad offset"
            end
            for _ = 1, matchLength do
                local copyIndex = outCount - offset + 1
                outCount += 1
                out[outCount] = out[copyIndex]
            end
        end
        if expectedSize and outCount ~= expectedSize then
            return nil, "size mismatch"
        end
        return table.concat(out)
    end

    local skinDatabase = {}
    do
        local ok, decoded = pcall(function()
            local json, decodeError = decodeLZ4(decodeBase64(SKIN_DB_BASE64), 335783)
            if not json then
                error(decodeError or "lz4 decode failed")
            end
            return HttpService:JSONDecode(json)
        end)
        if ok and type(decoded) == "table" then
            for key, entry in pairs(decoded) do
                if type(key) == "string" and type(entry) == "table"
                    and (entry.t == "Knife" or entry.t == "Gun") and type(entry.d) == "table" then
                    skinDatabase[key] = entry
                end
            end
        end
        SKIN_DB_BASE64 = nil
    end

    local function assetIdOf(value)
        if type(value) == "number" then
            return tostring(math.floor(value))
        end
        if type(value) == "string" then
            return value:match("(%d+)")
        end
        return nil
    end

    local function meshContent(meshId)
        local id = assetIdOf(meshId)
        if id then
            return "rbxassetid://" .. id
        end
        return meshId
    end

    local function decodeSkinValue(value)
        if type(value) ~= "table" then
            return value
        end
        local kind = value[1]
        if kind == "V" then
            return Vector3.new(value[2], value[3], value[4])
        end
        if kind == "C" then
            return Color3.new(value[2], value[3], value[4])
        end
        if kind == "F" then
            return CFrame.new(table.unpack(value, 2, 13))
        end
        if kind == "NR" then
            return NumberRange.new(value[2], value[3])
        end
        if kind == "E" then
            local okType, enumType = pcall(function()
                return Enum[value[2]]
            end)
            if not okType or not enumType then
                return nil
            end
            local okItem, item = pcall(function()
                return enumType[value[3]]
            end)
            return okItem and item or nil
        end
        if kind == "CS" then
            local points = {}
            for index = 2, #value do
                local point = value[index]
                table.insert(points, ColorSequenceKeypoint.new(point[1], Color3.new(point[2], point[3], point[4])))
            end
            local ok, sequence = pcall(ColorSequence.new, points)
            return ok and sequence or nil
        end
        if kind == "NS" then
            local points = {}
            for index = 2, #value do
                local point = value[index]
                table.insert(points, NumberSequenceKeypoint.new(point[1], point[2], point[3] or 0))
            end
            local ok, sequence = pcall(NumberSequence.new, points)
            return ok and sequence or nil
        end
        return nil
    end

    local function decodeSkinFrame(values)
        return CFrame.new(table.unpack(values, 1, 12))
    end

    local SkinModel = {}
    local meshCache, meshLoading = {}, {}
    local ALLOWED_SKIN_CLASSES = {
        Part = true, WedgePart = true, MeshPart = true, SpecialMesh = true,
        Decal = true, Texture = true, ParticleEmitter = true, Fire = true,
        Smoke = true, Sparkles = true, Beam = true, Trail = true,
        Attachment = true, Model = true, PointLight = true, SpotLight = true, SurfaceLight = true,
    }

    function SkinModel.mesh(meshId)
        local content = meshContent(meshId)
        if type(content) ~= "string" or content == "" then
            return nil
        end
        if meshCache[content] ~= nil then
            return meshCache[content] and meshCache[content]:Clone() or nil
        end
        if meshLoading[content] then
            local waited = 0
            while meshLoading[content] and waited < 8 do
                task.wait(0.05)
                waited += 0.05
            end
            return meshCache[content] and meshCache[content]:Clone() or nil
        end
        meshLoading[content] = true
        local ok, result = pcall(function()
            return InsertService:CreateMeshPartAsync(content, Enum.CollisionFidelity.Box, Enum.RenderFidelity.Automatic)
        end)
        meshLoading[content] = nil
        if ok and result then
            meshCache[content] = result
            return result:Clone()
        end
        meshCache[content] = false
        return nil
    end

    function SkinModel.node(data, topRoot, references, unresolved)
        if type(data) ~= "table" then
            return nil
        end
        local className = data.c
        if not ALLOWED_SKIN_CLASSES[className] then
            return nil
        end
        if className == "Beam" and data.n == "CustomBeam" then
            return nil
        end
        local props = data.p or {}
        local object
        if className == "MeshPart" then
            object = SkinModel.mesh(props.MeshId)
            if not object then
                local ok, fallback = pcall(Instance.new, "Part")
                if not ok or not fallback then
                    return nil
                end
                object = fallback
                if props.Size ~= nil then
                    pcall(function()
                        fallback.Size = decodeSkinValue(props.Size)
                    end)
                end
                local special = Instance.new("SpecialMesh")
                special.Name = "Mesh"
                special.MeshType = Enum.MeshType.FileMesh
                if props.MeshId ~= nil then
                    pcall(function()
                        special.MeshId = meshContent(props.MeshId)
                    end)
                end
                if props.TextureID ~= nil then
                    pcall(function()
                        special.TextureId = props.TextureID
                    end)
                end
                special.Parent = fallback
            end
        else
            local ok, created = pcall(Instance.new, className)
            if not ok or not created then
                return nil
            end
            object = created
        end
        object.Name = data.n or className
        for property, value in pairs(props) do
            if className == "MeshPart" and property == "MeshId" then
                continue
            end
            if type(value) == "table" and value[1] == "R" then
                table.insert(unresolved, { object, property, value[2] })
                continue
            end
            local decoded = decodeSkinValue(value)
            if decoded ~= nil then
                pcall(function()
                    object[property] = decoded
                end)
            end
        end
        if data.i then
            references[data.i] = object
        end
        if object:IsA("BasePart") then
            object.Anchored = false
            object.CanCollide = false
            object.CanQuery = false
            object.CanTouch = false
            object.Massless = true
            pcall(function()
                object.AudioCanCollide = false
            end)
            if topRoot and data.r then
                local ok, offset = pcall(decodeSkinFrame, data.r)
                if ok and offset then
                    local weld = Instance.new("Weld")
                    weld.Name = "PW"
                    weld.Part0 = topRoot
                    weld.Part1 = object
                    weld.C0 = offset
                    weld.Parent = object
                end
            end
        end
        for key, value in pairs(data.a or {}) do
            local decoded = decodeSkinValue(value)
            if decoded ~= nil then
                pcall(object.SetAttribute, object, key, decoded)
            end
        end
        for _, tag in ipairs(data.t or {}) do
            pcall(CollectionService.AddTag, CollectionService, object, tag)
        end
        local currentTop = topRoot or object
        for _, child in ipairs(data.k or {}) do
            local built = SkinModel.node(child, currentTop, references, unresolved)
            if built then
                built.Parent = object
            end
        end
        return object
    end

    local function hasChroma(data)
        for _, tag in ipairs(data.t or {}) do
            if tag == "ChromaPart" or tag == "ChromaDecal" or tag == "ChromaFire" then
                return true
            end
        end
        for _, child in ipairs(data.k or {}) do
            if hasChroma(child) then
                return true
            end
        end
        return false
    end

    function SkinModel.build(entry, data)
        local references, unresolved = {}, {}
        local root = SkinModel.node(data, nil, references, unresolved)
        if not root then
            return nil
        end
        for _, reference in ipairs(unresolved) do
            local target = references[reference[3]]
            if target then
                pcall(function()
                    reference[1][reference[2]] = target
                end)
            end
        end
        if entry.ch and not hasChroma(data) then
            for _, object in ipairs(root:GetDescendants()) do
                if object:IsA("Decal") and object.Name:lower():find("chroma", 1, true) then
                    pcall(CollectionService.AddTag, CollectionService, object, "ChromaDecal")
                elseif object:IsA("Fire") then
                    pcall(CollectionService.AddTag, CollectionService, object, "ChromaFire")
                end
            end
        end
        return root
    end

    local RARITY_RANK = { Ancient = 1, Unique = 2, Godly = 3, Classic = 4, Legendary = 5, Rare = 6 }
    local KIND_RANK = { Knife = 1, Gun = 2 }
    local VALID_KIND = { All = true, Knife = true, Gun = true }
    local VALID_RARITY = {
        Any = true, Chroma = true, Ancient = true, Godly = true,
        Legendary = true, Unique = true, Classic = true, Rare = true,
    }
    local RARITY_VALUES = { "Any", "Chroma", "Ancient", "Godly", "Legendary", "Unique", "Classic", "Rare" }

    local function classifyKind(text)
        local lower = tostring(text or ""):lower()
        if lower:find("gun", 1, true) or lower:find("revolver", 1, true)
            or lower:find("luger", 1, true) or lower:find("pistol", 1, true) then
            return "Gun"
        end
        if lower:find("knife", 1, true) or lower:find("blade", 1, true)
            or lower:find("scythe", 1, true) or lower:find("axe", 1, true)
            or lower:find("dagger", 1, true) or lower:find("sword", 1, true) then
            return "Knife"
        end
        return nil
    end

    local function readLiveWeapons()
        local ok, weapons = pcall(function()
            local database = ReplicatedStorage:FindFirstChild("Database")
            local sync = database and database:FindFirstChild("Sync")
            if not sync or not sync:IsA("ModuleScript") then
                return nil
            end
            local module = require(sync)
            if type(module) == "table" then
                return module.Weapons
            end
            return nil
        end)
        if ok and type(weapons) == "table" then
            return weapons
        end
        return {}
    end

    local function buildCatalog(liveWeapons)
        local catalog, byKey, seen = {}, {}, {}
        for key, entry in pairs(skinDatabase) do
            local kind = entry.t == "Knife" and "Knife" or (entry.t == "Gun" and "Gun" or nil)
            if kind and type(entry.nm) == "string" then
                local item = {
                    key = key,
                    kind = kind,
                    name = entry.nm,
                    rarity = entry.r or "Unknown",
                    chroma = entry.ch == true,
                    model = entry,
                    source = "embedded",
                }
                catalog[#catalog + 1] = item
                byKey[key] = item
                seen[kind .. "|" .. entry.nm:lower()] = true
            end
        end
        if type(liveWeapons) == "table" then
            for rawKey, meta in pairs(liveWeapons) do
                if type(meta) == "table" then
                    local key = tostring(rawKey)
                    local declared = meta.ItemType == "Knife" and "Knife" or (meta.ItemType == "Gun" and "Gun" or nil)
                    local name = tostring(meta.ItemName or meta.Name or key)
                    local kind = declared or classifyKind(key .. " " .. name)
                    local marker = kind and (kind .. "|" .. name:lower()) or nil
                    if kind and marker and not byKey[key] and not seen[marker] then
                        local item = {
                            key = key,
                            kind = kind,
                            name = name,
                            rarity = meta.Rarity or "Unknown",
                            chroma = meta.Chroma == true,
                            model = nil,
                            source = "live",
                        }
                        catalog[#catalog + 1] = item
                        byKey[key] = item
                        seen[marker] = true
                    end
                end
            end
        end
        table.sort(catalog, function(a, b)
            local rankA = (RARITY_RANK[a.rarity] or 9) + (a.chroma and 0.5 or 0)
            local rankB = (RARITY_RANK[b.rarity] or 9) + (b.chroma and 0.5 or 0)
            if rankA ~= rankB then
                return rankA < rankB
            end
            local kindA, kindB = KIND_RANK[a.kind] or 9, KIND_RANK[b.kind] or 9
            if kindA ~= kindB then
                return kindA < kindB
            end
            if a.name:lower() ~= b.name:lower() then
                return a.name:lower() < b.name:lower()
            end
            return a.key < b.key
        end)
        return catalog, byKey
    end

    local SKIN_EFFECT_CLASSES = {
        ParticleEmitter = true, Fire = true, Smoke = true, Sparkles = true,
        PointLight = true, SpotLight = true, SurfaceLight = true,
        Trail = true, Highlight = true,
    }
    local TOOL_KNIFE_TAG, TOOL_GUN_TAG = "Weapon_Knife", "Weapon_Gun"
    local engine = {
        catalog = {},
        byKey = {},
        selected = {},
        entries = {},
        displays = {},
        displayTokens = { Knife = 0, Gun = 0 },
        busy = {},
        enabled = false,
        kind = "All",
        rarity = "Any",
        query = "",
        suppressPick = false,
        lastPick = nil,
    }
    local skinPick, statusLabel

    local function disconnectEntry(entry)
        for _, connection in ipairs(entry.connections) do
            pcall(function()
                connection:Disconnect()
            end)
        end
        if entry.visual then
            pcall(function()
                entry.visual:Destroy()
            end)
        end
        for _, saved in ipairs(entry.restore) do
            local object, property, value = saved[1], saved[2], saved[3]
            if object then
                pcall(function()
                    if object.Parent then
                        object[property] = value
                    end
                end)
            end
        end
    end

    local function hideOriginal(entry, object)
        if object:IsA("BasePart") then
            table.insert(entry.restore, { object, "LocalTransparencyModifier", object.LocalTransparencyModifier })
            object.LocalTransparencyModifier = 1
        elseif object:IsA("Decal") or object:IsA("Texture") then
            table.insert(entry.restore, { object, "Transparency", object.Transparency })
            object.Transparency = 1
        elseif SKIN_EFFECT_CLASSES[object.ClassName] then
            table.insert(entry.restore, { object, "Enabled", object.Enabled })
            object.Enabled = false
        end
    end

    local function hideDisplayOriginal(entry, object)
        if object:IsA("BasePart") then
            table.insert(entry.restore, { object, "LocalTransparencyModifier", object.LocalTransparencyModifier })
            table.insert(entry.restore, { object, "Transparency", object.Transparency })
            object.LocalTransparencyModifier = 1
            object.Transparency = 1
        elseif object:IsA("Decal") or object:IsA("Texture") then
            table.insert(entry.restore, { object, "Transparency", object.Transparency })
            object.Transparency = 1
        elseif SKIN_EFFECT_CLASSES[object.ClassName] then
            table.insert(entry.restore, { object, "Enabled", object.Enabled })
            object.Enabled = false
        end
    end

    function engine:Notify(text)
        pcall(function()
            OasisUI:Notify({
                Title = "Skinchanger",
                Content = tostring(text),
                Type = "Info",
                Duration = 4,
            })
        end)
    end

    function engine:toolKind(tool)
        if not tool or not tool:IsA("Tool") then
            return nil
        end
        local attribute = tool:GetAttribute("ItemType")
        if attribute == "Knife" or attribute == "Gun" then
            return attribute
        end
        if tool.Name == "Knife" or tool.Name == "Gun" then
            return tool.Name
        end
        local okKnife, knife = pcall(CollectionService.HasTag, CollectionService, tool, TOOL_KNIFE_TAG)
        if okKnife and knife then
            return "Knife"
        end
        local okGun, gun = pcall(CollectionService.HasTag, CollectionService, tool, TOOL_GUN_TAG)
        if okGun and gun then
            return "Gun"
        end
        return nil
    end

    function engine:FilteredCatalog()
        local result = {}
        local query = tostring(self.query or ""):lower():match("^%s*(.-)%s*$")
        for _, item in ipairs(self.catalog) do
            if self.kind ~= "All" and item.kind ~= self.kind then
                continue
            end
            if self.rarity ~= "Any" then
                local chromaMatch = self.rarity == "Chroma" and item.chroma
                local rarityMatch = item.rarity == self.rarity and not item.chroma
                if not chromaMatch and not rarityMatch then
                    continue
                end
            end
            if query ~= "" then
                local haystack = (item.name .. " " .. item.key .. " " .. item.kind .. " " .. tostring(item.rarity)):lower()
                if not haystack:find(query, 1, true) then
                    continue
                end
            end
            result[#result + 1] = item
        end
        return result
    end

    function engine:UpdateStatus()
        if not statusLabel then
            return
        end
        local total = #self.catalog
        local filtered = #self:FilteredCatalog()
        local parts = { "Catalog: " .. total .. " skins" }
        if filtered ~= total then
            parts[#parts + 1] = "Filter: " .. filtered
        end
        local character = LocalPlayer.Character
        for _, kind in ipairs({ "Knife", "Gun" }) do
            local key = self.selected[kind]
            local item = key and self.byKey[key]
            if not item then
                parts[#parts + 1] = kind .. ": default"
            else
                local held, applied, displayApplied, displayPresent = false, false, false, false
                if character then
                    for _, tool in ipairs(character:GetChildren()) do
                        if tool:IsA("Tool") and self:toolKind(tool) == kind then
                            held = true
                            local entry = self.entries[tool]
                            if entry and entry.skinKey == key and entry.visual and entry.visual.Parent then
                                applied = true
                            end
                        end
                    end
                    local reference = character:FindFirstChild("DisplayRef" .. kind)
                    local display = reference and reference.Value
                    if display and display.Parent then
                        displayPresent = true
                        local displayEntry = self.displays[kind]
                        if displayEntry and displayEntry.skinKey == key
                            and displayEntry.visual and displayEntry.visual.Parent then
                            displayApplied = true
                        end
                    end
                end
                local suffix
                if not self.enabled then
                    suffix = "off"
                elseif applied or displayApplied then
                    suffix = "applied"
                elseif not item.model then
                    suffix = "no model"
                elseif held or displayPresent then
                    suffix = "pending"
                else
                    suffix = "equip " .. kind
                end
                parts[#parts + 1] = kind .. ": " .. item.name .. " (" .. suffix .. ")"
            end
        end
        statusLabel:SetContent(table.concat(parts, " | "))
    end

    function engine:RefreshPick()
        if not skinPick then
            return
        end
        local values, available = {}, {}
        for _, item in ipairs(self:FilteredCatalog()) do
            available[item.key] = true
            values[#values + 1] = {
                Title = item.name .. "  [" .. tostring(item.rarity) .. " - " .. item.kind .. "]",
                Value = item.key,
            }
        end
        self.suppressPick = true
        skinPick:Refresh(values, true)
        local selectedKey = self.lastPick
        if self.kind == "Knife" or self.kind == "Gun" then
            selectedKey = self.selected[self.kind] or selectedKey
        end
        if not (selectedKey and available[selectedKey]) then
            selectedKey = nil
        end
        skinPick:Set(selectedKey, true)
        self.suppressPick = false
        self:UpdateStatus()
    end

    function engine:ClearTool(tool)
        local entry = self.entries[tool]
        if not entry then
            return
        end
        self.entries[tool] = nil
        disconnectEntry(entry)
        self:UpdateStatus()
    end

    function engine:ClearDisplay(kind)
        self.displayTokens[kind] = (self.displayTokens[kind] or 0) + 1
        local entry = self.displays[kind]
        if not entry then
            return
        end
        self.displays[kind] = nil
        disconnectEntry(entry)
        self:UpdateStatus()
    end

    function engine:ClearDisplays()
        for _, kind in ipairs({ "Knife", "Gun" }) do
            self:ClearDisplay(kind)
        end
    end

    function engine:ClearAll()
        local tools = {}
        for tool in pairs(self.entries) do
            tools[#tools + 1] = tool
        end
        for _, tool in ipairs(tools) do
            self:ClearTool(tool)
        end
        self:ClearDisplays()
    end

    function engine:GetDisplayTransparency()
        if LocalPlayer.CameraMode == Enum.CameraMode.LockFirstPerson then
            return 1
        end
        local character = LocalPlayer.Character
        local head = character and character:FindFirstChild("Head")
        local camera = workspace and workspace.CurrentCamera
        if camera and head then
            local ok, distance = pcall(function()
                return (camera.CFrame.Position - head.Position).Magnitude
            end)
            if ok and distance < 1.4 then
                return 1
            end
        end
        return 0
    end

    function engine:RenderDisplays()
        local transparency = self:GetDisplayTransparency()
        for _, entry in pairs(self.displays) do
            for _, saved in ipairs(entry.restore) do
                local object, property = saved[1], saved[2]
                if object.Parent then
                    if property == "Enabled" then
                        if object.Enabled then
                            object.Enabled = false
                        end
                    elseif (property == "Transparency" or property == "LocalTransparencyModifier")
                        and object[property] ~= 1 then
                        object[property] = 1
                    end
                end
            end
            entry.ltm = transparency
            for object in pairs(entry.appearance) do
                if object.Parent and object.LocalTransparencyModifier ~= transparency then
                    object.LocalTransparencyModifier = transparency
                end
            end
            for object, enabled in pairs(entry.effects) do
                if object.Parent then
                    local wanted = enabled and transparency < 1
                    if object.Enabled ~= wanted then
                        object.Enabled = wanted
                    end
                end
            end
        end
    end

    function engine:ApplyDisplay(kind)
        if kind ~= "Knife" and kind ~= "Gun" then
            return
        end
        local character = LocalPlayer.Character
        local reference = character and character:FindFirstChild("DisplayRef" .. kind)
        local display = reference and reference.Value
        local key = self.selected[kind]
        local item = key and self.byKey[key]
        local existing = self.displays[kind]
        if existing and existing.skinKey == key and existing.display == display
            and existing.visual and existing.visual.Parent then
            return
        end
        self:ClearDisplay(kind)
        if not self.enabled or not item or not item.model or not display or not display.Parent then
            self:UpdateStatus()
            return
        end
        local token = self.displayTokens[kind]
        task.spawn(function()
            local rigid
            for _ = 1, 60 do
                if self.displayTokens[kind] ~= token or not self.enabled or self.selected[kind] ~= key
                    or LocalPlayer.Character ~= character or not display.Parent then
                    return
                end
                rigid = display:FindFirstChildWhichIsA("RigidConstraint", true)
                if rigid and rigid.Attachment0 and rigid.Attachment1 then
                    break
                end
                rigid = nil
                task.wait(0.1)
            end
            if not rigid or not rigid.Attachment1 or self.displayTokens[kind] ~= token then
                return
            end
            local visual
            local buildOk = pcall(function()
                visual = SkinModel.build(item.model, item.model.d)
            end)
            if not buildOk or not visual or not visual:IsA("BasePart") then
                if visual then
                    pcall(function()
                        visual:Destroy()
                    end)
                end
                return
            end
            if self.displayTokens[kind] ~= token or not self.enabled or self.selected[kind] ~= key
                or LocalPlayer.Character ~= character or not display.Parent then
                pcall(function()
                    visual:Destroy()
                end)
                return
            end
            local mountPart = rigid.Attachment1.Parent
            if not (mountPart and mountPart:IsA("BasePart")) then
                mountPart = display:IsA("BasePart") and display or display:FindFirstChildWhichIsA("BasePart", true)
            end
            if not mountPart then
                pcall(function()
                    visual:Destroy()
                end)
                return
            end
            local attachment = CFrame.identity
            if item.model.a1 then
                local okFrame, frame = pcall(decodeSkinFrame, item.model.a1)
                if okFrame and frame then
                    attachment = frame
                end
            end
            local offset = rigid.Attachment1.CFrame * attachment:Inverse()
            visual.Name = "DuskSkinDisplay"
            visual.CFrame = mountPart.CFrame * offset
            local weld = Instance.new("Weld")
            weld.Name = "DuskSkinMount"
            weld.Part0 = mountPart
            weld.Part1 = visual
            weld.C0 = offset
            weld.Parent = visual
            visual.Parent = display.Parent or workspace
            local entry = {
                kind = kind, skinKey = key, skinName = item.name,
                display = display, mount = mountPart, visual = visual,
                restore = {}, connections = {}, appearance = {}, effects = {},
            }
            self.displays[kind] = entry
            local function capture(object)
                if object:IsA("BasePart") then
                    entry.appearance[object] = true
                elseif SKIN_EFFECT_CLASSES[object.ClassName] then
                    entry.effects[object] = object.Enabled
                end
            end
            capture(visual)
            for _, object in ipairs(visual:GetDescendants()) do
                capture(object)
            end
            local originals = {}
            if display:IsA("BasePart") or display:IsA("Decal") or display:IsA("Texture")
                or SKIN_EFFECT_CLASSES[display.ClassName] then
                originals[#originals + 1] = display
            end
            for _, object in ipairs(display:GetDescendants()) do
                originals[#originals + 1] = object
            end
            for _, object in ipairs(originals) do
                hideDisplayOriginal(entry, object)
            end
            entry.connections[#entry.connections + 1] = display.DescendantAdded:Connect(function(object)
                if self.displays[kind] == entry then
                    hideDisplayOriginal(entry, object)
                end
            end)
            entry.connections[#entry.connections + 1] = display.AncestryChanged:Connect(function()
                if self.displays[kind] == entry and not display.Parent then
                    task.defer(function()
                        if self.displays[kind] == entry then
                            self:ApplyDisplay(kind)
                        end
                    end)
                end
            end)
            self:RenderDisplays()
            self:UpdateStatus()
        end)
    end

    function engine:ApplyDisplays()
        if not self.enabled then
            return
        end
        for _, kind in ipairs({ "Knife", "Gun" }) do
            self:ApplyDisplay(kind)
        end
    end

    function engine:ApplyHeld(manual)
        local character = LocalPlayer.Character
        if not character then
            if manual then
                self:Notify("No character is loaded yet.")
            end
            return false
        end
        local found, anySelected = false, false
        for _, kind in ipairs({ "Knife", "Gun" }) do
            if self.selected[kind] then
                anySelected = true
                for _, tool in ipairs(character:GetChildren()) do
                    if tool:IsA("Tool") and self:toolKind(tool) == kind then
                        found = true
                        task.spawn(function()
                            self:ApplyTool(tool)
                        end)
                    end
                end
                local reference = character:FindFirstChild("DisplayRef" .. kind)
                local display = reference and reference.Value
                if display and display.Parent then
                    found = true
                end
                if self.enabled then
                    self:ApplyDisplay(kind)
                end
            end
        end
        if manual then
            if not anySelected then
                self:Notify("Select a skin first.")
            elseif not found then
                self:Notify("Equip the matching Knife or Gun, or wait for your character's weapon display.")
            end
        end
        self:UpdateStatus()
        return found
    end

    function engine:SetEnabled(enabled)
        self.enabled = enabled == true
        if not self.enabled then
            self:ClearAll()
        else
            self:ApplyHeld(false)
        end
        self:UpdateStatus()
    end

    function engine:ClearSelection()
        self.selected.Knife, self.selected.Gun = nil, nil
        self.lastPick = nil
        self:ClearAll()
        if skinPick then
            self.suppressPick = true
            skinPick:Set(nil, true)
            self.suppressPick = false
        end
        self:UpdateStatus()
        self:Notify("Visual skins restored to default.")
    end

    function engine:Select(key)
        if self.suppressPick or type(key) ~= "string" then
            return
        end
        local item = self.byKey[key]
        if not item then
            return
        end
        local kind = item.kind
        local previous = self.selected[kind]
        self.selected[kind] = key
        self.lastPick = key
        if previous and previous ~= key then
            local stale = {}
            for tool, entry in pairs(self.entries) do
                if entry.kind == kind and entry.skinKey ~= key then
                    stale[#stale + 1] = tool
                end
            end
            for _, tool in ipairs(stale) do
                self:ClearTool(tool)
            end
        end
        local held, displayPresent = false, false
        local character = LocalPlayer.Character
        if character then
            local reference = character:FindFirstChild("DisplayRef" .. kind)
            local display = reference and reference.Value
            displayPresent = display ~= nil and display.Parent ~= nil
        end
        if self.enabled then
            if character then
                for _, tool in ipairs(character:GetChildren()) do
                    if tool:IsA("Tool") and self:toolKind(tool) == kind then
                        held = true
                        task.spawn(function()
                            self:ApplyTool(tool)
                        end)
                    end
                end
            end
            self:ApplyDisplay(kind)
            if not held and not displayPresent then
                self:Notify("Selected " .. item.name .. " (" .. kind .. "). Equip your " .. kind .. " to preview it.")
            end
        end
        self:UpdateStatus()
    end

    function engine:Rescan(silent)
        local catalog, byKey = buildCatalog(readLiveWeapons())
        self.catalog, self.byKey = catalog, byKey
        for _, kind in ipairs({ "Knife", "Gun" }) do
            local key = self.selected[kind]
            if key and not byKey[key] then
                self.selected[kind] = nil
            end
        end
        if self.lastPick and not byKey[self.lastPick] then
            self.lastPick = nil
        end
        local stale = {}
        for tool, entry in pairs(self.entries) do
            if not byKey[entry.skinKey] then
                stale[#stale + 1] = tool
            end
        end
        for _, tool in ipairs(stale) do
            self:ClearTool(tool)
        end
        for _, kind in ipairs({ "Knife", "Gun" }) do
            local entry = self.displays[kind]
            if entry and not byKey[entry.skinKey] then
                self:ClearDisplay(kind)
            end
        end
        self:RefreshPick()
        if not silent then
            self:Notify("Catalog scanned: " .. #catalog .. " Knife/Gun skins.")
        end
    end

    function engine:ApplyTool(tool)
        if not self.enabled or not tool or not tool:IsA("Tool") then
            return
        end
        local kind = self:toolKind(tool)
        if not kind then
            return
        end
        local key = self.selected[kind]
        local item = key and self.byKey[key]
        if not item then
            if self.entries[tool] then
                self:ClearTool(tool)
            end
            return
        end
        local character = LocalPlayer.Character
        if not character or tool.Parent ~= character then
            return
        end
        local existing = self.entries[tool]
        if existing and existing.skinKey == key and existing.visual and existing.visual.Parent then
            return
        end
        if self.busy[tool] == key then
            return
        end
        self.busy[tool] = key
        if existing then
            self:ClearTool(tool)
        end
        task.spawn(function()
            local handle = tool:FindFirstChild("Handle")
            local tries = 0
            while (not handle or not handle:IsA("BasePart")) and tries < 30 and tool.Parent do
                task.wait(0.05)
                tries += 1
                handle = tool:FindFirstChild("Handle")
            end
            local function clearBusy()
                if self.busy[tool] == key then
                    self.busy[tool] = nil
                end
            end
            if not handle or not handle:IsA("BasePart") then
                clearBusy()
                self:UpdateStatus()
                return
            end
            if not self.enabled or self.selected[kind] ~= key
                or LocalPlayer.Character ~= character or tool.Parent ~= character then
                clearBusy()
                return
            end
            if not item.model then
                clearBusy()
                self:UpdateStatus()
                if self.enabled and self.selected[kind] == key then
                    self:Notify("No visual model is available for " .. item.name .. ".")
                end
                return
            end
            local visual, offset = nil, CFrame.identity
            local buildOk = pcall(function()
                visual = SkinModel.build(item.model, item.model.h or item.model.d)
                if visual then
                    if item.model.g then
                        local okFrame, gripFrame = pcall(decodeSkinFrame, item.model.g)
                        offset = (okFrame and gripFrame) and tool.Grip * gripFrame:Inverse() or tool.Grip
                    else
                        offset = tool.Grip
                    end
                end
            end)
            if not buildOk then
                if visual then
                    pcall(function()
                        visual:Destroy()
                    end)
                end
                visual = nil
            end
            if not visual or not visual:IsA("BasePart") then
                if visual then
                    pcall(function()
                        visual:Destroy()
                    end)
                end
                clearBusy()
                self:UpdateStatus()
                if self.enabled and self.selected[kind] == key then
                    self:Notify("Could not build the visual for " .. item.name .. ".")
                end
                return
            end
            if not self.enabled or self.selected[kind] ~= key
                or LocalPlayer.Character ~= character or tool.Parent ~= character or not handle.Parent then
                pcall(function()
                    visual:Destroy()
                end)
                clearBusy()
                return
            end
            visual.Name = "DuskSkinVisual"
            local entry = {
                tool = tool, kind = kind, skinKey = key, skinName = item.name,
                handle = handle, visual = visual, restore = {}, connections = {},
                appearance = {}, effects = {},
            }
            local originals = { handle }
            for _, object in ipairs(handle:GetDescendants()) do
                originals[#originals + 1] = object
            end
            visual.CFrame = handle.CFrame * offset
            local weld = Instance.new("Weld")
            weld.Name = "DuskSkinGrip"
            weld.Part0 = handle
            weld.Part1 = visual
            weld.C0 = offset
            weld.Parent = visual
            visual.Parent = handle
            self.entries[tool] = entry
            local function capture(object)
                if object:IsA("BasePart") or object:IsA("Decal") or object:IsA("Texture") then
                    entry.appearance[object] = object.Transparency
                elseif SKIN_EFFECT_CLASSES[object.ClassName] then
                    entry.effects[object] = object.Enabled
                end
            end
            capture(visual)
            for _, object in ipairs(visual:GetDescendants()) do
                capture(object)
            end
            local function updateVisibility()
                local hidden = handle.Transparency >= 0.99
                for object, transparency in pairs(entry.appearance) do
                    if object.Parent then
                        object.Transparency = hidden and 1 or transparency
                    end
                end
                for object, enabled in pairs(entry.effects) do
                    if object.Parent then
                        object.Enabled = enabled and not hidden
                    end
                end
            end
            updateVisibility()
            for _, object in ipairs(originals) do
                hideOriginal(entry, object)
            end
            entry.connections[#entry.connections + 1] = handle:GetPropertyChangedSignal("LocalTransparencyModifier"):Connect(function()
                if self.entries[tool] == entry and handle.LocalTransparencyModifier ~= 1 then
                    handle.LocalTransparencyModifier = 1
                end
            end)
            entry.connections[#entry.connections + 1] = handle:GetPropertyChangedSignal("Transparency"):Connect(function()
                if self.entries[tool] == entry then
                    updateVisibility()
                end
            end)
            entry.connections[#entry.connections + 1] = tool.AncestryChanged:Connect(function()
                if self.entries[tool] == entry and tool.Parent ~= LocalPlayer.Character then
                    self:ClearTool(tool)
                end
            end)
            entry.connections[#entry.connections + 1] = handle.AncestryChanged:Connect(function()
                if self.entries[tool] == entry and not handle:IsDescendantOf(tool) then
                    self:ClearTool(tool)
                end
            end)
            clearBusy()
            self:UpdateStatus()
        end)
    end

    local activeCharacter
    local characterConnections = {}
    local watchedReferences = {}

    local function clearCharacterConnections()
        for _, connection in ipairs(characterConnections) do
            pcall(function()
                connection:Disconnect()
            end)
        end
        table.clear(characterConnections)
        table.clear(watchedReferences)
    end

    local function displayKindOf(object)
        if not object or not object:IsA("ObjectValue") then
            return nil
        end
        if object.Name == "DisplayRefKnife" then
            return "Knife"
        end
        if object.Name == "DisplayRefGun" then
            return "Gun"
        end
        return nil
    end

    function engine:WatchCharacter(character)
        if activeCharacter == character then
            self:UpdateStatus()
            return
        end
        clearCharacterConnections()
        self:ClearAll()
        activeCharacter = character
        if not character then
            return
        end
        local function attachTool(tool)
            if not tool:IsA("Tool") or not self.enabled then
                return
            end
            task.defer(function()
                if activeCharacter == character and tool.Parent == character then
                    self:ApplyTool(tool)
                end
            end)
        end
        local function scheduleDisplay(kind)
            task.defer(function()
                if activeCharacter ~= character then
                    return
                end
                if self.enabled then
                    self:ApplyDisplay(kind)
                else
                    self:ClearDisplay(kind)
                end
                self:UpdateStatus()
            end)
        end
        local function watchReference(reference)
            if not reference or watchedReferences[reference] then
                return
            end
            local kind = displayKindOf(reference)
            if not kind then
                return
            end
            watchedReferences[reference] = true
            characterConnections[#characterConnections + 1] = reference:GetPropertyChangedSignal("Value"):Connect(function()
                scheduleDisplay(kind)
            end)
            scheduleDisplay(kind)
        end
        for _, child in ipairs(character:GetChildren()) do
            if child:IsA("Tool") then
                attachTool(child)
            else
                watchReference(child)
            end
        end
        characterConnections[#characterConnections + 1] = character.ChildAdded:Connect(function(child)
            if child:IsA("Tool") then
                attachTool(child)
            else
                watchReference(child)
            end
        end)
        characterConnections[#characterConnections + 1] = character.ChildRemoved:Connect(function(child)
            if child:IsA("Tool") then
                self:ClearTool(child)
                return
            end
            local kind = displayKindOf(child)
            if kind then
                scheduleDisplay(kind)
            end
        end)
        self:UpdateStatus()
    end

    LocalPlayer.CharacterAdded:Connect(function(character)
        engine:WatchCharacter(character)
    end)
    LocalPlayer.CharacterRemoving:Connect(function()
        engine:WatchCharacter(nil)
    end)
    engine:WatchCharacter(LocalPlayer.Character)

    engine:Rescan(true)

    local RenderService = Services.RunService
    if RenderService and RenderService.RenderStepped then
        RenderService.RenderStepped:Connect(function()
            if next(engine.displays) ~= nil then
                engine:RenderDisplays()
            end
        end)
    end

    local SkinSection = Tabs.Skinchanger:Section({
        Title = "Visual Skins",
        Description = "Client-side preview of knife and gun skins on your held weapon and body display.",
        Icon = "paintbrush",
    })

    SkinSection:Toggle({
        Title = "Enable Visual Skinchanger",
        Description = "Only changes what you see on your weapon and its body display. Inventory and server data stay untouched.",
        Icon = "paintbrush",
        Flag = "SkinchangerEnabled",
        Default = false,
        Callback = function(enabled)
            engine:SetEnabled(enabled)
        end,
    })

    SkinSection:Dropdown({
        Title = "Weapon Type",
        Description = "Limit the skin list to knives, guns, or show everything.",
        Flag = "SkinchangerKind",
        Values = {
            { Title = "All Weapons", Value = "All" },
            { Title = "Knives", Value = "Knife" },
            { Title = "Guns", Value = "Gun" },
        },
        Multi = false,
        Default = "All",
        Callback = function(value)
            engine.kind = VALID_KIND[value] and value or "All"
            engine:RefreshPick()
        end,
    })

    SkinSection:Dropdown({
        Title = "Rarity",
        Description = "Filter by rarity or show chroma variants only.",
        Flag = "SkinchangerRarity",
        Values = RARITY_VALUES,
        Multi = false,
        Default = "Any",
        Callback = function(value)
            engine.rarity = VALID_RARITY[value] and value or "Any"
            engine:RefreshPick()
        end,
    })

    SkinSection:Input({
        Title = "Search",
        Description = "Filter skins by name, key, type, or rarity.",
        Icon = "search",
        Flag = "SkinchangerSearch",
        Placeholder = "Skin name or key",
        Default = "",
        Finished = false,
        Callback = function(value)
            engine.query = tostring(value or "")
            engine:RefreshPick()
        end,
    })

    skinPick = SkinSection:Dropdown({
        Title = "Skin",
        Description = "Pick any catalog skin; it is previewed on the matching weapon and your body display.",
        Flag = "SkinchangerPick",
        Values = {},
        Multi = false,
        Search = true,
        AllowNone = true,
        Placeholder = "Select a skin",
        Callback = function(value)
            if engine.suppressPick then
                return
            end
            if value == nil then
                engine:ClearSelection()
            else
                engine:Select(value)
            end
        end,
    })

    statusLabel = SkinSection:Paragraph({
        Title = "Status",
        Content = "Catalog: 0 skins",
    })

    SkinSection:Button({
        Title = "Apply To Character",
        Description = "Re-apply the selected visuals to your held weapon and body display.",
        Icon = "paintbrush",
        Style = "Primary",
        Callback = function()
            if not engine.enabled then
                engine:Notify("Enable the visual skinchanger first.")
                return
            end
            engine:ApplyHeld(true)
        end,
    })

    SkinSection:Button({
        Title = "Restore Default Skins",
        Icon = "rotate-ccw",
        Style = "Default",
        Callback = function()
            engine:ClearSelection()
        end,
    })

    SkinSection:Button({
        Title = "Rescan Catalog",
        Icon = "refresh-cw",
        Style = "Default",
        Callback = function()
            engine:Rescan(false)
        end,
    })

    engine:RefreshPick()
end
-- END SKINCHANGER

Window:SelectTab(Tabs.Main)

local function getPlatformPosition(character)
    local root = character:FindFirstChild("HumanoidRootPart")
    local humanoid = character:FindFirstChildOfClass("Humanoid")

    if not root or not humanoid then
        return nil
    end

    if humanoid.FloorMaterial == Enum.Material.Air then
        return nil
    end

    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = {character}

    local result = workspace:Raycast(
        root.Position,
        Vector3.new(0, -10, 0),
        params
    )

    if result and result.Instance:IsA("BasePart") then
        return root.CFrame
    end

    return nil
end

while task.wait(0.1) do
    local character = LocalPlayer.Character
    local root = character and character:FindFirstChild("HumanoidRootPart")

    if root then
        local y = root.Position.Y

        local inVoid = y < VOID_Y
        local tooHigh = y > MAX_Y
        local outOfBounds = inVoid or tooHigh


        if not outOfBounds then
            local platformPosition = getPlatformPosition(character)

            if platformPosition then
                lastPlatformCFrame = platformPosition
            end

            outOfBoundsStart = nil
        else
            if not outOfBoundsStart then
                outOfBoundsStart = os.clock()
            end

            local elapsed = os.clock() - outOfBoundsStart

            if elapsed >= LIMIT_TIME then

                if lastPlatformCFrame then
                    root.CFrame = lastPlatformCFrame + Vector3.new(0, 4, 0)

                    root.AssemblyLinearVelocity = Vector3.zero
                    root.AssemblyAngularVelocity = Vector3.zero

                end

                outOfBoundsStart = nil
            end
        end
    else
        outOfBoundsStart = nil
    end
end
	