if not game:IsLoaded() then 
    game.Loaded:Wait()
end

-- Keep these fallbacks local to this script.
local setHiddenProperty, getHiddenProperty = sethiddenproperty, gethiddenproperty
local fireTouchInterest = firetouchinterest
do
    local genv
    local ok, result = pcall(function()
        return type(getgenv) == "function" and getgenv() or nil
    end)
    if ok then
        genv = result
    end
    if type(genv) == "table" then
        if type(setHiddenProperty) ~= "function" then
            local hiddenSetter = rawget(genv, "sethiddenproperty") or rawget(genv, "sethiddenprop")
            if type(hiddenSetter) == "function" then
                setHiddenProperty = hiddenSetter
            end
        end
        if type(getHiddenProperty) ~= "function" then
            local hiddenGetter = rawget(genv, "gethiddenproperty") or rawget(genv, "gethiddenprop")
            if type(hiddenGetter) == "function" then
                getHiddenProperty = hiddenGetter
            end
        end
        if type(fireTouchInterest) ~= "function" and type(rawget(genv, "firetouchinterest")) == "function" then
            fireTouchInterest = rawget(genv, "firetouchinterest")
        end
        if http_request == nil and rawget(genv, "http_request") ~= nil then
            http_request = rawget(genv, "http_request")
        end
    end
    if InstanceHandle == nil then
        local okEnv, env = pcall(function()
            return type(getrenv) == "function" and getrenv() or nil
        end)
        if okEnv and type(env) == "table" and rawget(env, "InstanceHandle") ~= nil then
            InstanceHandle = rawget(env, "InstanceHandle")
        end
    end
end

local function fetchRemoteSource(url)
    local function extractBody(response)
        if type(response) == "string" then
            if #response > 0 then
                return response
            end
            return nil
        end
        if type(response) == "table" then
            local body = response.Body or response.body or response.Content or response.content
            if type(body) == "string" and #body > 0 then
                return body
            end
        end
        return nil
    end
    local okGet, body = pcall(function()
        return game:HttpGet(url)
    end)
    if okGet then
        local text = extractBody(body)
        if text then
            return text
        end
    end
    local okNoCache, noCacheBody = pcall(function()
        return game:HttpGet(url, true)
    end)
    if okNoCache then
        local text = extractBody(noCacheBody)
        if text then
            return text
        end
    end
    local requestFn = http_request
    if type(requestFn) ~= "function" then
        local okEnv, genv = pcall(function()
            return type(getgenv) == "function" and getgenv() or nil
        end)
        if okEnv and type(genv) == "table" then
            requestFn = rawget(genv, "http_request") or rawget(genv, "request")
            if type(requestFn) ~= "function" then
                local synLib = rawget(genv, "syn")
                if type(synLib) == "table" then
                    requestFn = synLib.request
                end
            end
        end
    end
    if type(requestFn) ~= "function" then
        requestFn = (syn and syn.request) or (http and http.request) or (fluxus and fluxus.request) or request
    end
    if type(requestFn) == "function" then
        local okRequest, response = pcall(requestFn, { Url = url, Method = "GET" })
        if okRequest then
            local text = extractBody(response)
            if text then
                return text
            end
        end
    end
    return nil
end

local function loadRemoteChunk(urls, chunkName)
    local failures = {}
    for _, entry in ipairs(urls) do
        local url = type(entry) == "table" and entry.Url or entry
        local source = fetchRemoteSource(url)
        if type(source) == "string" then
            local chunk, compileError = loadstring(source, chunkName)
            if chunk then
                return chunk
            end
            failures[#failures + 1] = url .. " compile: " .. tostring(compileError)
        else
            failures[#failures + 1] = url .. " fetch failed"
        end
    end
    return nil, table.concat(failures, "; ")
end

local module = nil
do
    local moduleChunk, moduleError = loadRemoteChunk({
        "https://raw.smokingscripts.org/module",
    }, "=Dusk_module")
    if moduleChunk then
        local okChunk, loadedModule = pcall(moduleChunk)
        if okChunk then
            module = loadedModule
        else
            warn("[Dusk] helper module failed: " .. tostring(loadedModule))
        end
    else
        warn("[Dusk] helper module unavailable: " .. tostring(moduleError))
    end
end

local OASIS_URL = "https://raw.githubusercontent.com/Mold53/OasisUI/v1.14.1/dist/OasisUI.lua"
local OASIS_URLS = {
    OASIS_URL,
    "https://cdn.jsdelivr.net/gh/Mold53/OasisUI@v1.14.1/dist/OasisUI.lua",
    "https://github.com/Mold53/OasisUI/raw/refs/tags/v1.14.1/dist/OasisUI.lua",
}
local oasisChunk, oasisError = loadRemoteChunk(OASIS_URLS, "=Dusk_OasisUI")
if not oasisChunk then
    warn("[Dusk] OasisUI load failed: " .. tostring(oasisError))
    return
end
local OasisUI = oasisChunk()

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
local roles = {}
local highlightedPlayers = {}
local currentTween, lastTeleportedCoin = nil, nil
local flingBusy = false
local bagState = {}
local initialElite = LocalPlayer:GetAttribute("Elite")
local nativeElite = initialElite ~= nil and initialElite ~= false

-- Always-on client-side Elite attribute (local display/state only; no server purchase).
do
    local function applyElite()
        pcall(function()
            if LocalPlayer:GetAttribute("Elite") ~= true then
                LocalPlayer:SetAttribute("Elite", true)
            end
        end)
    end
    applyElite()
    pcall(function()
        LocalPlayer:GetAttributeChangedSignal("Elite"):Connect(applyElite)
    end)
    task.spawn(function()
        while true do
            task.wait(1)
            if LocalPlayer.Parent then
                applyElite()
            end
        end
    end)
    LocalPlayer.CharacterAdded:Connect(function()
        table.clear(bagState)
    end)
end
local VOID_Y = workspace.FallenPartsDestroyHeight
local MAX_Y = 5000
local LIMIT_TIME = 5
local outOfBoundsStart = nil
local lastPlatformCFrame = nil

-- Winter is a separate preset in the existing Settings appearance dropdown.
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

do
    local presets = OasisUI.Theme.Presets
    presets.Winter = WINTER_THEME
    if not table.find(presets.Order, "Winter") then
        table.insert(presets.Order, "Winter")
    end
end

local Window = OasisUI:CreateWindow({
    Title = "Dusk",
    Icon = "sparkles",
    Folder = "Dusk/MM2",
    Size = size,
    MinSize = Vector2.new(500, 350),
    Theme = "Midnight",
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
        return nil
    end

    local toggle = Window.SettingsTab and findSetting(Window.SettingsTab, "Card descriptions")
    if toggle then
        toggle:Set(false, true)
    end
    for _, settingsModule in ipairs(Window:Modules()) do
        settingsModule.StateChanged:Fire("Description")
    end
end

-- Snowfall belongs to Winter and releases its connections with the window.
do
    local theme = OasisUI.Theme
    local preset = theme.Presets[theme.Palette]
    local legacyWinter = theme.Palette ~= "Winter" and type(preset) == "table"
    for _, key in ipairs(theme.PaletteKeys) do
        if theme.Current[key] ~= WINTER_THEME[key] then
            legacyWinter = false
            break
        end
    end
    if legacyWinter then
        -- Older versions saved Winter's overrides under every selected preset.
        local patch = table.clone(preset)
        for key, value in pairs(theme.StyleDefaults) do
            if theme.Current[key] == WINTER_THEME[key] then
                patch[key] = value
            end
        end
        OasisUI:SetThemeValues(patch)
    end

    local SnowFall = 84
    local snowLayer = Instance.new("Frame")
    snowLayer.Name = "Snowfall"
    snowLayer.BackgroundTransparency = 1
    snowLayer.Size = UDim2.fromScale(1, 1)
    snowLayer.ZIndex = 5
    snowLayer.Active = false
    snowLayer.Visible = theme.Palette == "Winter"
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

    local previousPalette = theme.Palette
    local regularStyle = table.clone(theme.StyleDefaults)
    local function updateWinter(patch)
        local palette = theme.Palette
        local leavingWinter = previousPalette == "Winter" and palette ~= "Winter"
        previousPalette = palette
        snowLayer.Visible = palette == "Winter"
        if leavingWinter then
            local restore = {}
            for key, value in pairs(regularStyle) do
                if type(patch) ~= "table" or patch[key] == nil then
                    restore[key] = value
                end
            end
            if next(restore) then
                OasisUI:SetThemeValues(restore)
            end
        end
        if palette ~= "Winter" then
            for key in pairs(theme.StyleDefaults) do
                regularStyle[key] = theme.Current[key]
            end
        end
    end
    updateWinter()
    Window.Maid:Give(theme.Changed:Connect(updateWinter))

    local elapsed = 0
    Window.Maid:Give(RunService.RenderStepped:Connect(function(dt)
        if not snowLayer.Visible or not Window.Visible or not Window.Root.Visible then return end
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
    end))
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

local function _isMobileDevice()
    return UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
end

local ROLE_TOOL_TAGS = {
    Knife = { "Weapon_Knife", "Knife" },
    Gun = { "Weapon_Gun", "Gun" },
}

local function toolMatchesKind(tool, kind)
    if not tool or not tool:IsA("Tool") then
        return false
    end
    local lower = string.lower(tool.Name)
    if kind == "Knife" then
        if lower:find("knife", 1, true) then
            return true
        end
        local events = tool:FindFirstChild("Events")
        if events and events:FindFirstChild("KnifeStabbed") and events:FindFirstChild("HandleTouched") then
            return true
        end
    elseif kind == "Gun" then
        if lower:find("gun", 1, true) then
            return true
        end
        local shoot = tool:FindFirstChild("Shoot")
        if shoot and (shoot:IsA("RemoteEvent") or shoot:IsA("RemoteFunction")) then
            return true
        end
    end
    local tags = ROLE_TOOL_TAGS[kind]
    if tags then
        for _, tag in ipairs(tags) do
            local ok, tagged = pcall(function()
                return Services.CollectionService:HasTag(tool, tag)
            end)
            if ok and tagged then
                return true
            end
        end
    end
    return false
end

local function findRoleTool(parent, kind)
    if not parent then
        return nil
    end
    local ok, children = pcall(function()
        return parent:GetChildren()
    end)
    if not ok or type(children) ~= "table" then
        return nil
    end
    for _, child in ipairs(children) do
        if child:IsA("Tool") and toolMatchesKind(child, kind) then
            return child
        end
    end
    return nil
end

local function getPlayerBackpack(player)
    if not player then
        return nil
    end
    local ok, backpack = pcall(function()
        return player:FindFirstChildOfClass("Backpack") or player:FindFirstChild("Backpack")
    end)
    if ok then
        return backpack
    end
    return nil
end

local function playerHasTool(player, kind)
    if not player then
        return false
    end
    local character = player.Character
    if character and findRoleTool(character, kind) then
        return true
    end
    local backpack = getPlayerBackpack(player)
    return backpack ~= nil and findRoleTool(backpack, kind) ~= nil
end

local function findToolHolder(kind)
    for _, player in ipairs(Players:GetPlayers()) do
        if playerHasTool(player, kind) then
            return player.Name
        end
    end
    return nil
end

local function Equip(toolName)
    local humanoid = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
    if not humanoid then
        return
    end
    local kind = string.find(string.lower(tostring(toolName or "")), "knife", 1, true) and "Knife" or "Gun"
    local backpack = getPlayerBackpack(LocalPlayer)
    local tool = findRoleTool(backpack, kind)
    if tool then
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
    return nil
end

local roleSyncState = {
    module = nil,
    moduleAt = 0,
    remoteAt = 0,
    legacyAt = 0,
    legacyWarned = false,
}

local function extractRoleTable(payload)
    if type(payload) ~= "table" then
        return nil
    end
    if type(payload.PlayerData) == "table" and payload.PlayerData ~= payload then
        return payload.PlayerData
    end
    return payload
end

local function roleNameOf(entry: unknown)
    if type(entry) ~= "table" then
        return nil
    end
    local fields = entry :: { Role: unknown, SelectedRole: unknown }
    local raw = fields.Role
    if type(raw) ~= "string" then
        raw = fields.SelectedRole
    end
    if type(raw) ~= "string" then
        return nil
    end
    local lower = string.lower(raw)
    if lower == "murderer" then
        return "Murderer"
    elseif lower == "sheriff" then
        return "Sheriff"
    elseif lower == "hero" then
        return "Hero"
    elseif lower == "innocent" then
        return "Innocent"
    end
    return raw
end

local function roleDead(entry)
    if type(entry) ~= "table" then
        return false
    end
    local dead = entry.Dead
    if dead == true or dead == 1 or dead == "true" then
        return true
    end
    local killed = entry.Killed
    return killed == true or killed == 1 or killed == "true" or entry.Alive == false
end

local function normalizeRoleEntry(entry)
    if type(entry) ~= "table" then
        return nil
    end
    local roleName = roleNameOf(entry)
    if roleName == nil and entry.Dead == nil and entry.Killed == nil then
        return nil
    end
    if roleName == nil or entry.Role == roleName then
        return entry
    end
    local copy = {}
    for key, value in pairs(entry) do
        copy[key] = value
    end
    copy.Role = roleName
    return copy
end

local function looksLikeRoleTable(payload)
    local data = extractRoleTable(payload)
    if type(data) ~= "table" then
        return false
    end
    for name, entry in pairs(data) do
        if type(name) == "string" and normalizeRoleEntry(entry) ~= nil then
            return true
        end
    end
    return false
end

local function mergeRolePayload(payload)
    local data = extractRoleTable(payload)
    if type(data) ~= "table" then
        return false
    end
    local merged = false
    for name, entry in pairs(data) do
        if type(name) == "string" then
            local normalized = normalizeRoleEntry(entry)
            if normalized ~= nil then
                roles[name] = normalized
                merged = true
            end
        end
    end
    return merged
end

local function getRoundModuleData()
    local now = os.clock()
    local state = roleSyncState
    if state.module then
        local ok, data = pcall(function()
            return state.module.PlayerData
        end)
        if ok and type(data) == "table" and next(data) ~= nil then
            return data
        end
    end
    if now - state.moduleAt < 1 then
        return nil
    end
    state.moduleAt = now
    local modules = ReplicatedStorage:FindFirstChild("Modules")
    local roundModule = modules and modules:FindFirstChild("CurrentRoundClient")
    if not roundModule then
        roundModule = ReplicatedStorage:FindFirstChild("CurrentRoundClient", true)
    end
    if not roundModule then
        return nil
    end
    local ok, mod = pcall(require, roundModule)
    if ok and type(mod) == "table" then
        state.module = mod
        local okData, data = pcall(function()
            return mod.PlayerData
        end)
        if okData and type(data) == "table" then
            return data
        end
    end
    return nil
end

local function syncRoles()
    local moduleData = getRoundModuleData()
    if type(moduleData) == "table" and next(moduleData) ~= nil then
        local fresh = {}
        local saw = false
        for name, entry in pairs(moduleData) do
            if type(name) == "string" then
                local normalized = normalizeRoleEntry(entry)
                if normalized ~= nil then
                    fresh[name] = normalized
                    saw = true
                end
            end
        end
        if saw then
            roles = fresh
            return true
        end
    end

    local now = os.clock()
    if now - roleSyncState.remoteAt >= 0.75 then
        roleSyncState.remoteAt = now
        local remotes = ReplicatedStorage:FindFirstChild("Remotes")
        local gameplay = remotes and remotes:FindFirstChild("Gameplay")
        local remote = gameplay and gameplay:FindFirstChild("GetCurrentPlayerData")
        if remote and remote:IsA("RemoteFunction") then
            local ok, result = pcall(function()
                return remote:InvokeServer()
            end)
            if ok and type(result) == "table" and mergeRolePayload(result) then
                return true
            end
        end
    end

    if now - roleSyncState.legacyAt >= 3 and not roleSyncState.legacyWarned then
        roleSyncState.legacyAt = now
        local legacy = ReplicatedStorage:FindFirstChild("GetPlayerData", true)
        if legacy and legacy:IsA("RemoteFunction") then
            local ok, result = pcall(function()
                return legacy:InvokeServer()
            end)
            if ok and looksLikeRoleTable(result) then
                if mergeRolePayload(result) then
                    return true
                end
            else
                roleSyncState.legacyWarned = true
            end
        else
            roleSyncState.legacyWarned = true
        end
    end
    return false
end

local function resolveMurdererAndSheriff()
    local murdererName, sheriffName = nil, nil
    if type(roles) == "table" then
        for name, entry in pairs(roles) do
            local roleName = roleNameOf(entry)
            if roleName ~= nil and not roleDead(entry) then
                if roleName == "Murderer" and murdererName == nil then
                    murdererName = name
                elseif (roleName == "Sheriff" or roleName == "Hero") and sheriffName == nil then
                    sheriffName = name
                end
            end
        end
    end
    if murdererName == nil then
        murdererName = findToolHolder("Knife")
    end
    if sheriffName == nil then
        sheriffName = findToolHolder("Gun")
    end
    Murderer = murdererName
    Sheriff = sheriffName
end

local function IsAlive(Player, roleTable)
    if not Player then
        return false
    end
    local char = Player.Character
    if not char then
        return false
    end
    local humanoid = char:FindFirstChildOfClass("Humanoid")
    local entry = nil
    if type(roleTable) == "table" then
        entry = roleTable[Player.Name]
        if type(entry) ~= "table" and type(roleTable.PlayerData) == "table" then
            entry = roleTable.PlayerData[Player.Name]
        end
    end
    -- Death signals win over stale tools, cloned humanoids and cached roles.
    if roleDead(entry) or Player:GetAttribute("Alive") == false then
        return false
    end
    if humanoid then
        if humanoid.Health <= 0 then return false end
        local ok, state = pcall(function() return humanoid:GetState() end)
        if ok and state == Enum.HumanoidStateType.Dead then return false end
    end
    local alive = Player:GetAttribute("Alive")
    if alive == true then
        return humanoid == nil or humanoid.Health > 0
    end
    if humanoid and humanoid.Health > 0 and (char:FindFirstChild("HumanoidRootPart") ~= nil or char.PrimaryPart ~= nil) then
        return true
    end
    if playerHasTool(Player, "Knife") or playerHasTool(Player, "Gun") then
        return humanoid == nil or humanoid.Health > 0
    end
    return false
end

local function _Fetch(itemName)
    local lower = string.lower(tostring(itemName or ""))
    if string.find(lower, "knife", 1, true) then
        return findToolHolder("Knife")
    end
    return findToolHolder("Gun")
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
    if not part or not part.Parent then
        return false
    end
    local character = LocalPlayer.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    local root = character and (character:FindFirstChild("HumanoidRootPart") or character.PrimaryPart)
    if not humanoid or not root or humanoid.Health <= 0 then
        return false
    end
    local partPosition = part.Position
    local humanoidPosition = root.Position

    if (partPosition - humanoidPosition).Magnitude <= 4 and shared.Premium then task.wait()
        fireTouchInterest(part, root, 1)
        task.wait(.1)
        fireTouchInterest(part, root, 0)
        part:Destroy()
    end
    if (partPosition - humanoidPosition).Magnitude <= 2 then task.wait(.1)
        part.Name = "vertex_collected"
    end

    if part.Parent and part:GetAttribute("Collected") ~= true and CheckCoin then
        return true
    end
    return false
end

local function TrackCoinBag()
    local sawBag = false
    for _, state in pairs(bagState) do
        local current = tonumber(state.current) or 0
        local max = tonumber(state.max) or 0
        if max > 0 then
            sawBag = true
            if current >= max then
                return true
            end
        end
    end
    if sawBag then
        return false
    end

    local role = roles and roles[LocalPlayer.Name]
    if role then
        local coins = tonumber(role.Coins) or 0
        if nativeElite and coins >= 50 then
            return true
        elseif not nativeElite and coins >= 40 then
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
        move.Completed:Connect(function()
            if currentTween == move then
                currentTween = nil
            end
        end)

        if fullywait == true then 
            repeat
                task.wait()
                CoinAttribute(coin, true)
            until not CoinAttribute(coin, true)
               or TrackCoinBag()
               or not IsAlive(LocalPlayer, roles)
               or currentTween ~= move
            if currentTween == move then
                currentTween = nil
            end
        end
        return move
    end
    return nil
end

local function findMurdererPlayer()
    local function aliveTarget(player)
        if not player or player == LocalPlayer then
            return nil
        end
        if player:GetAttribute("Alive") == false then
            return nil
        end
        local char = player.Character
        if not char then
            return nil
        end
        local humanoid = char:FindFirstChildOfClass("Humanoid")
        if humanoid and humanoid.Health <= 0 then
            return nil
        end
        return player
    end
    if type(roles) == "table" then
        for _, player in ipairs(Players:GetPlayers()) do
            if player ~= LocalPlayer then
                local data = roles[player.Name]
                if type(data) == "table" and roleNameOf(data) == "Murderer"
                    and not roleDead(data) then
                    local target = aliveTarget(player)
                    if target then
                        return target
                    end
                end
            end
        end
    end
    local murdererName = Murderer
    if murdererName and murdererName ~= LocalPlayer.Name then
        local player = aliveTarget(Players:FindFirstChild(tostring(murdererName)))
        if player then
            return player
        end
    end
    local knifeHolder = findToolHolder("Knife")
    if knifeHolder and knifeHolder ~= LocalPlayer.Name then
        local player = aliveTarget(Players:FindFirstChild(knifeHolder))
        if player then
            return player
        end
    end
    return nil
end

local function getMurdererAimCFrame(target)
    if not target or target == LocalPlayer then return nil end
    local character = target.Character
    if not character then return nil end
    local humanoid = character:FindFirstChildOfClass("Humanoid") or character:FindFirstChild("Humanoid")
    local root = character:FindFirstChild("HumanoidRootPart")
        or character:FindFirstChild("UpperTorso")
        or character:FindFirstChild("Torso")
        or character:FindFirstChild("Head")
    if not humanoid or humanoid.Health <= 0 or not root then return nil end
    local velocity = root.AssemblyLinearVelocity or Vector3.zero
    if velocity.Magnitude > 65 then
        velocity = velocity.Unit * 65
    end
    local moveDir = humanoid.MoveDirection or Vector3.zero
    if moveDir.Magnitude > 0.1 then
        local walkSpeed = humanoid.WalkSpeed or 16
        velocity = Vector3.new(moveDir.X * walkSpeed, velocity.Y * 0.65, moveDir.Z * walkSpeed)
    end
    local ping = 0.05
    local ok, networkPing = pcall(function()
        return LocalPlayer:GetNetworkPing()
    end)
    if ok and type(networkPing) == "number" then
        ping = math.clamp(networkPing, 0.02, 0.22)
    end
    local lead = ping * 0.9 + 0.05
    return CFrame.new(root.Position + velocity * lead)
end

local silentAimCachedEnabled = false
local silentAimCachedCFrame = nil

local function refreshSilentAimCache()
    local enabled = false
    if Options.SilentAim ~= nil then
        local okValue, value = pcall(function()
            return Options.SilentAim:GetValue()
        end)
        enabled = okValue and value == true
    end
    silentAimCachedEnabled = enabled
    if not enabled then
        silentAimCachedCFrame = nil
        return
    end
    local okTarget, targetCFrame = pcall(function()
        local murderer = findMurdererPlayer()
        return murderer and getMurdererAimCFrame(murderer)
    end)
    silentAimCachedCFrame = okTarget and targetCFrame or nil
end

task.spawn(function()
    while task.wait(0.05) do
        pcall(refreshSilentAimCache)
    end
end)

local SILENT_AIM_COOLDOWN = 0.16
local lastSilentAimShot = 0

local function findShootRemote(gun)
    if not gun then
        return nil
    end
    local direct = gun:FindFirstChild("Shoot")
    if direct and (direct:IsA("RemoteEvent") or direct:IsA("UnreliableRemoteEvent") or direct:IsA("RemoteFunction")) then
        return direct
    end
    for _, name in ipairs({ "Shoot", "ShootGun" }) do
        local found = gun:FindFirstChild(name, true)
        if found and (found:IsA("RemoteEvent") or found:IsA("UnreliableRemoteEvent") or found:IsA("RemoteFunction")) then
            return found
        end
    end
    local charFolder = workspace:FindFirstChild(LocalPlayer.Name)
    local gunModel = charFolder and charFolder:FindFirstChild("Gun")
    if gunModel then
        for _, name in ipairs({ "Shoot", "ShootGun" }) do
            local found = gunModel:FindFirstChild(name, true)
            if found and (found:IsA("RemoteEvent") or found:IsA("UnreliableRemoteEvent") or found:IsA("RemoteFunction")) then
                return found
            end
        end
    end
    return nil
end

local function getGunOrigin(character, humanoidRootPart)
    local root = humanoidRootPart or (character and character:FindFirstChild("HumanoidRootPart"))
    if not root then
        return nil
    end
    local gunRaycast = root:FindFirstChild("GunRaycastAttachment")
    if gunRaycast then
        return gunRaycast.WorldCFrame
    end
    local gunShoulder = root:FindFirstChild("GunShoulderAttachment")
    if gunShoulder then
        return gunShoulder.WorldCFrame
    end
    return root.CFrame
end

function ShootMurderer(forceBlatant)
    local player = LocalPlayer
    local character = player.Character
    if not character then return end
    local humanoidRootPart = character:FindFirstChild("HumanoidRootPart")
    if not humanoidRootPart then return end
    local murderer = findMurdererPlayer()
    if not murderer then return end
    local targetCFrame = getMurdererAimCFrame(murderer)
    if not targetCFrame then return end
    local now = os.clock()
    if now - lastSilentAimShot < SILENT_AIM_COOLDOWN then
        return
    end

    local gun = findRoleTool(character, "Gun")
    if not gun then
        Equip("Gun")
        character = player.Character
        gun = character and findRoleTool(character, "Gun")
        humanoidRootPart = character and (character:FindFirstChild("HumanoidRootPart") or humanoidRootPart)
    end
    if not gun then return end

    local handle = gun:FindFirstChild("Handle")
    local reload = handle and handle:FindFirstChild("Reload")
    if reload and reload.Playing then return end

    local murdererHRP = murderer.Character and murderer.Character:FindFirstChild("HumanoidRootPart")
    local origin
    if forceBlatant == true or (Options.KillM and Options.KillM:GetValue()) then
        local rootAttachment = murdererHRP and murdererHRP:FindFirstChild("RootAttachment")
        if rootAttachment then
            origin = rootAttachment.WorldCFrame * CFrame.new(0, 2, 0)
        elseif murdererHRP then
            origin = murdererHRP.CFrame
        else
            origin = getGunOrigin(character, humanoidRootPart)
        end
    else
        origin = getGunOrigin(character, humanoidRootPart)
    end
    if not origin then return end
    local shootEvent = findShootRemote(gun)
    if not shootEvent then return end
    lastSilentAimShot = now
    local ok = pcall(function()
        if shootEvent:IsA("RemoteFunction") then
            shootEvent:InvokeServer(origin, targetCFrame)
        else
            shootEvent:FireServer(origin, targetCFrame)
        end
    end)
    if not ok then
        lastSilentAimShot = now - SILENT_AIM_COOLDOWN
    end
end

local silentAimHookInstalled = false

local function installSilentAimHook()
    if silentAimHookInstalled then
        return true
    end
    if typeof(hookmetamethod) ~= "function" or typeof(getnamecallmethod) ~= "function" then
        return false
    end
    local function isOwnCaller()
        if typeof(checkcaller) ~= "function" then
            return false
        end
        local ok, caller = pcall(checkcaller)
        return ok and caller == true
    end
    local oldNamecall
    local hookFunction = function(self, ...)
        local method = getnamecallmethod()
        if not isOwnCaller() and typeof(self) == "Instance"
            and (method == "FireServer" or method == "InvokeServer" or method == "Fire" or method == "Invoke") then
            -- Avoid Instance method calls before oldNamecall: nested namecalls can
            -- overwrite the current namecall method on some executors.
            local className = self.ClassName
            local isRemote = className == "RemoteEvent"
                or className == "UnreliableRemoteEvent"
                or className == "RemoteFunction"
            local remoteName = self.Name
            local isFireShoot = (method == "FireServer" or method == "Fire") and remoteName == "Shoot"
            local isInvokeShoot = (method == "InvokeServer" or method == "Invoke")
                and (remoteName == "ShootGun" or remoteName == "Shoot")
            if isRemote and (isFireShoot or isInvokeShoot) then
                local argCount = select("#", ...)
                local firstArg = ...
                local looksLikeShot = argCount >= 2
                    and (typeof(firstArg) == "CFrame" or typeof(firstArg) == "Vector3")
                local targetCFrame = silentAimCachedEnabled and looksLikeShot and silentAimCachedCFrame or nil
                if targetCFrame then
                    local args = table.pack(...)
                    if method == "FireServer" or method == "Fire" then
                        args[2] = targetCFrame
                    else
                        args[2] = targetCFrame.Position
                    end
                    local outCount = math.max(2, argCount)
                    return oldNamecall(self, table.unpack(args, 1, outCount))
                end
            end
        end
        return oldNamecall(self, ...)
    end
    if typeof(newcclosure) == "function" then
        local okWrap, wrapped = pcall(newcclosure, hookFunction)
        if okWrap and typeof(wrapped) == "function" then
            hookFunction = wrapped
        end
    end
    local ok, original = pcall(function()
        oldNamecall = hookmetamethod(game, "__namecall", hookFunction)
        return oldNamecall
    end)
    if ok and typeof(original) == "function" then
        silentAimHookInstalled = true
        return true
    end
    return false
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
    local character = LocalPlayer.Character
    local root = character and character:FindFirstChild("HumanoidRootPart")
    if root and not root:FindFirstChild("BodyVelocity") then
        local bodyVelocity = Instance.new('BodyVelocity')
        bodyVelocity.Name = "BodyVelocity"
        bodyVelocity.velocity = Vector3.new(0, 0, 0)
        bodyVelocity.maxForce = Vector3.new(math.huge, math.huge, math.huge)
        bodyVelocity.Parent = root
    end
end 

local function DestroyBody(character)
    character = character or LocalPlayer.Character
    local root = character and character:FindFirstChild("HumanoidRootPart")
    if root then
        local bodyVelocity = root:FindFirstChild("BodyVelocity")
        if bodyVelocity then
            bodyVelocity:Destroy()
        end
    end
end

local FARM_MOVE_SPEED = 25
local SAFE_FARM_MOVE_SPEED = 25
local FARM_HOP_DISTANCE = 90
local FARM_HOP_PAUSE = 0.3
local FARM_STEP_PAUSE = 0
local FARM_STEP_PAUSE_JITTER = 0
local FARM_SPAWN_GRACE = 2.5
local FARM_MOVE_INTERVAL = 2.15
local FARM_MAX_SPEED_WARN = 110
local FARM_UNSTABLE_PAUSE = 6
local FARM_LOBBY_SPEED = 60
local FARM_LOBBY_RESET_INTERVAL = 2.5

local lastLobbyResetAt = 0

local farmMoveState = {
    generation = 0,
    collisions = {} :: { [BasePart]: boolean },
    character = nil,
    characterAt = 0,
    lastMoveAt = 0,
    nextPause = 0,
    lastPosition = nil,
    lastPositionAt = 0,
    unstableUntil = 0,
}
setmetatable(farmMoveState.collisions, { __mode = "k" })

local function applyFarmNoclip(character)
    for _, part in ipairs(character:GetDescendants()) do
        if part:IsA("BasePart") then
            if farmMoveState.collisions[part] == nil then
                farmMoveState.collisions[part] = part.CanCollide
            end
            part.CanCollide = false
        end
    end
end

local function restoreFarmCollisions()
    for part, canCollide in pairs(farmMoveState.collisions) do
        if part.Parent then
            part.CanCollide = canCollide
        end
    end
    table.clear(farmMoveState.collisions)
end

local function resetCharacter()
    pcall(function()
    if Options.Mode:GetValue() == "Nearest"  then 
        local character = LocalPlayer.Character
        local humanoid = character and character:FindFirstChildOfClass("Humanoid")
        if humanoid then
            humanoid.Health = 0
        end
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
                            local now = os.clock()
                            if currentTween or now - lastLobbyResetAt < FARM_LOBBY_RESET_INTERVAL then
                                return
                            end
                            lastLobbyResetAt = now
                            tween_teleport(
                                CFrame.new(object.Position + Vector3.new(0, 5, 0)),
                                FARM_LOBBY_SPEED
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

local flingTarget

local SAFE_FARM_COIN_RADIUS = 35
local SAFE_FARM_PATH_RADIUS = 28
local SAFE_FARM_UNDER_OFFSET = 6

local function isSafeFarmMode()
    return Options.Mode ~= nil and Options.Mode:GetValue() == "Safe Mode"
end

local safeFarmState = {
    active = false,
    character = nil,
    root = nil,
    home = nil,
    holdY = nil,
    travel = nil,
    lastPosition = nil,
    updatedAt = nil,
    platformStand = nil,
    autoRotate = nil,
    walkSpeed = nil,
    jumpPower = nil,
    jumpHeight = nil,
}

local farmRoundState = { map = nil }

local safeCoinCooldowns = setmetatable({}, { __mode = "k" })
local safeTouchState = {
    coin = nil,
    root = nil,
    arrivedAt = nil,
    nextTouchAt = 0,
    attempts = 0,
    contactCoin = nil,
    contactEndsAt = 0,
}

local function getCoinPosition(coin)
    if not coin then
        return nil
    end
    if coin:IsA("BasePart") then
        return coin.Position
    end
    local visual = coin:FindFirstChild("CoinVisual")
    return visual and visual.Position or nil
end

local function resetSafeTouchState()
    local contact = safeTouchState.contactCoin
    local root = safeTouchState.root
    if contact and root and contact.Parent and root.Parent
        and contact:GetAttribute("Collected") ~= true and typeof(fireTouchInterest) == "function" then
        pcall(fireTouchInterest, root, contact, 1)
    end
    safeTouchState.coin = nil
    safeTouchState.root = nil
    safeTouchState.arrivedAt = nil
    safeTouchState.nextTouchAt = 0
    safeTouchState.attempts = 0
    safeTouchState.contactCoin = nil
    safeTouchState.contactEndsAt = 0
end

local function horizontalDistance(a, b)
    return Vector3.new(a.X - b.X, 0, a.Z - b.Z).Magnitude
end

local function pointSegmentDistance2D(point, a, b)
    local ax, az = a.X, a.Z
    local bx, bz = b.X, b.Z
    local dx, dz = bx - ax, bz - az
    local lengthSq = dx * dx + dz * dz
    if lengthSq < 0.0001 then
        return horizontalDistance(point, a)
    end
    local t = math.clamp(((point.X - ax) * dx + (point.Z - az) * dz) / lengthSq, 0, 1)
    local closest = Vector3.new(ax + dx * t, 0, az + dz * t)
    return horizontalDistance(point, closest)
end

local function getSafeMurdererPosition()
    local murderer = findMurdererPlayer()
    local character = murderer and murderer.Character
    local root = character and character:FindFirstChild("HumanoidRootPart")
    return root and root.Position or nil
end

local function safeCoinPosition(coinPosition, myPosition, murdererPosition)
    if not murdererPosition then
        return true
    end
    if horizontalDistance(coinPosition, murdererPosition) < SAFE_FARM_COIN_RADIUS then
        return false
    end
    if horizontalDistance(myPosition, murdererPosition) < SAFE_FARM_PATH_RADIUS then
        local away = Vector3.new(myPosition.X - murdererPosition.X, 0, myPosition.Z - murdererPosition.Z)
        local travel = Vector3.new(coinPosition.X - myPosition.X, 0, coinPosition.Z - myPosition.Z)
        -- Permit escape from an already unsafe starting point.
        return away.Magnitude > 0.01 and away:Dot(travel) >= 0
    end
    if pointSegmentDistance2D(murdererPosition, myPosition, coinPosition) < SAFE_FARM_PATH_RADIUS then
        return false
    end
    return true
end

local function clearSafeFarmState()
    safeFarmState.active = false
    safeFarmState.character = nil
    safeFarmState.root = nil
    safeFarmState.home = nil
    safeFarmState.holdY = nil
    safeFarmState.travel = nil
    safeFarmState.lastPosition = nil
    safeFarmState.updatedAt = nil
    safeFarmState.platformStand = nil
    safeFarmState.autoRotate = nil
    safeFarmState.walkSpeed = nil
    safeFarmState.jumpPower = nil
    safeFarmState.jumpHeight = nil
end

local function safeFarmHeight(now)
    local travel = safeFarmState.travel
    if not travel then
        return safeFarmState.holdY
    end
    if travel.move.PlaybackState == Enum.PlaybackState.Completed then
        return travel.toY
    end
    if travel.move ~= currentTween or travel.move.PlaybackState ~= Enum.PlaybackState.Playing then
        return travel.lastY or travel.fromY
    end
    local alpha = math.clamp((now - travel.startedAt) / travel.duration, 0, 1)
    travel.lastY = travel.fromY + (travel.toY - travel.fromY) * alpha
    return travel.lastY
end

local function restoreSafeFarm(returnHome)
    if not safeFarmState.active then
        return
    end
    local state = safeFarmState
    if currentTween then
        pcall(function() currentTween:Cancel() end)
        currentTween = nil
    end
    local character = LocalPlayer.Character
    if state.character == character and character then
        local root = character:FindFirstChild("HumanoidRootPart")
        local humanoid = character:FindFirstChildOfClass("Humanoid")
        if root and root == state.root then
            if state.home and returnHome ~= false then
                root.CFrame = state.home
            end
            root.AssemblyLinearVelocity = Vector3.zero
            root.AssemblyAngularVelocity = Vector3.zero
        end
        if humanoid then
            pcall(function() humanoid.PlatformStand = state.platformStand == true end)
            pcall(function() humanoid.AutoRotate = state.autoRotate ~= false end)
            if state.walkSpeed then pcall(function() humanoid.WalkSpeed = state.walkSpeed end) end
            if state.jumpPower then pcall(function() humanoid.JumpPower = state.jumpPower end) end
            if state.jumpHeight then pcall(function() humanoid.JumpHeight = state.jumpHeight end) end
            if humanoid.Health > 0 then
                pcall(function() humanoid:ChangeState(Enum.HumanoidStateType.GettingUp) end)
            end
        end
    end
    resetSafeTouchState()
    table.clear(safeCoinCooldowns)
    clearSafeFarmState()
    restoreFarmCollisions()
    lastTeleportedCoin = nil
end

function farmRoundState.stop()
    if safeFarmState.active or currentTween or next(farmMoveState.collisions) ~= nil or lastTeleportedCoin then
        farmMoveState.generation += 1
    end
    if currentTween then
        pcall(function() currentTween:Cancel() end)
        currentTween = nil
    end
    local previousCharacter = safeFarmState.character or farmMoveState.character
    -- A death/lobby transition may already have moved this same root.
    restoreSafeFarm(false)
    restoreFarmCollisions()
    if previousCharacter and previousCharacter ~= LocalPlayer.Character then DestroyBody(previousCharacter) end
    DestroyBody()
    farmMoveState.character = nil
    farmMoveState.lastPosition = nil
    resetSafeTouchState()
    table.clear(safeCoinCooldowns)
    lastTeleportedCoin = nil
    farmRoundState.map = nil
    farmRoundState.character, farmRoundState.root = nil, nil
    farmRoundState.position, farmRoundState.at = nil, nil
end

local function applySafeFarm(character, humanoid, root)
    if not farmRoundState.allows(character, humanoid, root) then
        farmRoundState.stop()
        return
    end
    if not (character and humanoid and root) or humanoid.Health <= 0
        or LocalPlayer.Character ~= character or character:FindFirstChild("HumanoidRootPart") ~= root then
        return
    end
    BodyVelocity()
    applyFarmNoclip(character)
    local now = os.clock()
    local changedHumanoid = safeFarmState.character ~= character or not safeFarmState.active
    local newCharacter = changedHumanoid or safeFarmState.root ~= root
    local elapsed = safeFarmState.updatedAt and math.max(0, now - safeFarmState.updatedAt) or 0
    local lastPosition = safeFarmState.lastPosition
    local relocated = not newCharacter and lastPosition
        and (root.Position - lastPosition).Magnitude > math.max(12, elapsed * SAFE_FARM_MOVE_SPEED * 2 + 4)
    if newCharacter then
        if changedHumanoid and safeFarmState.active then
            clearSafeFarmState()
        end
        safeFarmState.character = character
        safeFarmState.root = root
        safeFarmState.home = root.CFrame
        if changedHumanoid then
            safeFarmState.platformStand = humanoid.PlatformStand
            safeFarmState.autoRotate = humanoid.AutoRotate
            safeFarmState.walkSpeed = humanoid.WalkSpeed
            safeFarmState.jumpPower = humanoid.JumpPower
            safeFarmState.jumpHeight = humanoid.JumpHeight
        end
        safeFarmState.active = true
    end
    if newCharacter or relocated then
        local invalidated = false
        if currentTween then
            pcall(function() currentTween:Cancel() end)
            currentTween = nil
            farmMoveState.generation += 1
            invalidated = true
        end
        if not invalidated and (relocated or (newCharacter and not changedHumanoid)) then
            farmMoveState.generation += 1
        end
        -- A server spawn replaces the return point and starts a fresh descent.
        safeFarmState.home = root.CFrame
        safeFarmState.travel = nil
        lastTeleportedCoin = nil
        resetSafeTouchState()
        table.clear(safeCoinCooldowns)
        local underY = root.Position.Y - SAFE_FARM_UNDER_OFFSET
        local okFloor, floor = pcall(function()
            local params = RaycastParams.new()
            params.FilterType = Enum.RaycastFilterType.Exclude
            params.FilterDescendantsInstances = { character }
            params.RespectCanCollide = true
            return workspace:Raycast(root.Position, Vector3.new(0, -64, 0), params)
        end)
        if okFloor and floor then
            underY = floor.Position.Y - SAFE_FARM_UNDER_OFFSET
        end
        safeFarmState.holdY = underY
        root.CFrame = CFrame.new(root.Position.X, underY, root.Position.Z)
            * CFrame.Angles(-math.pi / 2, 0, 0)
        root.AssemblyLinearVelocity = Vector3.zero
        root.AssemblyAngularVelocity = Vector3.zero
    end
    pcall(function() humanoid.PlatformStand = true end)
    pcall(function() humanoid.AutoRotate = false end)
    pcall(function() humanoid:ChangeState(Enum.HumanoidStateType.Physics) end)
    root.AssemblyLinearVelocity = Vector3.zero
    root.AssemblyAngularVelocity = Vector3.zero
    -- Keep the commanded depth through small server corrections and active tweens.
    local height = safeFarmHeight(now) or root.Position.Y
    root.CFrame = CFrame.new(root.Position.X, height, root.Position.Z) * CFrame.Angles(-math.pi / 2, 0, 0)
    safeFarmState.lastPosition = root.Position
    safeFarmState.updatedAt = now
end

local function safeCollectCoin(coin, humanoidRootPart, now)
    if not coin or not coin.Parent then
        resetSafeTouchState()
        return false
    end
    if coin:GetAttribute("Collected") == true then
        resetSafeTouchState()
        return false
    end
    local coinPosition = getCoinPosition(coin)
    if not coinPosition then
        return false
    end
    if safeTouchState.coin ~= coin or safeTouchState.root ~= humanoidRootPart then
        resetSafeTouchState()
        safeTouchState.coin = coin
        safeTouchState.root = humanoidRootPart
    end
    if safeTouchState.contactCoin then
        if now >= safeTouchState.contactEndsAt then
            if safeTouchState.contactCoin.Parent and typeof(fireTouchInterest) == "function" then
                pcall(fireTouchInterest, humanoidRootPart, safeTouchState.contactCoin, 1)
            end
            safeTouchState.contactCoin = nil
            safeTouchState.contactEndsAt = 0
        end
        return false
    end
    local destination = Vector3.new(
        coinPosition.X,
        coinPosition.Y - SAFE_FARM_UNDER_OFFSET,
        coinPosition.Z
    )
    local rootPosition = humanoidRootPart.Position
    local distanceToDestination = (destination - rootPosition).Magnitude
    local distanceToCoin = (coinPosition - rootPosition).Magnitude
    if distanceToDestination <= 1.2 or distanceToCoin <= 7 then
        if not safeTouchState.arrivedAt then
            safeTouchState.arrivedAt = now
            safeTouchState.attempts = 0
            safeTouchState.nextTouchAt = now + 0.15
        end
        if now >= safeTouchState.nextTouchAt and safeTouchState.attempts < 3 then
            safeTouchState.attempts += 1
            safeTouchState.nextTouchAt = now + 0.4
            if typeof(fireTouchInterest) == "function" and humanoidRootPart.Parent and coin.Parent then
                local ok = pcall(fireTouchInterest, humanoidRootPart, coin, 0)
                if ok then
                    safeTouchState.contactCoin = coin
                    safeTouchState.contactEndsAt = now + 0.06
                end
            end
        elseif safeTouchState.attempts >= 3 and now - safeTouchState.arrivedAt > 1.8 then
            safeCoinCooldowns[coin] = now + 8
            resetSafeTouchState()
            return false
        end
    end
    return false
end

local xpFullState = {
    active = false,
    completed = false,
    character = nil,
    stage = nil,
    startedAt = 0,
    lastAction = 0,
    lastFlingAt = 0,
    flingAttempts = 0,
}

local function clearXpFullState(character)
    xpFullState.active = false
    xpFullState.completed = false
    xpFullState.character = character
    xpFullState.stage = nil
    xpFullState.startedAt = 0
    xpFullState.lastAction = 0
    xpFullState.lastFlingAt = 0
    xpFullState.flingAttempts = 0
end

local function findSheriffPlayer()
    local function aliveSheriff(player)
        if not player or player == LocalPlayer then
            return nil
        end
        local char = player.Character
        if not char or player:GetAttribute("Alive") == false then
            return nil
        end
        local humanoid = char:FindFirstChildOfClass("Humanoid")
        if humanoid and humanoid.Health <= 0 then
            return nil
        end
        return player
    end
    if type(roles) == "table" then
        for _, player in ipairs(game.Players:GetPlayers()) do
            if player ~= LocalPlayer then
                local data = roles[player.Name]
                local roleName = roleNameOf(data)
                if (roleName == "Sheriff" or roleName == "Hero") and not roleDead(data) then
                    local target = aliveSheriff(player)
                    if target then
                        return target
                    end
                end
            end
        end
    end
    local sheriffName = Sheriff
    if sheriffName and sheriffName ~= LocalPlayer.Name then
        local player = aliveSheriff(game.Players:FindFirstChild(tostring(sheriffName)))
        if player then
            return player
        end
    end
    local gunHolder = findToolHolder("Gun")
    if gunHolder and gunHolder ~= LocalPlayer.Name then
        local player = aliveSheriff(game.Players:FindFirstChild(gunHolder))
        if player then
            return player
        end
    end
    return nil
end

local function playerHasGun(player)
    return playerHasTool(player, "Gun")
end

local function equipGun()
    local character = LocalPlayer.Character
    if not character then
        return false
    end
    if findRoleTool(character, "Gun") then
        return true
    end
    local backpack = getPlayerBackpack(LocalPlayer)
    local gun = findRoleTool(backpack, "Gun")
    if not gun then
        return false
    end
    local humanoid = character:FindFirstChildOfClass("Humanoid")
    if humanoid then
        pcall(function() humanoid:EquipTool(gun) end)
    end
    return findRoleTool(character, "Gun") ~= nil
end

local function grabDroppedGun(humanoidRootPart)
    local gunDrop = findGunDrop()
    if not gunDrop or not gunDrop.Parent then
        return false
    end
    local touchPart = gunDrop:IsA("BasePart") and gunDrop or gunDrop:FindFirstChildWhichIsA("BasePart", true)
    if gunDrop:IsA("BasePart") then
        pcall(function() gunDrop.CFrame = humanoidRootPart.CFrame end)
    elseif gunDrop.PivotTo then
        pcall(function() gunDrop:PivotTo(humanoidRootPart.CFrame) end)
    elseif touchPart then
        pcall(function() touchPart.CFrame = humanoidRootPart.CFrame end)
    end
    if touchPart and typeof(fireTouchInterest) == "function" then
        pcall(fireTouchInterest, touchPart, humanoidRootPart, 1)
        pcall(fireTouchInterest, touchPart, humanoidRootPart, 0)
    end
    return true
end

local function handleXpBagFull(character, humanoid, humanoidRootPart)
    if xpFullState.character ~= character then
        clearXpFullState(character)
    end
    if xpFullState.completed then
        return true
    end
    local now = os.clock()
    if not xpFullState.active then
        xpFullState.active = true
        xpFullState.completed = false
        xpFullState.startedAt = now
        xpFullState.lastAction = 0
        xpFullState.lastFlingAt = -math.huge
        xpFullState.flingAttempts = 0
        xpFullState.stage = "start"
        farmMoveState.generation += 1
        if safeFarmState.active then
            restoreSafeFarm()
        end
        if currentTween then
            pcall(function() currentTween:Cancel() end)
            currentTween = nil
        end
        lastTeleportedCoin = nil
        DestroyBody()
    end

    local murderer = findMurdererPlayer()
    if not murderer or murderer == LocalPlayer then
        xpFullState.completed = true
        xpFullState.active = false
        xpFullState.stage = "done"
        return true
    end
    local murdererCharacter = murderer.Character
    local murdererHumanoid = murdererCharacter and murdererCharacter:FindFirstChildOfClass("Humanoid")
    if not murdererCharacter or not murdererHumanoid or murdererHumanoid.Health <= 0 then
        xpFullState.completed = true
        xpFullState.active = false
        xpFullState.stage = "done"
        return true
    end

    local dead = not humanoid or humanoid.Health <= 0
        or roleDead(roles and roles[LocalPlayer.Name])
        or LocalPlayer:GetAttribute("Alive") == false
    if dead or now - xpFullState.startedAt >= 60 or xpFullState.stage == "fallback_murderer" then
        if xpFullState.stage ~= "fallback_murderer" then
            xpFullState.stage = "fallback_murderer"
            xpFullState.lastFlingAt = -math.huge
        end
        if now - xpFullState.lastFlingAt >= 4 then
            xpFullState.lastFlingAt = now
            pcall(function() flingTarget(murderer, true) end)
        end
        return true
    end
    if not humanoidRootPart then
        return true
    end

    if playerHasGun(LocalPlayer) then
        xpFullState.stage = "kill_murderer"
        if equipGun() and now - xpFullState.lastAction >= 0.12 then
            xpFullState.lastAction = now
            pcall(function() ShootMurderer(true) end)
        end
        return true
    end

    if findGunDrop() then
        xpFullState.stage = "take_gun"
        grabDroppedGun(humanoidRootPart)
        return true
    end

    local sheriff = findSheriffPlayer()
    local sheriffAlive = false
    if sheriff and sheriff ~= LocalPlayer and sheriff.Character then
        local sheriffHumanoid = sheriff.Character:FindFirstChildOfClass("Humanoid")
        local sheriffRole = roles and roles[sheriff.Name]
        if sheriffHumanoid and sheriffHumanoid.Health > 0
            and not roleDead(sheriffRole) then
            sheriffAlive = true
        end
    end

    if sheriffAlive then
        xpFullState.stage = "fling_sheriff"
        if now - xpFullState.lastFlingAt >= 1.5 then
            xpFullState.lastFlingAt = now
            xpFullState.flingAttempts += 1
            pcall(function() flingTarget(sheriff, false, xpFullState.startedAt + 60) end)
        end
        return true
    end

    xpFullState.stage = "wait_gun"
    return true
end

local coinContainerState = {
    container = nil,
    checkedAt = 0,
}

local function isCoinCollected(coin)
    if not coin then
        return true
    end
    local collected = coin:GetAttribute("Collected")
    if collected == true or collected == "true" then
        return true
    end
    local roundEnd = coin:GetAttribute("RoundEnd")
    if roundEnd == true or roundEnd == "true" then
        return true
    end
    local deleted = coin:GetAttribute("Delete")
    return deleted == true or deleted == "true"
end

local function isCoinPart(coin)
    if not coin or not coin:IsA("BasePart") or not coin.Parent then
        return false
    end
    if coin:GetAttribute("CoinID") ~= nil or coin.Name == "Coin_Server" then
        return true
    end
    local ok, tagged = pcall(function()
        return Services.CollectionService:HasTag(coin, "ServerCoinPart")
    end)
    if ok and tagged then
        return true
    end
    return false
end

local function getCoinContainer()
    local state = coinContainerState
    if state.container and state.container.Parent then
        return state.container
    end
    local now = os.clock()
    if now - state.checkedAt < 1 then
        return nil
    end
    state.checkedAt = now
    state.container = nil
    local direct = workspace:FindFirstChild("CoinContainer")
    if direct then
        state.container = direct
        return direct
    end
    for _, child in ipairs(workspace:GetChildren()) do
        if child:IsA("Model") or child:IsA("Folder") then
            local hit = child:FindFirstChild("CoinContainer")
            if hit then
                state.container = hit
                return hit
            end
        end
    end
    local ok, maps = pcall(function()
        return Services.CollectionService:GetTagged("CurrentMap")
    end)
    if ok and type(maps) == "table" then
        for _, map in ipairs(maps) do
            if typeof(map) == "Instance" then
                local hit = map:FindFirstChild("CoinContainer", true)
                if hit then
                    state.container = hit
                    return hit
                end
            end
        end
    end
    return nil
end

local function getCoinParts()
    local coins, seen = {}, {}
    local function add(coin)
        if not coin or seen[coin] then
            return
        end
        seen[coin] = true
        if isCoinPart(coin) and not isCoinCollected(coin) then
            coins[#coins + 1] = coin
        end
    end
    local container = getCoinContainer()
    if container then
        for _, child in ipairs(container:GetChildren()) do
            add(child)
        end
    end
    local ok, tagged = pcall(function()
        return Services.CollectionService:GetTagged("ServerCoinPart")
    end)
    if ok and type(tagged) == "table" then
        for _, coin in ipairs(tagged) do
            add(coin)
        end
    end
    return coins
end

function farmRoundState.allows(character, humanoid, root)
    if not character or LocalPlayer.Character ~= character or not root or not root.Parent
        or character:FindFirstChild("HumanoidRootPart") ~= root or not humanoid or humanoid.Health <= 0
        or LocalPlayer:GetAttribute("Alive") == false or not IsAlive(LocalPlayer, roles) then
        return false
    end
    local spawns = TargetModel("Spawns")
    local container = not spawns and getCoinContainer()
    local map = spawns and spawns.Parent or (container and container.Parent)
    if not map or map == workspace or not map.Parent then return false end
    local function accept()
        farmRoundState.map = map
        farmRoundState.character, farmRoundState.root = character, root
        farmRoundState.position, farmRoundState.at = root.Position, os.clock()
        return true
    end
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = { character }
    params.RespectCanCollide = true
    local ok, floor = pcall(function()
        return workspace:Raycast(root.Position + Vector3.new(0, 3, 0), Vector3.new(0, -128, 0), params)
    end)
    local surface = ok and floor and floor.Instance
    local ancestor = surface
    for _ = 1, 16 do
        if not ancestor or ancestor == workspace then break end
        if string.find(string.lower(ancestor.Name), "lobby", 1, true) then return false end
        ancestor = ancestor.Parent
    end
    if surface and surface:IsDescendantOf(map) then
        return accept()
    end
    -- Travel across gaps and below floors stays tied to this map and root.
    if farmRoundState.map == map and farmRoundState.character == character
        and farmRoundState.root == root and farmRoundState.position then
        local elapsed = math.max(0, os.clock() - (farmRoundState.at or os.clock()))
        if (root.Position - farmRoundState.position).Magnitude <= math.max(12, elapsed * FARM_MOVE_SPEED * 2 + 4) then
            return accept()
        end
    end
    -- Spawn markers also cover the short airborne interval before floor contact.
    if spawns then
        for _, spawn in ipairs(spawns:GetChildren()) do
            if spawn:IsA("BasePart") and (root.Position - spawn.Position).Magnitude <= 24 then
                return accept()
            end
        end
    end
    return false
end

local function findCoin(humanoidRootPart, mode)
    if not humanoidRootPart or not humanoidRootPart.Parent then
        return nil
    end
    if not IsAlive(LocalPlayer, roles) then
        return nil
    end
    local closestCoin = nil
    local minimum_distance = math.huge
    local validCoins = {}
    local farCoins = {}
    local safeMode = isSafeFarmMode()
    local myPosition = humanoidRootPart.Position
    local murdererPosition = getSafeMurdererPosition()
    local now = os.clock()

    for _, v in ipairs(getCoinParts()) do
        local visual = v:FindFirstChild("CoinVisual")
        local partPosition = getCoinPosition(v) or (visual and visual.Position)
        local coolingDown = safeMode and (safeCoinCooldowns[v] or 0) > now
        if partPosition and not coolingDown
            and (not safeMode or safeCoinPosition(partPosition, myPosition, murdererPosition)) then
            local distance = (myPosition - partPosition).Magnitude
            local murdererDistance = murdererPosition and (partPosition - murdererPosition).Magnitude or math.huge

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

    if safeMode then
        return closestCoin
    elseif mode == "closest" then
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


local function isFiniteVector3(vector)
    if typeof(vector) ~= "Vector3" then
        return false
    end
    local x, y, z = vector.X, vector.Y, vector.Z
    return x == x and y == y and z == z
        and math.abs(x) < 1e6 and math.abs(y) < 1e6 and math.abs(z) < 1e6
end

local function farmCanMove(humanoidRootPart, now)
    local character = LocalPlayer.Character
    if not character or not humanoidRootPart or not humanoidRootPart.Parent then
        return false
    end
    if farmMoveState.character ~= character then
        farmMoveState.character = character
        farmMoveState.characterAt = now
        farmMoveState.lastPosition = humanoidRootPart.Position
        farmMoveState.lastPositionAt = now
        farmMoveState.unstableUntil = now + FARM_SPAWN_GRACE
        return false
    end
    local position = humanoidRootPart.Position
    if not isFiniteVector3(position) then
        return false
    end
    if farmMoveState.lastPosition then
        local elapsed = now - farmMoveState.lastPositionAt
        if elapsed > 0.05 and elapsed <= 1.5 then
            local movedSpeed = (position - farmMoveState.lastPosition).Magnitude / elapsed
            if movedSpeed > FARM_MAX_SPEED_WARN then
                farmMoveState.unstableUntil = now + FARM_UNSTABLE_PAUSE
            end
        end
    end
    farmMoveState.lastPosition = position
    farmMoveState.lastPositionAt = now
    if now < farmMoveState.unstableUntil then
        return false
    end
    if now < farmMoveState.lastMoveAt + FARM_MOVE_INTERVAL + farmMoveState.nextPause then
        return false
    end
    return true
end

local function markFarmMove(now)
    farmMoveState.lastMoveAt = now or os.clock()
    farmMoveState.nextPause = FARM_STEP_PAUSE + math.random() * FARM_STEP_PAUSE_JITTER
end

local function waitForFarmTween(move, character, timeout, generation, safeOrientation, targetCoin)
    local started = os.clock()
    while move and currentTween == move do
        if os.clock() - started > (timeout or 25) then
            return false
        end
        task.wait()
        if generation ~= farmMoveState.generation or flingBusy then
            return false
        end
        if LocalPlayer.Character ~= character then
            return false
        end
        local humanoid = character and character:FindFirstChildOfClass("Humanoid")
        if not humanoid or humanoid.Health <= 0 or not IsAlive(LocalPlayer, roles) then
            farmRoundState.stop()
            return false
        end
        if Options.AutoFarm ~= nil and not Options.AutoFarm:GetValue() then
            return false
        end
        if not farmRoundState.allows(character, humanoid, character:FindFirstChild("HumanoidRootPart")) then
            farmRoundState.stop()
            return false
        end
        if TrackCoinBag() then
            return false
        end
        if safeOrientation then
            if not isSafeFarmMode() or not targetCoin or not targetCoin.Parent
                or targetCoin:GetAttribute("Collected") == true then
                return false
            end
            local root = character:FindFirstChild("HumanoidRootPart")
            local coinPosition = getCoinPosition(targetCoin)
            if not root or not coinPosition
                or not safeCoinPosition(coinPosition, root.Position, getSafeMurdererPosition()) then
                return false
            end
        end
    end
    return move ~= nil and move.PlaybackState == Enum.PlaybackState.Completed
end

local function cancelFarmTween(move)
    if move and currentTween == move then
        pcall(function() move:Cancel() end)
        currentTween = nil
    end
end

local function safeFarmTravel(destination, humanoidRootPart, moveSpeed, safeOrientation, targetCoin)
    local character = LocalPlayer.Character
    local generation = farmMoveState.generation
    if not character or not humanoidRootPart or not humanoidRootPart.Parent then
        return false
    end
    if not isFiniteVector3(destination) or not isFiniteVector3(humanoidRootPart.Position) then
        return false
    end
    local startPosition = humanoidRootPart.Position
    local totalDistance = (destination - startPosition).Magnitude
    local hops = math.max(1, math.ceil(totalDistance / FARM_HOP_DISTANCE))
    for hop = 1, hops do
        if LocalPlayer.Character ~= character or generation ~= farmMoveState.generation or flingBusy then
            return false
        end
        humanoidRootPart = character and character:FindFirstChild("HumanoidRootPart")
        if not humanoidRootPart or not humanoidRootPart.Parent then
            return false
        end
        local humanoid = character:FindFirstChildOfClass("Humanoid")
        if not humanoid or humanoid.Health <= 0 or not IsAlive(LocalPlayer, roles) then
            farmRoundState.stop()
            return false
        end
        if Options.AutoFarm ~= nil and not Options.AutoFarm:GetValue() then
            return false
        end
        if (safeOrientation and not isSafeFarmMode())
            or not farmRoundState.allows(character, humanoid, humanoidRootPart) then
            farmRoundState.stop()
            return false
        end
        if TrackCoinBag() then
            return false
        end
        if safeOrientation then
            local murdererPosition = getSafeMurdererPosition()
            local coinPosition = targetCoin and getCoinPosition(targetCoin)
            if murdererPosition and coinPosition
                and not safeCoinPosition(coinPosition, humanoidRootPart.Position, murdererPosition) then
                return false
            end
            if safeFarmState.active then
                applySafeFarm(character, humanoid, humanoidRootPart)
                if generation ~= farmMoveState.generation then return false end
            end
        end
        local alpha = hop / hops
        local hopPosition = startPosition:Lerp(destination, alpha)
        if not isFiniteVector3(hopPosition) then
            return false
        end
        local hopFrame = CFrame.new(hopPosition)
        if safeOrientation then
            hopFrame = hopFrame * CFrame.Angles(-math.pi / 2, 0, 0)
        end
        local jitter = 0.86 + math.random() * 0.14
        local hopSpeed = math.max(12, moveSpeed * jitter)
        local fromY, startedAt = humanoidRootPart.Position.Y, os.clock()
        local duration = math.clamp((humanoidRootPart.Position - hopPosition).Magnitude / hopSpeed, 0.15, 5)
        local move = tween_teleport(hopFrame, hopSpeed, false, false)
        if not move then
            return false
        end
        local travel
        if safeOrientation and safeFarmState.active and safeFarmState.root == humanoidRootPart then
            travel = { move = move, fromY = fromY, toY = hopPosition.Y, startedAt = startedAt, duration = duration }
            safeFarmState.holdY = fromY
            safeFarmState.travel = travel
        end
        local finished = waitForFarmTween(move, character, 25, generation, safeOrientation, targetCoin)
        if travel and safeFarmState.travel == travel then
            safeFarmState.holdY = finished and hopPosition.Y or safeFarmHeight(os.clock())
            safeFarmState.travel = nil
        end
        if not finished then
            cancelFarmTween(move)
            return false
        end
        local currentRoot = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
        if not currentRoot or (currentRoot.Position - hopPosition).Magnitude > 10 then
            return false
        end
        if hop < hops then
            task.wait(FARM_HOP_PAUSE)
        end
    end
    return true
end

local function teleportToCoin(targetCoin, humanoidRootPart)
    if not targetCoin or not targetCoin.Parent then
        return false
    end
    local targetPosition = getCoinPosition(targetCoin)
    if not targetPosition then
        local visual = targetCoin:FindFirstChild("CoinVisual")
        targetPosition = visual and visual.Position
    end
    if not targetPosition then
        return false
    end

    if isSafeFarmMode() then
        if not TrackCoinBag() and CoinAttribute(targetCoin, true) then
            local coinPosition = getCoinPosition(targetCoin) or targetPosition
            resetSafeTouchState()
            local destination = Vector3.new(
                coinPosition.X,
                coinPosition.Y - SAFE_FARM_UNDER_OFFSET,
                coinPosition.Z
            )
            return safeFarmTravel(destination, humanoidRootPart, SAFE_FARM_MOVE_SPEED, true, targetCoin)
        end
        return false
    end

    if not TrackCoinBag() and CoinAttribute(targetCoin, true) then
        local destination = Vector3.new(
            targetPosition.X,
            targetPosition.Y + 1.5,
            targetPosition.Z
        )
        return safeFarmTravel(destination, humanoidRootPart, FARM_MOVE_SPEED, false, targetCoin)
    end
    return false
end

local function AutoFarm()
    pcall(function()
        if flingBusy then
            return
        end
        local character = LocalPlayer.Character
        local humanoid = character and character:FindFirstChildOfClass("Humanoid")
        local humanoidRootPart = character and character:FindFirstChild("HumanoidRootPart")
        if not character or not humanoidRootPart or not humanoid or humanoid.Health <= 0
            or not IsAlive(LocalPlayer, roles) then
            farmRoundState.stop()
            return
        end
        local safeMode = isSafeFarmMode()
        if not farmRoundState.allows(character, humanoid, humanoidRootPart) then
            farmRoundState.stop()
            return
        end
        if xpFullState.character ~= character then
            clearXpFullState(character)
        end
        if not TrackCoinBag() and (xpFullState.active or xpFullState.completed) then
            clearXpFullState(character)
        end

        if not safeMode and safeFarmState.active then
            restoreSafeFarm()
        end

        if not safeMode and not Murderer and not findMurdererPlayer() and #getCoinParts() == 0 then
            farmRoundState.stop()
            return
        end

        if TrackCoinBag() and Options.AutoEndRound and Options.AutoEndRound:GetValue()
            and findMurdererPlayer() then
            -- The round-end worker owns the XP sequence in every farm mode.
            return
        end

        if safeMode and TrackCoinBag() then
            -- A full bag stays below ground until Auto End takes ownership or the round changes.
            applySafeFarm(character, humanoid, humanoidRootPart)
            return
        end

        if TrackCoinBag() and humanoid and humanoid.Health > 0 and IsAlive(LocalPlayer, roles) and ((not Options.KillAll:GetValue() and not Options.KillM:GetValue() and not Options.AutoShoot:GetValue()) or (Murderer ~= LocalPlayer.Name and Sheriff ~= LocalPlayer.Name)) then
            if Options.Mode:GetValue() == "Nearest + XP Farm" then
                if handleXpBagFull(character, humanoid, humanoidRootPart) then
                    return
                end
            end
            if safeFarmState.active then
                restoreSafeFarm()
            end
            resetCharacter()
            return 
        end 

        if safeMode then
            applySafeFarm(character, humanoid, humanoidRootPart)
        end

        if Options.AutoFarm:GetValue() and IsAlive(LocalPlayer, roles) and humanoidRootPart then 
            if safeMode then
                local now = os.clock()
                local murdererPosition = getSafeMurdererPosition()
                if lastTeleportedCoin and (not lastTeleportedCoin.Parent
                    or lastTeleportedCoin:GetAttribute("Collected") == true) then
                    resetSafeTouchState()
                    lastTeleportedCoin = nil
                end
                if murdererPosition and lastTeleportedCoin and lastTeleportedCoin.Parent then
                    local coinPosition = getCoinPosition(lastTeleportedCoin)
                    if coinPosition and not safeCoinPosition(coinPosition, humanoidRootPart.Position, murdererPosition) then
                        if currentTween then
                            pcall(function() currentTween:Cancel() end)
                            currentTween = nil
                        end
                        resetSafeTouchState()
                        lastTeleportedCoin = nil
                    end
                end
                if lastTeleportedCoin and lastTeleportedCoin.Parent then
                    safeCollectCoin(lastTeleportedCoin, humanoidRootPart, now)
                    if lastTeleportedCoin and lastTeleportedCoin.Parent
                        and (safeCoinCooldowns[lastTeleportedCoin] or 0) > now then
                        if currentTween then
                            pcall(function() currentTween:Cancel() end)
                            currentTween = nil
                        end
                        resetSafeTouchState()
                        lastTeleportedCoin = nil
                    end
                elseif lastTeleportedCoin then
                    lastTeleportedCoin = nil
                end
            end

            local targetCoin
            if safeMode and lastTeleportedCoin then
                targetCoin = lastTeleportedCoin
            elseif safeMode or Options.Mode:GetValue() == "Nearest" or Options.Mode:GetValue() == "Nearest + XP Farm" then
                targetCoin = findCoin(humanoidRootPart, "closest")
            else
                targetCoin = findCoin(humanoidRootPart, "random")
            end

            if targetCoin then
                if not humanoidRootPart then return end 

                if lastTeleportedCoin ~= targetCoin then
                    local now = os.clock()
                    if not farmCanMove(humanoidRootPart, now) then
                        return
                    end
                    BodyVelocity()
                    markFarmMove(now)
                    local generation = farmMoveState.generation
                    local arrived = teleportToCoin(targetCoin, humanoidRootPart)
                    if generation == farmMoveState.generation and LocalPlayer.Character == character then
                        lastTeleportedCoin = arrived and targetCoin or nil
                    end
                end
            end
        end
    end)
end

local function ManageHighlights()
    for _, player in ipairs(Services.Players:GetPlayers()) do
        if player ~= LocalPlayer then
            local character = player.Character
            if character then
                local highlight = character:FindFirstChild("Highlight")
                if not highlight then
                    highlight = Instance.new("Highlight")
                    highlight.Name = "Highlight"
                    highlight.Parent = character
                end
                highlightedPlayers[player] = highlight

                highlight.Enabled = true
                pcall(function() highlight.Adornee = character end)
                highlight.FillTransparency = 0.45
                highlight.OutlineTransparency = 0
                highlight.OutlineColor = Color3.fromRGB(255, 255, 255)
                pcall(function() highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop end)

                if IsAlive(player, roles) then
                    local roleName = roleNameOf(roles and roles[player.Name])
                    if roleName == "Murderer" then
                        highlight.FillColor = Color3.fromRGB(225, 0, 0)
                    elseif roleName == "Sheriff" or roleName == "Hero" then
                        highlight.FillColor = Color3.fromRGB(0, 90, 255)
                    else
                        highlight.FillColor = Color3.fromRGB(76, 215, 134)
                    end
                else
                    highlight.FillColor = Color3.fromRGB(160, 160, 160)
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

local Noclipping
local function NoclipLoop()
    if flingBusy or not Options.AutoFarm:GetValue() then return end
    local character = LocalPlayer.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    local root = character and character:FindFirstChild("HumanoidRootPart")
    if not character or not humanoid or not root or not IsAlive(LocalPlayer, roles) then
        farmRoundState.stop()
        return
    end
    if not farmRoundState.allows(character, humanoid, root) then
        farmRoundState.stop()
        return
    end
    if isSafeFarmMode() then
        if not xpFullState.active then applySafeFarm(character, humanoid, root) end
    else
        applyFarmNoclip(character)
    end
end

local AutoFarmModule = Tabs.Main:Module({
    Title = "Auto Farm",
    Description = "Automatically collects coins and farms XP.",
    Icon = "repeat",
    Flag = "AutoFarm",
    Default = false,
    Callback = function(enabled)
        farmMoveState.generation += 1
        if currentTween then
            currentTween:Cancel()
            currentTween = nil
        end
        if Noclipping then
            Noclipping:Disconnect()
            Noclipping = nil
        end
        restoreSafeFarm()
        DestroyBody()
        restoreFarmCollisions()
        lastTeleportedCoin = nil
        clearXpFullState(LocalPlayer.Character)
        farmMoveState.character = nil
        if not enabled then return end
        local connection = RunService.Stepped:Connect(NoclipLoop)
        Noclipping = connection
        task.spawn(function()
            while Noclipping == connection and Options.AutoFarm:GetValue() do
                task.wait()
                if Noclipping ~= connection or not Options.AutoFarm:GetValue() then
                    break
                end
                AutoFarm()
            end
        end)
    end,
})

AutoFarmModule:Dropdown({
    Title = "Farm Mode",
    Flag = "Mode",
    Values = { "Nearest + XP Farm", "Nearest", "Randomize", "Safe Mode" },
    Multi = false,
    Default = "Nearest",
    Callback = function(Value)
        farmMoveState.generation += 1
        if currentTween then
            currentTween:Cancel()
            currentTween = nil
        end
        restoreSafeFarm()
        lastTeleportedCoin = nil
        clearXpFullState(LocalPlayer.Character)
        resetSafeTouchState()
        table.clear(safeCoinCooldowns)
        DestroyBody()
        if Value == "Safe Mode" and typeof(fireTouchInterest) ~= "function" then
            OasisUI:Notify({
                Title = "Safe Mode",
                Content = "Collecting coins from below requires firetouchinterest.",
                Type = "Warning",
                Duration = 6,
            })
        end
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
                            local _distance = (MurdererHumanoid.Position - findGunDrop().Position).magnitude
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
local FLING_MAX_DY = 140
local SHERIFF_ROLES = { Sheriff = true, Hero = true }
local MURDERER_ROLES = { Murderer = true }
local flingLastAt = setmetatable({}, { __mode = "k" })
local flingRuntime = {
    pendingState = nil,
    resetFrames = 2,
    duration = 8,
    iterations = 200,
    references = setmetatable({}, { __mode = "k" }),
}

function flingRuntime.isMurderer(player)
    if not player then return false end
    if Murderer == player.Name then return true end
    local role = type(roles) == "table" and roles[player.Name]
    if roleNameOf(role) == "Murderer" then return true end
    return playerHasTool(player, "Knife")
end

local function badVector(v)
    return v.X ~= v.X or v.Y ~= v.Y or v.Z ~= v.Z
        or math.abs(v.X) == math.huge or math.abs(v.Y) == math.huge or math.abs(v.Z) == math.huge
end

function flingRuntime.writeReference(part, key, value)
    local wrote = false
    if typeof(setHiddenProperty) == "function" then
        local ok, result = pcall(setHiddenProperty, part, key, value)
        wrote = ok and result ~= false
    end
    local tracked = flingRuntime.references[part]
    if wrote and value ~= nil then
        tracked = tracked or {}
        tracked[key] = true
        flingRuntime.references[part] = tracked
    end
    local matched, readable = wrote, false
    if typeof(getHiddenProperty) == "function" then
        local read, current = pcall(getHiddenProperty, part, key)
        if read then
            matched, readable = current == value, true
        end
    end
    if matched and value == nil and tracked then
        tracked[key] = nil
        if next(tracked) == nil then flingRuntime.references[part] = nil end
    end
    return matched, readable
end

local function releaseFlingPart(part)
    if not part then return true end
    if typeof(setHiddenProperty) ~= "function" and typeof(getHiddenProperty) ~= "function" then
        return flingRuntime.references[part] == nil
    end
    -- One failed clear must never prevent the other reference from clearing.
    local tracked = flingRuntime.references[part] or {}
    local ownedPart, ownedRef = tracked.PhysicsRepRootPart, tracked.PhysicsRepRootRef
    local releasedPart = flingRuntime.writeReference(part, "PhysicsRepRootPart", nil)
    local releasedRef = flingRuntime.writeReference(part, "PhysicsRepRootRef", nil)
    -- This driver never owns those handles; readable engine defaults must not block cleanup.
    return (releasedPart or not ownedPart) and (releasedRef or not ownedRef)
end

local function canFling(player, allowDead)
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
    if not (myPart and myPart.Parent
        and targetHumanoid and targetHumanoid.Health > 0 and targetPart and targetPart.Parent) then
        return false
    end
    if not allowDead and not (myHumanoid and myHumanoid.Health > 0) then
        return false
    end
    if not allowDead and (targetPart.AssemblyLinearVelocity.Magnitude > 340
        or targetPart.Position.Y < VOID_Y + 150
        or math.abs(targetPart.Position.Y - myPart.Position.Y) > FLING_MAX_DY) then
        return false
    end
    return true
end

local function captureFlingState(player)
    local character = LocalPlayer.Character
    local root = character and character:FindFirstChild("HumanoidRootPart")
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    local targetCharacter = player.Character
    local targetRoot = targetCharacter and targetCharacter:FindFirstChild("HumanoidRootPart")
    local targetHumanoid = targetCharacter and targetCharacter:FindFirstChildOfClass("Humanoid")
    if not (root and root.Parent and targetRoot and targetRoot.Parent and targetHumanoid) then
        return nil
    end
    local state = {
        character = character,
        root = root,
        home = root.CFrame,
        humanoid = humanoid,
        platformStand = humanoid and humanoid.PlatformStand,
        autoRotate = humanoid and humanoid.AutoRotate,
        sit = humanoid and humanoid.Sit,
        targetCharacter = targetCharacter,
        targetRoot = targetRoot,
        targetHumanoid = targetHumanoid,
        targetPosition = nil,
        targetVelocity = nil,
        sampledAt = nil,
        parts = {},
        collisions = {},
        contacted = false,
        inside = flingRuntime.isMurderer(player),
        partProperties = {},
        humanoidProperties = {},
        humanoidStates = {},
        workspaceProperties = {},
        cameraProperties = {},
        movers = {},
        wasAlive = IsAlive(LocalPlayer, roles),
        returnHome = true,
    }
    local function saveProperties(object, names, destination)
        if not object then return end
        for _, name in ipairs(names) do
            local ok, value = pcall(function() return object[name] end)
            if ok and value ~= nil then destination[name] = value end
        end
    end
    saveProperties(humanoid, { "WalkSpeed", "JumpPower", "JumpHeight", "HipHeight", "UseJumpPower" }, state.humanoidProperties)
    for _, name in ipairs({ "Seated", "FallingDown", "Ragdoll", "GettingUp", "Running", "Physics" }) do
        local enum = Enum.HumanoidStateType[name]
        if enum and humanoid then
            local ok, enabled = pcall(function() return humanoid:GetStateEnabled(enum) end)
            if ok then state.humanoidStates[enum] = enabled end
        end
    end
    saveProperties(workspace, { "Gravity", "FallenPartsDestroyHeight" }, state.workspaceProperties)
    state.camera = workspace.CurrentCamera
    saveProperties(state.camera, { "CameraSubject", "CameraType", "CFrame", "Focus" }, state.cameraProperties)
    local contactParts = {
        HumanoidRootPart = true, Torso = true, UpperTorso = true, LowerTorso = true, Head = true,
    }
    for _, owner in ipairs({ character, targetCharacter }) do
        for _, part in ipairs(owner:GetDescendants()) do
            if part:IsA("BasePart") then
                if owner == character then
                    table.insert(state.parts, part)
                    local properties = {}
                    saveProperties(part, { "CanCollide", "CollisionGroup", "Massless", "CanTouch", "Anchored" }, properties)
                    state.partProperties[part] = properties
                end
                if contactParts[part.Name] then
                    state.collisions[part] = { canCollide = part.CanCollide, group = part.CollisionGroup }
                end
            end
        end
    end
    return state
end

function flingRuntime.ownsState(state)
    return LocalPlayer.Character == state.character and state.character.Parent
        and state.character:FindFirstChild("HumanoidRootPart") == state.root and state.root.Parent
end

function flingRuntime.writeProperty(object, key, value)
    local ok, matched = pcall(function()
        object[key] = value
        local actual = object[key]
        return actual == value or (type(value) == "number" and value ~= value and actual ~= actual)
    end)
    return ok and matched
end

function flingRuntime.zeroMotion(state)
    local settled = true
    for _, part in ipairs(state.parts) do
        if part.Parent then
            local linear = flingRuntime.writeProperty(part, "AssemblyLinearVelocity", Vector3.zero)
            local angular = flingRuntime.writeProperty(part, "AssemblyAngularVelocity", Vector3.zero)
            settled = linear and angular and settled
            if typeof(part.Velocity) == "Vector3" then
                settled = flingRuntime.writeProperty(part, "Velocity", Vector3.zero) and settled
            end
        end
    end
    return settled
end

local function settleFlingState(state)
    -- Keep this snapshot tied to the original root across death and respawn.
    if not flingRuntime.ownsState(state) then return false end
    local settled = flingRuntime.zeroMotion(state)
    if state.wasAlive and not IsAlive(LocalPlayer, roles) then state.returnHome = false end
    if state.returnHome == false then return settled end
    local moved, atHome = pcall(function()
        state.root.CFrame = state.home
        return (state.root.Position - state.home.Position).Magnitude < 0.05
    end)
    return settled and moved and atHome
end

function flingRuntime.restoreProperties(state)
    local restored = true
    for part, saved in pairs(state.collisions) do
        if part.Parent then
            local collision = flingRuntime.writeProperty(part, "CanCollide", saved.canCollide)
            local group = flingRuntime.writeProperty(part, "CollisionGroup", saved.group)
            restored = collision and group and restored
        end
    end
    for part, properties in pairs(state.partProperties) do
        if part.Parent then
            for property, value in pairs(properties) do
                restored = flingRuntime.writeProperty(part, property, value) and restored
            end
        end
    end
    local humanoid = state.humanoid
    if humanoid and humanoid.Parent then
        for enum, enabled in pairs(state.humanoidStates) do
            local ok = pcall(function() humanoid:SetStateEnabled(enum, enabled) end)
            restored = ok and restored
        end
        for property, value in pairs(state.humanoidProperties) do
            restored = flingRuntime.writeProperty(humanoid, property, value) and restored
        end
        local platform = flingRuntime.writeProperty(humanoid, "PlatformStand", state.platformStand)
        local rotate = flingRuntime.writeProperty(humanoid, "AutoRotate", state.autoRotate)
        local sit = flingRuntime.writeProperty(humanoid, "Sit", state.sit)
        restored = platform and rotate and sit and restored
        if humanoid.Health > 0 and not state.platformStand and not state.sit then
            pcall(function() humanoid:ChangeState(Enum.HumanoidStateType.GettingUp) end)
            pcall(function() humanoid:ChangeState(Enum.HumanoidStateType.Running) end)
        end
    end
    return restored
end

function flingRuntime.stopDriver(state)
    local stopped = true
    for index = #state.movers, 1, -1 do
        local mover = state.movers[index]
        local ok = pcall(function() mover:Destroy() end)
        if ok and not mover.Parent then
            table.remove(state.movers, index)
        else
            stopped = false
        end
    end
    return stopped
end

function flingRuntime.restoreEnvironment(state)
    local restored = true
    for property, value in pairs(state.workspaceProperties) do
        restored = flingRuntime.writeProperty(workspace, property, value) and restored
    end
    local camera = state.camera
    if camera and workspace.CurrentCamera == camera then
        for property, value in pairs(state.cameraProperties) do
            if property == "CameraSubject" and typeof(value) == "Instance" and not value.Parent then
                local character = LocalPlayer.Character
                value = character and character:FindFirstChildOfClass("Humanoid")
            end
            if value ~= nil then restored = flingRuntime.writeProperty(camera, property, value) and restored end
        end
    end
    return restored
end

local function cleanupFlingState(state)
    if not state then return true end
    local stopped = flingRuntime.stopDriver(state)
    local environment = flingRuntime.restoreEnvironment(state)
    -- Retry both clears and return home for only a few frames, then hand movement back.
    for _ = 1, 3 do
        releaseFlingPart(state.root)
        if not flingRuntime.ownsState(state) then break end
        settleFlingState(state)
        local waited = pcall(function() RunService.Heartbeat:Wait() end)
        if not waited then break end
    end
    local released = releaseFlingPart(state.root)
    local settled = not flingRuntime.ownsState(state) or settleFlingState(state)
    local restored = flingRuntime.restoreProperties(state)
    return stopped and environment and (released or not state.root.Parent) and settled and restored
end

-- Contact and BodyThrust adapted from LemresyFlinger by Lemresy.
-- https://github.com/lemresy/LemresyFlinger/blob/main/Main.lua
function flingRuntime.runLemresy(player, allowDead, state, deadline)
    local root, humanoid = state.root, state.humanoid
    local targetRoot, targetHumanoid = state.targetRoot, state.targetHumanoid
    local stopAt = math.min(os.clock() + flingRuntime.duration, deadline or math.huge)
    local function valid()
        if state.wasAlive and not IsAlive(LocalPlayer, roles) then
            state.returnHome = false
            return false
        end
        return os.clock() < stopAt and flingRuntime.ownsState(state) and not root.Anchored
            and player.Character == state.targetCharacter and targetRoot.Parent ~= nil
            and state.targetCharacter:FindFirstChild("HumanoidRootPart") == targetRoot
            and not targetRoot.Anchored and (allowDead or (humanoid and humanoid.Health > 0))
            and not badVector(root.Position) and not badVector(targetRoot.Position)
            and not badVector(targetRoot.AssemblyLinearVelocity)
    end
    if not valid() or targetHumanoid.Health <= 0 or targetHumanoid.Sit then return false end
    -- A retry starts with the previous assembly released and stationary.
    if not releaseFlingPart(root) or not settleFlingState(state) then return false end
    for _ = 1, flingRuntime.resetFrames do
        RunService.Heartbeat:Wait()
        if not valid() or targetHumanoid.Health <= 0 then return false end
        if not settleFlingState(state) then return false end
    end
    local torso = state.character:FindFirstChild("Torso") or state.character:FindFirstChild("UpperTorso") or root
    local thrust = Instance.new("BodyThrust")
    state.movers[#state.movers + 1] = thrust
    thrust.Name = "DuskLemresyThrust"
    thrust.Force = Vector3.new(12500, 0, 12500)
    thrust.Location = Vector3.new(-10, 5, 10)
    thrust.Parent = torso
    if state.camera and workspace.CurrentCamera == state.camera then
        state.camera.CameraSubject = targetHumanoid
    end
    local head = state.targetCharacter:FindFirstChild("Head") or targetRoot
    local function angularSpeed()
        local velocity = head.AssemblyAngularVelocity or head.RotVelocity
        return velocity and not badVector(velocity) and velocity.Magnitude or 0
    end
    local initialSpin = angularSpeed()
    local movel = 0.1
    state.targetVelocity = targetRoot.AssemblyLinearVelocity
    state.targetPosition, state.sampledAt = targetRoot.Position, os.clock()
    for _ = 1, flingRuntime.iterations do
        if not valid() then return false end
        if targetHumanoid.Health <= 0 then return state.contacted end
        local now = os.clock()
        if state.contacted then
            local velocity = targetRoot.AssemblyLinearVelocity
            local displacement = targetRoot.Position - state.targetPosition
            local elapsed = math.max(now - state.sampledAt, 1 / 240)
            local unexpectedVelocity = displacement * (1 / elapsed) - state.targetVelocity
            local spin = angularSpeed()
            if (spin >= 40 and (initialSpin < 40 or spin - initialSpin >= 40))
                or (velocity.Magnitude > 250 and (velocity - state.targetVelocity).Magnitude > 25)
                or (displacement.Magnitude > 25 and unexpectedVelocity.Magnitude > 250) then
                return true
            end
        end
        if targetHumanoid.Sit or root.Position.Y <= (workspace.FallenPartsDestroyHeight or VOID_Y) + 200 then
            return false
        end
        for _, part in ipairs(state.parts) do
            if part.Parent then part.CanCollide = false end
        end
        -- Actual contact needs collidable core parts on both assemblies.
        for part in pairs(state.collisions) do
            if part.Parent then
                part.CanCollide = true
                part.CollisionGroup = "Default"
            end
        end
        if humanoid and humanoid.Health > 0 then
            humanoid.Sit = false
            humanoid.AutoRotate = false
            humanoid.PlatformStand = true
            humanoid:ChangeState(Enum.HumanoidStateType.Physics)
        end
        local destination = targetRoot.Position
        if not state.contacted then
            root.CFrame = CFrame.new(destination) * (state.inside and CFrame.Angles(-math.pi / 2, 0, 0) or targetRoot.CFrame.Rotation)
        else
            -- Translate only, retaining the rotation produced by BodyThrust.
            root.CFrame = root.CFrame + (destination - root.Position)
        end
        -- Hidden touch-fling velocity pulse: slam through the target, then pin the local character
        -- back to contact so the target is launched instead of the user flying themselves.
        local contactVelocity = root.AssemblyLinearVelocity
        if typeof(contactVelocity) ~= "Vector3" then contactVelocity = root.Velocity end
        if typeof(contactVelocity) == "Vector3" and not badVector(contactVelocity) then
            local contactFrame = root.CFrame
            local function setRootVelocity(value)
                pcall(function() root.AssemblyLinearVelocity = value end)
                pcall(function()
                    if typeof(root.Velocity) == "Vector3" then root.Velocity = value end
                end)
            end
            local approach = targetRoot.Position - state.home.Position
            local direction = Vector3.new(approach.X, 0, approach.Z)
            if direction.Magnitude < 0.01 then
                direction = Vector3.new(1, 0, 0)
            else
                direction = direction.Unit
            end
            -- Start two studs behind the target and launch through it at touch-fling speed.
            pcall(function()
                root.CFrame = CFrame.new(targetRoot.Position - direction * 2) * contactFrame.Rotation
            end)
            setRootVelocity(Vector3.new(direction.X * 10000, 10000, direction.Z * 10000))
            pcall(function() RunService.RenderStepped:Wait() end)
            if flingRuntime.ownsState(state) then
                setRootVelocity(contactVelocity)
                pcall(function() root.CFrame = contactFrame end)
                pcall(function() RunService.Stepped:Wait() end)
            end
            if flingRuntime.ownsState(state) and humanoid and humanoid.Health > 0 then
                setRootVelocity(contactVelocity + Vector3.new(0, movel, 0))
                pcall(function() root.CFrame = contactFrame end)
            end
            movel = -movel
        end
        state.targetPosition, state.sampledAt = targetRoot.Position, now
        state.contacted = true
        RunService.Heartbeat:Wait()
    end
    return false
end

local function runFling(player, allowDead, state, deadline)
    return flingRuntime.runLemresy(player, allowDead, state, deadline)
end

flingTarget = function(player, allowDead, deadline)
    if flingBusy then return false end
    flingBusy = true
    local state
    local ok, result = pcall(function()
        if deadline ~= nil and (type(deadline) ~= "number" or deadline ~= deadline
            or math.abs(deadline) == math.huge or os.clock() >= deadline) then
            return false
        end
        if flingRuntime.pendingState then
            if not cleanupFlingState(flingRuntime.pendingState) then return false end
            flingRuntime.pendingState = nil
            if deadline and os.clock() >= deadline then return false end
        end
        if not canFling(player, allowDead) then return false end
        farmMoveState.generation += 1
        if currentTween then
            currentTween:Cancel()
            currentTween = nil
        end
        restoreSafeFarm()
        restoreFarmCollisions()
        lastTeleportedCoin = nil
        DestroyBody()
        state = captureFlingState(player)
        if not state then return false end
        flingRuntime.pendingState = state
        return runFling(player, allowDead, state, deadline)
    end)
    local cleanupOk, cleaned = pcall(cleanupFlingState, state)
    cleaned = cleanupOk and cleaned == true
    if not cleanupOk and state then
        pcall(flingRuntime.stopDriver, state)
        pcall(flingRuntime.restoreEnvironment, state)
        pcall(releaseFlingPart, state.root)
        pcall(settleFlingState, state)
        pcall(flingRuntime.restoreProperties, state)
    end
    if cleaned and state and flingRuntime.pendingState == state then flingRuntime.pendingState = nil end
    if ok and result == true and cleaned then
        flingLastAt[player] = os.clock()
    end
    flingBusy = false
    return ok and result == true and cleaned
end

local function flingRole(roleNames, fallbackName, allowDead)
    local candidates = {}
    local seen = {}
    local function addCandidate(player)
        if not player or player == LocalPlayer or seen[player] then return end
        seen[player] = true
        table.insert(candidates, player)
    end

    local heldTool = roleNames == MURDERER_ROLES and "Knife" or "Gun"
    for _, player in ipairs(Players:GetPlayers()) do
        if playerHasTool(player, heldTool) then
            addCandidate(player)
        end
    end
    for _, player in ipairs(Players:GetPlayers()) do
        local role = roleNameOf(roles and roles[player.Name])
        if role and roleNames[role] then
            addCandidate(player)
        end
    end
    if fallbackName and fallbackName ~= LocalPlayer.Name then
        addCandidate(Players:FindFirstChild(fallbackName))
    end
    for _, player in ipairs(candidates) do
        if flingTarget(player, allowDead) then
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
                local _success, _err = pcall(function()
                    if flingBusy or safeFarmState.active then return end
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
        if flingBusy or safeFarmState.active then return end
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

local autoEndRoundRun = 0

AutoFarmModule:Toggle({
    Title = "Auto End Round",
    Description = "Full bag: fling sheriff, collect gun and shoot blatantly. Fling murderer on death or after 60 seconds.",
    Icon = "skull",
    Flag = "AutoEndRound",
    Default = false,
    Callback = function(enabled)
        autoEndRoundRun += 1
        local run = autoEndRoundRun
        clearXpFullState(LocalPlayer.Character)
        if not enabled then return end
        task.spawn(function()
            while run == autoEndRoundRun and Options.AutoEndRound:GetValue() do
                task.wait(0.25)
                if run ~= autoEndRoundRun or not Options.AutoEndRound:GetValue() then
                    break
                end
                pcall(function()
                    if flingBusy then
                        return
                    end
                    if not TargetModel("Spawns") and not getCoinContainer() then
                        if xpFullState.active or xpFullState.completed then
                            clearXpFullState(LocalPlayer.Character)
                        end
                        return
                    end
                    local murderer = findMurdererPlayer()
                    if not murderer or murderer == LocalPlayer then
                        xpFullState.active = false
                        return
                    end
                    local murdererHumanoid = murderer.Character and murderer.Character:FindFirstChildOfClass("Humanoid")
                    if not murdererHumanoid or murdererHumanoid.Health <= 0 then
                        xpFullState.active = false
                        return
                    end
                    local role = roles and roles[LocalPlayer.Name]
                    local dead = roleDead(role) or LocalPlayer:GetAttribute("Alive") == false
                    local character = LocalPlayer.Character
                    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
                    local root = character and character:FindFirstChild("HumanoidRootPart")
                    if not dead then
                        dead = humanoid == nil or humanoid.Health <= 0 or not IsAlive(LocalPlayer, roles)
                    end
                    if dead then
                        clearXpFullState(character)
                        flingRole(MURDERER_ROLES, murderer.Name, true)
                    elseif TrackCoinBag() or xpFullState.active then
                        handleXpBagFull(character, humanoid, root)
                    elseif xpFullState.completed then
                        clearXpFullState(character)
                    end
                end)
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
                    if flingBusy or safeFarmState.active then return end
                    for _, child in ipairs(workspace:GetChildren()) do
                        if child.Name == "ThrowingKnife" then
                            local bladePosition = child:FindFirstChild("BladePosition")
                            local character = LocalPlayer.Character
                            local root = character and character:FindFirstChild("HumanoidRootPart")
                            if bladePosition and root then
                                local distance = (bladePosition.Position - root.Position).Magnitude

                                if distance <= 15 then                                
                                    local originalPosition = root.Position
                                    local generation = farmMoveState.generation
                                    root.CFrame = CFrame.new(originalPosition.X, originalPosition.Y + 100, originalPosition.Z)

                                    task.wait(.2)

                                    -- A completed fling or respawn invalidates the delayed return too.
                                    if flingBusy or safeFarmState.active or generation ~= farmMoveState.generation
                                        or LocalPlayer.Character ~= character or not root.Parent
                                        or character:FindFirstChild("HumanoidRootPart") ~= root then
                                        return
                                    end
                                    root.CFrame = CFrame.new(originalPosition)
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
                                FARM_LOBBY_SPEED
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
            tween_teleport(spawn.CFrame * CFrame.new(0, 5, 0) , FARM_LOBBY_SPEED) 
            return 
        end
    end,
})

local antiAfkConnection = nil

Tabs.Visual:Module({
    Title = "Anti AFK",
    Description = "Sends a tiny input when Roblox fires Idled so you are not kicked.",
    Icon = "clock",
    Flag = "AntiAFK",
    Default = false,
    Callback = function(enabled)
        if antiAfkConnection then
            pcall(function() antiAfkConnection:Disconnect() end)
            antiAfkConnection = nil
        end
        if not enabled then return end
        pcall(function()
            antiAfkConnection = LocalPlayer.Idled:Connect(function()
                if not Options.AntiAFK:GetValue() then return end
                pcall(function()
                    game:GetService("VirtualUser"):Button2Down(Vector2.new(0, 0), workspace.CurrentCamera.CFrame)
                end)
                task.wait(1)
                pcall(function()
                    game:GetService("VirtualUser"):Button2Up(Vector2.new(0, 0), workspace.CurrentCamera.CFrame)
                end)
            end)
        end)
    end,
})

local autoRejoinConnections = {}
local autoRejoinBusy = false

local AUTO_RELOAD_URL = "https://raw.githubusercontent.com/zxypablo11/Dusk-MM2/main/loader.lua"
local AUTO_RELOAD_FLAGS = {
    "Mode",
    "AutoFarm",
    "AutoGrab",
    "TargetFling",
    "AutoEndRound",
    "DodgeKnife",
    "AntiAFK",
    "AntiFling",
    "SilentAim",
    "KillM",
    "AutoShoot",
    "Chams",
    "GunDropCham",
    "CoinTracker",
    "SkinchangerEnabled",
    "SkinchangerKnife",
    "SkinchangerGun",
    "AutoRejoin",
}

local function clearAutoRejoinConnections()
    for _, connection in ipairs(autoRejoinConnections) do
        pcall(function() connection:Disconnect() end)
    end
    table.clear(autoRejoinConnections)
end

local function getExecutorQueueFunction()
    if type(queue_on_teleport) == "function" then
        return queue_on_teleport
    end
    if type(queueonteleport) == "function" then
        return queueonteleport
    end
    local genv
    local okEnv = pcall(function()
        genv = type(getgenv) == "function" and getgenv() or nil
    end)
    if not okEnv or type(genv) ~= "table" then
        return nil
    end
    local direct = rawget(genv, "queue_on_teleport") or rawget(genv, "queueonteleport")
    if type(direct) == "function" then
        return direct
    end
    for _, libraryName in ipairs({ "syn", "fluxus", "krnl", "solara", "wave", "delta" }) do
        local library = rawget(genv, libraryName)
        if type(library) == "table" and type(library.queue_on_teleport) == "function" then
            return library.queue_on_teleport
        end
    end
    return nil
end

local function luaLiteral(value)
    if type(value) == "boolean" then
        return tostring(value)
    end
    if type(value) == "number" then
        return tostring(value)
    end
    if type(value) == "string" then
        return string.format("%q", value)
    end
    return nil
end

local function buildAutoReloadScript()
    local entries = {}
    for _, flag in ipairs(AUTO_RELOAD_FLAGS) do
        local option = Options[flag]
        if option then
            local ok, value = pcall(function() return option:GetValue() end)
            local literal = ok and luaLiteral(value)
            if literal then
                entries[#entries + 1] = string.format("{ %q, %s }", flag, literal)
            end
        end
    end
    return table.concat({
        'if type(getgenv) == "function" then',
        '    getgenv().DuskMM2Restore = { ' .. table.concat(entries, ", ") .. ' }',
        'end',
        'loadstring(game:HttpGet("' .. AUTO_RELOAD_URL .. '", true))()',
    }, "\n")
end

local function queueAutoReload(script)
    local queue = getExecutorQueueFunction()
    if not queue then
        return false
    end
    local ok = pcall(queue, script or buildAutoReloadScript())
    return ok
end

local kickGuardRun = 0

local function getDisconnectReason()
    if not LocalPlayer.Parent then
        return "player removed"
    end
    local okError, message = pcall(function()
        local gui = game:GetService("GuiService")
        local text = gui:GetUiMessage()
        -- Informational UI messages can also be nonempty.
        if text ~= "" and gui:GetErrorCode() ~= Enum.ConnectionError.OK then
            return text
        end
        return nil
    end)
    if okError and type(message) == "string" and message ~= "" then
        return "error: " .. message
    end
    local okCore, coreGui = pcall(function()
        return game:GetService("CoreGui")
    end)
    if okCore and coreGui then
        local promptGui = coreGui:FindFirstChild("RobloxPromptGui")
        if promptGui then
            for _, descendant in ipairs(promptGui:GetDescendants()) do
                if descendant:IsA("TextLabel") and descendant.Visible then
                    local text = string.lower(descendant.Text or "")
                    if string.find(text, "kicked", 1, true)
                        or string.find(text, "disconnected", 1, true)
                        or string.find(text, "lost connection", 1, true)
                        or string.find(text, "connection lost", 1, true) then
                        return "prompt: " .. tostring(descendant.Text)
                    end
                end
            end
        end
    end
    return nil
end

local function attemptKickRejoin()
    if autoRejoinBusy then
        return
    end
    autoRejoinBusy = true
    task.spawn(function()
        pcall(function()
            OasisUI:Notify({
                Title = "Auto Rejoin",
                Content = "Connection lost, trying to rejoin automatically.",
                Type = "Warning",
                Duration = 5,
            })
        end)
        for attempt = 1, 5 do
            queueAutoReload()
            local ok = pcall(function()
                local jobId = game.JobId
                if jobId and jobId ~= "" then
                    TeleportService:TeleportToPlaceInstance(game.PlaceId, jobId, LocalPlayer)
                else
                    TeleportService:Teleport(game.PlaceId, LocalPlayer)
                end
            end)
            if ok then
                break
            end
            task.wait(0.5)
        end
        task.wait(5)
        autoRejoinBusy = false
    end)
end

local function scheduleRejoin()
    if autoRejoinBusy then return end
    autoRejoinBusy = true
    task.spawn(function()
        task.wait(1)
        queueAutoReload()
        pcall(function()
            local jobId = game.JobId
            if jobId and jobId ~= "" then
                TeleportService:TeleportToPlaceInstance(game.PlaceId, jobId, LocalPlayer)
            else
                TeleportService:Teleport(game.PlaceId, LocalPlayer)
            end
        end)
        task.wait(5)
        autoRejoinBusy = false
    end)
end

Tabs.Visual:Module({
    Title = "Auto Rejoin",
    Description = "Rejoins the same server on teleport failure, disconnect, kick or game close, and re-runs the script afterwards.",
    Icon = "refresh-cw",
    Flag = "AutoRejoin",
    Default = false,
    Callback = function(enabled)
        clearAutoRejoinConnections()
        kickGuardRun += 1
        local run = kickGuardRun
        if not enabled then
            queueAutoReload("")
            return
        end
        local queued = queueAutoReload()
        pcall(function()
            OasisUI:Notify({
                Title = "Auto Rejoin",
                Content = queued
                    and "Script re-executes automatically after the rejoin."
                    or "Executor has no queue_on_teleport; auto re-execute is unavailable.",
                Type = queued and "Success" or "Warning",
                Duration = 5,
            })
        end)
        pcall(function()
            local guiService = game:GetService("GuiService")
            if guiService and guiService.ErrorMessageChanged then
                local connection = guiService.ErrorMessageChanged:Connect(function()
                    if run ~= kickGuardRun or not Options.AutoRejoin:GetValue() then
                        return
                    end
                    if getDisconnectReason() then
                        attemptKickRejoin()
                    end
                end)
                table.insert(autoRejoinConnections, connection)
            end
        end)
        task.spawn(function()
            while run == kickGuardRun and Options.AutoRejoin:GetValue() do
                task.wait(0.5)
                if run ~= kickGuardRun or not Options.AutoRejoin:GetValue() then
                    break
                end
                if getDisconnectReason() then
                    attemptKickRejoin()
                    break
                end
            end
        end)
        pcall(function()
            local connection = TeleportService.TeleportInitFailed:Connect(function(player)
                if player == LocalPlayer then
                    scheduleRejoin()
                end
            end)
            table.insert(autoRejoinConnections, connection)
        end)
        pcall(function()
            local connection = LocalPlayer.OnTeleport:Connect(function(state)
                if state == Enum.TeleportState.Failed then
                    scheduleRejoin()
                end
            end)
            table.insert(autoRejoinConnections, connection)
        end)
        pcall(function()
            local onClose = game.OnClose
            if onClose and onClose.Connect then
                local connection = onClose:Connect(function()
                    scheduleRejoin()
                end)
                table.insert(autoRejoinConnections, connection)
            end
        end)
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
                local _success, _result = pcall(function()
                    local Knife = LocalPlayer.Backpack:FindFirstChild("Knife") or LocalPlayer.Character:FindFirstChild("Knife")
                    local _humanoid = LocalPlayer.Character:FindFirstChild("Humanoid")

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
    local _success, _result = pcall(function()
        local _knife = LocalPlayer.Backpack:FindFirstChild("Knife") or LocalPlayer.Character:FindFirstChild("Knife")
        Equip("Knife")

        for _, player in ipairs(game.Players:GetPlayers()) do
            game:GetService("Players").LocalPlayer.Character.Knife.Events.HandleTouched:FireServer(
                (workspace[player.Name] :: { HumanoidRootPart: BasePart }).HumanoidRootPart
            )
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
    Description = "Redirects your shots directly onto the murderer.",
    Icon = "target",
    Flag = "SilentAim",
    Default = false,
    Callback = function(enabled)
        if not enabled then return end
        task.spawn(function()
            pcall(refreshSilentAimCache)
            local hooked = installSilentAimHook()
            local shootConnection = nil
            local connectedGun = nil

            repeat task.wait()
                local character = LocalPlayer.Character
                local gun = findRoleTool(character, "Gun")
                if not hooked then
                    if connectedGun ~= gun then
                        if shootConnection then
                            pcall(function() shootConnection:Disconnect() end)
                        end
                        shootConnection = nil
                        connectedGun = gun
                    end
                    if gun and not shootConnection then
                        local ok, connection = pcall(function()
                            return gun.Activated:Connect(function()
                                if not Options.SilentAim:GetValue() then return end
                                pcall(function() ShootMurderer() end)
                            end)
                        end)
                        if ok then
                            shootConnection = connection
                        end
                    end
                end
            until not Options.SilentAim:GetValue()
            if shootConnection then
                pcall(function() shootConnection:Disconnect() end)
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
                local _success, _result = pcall(function()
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

WebhookSection:Input({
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

                    local _success, _err = pcall(function()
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
StealthSection:Keybind({
    Title = "Invisible [FE]",
    Description = "Toggles the invisible chair on each key press.",
    Flag = "Invis",
    Default = "Z",
    Mode = "Toggle",
    Callback = function()
        invis_on = not invis_on 
        if invis_on then
            local character = game.Players.LocalPlayer.Character
            local root = character and character:FindFirstChild("HumanoidRootPart")
            if not character or not root then
                invis_on = false
                return
            end
            local savedpos = root.CFrame
            task.wait(0)
            character:MoveTo(Vector3.new(-25, 6000, 100))
            task.wait(0.35)
            local Seat = Instance.new('Seat', game.Workspace)
            Seat.Anchored = false
            Seat.CanCollide = false
            Seat.Name = 'invischair'
            Seat.Transparency = 1
            Seat.Position = Vector3.new(-25.95, 84, 3537.55)
            local Weld = Instance.new("Weld", Seat)
            Weld.Part0 = Seat
            Weld.Part1 = root
            task.wait()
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

local antifling
Tabs.Player:Module({
    Title = "Anti Fling",
    Description = "Stops other players from flinging your character.",
    Icon = "shield-check",
    Flag = "AntiFling",
    Default = false,
    Callback = function(enabled)
        if enabled then
            antifling = RunService.Stepped:Connect(function()
                if flingBusy then return end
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

local coinsEarned = {}
local lastBagCounts = {}

local CollectedCoins = CoinCollected.OnClientEvent:Connect(function(bagName, currentCoins, maxCoins)
    if bagName ~= nil then
        bagState[bagName] = {
            current = tonumber(currentCoins) or 0,
            max = tonumber(maxCoins) or 0,
        }
    end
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

    pcall(function()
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

task.spawn(function()
    while task.wait() do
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


if typeof(hookmetamethod) ~= "function" or typeof(getnamecallmethod) ~= "function" then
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
        pcall(function()
            syncRoles()
            resolveMurdererAndSheriff()
        end)
    end
end)()

-- BEGIN SKINCHANGER
-- Client-only visual skinchanger. Real inventory, equipped items and trades stay untouched.
do
(function()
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
            local json, decodeError = decodeLZ4(decodeBase64(SKIN_DB_BASE64), 415022)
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

    local function assetIdOf(value: unknown)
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
            local ok, sequence = pcall(function()
                local points: {ColorSequenceKeypoint} = {}
                for index = 2, #value do
                    local point = value[index]
                    table.insert(points, ColorSequenceKeypoint.new(point[1], Color3.new(point[2], point[3], point[4])))
                end
                return ColorSequence.new(points)
            end)
            return ok and sequence or nil
        end
        if kind == "NS" then
            local ok, sequence = pcall(function()
                local points: {NumberSequenceKeypoint} = {}
                for index = 2, #value do
                    local point = value[index]
                    table.insert(points, NumberSequenceKeypoint.new(point[1], point[2], point[3] or 0))
                end
                return NumberSequence.new(points)
            end)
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

    function SkinModel.cloneVisual(source)
        local clone, root
        local ok = pcall(function()
            clone = source:Clone()
            if not clone then return end
            root = clone:IsA("BasePart") and clone
                or clone:FindFirstChild("Handle") or clone:FindFirstChildWhichIsA("BasePart", true)
            if not root or not root:IsA("BasePart") then root = nil; return end
            local objects = clone:GetDescendants()
            if #objects > 1500 then root = nil; return end
            for _, object in ipairs(objects) do
                if object:IsA("LuaSourceContainer") or object:IsA("RemoteEvent") or object:IsA("RemoteFunction")
                    or object:IsA("BindableEvent") or object:IsA("BindableFunction")
                    or object:IsA("JointInstance") or object:IsA("WeldConstraint") or object:IsA("RigidConstraint")
                    or object:IsA("BodyMover") or object:IsA("Constraint") or object:IsA("Humanoid") then
                    object:Destroy()
                end
            end
            local parts = { root }
            for _, object in ipairs(objects) do
                if object ~= root and object.Parent and object:IsA("BasePart") then parts[#parts + 1] = object end
            end
            for _, part in ipairs(parts) do
                part.Anchored = false
                part.CanCollide, part.CanTouch, part.CanQuery, part.Massless = false, false, false, true
                if part ~= root then
                    local offset = root.CFrame:ToObjectSpace(part.CFrame)
                    part.Parent = root
                    local weld = Instance.new("Weld")
                    weld.Part0, weld.Part1, weld.C0, weld.Parent = root, part, offset, part
                end
            end
            if clone ~= root then
                root.Parent = nil
                clone:Destroy()
            end
        end)
        if not ok or not root then
            if clone then pcall(function() clone:Destroy() end) end
            if root then pcall(function() root:Destroy() end) end
            return nil
        end
        return root
    end

    function SkinModel.build(entry, data)
        if typeof(data) == "Instance" then return SkinModel.cloneVisual(data) end
        if type(data) ~= "table" then return nil end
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

    local function skinImageContent(value: unknown)
        if type(value) == "number" then
            if value ~= value or value <= 0 or value == math.huge then return "" end
            return "rbxassetid://" .. string.format("%.0f", value)
        end
        if type(value) ~= "string" then return "" end
        value = value:match("^%s*(.-)%s*$")
        if value:match("^%d+$") then
            return tonumber(value) > 0 and ("rbxassetid://" .. value) or ""
        end
        if value:match("^rbxassetid://%d+$") or value:match("^rbxthumb://")
            or value:match("^rbxasset://") then
            return value
        end
        local asset = value:match("[?&][Aa]sset[Ii]d=(%d+)") or value:match("[?&]id=(%d+)")
        if asset and value:match("^https?://") then
            return "rbxthumb://type=Asset&id=" .. asset .. "&w=150&h=150"
        end
        return ""
    end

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

    local function skinVisualIndex()
        local index = {}
        if not ReplicatedStorage then return index end
        local pending, cursor = { ReplicatedStorage }, 1
        while cursor <= #pending and cursor <= 6000 do
            local object = pending[cursor]
            cursor += 1
            if object ~= ReplicatedStorage and (object:IsA("Tool") or object:IsA("Model") or object:IsA("BasePart")) then
                local name = object.Name:lower()
                if not index[name] then index[name] = object end
            end
            if #pending < 6000 and not object:IsA("LuaSourceContainer") then
                for _, child in ipairs(object:GetChildren()) do
                    if #pending >= 6000 then break end
                    pending[#pending + 1] = child
                end
            end
        end
        return index
    end

    local function skinLiveModel(meta, key, name, image, index)
        local source
        for _, field in ipairs({ "Model", "WeaponModel", "DisplayModel" }) do
            local value = meta[field]
            if typeof(value) == "Instance" then source = value; break end
            if type(value) == "string" and index[value:lower()] then source = index[value:lower()]; break end
        end
        source = source or index[key:lower()] or index[name:lower()]
        if not source or not (source:IsA("BasePart") or source:IsA("Model") or source:IsA("Tool")) then return nil end
        local root = source:IsA("BasePart") and source
            or source:FindFirstChild("Handle") or source:FindFirstChildWhichIsA("BasePart", true)
        if not root or not root:IsA("BasePart") or source.Archivable == false or root.Archivable == false then return nil end
        local grip
        if source:IsA("Tool") then
            pcall(function() grip = { source.Grip:GetComponents() } end)
        end
        -- Thumbnail and inventory IDs never identify a mesh or model here.
        return { d = source, h = source, g = grip, img = image, ch = meta.Chroma == true }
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
        local visualIndex = skinVisualIndex()
        for key, entry in pairs(skinDatabase) do
            local kind = entry.t == "Knife" and "Knife" or (entry.t == "Gun" and "Gun" or nil)
            if kind and type(entry.nm) == "string" then
                local item = {
                    key = key,
                    kind = kind,
                    name = entry.nm,
                    rarity = entry.r or "Unknown",
                    chroma = entry.ch == true,
                    image = skinImageContent(entry.img),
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
                    local image = skinImageContent(meta.Image)
                    if image == "" then image = skinImageContent(meta.ImageId) end
                    if image == "" then image = skinImageContent(meta.ItemImage) end
                    if image == "" then image = skinImageContent(meta.Icon) end
                    local existing = byKey[key]
                    if not existing and marker and seen[marker] then
                        for _, item in ipairs(catalog) do
                            if item.kind == kind and item.name:lower() == name:lower() then
                                existing = item
                                break
                            end
                        end
                    end
                    if existing then
                        byKey[key] = existing
                        if existing.image == "" then existing.image = image end
                    end
                    if kind and marker and not existing and not seen[marker] then
                        local item = {
                            key = key,
                            kind = kind,
                            name = name,
                            rarity = meta.Rarity or "Unknown",
                            chroma = meta.Chroma == true,
                            image = image,
                            model = skinLiveModel(meta, key, name, image, visualIndex),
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
    local SKIN_SOUND_PROPERTIES = {
        "SoundId", "Volume", "PlaybackSpeed", "RollOffMaxDistance", "RollOffMinDistance",
        "RollOffMode", "Looped", "PlayOnRemove",
    }
    local engine = {
        catalog = {},
        byKey = {},
        selected = {},
        entries = {},
        displays = {},
        displayTokens = { Knife = 0, Gun = 0 },
        selectionTokens = { Knife = 0, Gun = 0 },
        details = {},
        busy = {},
        enabled = false,
        kind = "Knife",
        rarity = "Any",
        query = "",
        suppressPick = false,
        lastPick = nil,
    }

    local function disconnectEntry(entry)
        for _, connection in ipairs(entry.connections) do
            pcall(function()
                connection:Disconnect()
            end)
        end
        if entry.track then
            pcall(function()
                entry.track:Stop(0)
            end)
        end
        if entry.holdAnimation then
            pcall(function()
                entry.holdAnimation:Destroy()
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
                    if saved[4] then
                        object:SetAttribute(property, value)
                    else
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

    local function restoreBackpack(entry)
        if not entry.backpackIcons then
            return
        end
        for icon, saved in pairs(entry.backpackIcons) do
            if icon then
                pcall(function()
                    icon.Image = saved.image
                end)
            end
            if saved.label then
                pcall(function()
                    saved.label.Text = saved.text
                end)
            end
        end
        table.clear(entry.backpackIcons)
    end

    local function getCharacterAnimator()
        local character = LocalPlayer.Character
        local humanoid = character and character:FindFirstChildOfClass("Humanoid")
        return humanoid and humanoid:FindFirstChildOfClass("Animator")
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

    function engine:FilteredCatalog(kind, search)
        local result = {}
        kind = kind or self.kind
        local query = tostring((search == nil and self.query or search) or ""):lower():match("^%s*(.-)%s*$")
        for _, item in ipairs(self.catalog) do
            if kind ~= "All" and item.kind ~= kind then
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
                local haystack = item.name:lower()
                if not haystack:find(query, 1, true) then
                    continue
                end
            end
            result[#result + 1] = item
        end
        return result
    end

    function engine:UpdateStatus()
        if self.gallery then self.gallery:UpdateSelection() end
    end

    function engine:RefreshPick()
        if self.gallery then self.gallery:Refresh() end
        self:UpdateStatus()
    end

    function engine:ClearTool(tool)
        local entry = self.entries[tool]
        if not entry then
            return
        end
        self.entries[tool] = nil
        disconnectEntry(entry)
        self:RestoreOriginalHold(entry, tool)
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

    function engine:ClearDetails()
        local tools = {}
        for tool in pairs(self.details) do
            tools[#tools + 1] = tool
        end
        for _, tool in ipairs(tools) do
            self:ClearDetail(tool)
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
        self:ClearDetails()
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

    function engine:ClearDetail(tool)
        local entry = self.details[tool]
        if not entry then
            return
        end
        self.details[tool] = nil
        restoreBackpack(entry)
        disconnectEntry(entry)
    end

    function engine:ApplyDetail(tool, kind, key, item)
        local existing = self.details[tool]
        if existing and existing.skinKey == key then
            return
        end
        self:ClearDetail(tool)
        if not self.enabled or not item or not item.model then
            return
        end
        local model = item.model
        local img = type(model.img) == "string" and model.img ~= "" and model.img or nil
        local entry = {
            tool = tool, kind = kind, skinKey = key, restore = {},
            connections = {},
            backpackIcons = {},
        }
        self.details[tool] = entry
        if img then
            local rawTexture = tool.TextureId
            local oldTexture = rawTexture or ""
            table.insert(entry.restore, { tool, "TextureId", rawTexture })
            pcall(function()
                tool.TextureId = img
            end)
            local function paintBackpack()
                local playerGui = LocalPlayer:FindFirstChild("PlayerGui")
                local backpackUi = playerGui and playerGui:FindFirstChild("BackpackUI")
                local frame = backpackUi and backpackUi:FindFirstChild("BackpackFrame")
                if not frame then
                    return
                end
                for _, child in ipairs(frame:GetChildren()) do
                    local container = child:FindFirstChild("Container")
                    local icon = container and container:FindFirstChild("ToolIcon")
                    local label = container and container:FindFirstChild("NameLabel")
                    if icon and label and icon.Image == oldTexture
                        and (oldTexture ~= "" or label.Text == tool.Name) then
                        if not entry.backpackIcons[icon] then
                            entry.backpackIcons[icon] = {
                                label = label, image = icon.Image, text = label.Text,
                            }
                        end
                        pcall(function()
                            icon.Image = img
                            label.Text = ""
                        end)
                    end
                end
            end
            paintBackpack()
            task.delay(0.5, function()
                if self.details[tool] == entry then
                    paintBackpack()
                end
            end)
        end
        local attributes = {
            ItemName = item.name,
            Image = img,
            Rarity = item.rarity,
        }
        for _, property in ipairs({ "ItemName", "Image", "Rarity" }) do
            local oldValue = tool:GetAttribute(property)
            local newValue = attributes[property]
            if oldValue ~= nil and newValue ~= nil and oldValue ~= newValue then
                table.insert(entry.restore, { tool, property, oldValue, true })
                pcall(function()
                    tool:SetAttribute(property, newValue)
                end)
            end
        end
    end

    function engine:RefreshDetails()
        local character = LocalPlayer.Character
        local backpack = LocalPlayer:FindFirstChildOfClass("Backpack") or LocalPlayer.Backpack
        for _, kind in ipairs({ "Knife", "Gun" }) do
            local key = self.selected[kind]
            local item = key and self.byKey[key]
            local active = self.enabled and item ~= nil and item.model ~= nil and key or nil
            local wanted = {}
            if active then
                for _, container in ipairs({ character, backpack }) do
                    if container then
                        for _, child in ipairs(container:GetChildren()) do
                            if child:IsA("Tool") and self:toolKind(child) == kind then
                                wanted[child] = true
                                self:ApplyDetail(child, kind, key, item)
                            end
                        end
                    end
                end
            end
            local stale = {}
            for tool, entry in pairs(self.details) do
                if entry.kind == kind and (not wanted[tool] or entry.skinKey ~= key) then
                    stale[#stale + 1] = tool
                end
            end
            for _, tool in ipairs(stale) do
                self:ClearDetail(tool)
            end
        end
    end

    function engine:ApplySounds(entry, tool, item)
        if entry.sounds then
            return
        end
        local specs = {}
        for _, spec in ipairs(item.model.sounds or {}) do
            if type(spec) == "table" and type(spec.n) == "string" then
                specs[spec.n] = spec
            end
        end
        if not next(specs) then
            return
        end
        entry.sounds = {}
        local function apply(object)
            local spec = specs[object.Name]
            if not spec or not object:IsA("Sound") or entry.sounds[object] then
                return
            end
            if entry.visual and object:IsDescendantOf(entry.visual) then
                return
            end
            entry.sounds[object] = true
            local values = {}
            for _, property in ipairs(SKIN_SOUND_PROPERTIES) do
                local encoded = spec.p and spec.p[property]
                if encoded ~= nil then
                    local okDecode, value = pcall(decodeSkinValue, encoded)
                    if okDecode and value ~= nil then
                        values[property] = value
                        table.insert(entry.restore, { object, property, object[property] })
                        pcall(function()
                            object[property] = value
                        end)
                    end
                end
            end
            if values.SoundId then
                entry.connections[#entry.connections + 1] = object:GetPropertyChangedSignal("SoundId"):Connect(function()
                    if self.entries[tool] ~= entry then
                        return
                    end
                    if object.SoundId ~= values.SoundId then
                        for property, value in pairs(values) do
                            pcall(function()
                                object[property] = value
                            end)
                        end
                    end
                end)
            end
        end
        for _, object in ipairs(tool:GetDescendants()) do
            apply(object)
        end
        entry.connections[#entry.connections + 1] = tool.DescendantAdded:Connect(function(object)
            if self.entries[tool] == entry then
                apply(object)
            end
        end)
    end

    function engine:StopOriginalHold(entry, tool, newHoldId)
        local hold = tool:FindFirstChild("CustomHold")
        if not hold or not hold:IsA("Animation") or hold.AnimationId == newHoldId then
            return
        end
        local originalId = hold.AnimationId
        entry.originalHoldId = originalId
        local function stop()
            local animator = getCharacterAnimator()
            if not animator then
                return
            end
            for _, track in ipairs(animator:GetPlayingAnimationTracks()) do
                local animation = track.Animation
                if animation and animation.AnimationId == originalId then
                    pcall(function()
                        track:Stop(0)
                    end)
                end
            end
        end
        stop()
        task.delay(0.05, function()
            if self.entries[tool] == entry then
                stop()
            end
        end)
        task.delay(0.3, function()
            if self.entries[tool] == entry then
                stop()
            end
        end)
    end

    function engine:PlayHold(entry, tool, animationId)
        if type(animationId) ~= "string" or animationId == "" then
            return
        end
        local animator = getCharacterAnimator()
        if not animator then
            return
        end
        local animation = Instance.new("Animation")
        animation.AnimationId = animationId
        local ok, track = pcall(function()
            return animator:LoadAnimation(animation)
        end)
        if not ok or not track then
            return
        end
        entry.holdAnimation = animation
        entry.track = track
        pcall(function()
            track:Play()
        end)
    end

    function engine:RestoreOriginalHold(entry, tool)
        if not entry or not entry.originalHoldId then
            return
        end
        if not tool or tool.Parent ~= LocalPlayer.Character then
            return
        end
        local animator = getCharacterAnimator()
        if not animator then
            return
        end
        local animation = Instance.new("Animation")
        animation.AnimationId = entry.originalHoldId
        local ok, track = pcall(function()
            return animator:LoadAnimation(animation)
        end)
        if ok and track then
            pcall(function()
                track:Play()
            end)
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
            for _, kind in ipairs({ "Knife", "Gun" }) do
                self.selectionTokens[kind] = (self.selectionTokens[kind] or 0) + 1
            end
            self:ClearAll()
        else
            self:ApplyHeld(false)
            self:RefreshDetails()
        end
        self:UpdateStatus()
    end

    function engine:DefaultImage(kind)
        local containers = {}
        if LocalPlayer.Character then containers[#containers + 1] = LocalPlayer.Character end
        local backpack = LocalPlayer:FindFirstChildOfClass("Backpack")
        if backpack then containers[#containers + 1] = backpack end
        for _, container in ipairs(containers) do
            for _, tool in ipairs(container:GetChildren()) do
                if self:toolKind(tool) == kind then
                    local detail = self.details[tool]
                    if detail then
                        for _, saved in ipairs(detail.restore) do
                            if saved[1] == tool and saved[2] == "TextureId" and not saved[4] then
                                local image = skinImageContent(saved[3])
                                if image ~= "" then return image end
                            end
                        end
                        for _, saved in ipairs(detail.restore) do
                            if saved[1] == tool and saved[2] == "Image" and saved[4] then
                                local image = skinImageContent(saved[3])
                                if image ~= "" then return image end
                            end
                        end
                    else
                        local image = skinImageContent(tool.TextureId)
                        if image == "" then image = skinImageContent(tool:GetAttribute("Image")) end
                        if image ~= "" then return image end
                    end
                end
            end
        end
        return ""
    end

    function engine:ClearKind(kind)
        if kind ~= "Knife" and kind ~= "Gun" then return end
        self.selected[kind] = nil
        self.selectionTokens[kind] = (self.selectionTokens[kind] or 0) + 1
        local previous = self.lastPick and self.byKey[self.lastPick]
        if previous and previous.kind == kind then self.lastPick = nil end
        self:ClearDisplay(kind)
        local tools, details = {}, {}
        for tool, entry in pairs(self.entries) do
            if entry.kind == kind then tools[#tools + 1] = tool end
        end
        for tool, entry in pairs(self.details) do
            if entry.kind == kind then details[#details + 1] = tool end
        end
        for _, tool in ipairs(tools) do self:ClearTool(tool) end
        for _, tool in ipairs(details) do self:ClearDetail(tool) end
        self:UpdateStatus()
    end

    function engine:ClearSelection()
        self:ClearKind("Knife")
        self:ClearKind("Gun")
        self.lastPick = nil
        self:Notify("Visual skins restored to default.")
    end

    function engine:Select(key)
        if self.suppressPick or type(key) ~= "string" then
            return
        end
        local item = self.byKey[key]
        if not item or (item.source == "live" and not item.model) then
            return
        end
        key = item.key
        local kind = item.kind
        local previous = self.selected[kind]
        if previous ~= key then
            self.selectionTokens[kind] = (self.selectionTokens[kind] or 0) + 1
        end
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
        self:RefreshDetails()
        self:UpdateStatus()
    end

    function engine:Rescan(silent)
        local catalog, byKey = buildCatalog(readLiveWeapons())
        self.catalog, self.byKey = catalog, byKey
        for _, kind in ipairs({ "Knife", "Gun" }) do
            local key = self.selected[kind]
            if key and (not byKey[key] or not byKey[key].model) then
                self:ClearKind(kind)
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
        self:RefreshDetails()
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
        local selectionToken = self.selectionTokens[kind] or 0
        local pending = self.busy[tool]
        if pending and pending.skinKey == key and pending.token == selectionToken then
            return
        end
        local requestToken = { skinKey = key, token = selectionToken }
        self.busy[tool] = requestToken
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
                if self.busy[tool] == requestToken then
                    self.busy[tool] = nil
                end
            end
            if not handle or not handle:IsA("BasePart") then
                clearBusy()
                self:UpdateStatus()
                return
            end
            if not self.enabled or self.selected[kind] ~= key or self.selectionTokens[kind] ~= selectionToken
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
            if not self.enabled or self.selected[kind] ~= key or self.selectionTokens[kind] ~= selectionToken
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
            self:ApplySounds(entry, tool, item)
            if item.model.hold then
                self:StopOriginalHold(entry, tool, item.model.hold)
                self:PlayHold(entry, tool, item.model.hold)
            end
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
            if not tool:IsA("Tool") then
                return
            end
            task.defer(function()
                if activeCharacter == character and tool.Parent == character then
                    if self.enabled then
                        self:ApplyTool(tool)
                        self:RefreshDetails()
                    end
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
                task.defer(function()
                    if activeCharacter == character then
                        self:RefreshDetails()
                    end
                end)
                return
            end
            local kind = displayKindOf(child)
            if kind then
                scheduleDisplay(kind)
            end
        end)
        local backpack = LocalPlayer:FindFirstChildOfClass("Backpack") or LocalPlayer.Backpack
        if backpack then
            characterConnections[#characterConnections + 1] = backpack.ChildAdded:Connect(function(child)
                if child:IsA("Tool") then
                    task.defer(function()
                        if activeCharacter == character then
                            self:RefreshDetails()
                        end
                    end)
                end
            end)
            characterConnections[#characterConnections + 1] = backpack.ChildRemoved:Connect(function(child)
                if child:IsA("Tool") then
                    task.defer(function()
                        if activeCharacter == character then
                            self:RefreshDetails()
                        end
                    end)
                end
            end)
        end
        self:RefreshDetails()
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

    local function skinGalleryItems(controller, kind, query)
        local standard = { key = false, kind = kind, name = "Standard " .. kind, rarity = "Default", image = "" }
        if controller.DefaultImage then standard.image = controller:DefaultImage(kind) end
        local function isDefault(item)
            local key = item.key:lower():gsub("[%s_%-]", "")
            local name = item.name:lower():gsub("[%s_%-]", "")
            local suffix = kind:lower()
            return key == suffix or key == "default" .. suffix or key == "standard" .. suffix
                or name == "default" or name == "default" .. suffix or name == "standard" .. suffix
        end
        for _, item in ipairs(controller.catalog) do
            if item.kind == kind and isDefault(item) and standard.image == "" then
                standard.image = skinImageContent(item.image)
            end
        end
        local result = { standard }
        for _, item in ipairs(controller:FilteredCatalog(kind, query)) do
            if not isDefault(item) and (item.source ~= "live" or item.model) then result[#result + 1] = item end
        end
        return result
    end

    local function skinGalleryWindow(count, width, height, offset)
        local gap = 10
        width = math.max(1, width - 12)
        height = math.max(1, height)
        local columns = math.clamp(math.floor((width + gap) / 134), 1, 6)
        local cellWidth = math.floor((width - gap * (columns - 1)) / columns)
        local cellHeight = math.floor(cellWidth * 0.82) + 58
        local stride = cellHeight + gap
        local rows = math.ceil(count / columns)
        local canvas = math.max(0, rows * stride - gap) + 4
        offset = math.clamp(offset, 0, math.max(0, canvas - height))
        local firstRow = math.max(0, math.floor(offset / stride) - 1)
        local lastRow = math.min(rows - 1, math.floor((offset + height) / stride) + 1)
        return {
            columns = columns, width = cellWidth, height = cellHeight, stride = stride,
            first = firstRow * columns + 1, last = math.min(count, (lastRow + 1) * columns),
            canvas = canvas, offset = offset, gap = gap,
        }
    end

    local function createSkinGallery(controller)
        local Util, Theme = OasisUI.Util, OasisUI.Theme
        local gallery = { views = {}, alive = true }
        local rarityColors = {
            Ancient = Color3.fromRGB(184, 122, 255), Unique = Color3.fromRGB(255, 193, 88),
            Godly = Color3.fromRGB(255, 115, 165), Legendary = Color3.fromRGB(125, 153, 255),
            Rare = Color3.fromRGB(102, 202, 251), Uncommon = Color3.fromRGB(112, 214, 159),
        }
        local function track(connection)
            return Window.Maid:Give(connection)
        end
        local function touchConfig()
            Window.Config:Touch()
        end
        local function makeCard(view)
            local card = {
                selected = false,
                hovered = false,
                item = nil :: { key: string | false, name: string, source: string?, model: unknown, image: string? }?,
                color = nil :: Color3?,
            }
            card.button = Util.New("ImageButton", {
                Name = "WeaponCard", Image = "", ClipsDescendants = true,
                Theme = {
                    BackgroundColor3 = function(t)
                        if card.selected then return t.Surface:Lerp(t.Accent, 0.16) end
                        return card.hovered and t.SurfaceHover or t.Surface
                    end,
                    BackgroundTransparency = "SurfaceTransparency",
                },
                Parent = view.scroll,
            })
            Util.Corner("ElementRadius", card.button)
            card.stroke = Util.New("UIStroke", {
                ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
                Theme = {
                    Color = function(t) return card.selected and t.Accent or t.Stroke end,
                    Transparency = function(t) return card.selected and 0.1 or t.StrokeTransparency end,
                    Thickness = function() return card.selected and 2 or 1 end,
                }, Parent = card.button,
            })
            card.image = Util.New("ImageLabel", {
                Name = "WeaponImage", ScaleType = Enum.ScaleType.Fit,
                Position = UDim2.fromOffset(14, 14), Size = UDim2.new(1, -28, 1, -72),
                ImageColor3 = Color3.new(1, 1, 1), Parent = card.button,
            })
            card.fallback = Util.Icon(view.kind == "Knife" and "swords" or "crosshair", {
                AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, 0, 0.5, -24),
                Size = UDim2.fromOffset(46, 46), Theme = { ImageColor3 = "TextMuted" },
                Parent = card.button,
            })
            card.name = Util.Label({
                Name = "WeaponName", Text = "", TextSize = 13, Weight = Enum.FontWeight.SemiBold,
                TextTruncate = Enum.TextTruncate.AtEnd, TextXAlignment = Enum.TextXAlignment.Left,
                Position = UDim2.new(0, 12, 1, -51), Size = UDim2.new(1, -24, 0, 20),
                Parent = card.button,
            })
            card.rarity = Util.Label({
                Text = "", TextSize = 11, Color = "TextDim", TextXAlignment = Enum.TextXAlignment.Left,
                Position = UDim2.new(0, 12, 1, -29), Size = UDim2.new(1, -24, 0, 17), Parent = card.button,
            })
            card.mark = Util.Label({
                Text = "ACTIVE", TextSize = 9, Weight = Enum.FontWeight.Bold, Color = "Accent",
                TextXAlignment = Enum.TextXAlignment.Right,
                Position = UDim2.fromOffset(10, 7), Size = UDim2.new(1, -20, 0, 15), Parent = card.button,
            })
            card.strip = Util.New("Frame", {
                BorderSizePixel = 0, BackgroundTransparency = 0.25,
                Position = UDim2.new(0, 0, 1, -3), Size = UDim2.new(1, 0, 0, 3),
                Theme = { BackgroundColor3 = function(t) return card.color or t.Stroke end },
                Parent = card.button,
            })
            function card:Paint()
                local item = self.item
                if item and item.key == false then
                    local image = skinImageContent(item.image)
                    self.image.Image = image
                    self.image.Visible = image ~= ""
                    self.fallback.Visible = image == ""
                end
                self.selected = item ~= nil and ((item.key == false and
                    (not controller.enabled or not controller.selected[view.kind]))
                    or (item.key ~= false and controller.enabled and controller.selected[view.kind] == item.key))
                self.mark.Visible = self.selected
                self.mark.Text = item and item.key == false and "DEFAULT" or "ACTIVE"
                Theme.Refresh(self.button)
                Theme.Refresh(self.stroke)
                Theme.Refresh(self.strip)
            end
            track(card.button.MouseEnter:Connect(function()
                card.hovered = true
                card:Paint()
                if card.item then view.preview.Text = card.item.name end
            end))
            track(card.button.MouseLeave:Connect(function()
                card.hovered = false
                card:Paint()
                gallery:UpdateSelection()
            end))
            track(card.button.Activated:Connect(function()
                local item = card.item
                if not gallery.alive or not item then return end
                if item.source == "live" and not item.model then
                    return
                end
                if item.key == false then
                    controller:ClearKind(view.kind)
                else
                    controller:Select(item.key)
                    if not controller.enabled then controller:SetEnabled(true) end
                end
                touchConfig()
            end))
            return card
        end
        function gallery:Render(view)
            if not self.alive then return end
            local scale = math.max(Window:GetScale(), 0.01)
            local width = view.scroll.AbsoluteSize.X / scale
            local height = view.scroll.AbsoluteSize.Y / scale
            if width <= 1 or height <= 1 then return end
            local layout = skinGalleryWindow(#view.items, width, height, view.scroll.CanvasPosition.Y)
            view.scroll.CanvasSize = UDim2.fromOffset(0, layout.canvas)
            if math.abs(view.scroll.CanvasPosition.Y - layout.offset) > 0.5 then
                view.scroll.CanvasPosition = Vector2.new(0, layout.offset)
            end
            local used = 0
            for index = layout.first, layout.last do
                used += 1
                local card = view.pool[used]
                if not card then
                    card = makeCard(view)
                    view.pool[used] = card
                end
                local item = view.items[index]
                local changed = card.item ~= item
                card.item = item
                card.color = item.chroma and Color3.fromRGB(230, 144, 255) or rarityColors[item.rarity]
                card.button.Name = item.key or ("Standard" .. view.kind)
                card.button.LayoutOrder = index
                card.button.Position = UDim2.fromOffset(
                    ((index - 1) % layout.columns) * (layout.width + layout.gap) + 2,
                    math.floor((index - 1) / layout.columns) * layout.stride + 2)
                card.button.Size = UDim2.fromOffset(layout.width - 4, layout.height - 4)
                card.button.Visible = true
                card.name.Text = item.name
                card.rarity.Text = item.key == false and "Original appearance" or
                    ((item.source == "live" and not item.model) and "Preview unavailable" or
                    ((item.chroma and "Chroma / " or "") .. tostring(item.rarity)))
                local image = skinImageContent(item.image)
                if card.image.Image ~= image then card.image.Image = image end
                card.image.Visible = image ~= ""
                card.fallback.Visible = image == ""
                if changed then card.hovered = false end
                card:Paint()
            end
            for index = used + 1, #view.pool do
                local card = view.pool[index]
                card.item = nil
                card.hovered = false
                card.button.Visible = false
                card.image.Image = ""
            end
        end
        function gallery:UpdateSelection()
            if not self.alive then return end
            for _, view in pairs(self.views) do
                if view.items[1] and controller.DefaultImage then
                    local image = controller:DefaultImage(view.kind)
                    if image ~= "" then view.items[1].image = image end
                end
                local selected = controller.enabled and controller.selected[view.kind]
                local item = selected and controller.byKey[selected]
                view.preview.Text = item and ("Selected  /  " .. item.name) or ("Standard " .. view.kind .. "  /  Original appearance")
                for _, card in ipairs(view.pool) do
                    if card.item then card:Paint() end
                end
            end
        end
        function gallery:Refresh()
            if not self.alive then return end
            for _, view in pairs(self.views) do
                view.items = skinGalleryItems(controller, view.kind, view.search.Text)
                local count = #view.items - 1
                view.count.Text = count .. (count == 1 and " SKIN" or " SKINS")
                view.scroll.CanvasPosition = Vector2.zero
                self:Render(view)
            end
            self:UpdateSelection()
        end
        for _, kind in ipairs({ "Knife", "Gun" }) do
            local sub = Tabs.Skinchanger:SubTab({ Title = kind, Id = kind, Columns = 1, Draggable = false, Empty = "" })
            for _, column in ipairs(sub.Page.Columns) do column.Visible = false end
            sub.Page.EmptyLabel.Visible = false
            sub.Page.EmptyIcon.Visible = false
            local root = Util.New("Frame", {
                Name = kind .. "Gallery", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1),
                Parent = sub.Page.Frame,
            })
            local view = { kind = kind, root = root, pool = {}, items = {} }
            gallery.views[kind] = view
            Util.Label({
                Text = kind .. " skins", TextSize = 18, Weight = Enum.FontWeight.Bold,
                TextXAlignment = Enum.TextXAlignment.Left,
                Position = UDim2.fromOffset(2, 0), Size = UDim2.new(0.65, 0, 0, 28), Parent = root,
            })
            view.count = Util.Label({
                Text = "", TextSize = 10, Weight = Enum.FontWeight.Bold, Color = "TextMuted",
                TextXAlignment = Enum.TextXAlignment.Right,
                Position = UDim2.new(0.65, 0, 0, 0), Size = UDim2.new(0.35, -4, 0, 28), Parent = root,
            })
            local searchFrame = Util.New("Frame", {
                Name = "Search", Position = UDim2.fromOffset(2, 36), Size = UDim2.new(1, -6, 0, 40),
                Theme = { BackgroundColor3 = "Surface", BackgroundTransparency = "SurfaceTransparency" }, Parent = root,
            })
            Util.Corner("ElementRadius", searchFrame)
            Util.Stroke(searchFrame)
            Util.Icon("search", {
                Position = UDim2.fromOffset(12, 12), Size = UDim2.fromOffset(16, 16),
                Theme = { ImageColor3 = "TextMuted" }, Parent = searchFrame,
            })
            view.search = Util.New("TextBox", {
                Name = "NameSearch", Text = "", PlaceholderText = "Search " .. kind:lower() .. " by name...",
                TextSize = 13, TextTruncate = Enum.TextTruncate.AtEnd,
                Position = UDim2.fromOffset(40, 0), Size = UDim2.new(1, -78, 1, 0),
                Theme = { TextColor3 = "Text", PlaceholderColor3 = "TextMuted", FontFace = Theme.Font() },
                Parent = searchFrame,
            })
            local clear = Util.New("TextButton", {
                Text = "×", TextSize = 22, BackgroundTransparency = 1,
                Position = UDim2.new(1, -38, 0, 0), Size = UDim2.fromOffset(38, 40),
                Theme = { TextColor3 = "TextDim", FontFace = Theme.Font() }, Parent = searchFrame,
            })
            Util.Label({
                Text = "Click a weapon to apply its local preview.", TextSize = 11, Color = "TextMuted",
                TextXAlignment = Enum.TextXAlignment.Left,
                Position = UDim2.fromOffset(4, 82), Size = UDim2.new(1, -8, 0, 16), Parent = root,
            })
            view.scroll = Util.New("ScrollingFrame", {
                Name = "WeaponGrid", BackgroundTransparency = 1, BorderSizePixel = 0,
                Position = UDim2.fromOffset(0, 106), Size = UDim2.new(1, 0, 1, -134),
                CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.None, ScrollBarThickness = 3,
                ScrollingDirection = Enum.ScrollingDirection.Y, ElasticBehavior = Enum.ElasticBehavior.Never,
                Theme = { ScrollBarImageColor3 = "Accent" }, Parent = root,
            })
            view.preview = Util.Label({
                Text = "", TextSize = 11, Color = "TextDim", TextTruncate = Enum.TextTruncate.AtEnd,
                TextXAlignment = Enum.TextXAlignment.Left, Position = UDim2.new(0, 4, 1, -22),
                Size = UDim2.new(1, -8, 0, 20), Parent = root,
            })
            track(clear.Activated:Connect(function() view.search.Text = "" end))
            track(view.search:GetPropertyChangedSignal("Text"):Connect(function()
                if not gallery.alive then return end
                view.items = skinGalleryItems(controller, kind, view.search.Text)
                local count = #view.items - 1
                view.count.Text = count .. (count == 1 and " SKIN" or " SKINS")
                view.scroll.CanvasPosition = Vector2.zero
                gallery:Render(view)
            end))
            track(view.scroll:GetPropertyChangedSignal("CanvasPosition"):Connect(function() gallery:Render(view) end))
            track(view.scroll:GetPropertyChangedSignal("AbsoluteSize"):Connect(function() gallery:Render(view) end))
            track(sub.Page.Frame:GetPropertyChangedSignal("Visible"):Connect(function()
                if sub.Page.Frame.Visible then task.defer(function() gallery:Render(view) end) end
            end))
            Window.Maid:Give(function()
                for _, object in ipairs(root:GetDescendants()) do Theme.Unbind(object) end
                Theme.Unbind(root)
                root:Destroy()
            end)
        end
        Window.Maid:Give(function() gallery.alive = false end)
        return gallery
    end

    local function registerSkinFlag(flag, get, set, save)
        local handle = { NoSave = false }
        function handle:Get() return get() end
        function handle:Set(value, silent)
            set(value)
            if not silent then Window.Config:Touch() end
        end
        function handle:Load(value) self:Set(value, true) end
        function handle:Save() return (save or get)() end
        OasisUI.Flags[flag] = handle
        Window.Config:Register(flag, handle)
        Window.Maid:Give(function()
            Window.Config:Unregister(flag, handle)
            if OasisUI.Flags[flag] == handle then OasisUI.Flags[flag] = nil end
        end)
    end
    registerSkinFlag("SkinchangerEnabled", function() return engine.enabled end,
        function(value) engine:SetEnabled(value == true) end)
    for _, kind in ipairs({ "Knife", "Gun" }) do
        registerSkinFlag("Skinchanger" .. kind, function() return engine.selected[kind] or false end, function(value)
            local item = type(value) == "string" and engine.byKey[value]
            if item and item.kind == kind then engine:Select(value) else engine:ClearKind(kind) end
        end)
    end
    -- Older saved configurations store a single pick. New saves retain both weapon types.
    registerSkinFlag("SkinchangerPick", function() return engine.lastPick or false end, function(value)
        if type(value) == "string" and engine.byKey[value] then engine:Select(value) end
    end, function() return nil end)
    engine.gallery = createSkinGallery(engine)
    engine:RefreshPick()
end)()
end
-- END SKINCHANGER



Window:SelectTab(Tabs.Main)

-- Restore flags queued by Auto Rejoin before the teleport.
do
    local genv
    local okEnv = pcall(function()
        genv = type(getgenv) == "function" and getgenv() or nil
    end)
    if okEnv and type(genv) == "table" then
        local restore = rawget(genv, "DuskMM2Restore")
        if type(restore) == "table" then
            rawset(genv, "DuskMM2Restore", nil)
            local legacySafeFarm = false
            for _, entry in ipairs(restore) do
                local flag = type(entry) == "table" and entry[1] or nil
                local value = if type(entry) == "table" then entry[2] else nil
                if flag == "SafeFarm" then
                    legacySafeFarm = value == true
                elseif type(flag) == "string" and value ~= nil then
                    pcall(function()
                        Options[flag]:SetValue(value)
                    end)
                end
            end
            if legacySafeFarm then
                Options.Mode:SetValue("Safe Mode")
            end
        end
    end
end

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

    if flingBusy or safeFarmState.active then
        outOfBoundsStart = nil
    elseif root then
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
