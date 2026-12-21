-- Dusk Remote Probe (standalone executor script)
-- Scans, logs and probes MM2 remotes for Battlepass / Coin / XP research.
-- Load with: loadstring(game:HttpGet("https://raw.githubusercontent.com/zxypablo11/Dusk-MM2/main/dusk_remote_probe.lua", true))()

if not game:IsLoaded() then
    game.Loaded:Wait()
end

local Players = game:GetService("Players")
local LocalPlayer = Players.LocalPlayer
local UserInputService = game:GetService("UserInputService")

local function getGuiParent()
    local ok, parent = pcall(function()
        if type(gethui) == "function" then
            return gethui()
        end
        return nil
    end)
    if ok and parent then
        return parent
    end
    local okCore, core = pcall(function()
        return game:GetService("CoreGui")
    end)
    if okCore and core then
        return core
    end
    return LocalPlayer:WaitForChild("PlayerGui")
end

local oldGui = getGuiParent():FindFirstChild("DuskRemoteProbe")
if oldGui then
    oldGui:Destroy()
end

local state = {
    remotes = {},
    byPath = {},
    lastCallByPath = {},
    logLines = {},
    selectedPath = nil,
    live = false,
    runToken = 0,
    running = false,
    watchProfile = false,
    profileWatchToken = 0,
    internalCallDepth = 0,
}

local REMOTE_SCORE_RULES = {
    { tag = "battlepass/progress", score = 5, words = { "battlepass", "battle", "pass", "tier", "season", "xp", "level", "prestige" } },
    { tag = "currency/reward", score = 5, words = { "coin", "cash", "money", "gem", "token", "currency", "reward", "claim", "collect", "bonus" } },
    { tag = "shop/redeem", score = 4, words = { "buy", "purchase", "shop", "store", "spin", "crate", "case", "unbox", "roll", "gift", "redeem", "code", "promo", "coupon", "offer" } },
    { tag = "inventory/trade", score = 4, words = { "trade", "inventory", "item", "skin", "weapon", "give", "grant", "admin", "command", "equip" } },
    { tag = "tasks/events", score = 3, words = { "quest", "daily", "mission", "task", "event", "emote", "vote", "map", "wheel" } },
    { tag = "gameplay", score = 2, words = { "kill", "shoot", "knife", "gun", "hit", "damage", "drop", "spawn", "role", "sheriff", "murderer", "round" } },
}

local PROBE_READ_PREFIXES = { "Get", "Check", "Am", "Has", "Is", "Can", "Search", "Fetch" }

local PROBE_ACTION_NAMES = {
    BuyBattlePassTiers = true,
    BuyBattlePassFinalReward = true,
    ClaimBattlePassReward = true,
    ClaimGiftReward = true,
    ClaimTrackReward = true,
    GiveXP = true,
    Prestige = true,
    LevelUp = true,
    GetCoin = true,
    CoinCollected = true,
    CoinsStarted = true,
    SpecialXPEvent = true,
    GiveWeapon = true,
    EliminatePlayer = true,
    KillEvent = true,
    ActivatePerk = true,
    ChangeTarget = true,
    ChangeProfileData = true,
    UpdateLeaderboard = true,
    OpenCrate = true,
    Buy = true,
    GetElite = true,
    GetPack = true,
    GetRadio = true,
    RedeemCode = true,
    Craft = true,
    Recycle = true,
    Salvage = true,
    RequestCraft = true,
    Admin = true,
    SetMurderer = true,
    SetSheriff = true,
    SetMap = true,
}

local logBox, statusLabel, liveButton, pathBox, argsBox

local function refreshLog()
    if logBox then
        local text = table.concat(state.logLines, "\n")
        pcall(function()
            logBox.Text = text
        end)
    end
end

local function log(line)
    local stamped = tostring(line)
    state.logLines[#state.logLines + 1] = stamped
    if #state.logLines > 500 then
        table.remove(state.logLines, 1)
    end
    refreshLog()
    pcall(print, "[DuskProbe] " .. stamped)
end

local function setStatus(text)
    if statusLabel then
        pcall(function()
            statusLabel.Text = tostring(text)
        end)
    end
end

local function serializeValue(value, depth)
    depth = depth or 0
    local kind = typeof(value)
    if kind == "string" then
        local text = value
        if #text > 120 then
            text = string.sub(text, 1, 120) .. "..."
        end
        return string.format("%q", text)
    elseif kind == "number" or kind == "boolean" then
        return tostring(value)
    elseif kind == "Instance" then
        return "Instance(" .. value:GetFullName() .. ")"
    elseif kind == "table" then
        if depth >= 2 then
            return "{...}"
        end
        local parts = {}
        local count = 0
        for key, item in pairs(value) do
            count += 1
            if count > 14 then
                parts[#parts + 1] = "..."
                break
            end
            local keyText
            if type(key) == "number" then
                keyText = tostring(key)
            else
                keyText = "[" .. serializeValue(key, depth + 1) .. "]"
            end
            parts[#parts + 1] = keyText .. "=" .. serializeValue(item, depth + 1)
        end
        return "{" .. table.concat(parts, ", ") .. "}"
    elseif kind == "Vector3" or kind == "Vector2" or kind == "CFrame" or kind == "Color3" or kind == "EnumItem" then
        return tostring(value)
    end
    return tostring(kind)
end

local function formatPack(pack, emptyText)
    if not pack or pack.n == nil or pack.n == 0 then
        return emptyText or "(no args)"
    end
    local parts = {}
    local shown = math.min(pack.n, 14)
    for index = 1, shown do
        parts[#parts + 1] = serializeValue(pack[index], 0)
    end
    if pack.n > shown then
        parts[#parts + 1] = "...+" .. tostring(pack.n - shown)
    end
    return table.concat(parts, ", ")
end

local function makeArgsPack(list)
    if type(list) ~= "table" then
        list = {}
    end
    local pack = { n = #list }
    for index = 1, #list do
        pack[index] = list[index]
    end
    return pack
end

local function scoreRemote(path, name)
    local haystack = string.lower(tostring(path or "") .. " " .. tostring(name or ""))
    local bestScore, bestTag = 0, ""
    for _, rule in ipairs(REMOTE_SCORE_RULES) do
        for _, word in ipairs(rule.words) do
            if string.find(haystack, word, 1, true) then
                if rule.score > bestScore then
                    bestScore, bestTag = rule.score, rule.tag
                end
                break
            end
        end
    end
    return bestScore, bestTag
end

local function priorityFor(score)
    if score >= 5 then
        return "HIGH"
    elseif score >= 3 then
        return "MEDIUM"
    elseif score >= 1 then
        return "LOW"
    end
    return "INFO"
end

local function isRemoteInstance(instance)
    return instance:IsA("RemoteEvent")
        or instance:IsA("UnreliableRemoteEvent")
        or instance:IsA("RemoteFunction")
end

local function collectRoots()
    local roots = {}
    local seen = {}
    local function add(instance)
        if instance and not seen[instance] then
            seen[instance] = true
            roots[#roots + 1] = instance
        end
    end
    pcall(function() add(game:GetService("ReplicatedStorage")) end)
    pcall(function() add(game:GetService("ReplicatedFirst")) end)
    pcall(function() add(workspace) end)
    pcall(function()
        local character = LocalPlayer.Character
        if character then
            add(character)
        end
        local backpack = LocalPlayer:FindFirstChildOfClass("Backpack")
        if backpack then
            add(backpack)
        end
    end)
    return roots
end

local function addEntry(remote, path)
    local existing = state.byPath[path]
    if existing then
        existing.instance = remote
        return existing
    end
    local score, tag = scoreRemote(path, remote.Name)
    local entry = {
        instance = remote,
        path = path,
        name = remote.Name,
        className = remote.ClassName,
        score = score,
        tag = tag,
        priority = priorityFor(score),
    }
    state.byPath[path] = entry
    state.remotes[#state.remotes + 1] = entry
    return entry
end

local function sortEntries()
    table.sort(state.remotes, function(a, b)
        if a.score ~= b.score then
            return a.score > b.score
        end
        return string.lower(a.path) < string.lower(b.path)
    end)
end

local function scanRemotes(verbose)
    state.remotes = {}
    state.byPath = {}
    local seen = {}
    local counted = 0
    for _, root in ipairs(collectRoots()) do
        local ok, descendants = pcall(function()
            return root:GetDescendants()
        end)
        if ok and descendants then
            for _, descendant in ipairs(descendants) do
                if not seen[descendant] and isRemoteInstance(descendant) then
                    seen[descendant] = true
                    local path = descendant:GetFullName()
                    addEntry(descendant, path)
                    counted += 1
                end
            end
        end
    end
    sortEntries()
    if verbose then
        for _, entry in ipairs(state.remotes) do
            local last = state.lastCallByPath[entry.path]
            local line = string.format("[%s %d] %s %s <%s>", entry.priority, entry.score, entry.className, entry.path, entry.tag or "")
            if last then
                line = line .. " | " .. last.method .. "(" .. last.args .. ")"
                if last.result ~= "" then
                    line = line .. " -> " .. last.result
                end
                if last.count > 1 then
                    line = line .. " x" .. tostring(last.count)
                end
            end
            log(line)
        end
    end
    log(string.format("Scan finished: %d remotes.", counted))
    setStatus(string.format("Scanned %d remotes.", counted))
    return counted
end

local function resolvePath(path)
    path = tostring(path or ""):match("^%s*(.-)%s*$")
    if path == "" then
        return nil
    end
    local current
    local first = true
    for segment in string.gmatch(path, "[^%.]+") do
        if first then
            first = false
            local ok, service = pcall(function()
                return game:GetService(segment)
            end)
            if ok and service then
                current = service
            else
                local found = game:FindFirstChild(segment)
                if not found then
                    return nil
                end
                current = found
            end
        else
            if not current then
                return nil
            end
            current = current:FindFirstChild(segment)
            if not current then
                return nil
            end
        end
    end
    return current
end

local function findRemoteByName(name)
    for _, entry in ipairs(state.remotes) do
        if entry.name == name and entry.instance and entry.instance.Parent then
            return entry.instance
        end
    end
    return nil
end

local function isDisconnected()
    if not LocalPlayer.Parent then
        return true
    end
    local okError, message = pcall(function()
        return game:GetService("GuiService"):GetErrorMessage()
    end)
    if okError and type(message) == "string" and message ~= "" then
        return true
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
                        return true
                    end
                end
            end
        end
    end
    return false
end

local function invokeWithTimeout(remote, argsPack, timeout)
    timeout = timeout or 3
    local result = { done = false }
    task.spawn(function()
        state.internalCallDepth += 1
        local packed = table.pack(pcall(function()
            return remote:InvokeServer(table.unpack(argsPack, 1, argsPack.n or 0))
        end))
        state.internalCallDepth -= 1
        result.done = true
        if packed[1] then
            result.ok = true
            result.pack = table.pack(table.unpack(packed, 2, packed.n))
        else
            result.ok = false
            result.error = packed[2]
        end
    end)
    local started = os.clock()
    while not result.done and os.clock() - started < timeout do
        task.wait(0.05)
    end
    return result
end

local STAT_FIELD_WORDS = {
    "xp",
    "level",
    "prestige",
    "coin",
    "cash",
    "gem",
    "token",
    "battlepass",
    "tier",
    "season",
    "elite",
    "reward",
}

local STAT_TABLE_WORDS = { "profile", "stats", "data", "battlepass", "progress", "level", "xp" }

local function isStatFieldKey(name)
    local lower = string.lower(tostring(name or ""))
    for _, word in ipairs(STAT_FIELD_WORDS) do
        if string.find(lower, word, 1, true) then
            return true
        end
    end
    return false
end

local function isStatTableKey(name)
    local lower = string.lower(tostring(name or ""))
    for _, word in ipairs(STAT_TABLE_WORDS) do
        if string.find(lower, word, 1, true) then
            return true
        end
    end
    return false
end

local function collectStatFields(value, prefix, out, depth, seen)
    if type(value) ~= "table" or depth > 2 then
        return
    end
    if seen[value] then
        return
    end
    seen[value] = true
    for key, item in pairs(value) do
        local keyText = tostring(key)
        local path = prefix ~= "" and (prefix .. "." .. keyText) or keyText
        if type(item) == "table" then
            if depth < 2 and (depth > 0 or isStatTableKey(key)) then
                collectStatFields(item, path, out, depth + 1, seen)
            end
        elseif isStatFieldKey(key) then
            out[path] = serializeValue(item, 1)
        end
    end
end

local function formatStatMap(fields)
    local keys = {}
    for key in pairs(fields) do
        keys[#keys + 1] = key
    end
    table.sort(keys)
    local parts = {}
    for _, key in ipairs(keys) do
        parts[#parts + 1] = key .. "=" .. tostring(fields[key])
    end
    return table.concat(parts, ", ")
end

local function diffStatMaps(oldFields, newFields)
    local changes = {}
    for key, value in pairs(newFields) do
        if oldFields[key] ~= value then
            changes[#changes + 1] = key .. ": " .. tostring(oldFields[key] or "nil") .. " -> " .. tostring(value)
        end
    end
    for key, value in pairs(oldFields) do
        if newFields[key] == nil then
            changes[#changes + 1] = key .. ": " .. tostring(value) .. " -> nil"
        end
    end
    table.sort(changes)
    return changes
end

local function readProfileStats()
    local remote = findRemoteByName("GetFullInventory")
    if not remote then
        local pathRemote = resolvePath("ReplicatedStorage.Remotes.Extras.GetFullInventory")
        if pathRemote and pathRemote:IsA("RemoteFunction") then
            remote = pathRemote
        end
    end
    if not remote then
        return "(GetFullInventory not found)", nil
    end
    local result = invokeWithTimeout(remote, makeArgsPack({ LocalPlayer.Name }), 3)
    if not result.ok then
        if not result.done then
            return "ERROR TIMEOUT", nil
        end
        return "ERROR " .. tostring(result.error), nil
    end
    local response = result.pack[1]
    if type(response) ~= "table" then
        return "(no table) " .. formatPack(result.pack, "(no return)"), nil
    end
    local fields = {}
    collectStatFields(response, "", fields, 0, {})
    if next(fields) == nil then
        return "(no stat fields)", fields
    end
    return formatStatMap(fields), fields
end

local function toggleProfileWatch(button)
    state.watchProfile = not state.watchProfile
    state.profileWatchToken += 1
    local token = state.profileWatchToken
    if not state.watchProfile then
        button.Text = "Watch: OFF"
        log("Profile watch stopped.")
        return
    end
    button.Text = "Watch: ON"
    log("Profile watch started (read-only, every 1.5s).")
    task.spawn(function()
        local lastText, lastFields = readProfileStats()
        log("[PROFILE] start: " .. lastText)
        while state.watchProfile and state.profileWatchToken == token do
            task.wait(1.5)
            if not state.watchProfile or state.profileWatchToken ~= token then
                break
            end
            local currentText, currentFields = readProfileStats()
            if currentText ~= lastText then
                if lastFields and currentFields then
                    local changes = diffStatMaps(lastFields, currentFields)
                    if #changes > 0 then
                        log("[PROFILE] changed: " .. table.concat(changes, ", "))
                    else
                        log("[PROFILE] changed: " .. currentText)
                    end
                else
                    log("[PROFILE] changed: " .. currentText)
                end
                lastText, lastFields = currentText, currentFields
            end
        end
    end)
end

local function probeOneRemote(remote, templates, delayBetween, runId)
    if not remote or not remote.Parent then
        log("Remote no longer exists: " .. tostring(remote))
        return
    end
    local isFunction = remote:IsA("RemoteFunction")
    for _, template in ipairs(templates) do
        if state.runToken ~= runId then
            return
        end
        local templateArgs = template.args
        if templateArgs == nil then
            templateArgs = template[2]
        end
        local argsPack = makeArgsPack(templateArgs)
        local argsText = formatPack(argsPack)
        local head = remote:GetFullName() .. "(" .. argsText .. ")"
        if isFunction then
            local result = invokeWithTimeout(remote, argsPack, 3)
            if not result.done then
                log(head .. " -> TIMEOUT")
            elseif result.ok then
                log(head .. " -> " .. formatPack(result.pack, "(no return)"))
            else
                log(head .. " -> ERROR " .. tostring(result.error))
            end
        else
            state.internalCallDepth += 1
            local ok, fireError = pcall(function()
                remote:FireServer(table.unpack(argsPack, 1, argsPack.n or 0))
            end)
            state.internalCallDepth -= 1
            log(head .. " -> " .. (ok and "fired" or ("ERR " .. tostring(fireError))))
        end
        task.wait(delayBetween or 0.8)
        if state.runToken ~= runId then
            return
        end
        if isDisconnected() then
            log("Disconnect detected, probe stopped.")
            state.runToken += 1
            state.running = false
            return
        end
    end
end

local function beginRun(title)
    state.runToken += 1
    local runId = state.runToken
    state.running = true
    log("=== " .. title .. " ===")
    setStatus(title)
    return runId
end

local function finishRun(runId, title)
    if state.runToken == runId then
        state.running = false
        log("Probe finished: " .. title)
        setStatus("Finished: " .. title)
    end
end

local function fullTemplates()
    local playerName = LocalPlayer.Name
    return {
        { "no args", {} },
        { "name", { playerName } },
        { "name, 1", { playerName, 1 } },
        { "name, 600", { playerName, 600 } },
        { "1", { 1 } },
        { "600", { 600 } },
        { "true", { true } },
        { "name, true", { playerName, true } },
        { "name, 1, true", { playerName, 1, true } },
    }
end

local function readTemplates()
    local playerName = LocalPlayer.Name
    return {
        { "no args", {} },
        { "name", { playerName } },
    }
end

local function actionTemplates()
    local playerName = LocalPlayer.Name
    return {
        { "no args", {} },
        { "name", { playerName } },
        { "1", { 1 } },
        { "600", { 600 } },
        { "name, 1, true", { playerName, 1, true } },
    }
end

local function probeTargets(title, targets, templateBuilder, delayBetween, onFinished)
    local runId = beginRun(title)
    task.spawn(function()
        for _, entry in ipairs(targets) do
            if state.runToken ~= runId then
                break
            end
            local remote = entry.instance
            if remote and remote.Parent then
                probeOneRemote(remote, templateBuilder(), delayBetween, runId)
            end
        end
        if state.runToken == runId and onFinished then
            onFinished()
        end
        finishRun(runId, title)
    end)
end

local function probeGetters()
    local targets = {}
    for _, entry in ipairs(state.remotes) do
        if entry.className == "RemoteFunction" then
            for _, prefix in ipairs(PROBE_READ_PREFIXES) do
                if string.sub(entry.name, 1, #prefix) == prefix then
                    targets[#targets + 1] = entry
                    break
                end
            end
        end
    end
    if #targets == 0 then
        log("No getter functions found. Run Scan first.")
        return
    end
    probeTargets("getter functions (" .. tostring(#targets) .. ")", targets, readTemplates, 0.4)
end

local function probeBattlepass()
    local targets = {}
    for _, entry in ipairs(state.remotes) do
        if PROBE_ACTION_NAMES[entry.name] then
            targets[#targets + 1] = entry
        end
    end
    if #targets == 0 then
        log("No Battlepass/Coin remotes found. Run Scan first.")
        return
    end
    log("Profile before: " .. readProfileStats())
    probeTargets("battlepass/coin remotes (" .. tostring(#targets) .. ")", targets, actionTemplates, 0.9, function()
        log("Profile after: " .. readProfileStats())
    end)
end

local function readLevelSnapshot()
    local levelRemote = findRemoteByName("GetPlayerLevel")
    if not levelRemote then
        local pathRemote = resolvePath("ReplicatedStorage.Remotes.Extras.GetPlayerLevel")
        if pathRemote and pathRemote:IsA("RemoteFunction") then
            levelRemote = pathRemote
        end
    end
    local levelText = nil
    if not levelRemote then
        levelText = "(GetPlayerLevel not found)"
    else
        local attempts = {
            makeArgsPack({}),
            makeArgsPack({ LocalPlayer.Name }),
        }
        local lastFailure = nil
        for _, argsPack in ipairs(attempts) do
            local result = invokeWithTimeout(levelRemote, argsPack, 3)
            if result.ok then
                levelText = formatPack(result.pack, "(no return)")
                break
            end
            if not result.done then
                lastFailure = "ERROR TIMEOUT"
            else
                lastFailure = "ERROR " .. tostring(result.error)
            end
        end
        levelText = levelText or lastFailure or "ERROR"
    end
    return levelText .. " | profile: " .. readProfileStats()
end

local function xpBoostTest()
    local runId = beginRun("XP boost test")
    task.spawn(function()
        log("GetPlayerLevel before: " .. readLevelSnapshot())
        local giveXp = findRemoteByName("GiveXP")
        if not giveXp then
            log("GiveXP remote not found.")
        else
            local playerName = LocalPlayer.Name
            local payloads = {
                { 1 },
                { 10 },
                { 100 },
                { playerName, 1 },
                { playerName, 10 },
                { playerName, 100 },
                { playerName, 600 },
                { 600 },
            }
            for _, payload in ipairs(payloads) do
                if state.runToken ~= runId then
                    return
                end
                local pack = makeArgsPack(payload)
                state.internalCallDepth += 1
                local ok, fireError = pcall(function()
                    giveXp:FireServer(table.unpack(pack, 1, pack.n or 0))
                end)
                state.internalCallDepth -= 1
                log("GiveXP(" .. formatPack(pack) .. ") -> " .. (ok and "fired" or ("ERR " .. tostring(fireError))))
                task.wait(1.2)
                log("GetPlayerLevel after: " .. readLevelSnapshot())
                if isDisconnected() then
                    log("Disconnect detected, test stopped.")
                    state.runToken += 1
                    state.running = false
                    return
                end
            end
        end
        local levelUp = findRemoteByName("LevelUp")
        if levelUp then
            for _, payload in ipairs({ {}, { 1 }, { LocalPlayer.Name, 1 } }) do
                if state.runToken ~= runId then
                    return
                end
                local pack = makeArgsPack(payload)
                state.internalCallDepth += 1
                local ok = pcall(function()
                    levelUp:FireServer(table.unpack(pack, 1, pack.n or 0))
                end)
                state.internalCallDepth -= 1
                log("LevelUp(" .. formatPack(pack) .. ") -> " .. (ok and "fired" or "ERR"))
                task.wait(1.0)
            end
        end
        log("GetPlayerLevel final: " .. readLevelSnapshot())
        finishRun(runId, "XP boost test")
    end)
end

local function parseArgsText(text)
    text = tostring(text or ""):match("^%s*(.-)%s*$") or ""
    if text == "" then
        return table.pack()
    end
    local loader
    if type(loadstring) == "function" then
        loader = loadstring
    elseif type(getgenv) == "function" then
        local genv = getgenv()
        if type(genv) == "table" and type(rawget(genv, "loadstring")) == "function" then
            loader = rawget(genv, "loadstring")
        end
    end
    if not loader then
        return nil, "loadstring is not available."
    end
    local chunk, compileError = loader("return table.pack(" .. text .. ")")
    if not chunk then
        return nil, tostring(compileError)
    end
    local ok, pack = pcall(chunk)
    if not ok then
        return nil, tostring(pack)
    end
    if type(pack) ~= "table" then
        return nil, "Arguments did not evaluate to a list."
    end
    return pack
end

local function getPathInputRemote()
    local path = pathBox and tostring(pathBox.Text or "") or ""
    if path:match("^%s*$") then
        log("No remote path entered. Pick a remote or paste a path.")
        setStatus("No remote path.")
        return nil
    end
    local instance = resolvePath(path)
    if not instance then
        log("Remote not found: " .. path)
        setStatus("Remote not found.")
        return nil
    end
    if not instance:IsA("RemoteEvent") and not instance:IsA("UnreliableRemoteEvent") and not instance:IsA("RemoteFunction") then
        log("Instance is not a remote: " .. instance:GetFullName())
        setStatus("Not a remote.")
        return nil
    end
    state.selectedPath = instance:GetFullName()
    return instance
end

local function sendFromInputs(invoke)
    local remote = getPathInputRemote()
    if not remote then
        return
    end
    local pack, err = parseArgsText(argsBox and argsBox.Text or "")
    if not pack then
        log("Argument error: " .. tostring(err))
        setStatus("Argument error.")
        return
    end
    if invoke then
        if not remote:IsA("RemoteFunction") then
            log("Not a RemoteFunction: " .. remote:GetFullName())
            return
        end
        task.spawn(function()
            local result = invokeWithTimeout(remote, pack, 10)
            if not result.done then
                log("Invoke " .. remote:GetFullName() .. " -> TIMEOUT")
            elseif result.ok then
                log("Invoke " .. remote:GetFullName() .. "(" .. formatPack(pack) .. ") -> " .. formatPack(result.pack, "(no return)"))
            else
                log("Invoke " .. remote:GetFullName() .. " -> ERROR " .. tostring(result.error))
            end
        end)
    else
        if remote:IsA("RemoteFunction") then
            log("This is a RemoteFunction, use Invoke.")
            return
        end
        local ok, fireError = pcall(function()
            remote:FireServer(table.unpack(pack, 1, pack.n or 0))
        end)
        log("Fire " .. remote:GetFullName() .. "(" .. formatPack(pack) .. ") -> " .. (ok and "fired" or ("ERR " .. tostring(fireError))))
    end
end

local hookInstalled = false
local oldNamecall

local function ensureHook()
    if hookInstalled then
        return true
    end
    if type(hookmetamethod) ~= "function" or type(getnamecallmethod) ~= "function" then
        return false
    end
    local ok = pcall(function()
        oldNamecall = hookmetamethod(game, "__namecall", function(self, ...)
            local method = getnamecallmethod()
            if state.live and state.internalCallDepth == 0 and typeof(self) == "Instance"
                and (method == "FireServer" or method == "InvokeServer") then
                -- Read properties only; Instance method calls here would run nested
                -- namecalls and can overwrite oldNamecall's method on some executors.
                local className = self.ClassName
                local isRemote = className == "RemoteEvent"
                    or className == "UnreliableRemoteEvent"
                    or className == "RemoteFunction"
                if isRemote then
                    local incoming = table.pack(...)
                    if method == "InvokeServer" then
                        local results = table.pack(oldNamecall(self, ...))
                        pcall(function()
                            local path = self:GetFullName()
                            local argsText = formatPack(incoming)
                            local resultText = formatPack(table.pack(table.unpack(results, 2, results.n)), "")
                            state.lastCallByPath[path] = {
                                method = method,
                                args = argsText,
                                result = resultText,
                                count = ((state.lastCallByPath[path] or {}).count or 0) + 1,
                            }
                            log("[LIVE] " .. method .. " " .. path .. "(" .. argsText .. ")" .. (resultText ~= "" and (" -> " .. resultText) or ""))
                        end)
                        return table.unpack(results, 1, results.n)
                    end
                    local results = table.pack(oldNamecall(self, ...))
                    pcall(function()
                        local path = self:GetFullName()
                        local argsText = formatPack(incoming)
                        state.lastCallByPath[path] = {
                            method = method,
                            args = argsText,
                            result = "",
                            count = ((state.lastCallByPath[path] or {}).count or 0) + 1,
                        }
                        log("[LIVE] " .. method .. " " .. path .. "(" .. argsText .. ")")
                    end)
                    return table.unpack(results, 1, results.n)
                end
            end
            return oldNamecall(self, ...)
        end)
    end)
    if ok and type(oldNamecall) == "function" then
        hookInstalled = true
        return true
    end
    return false
end

-- GUI
local screenGui = Instance.new("ScreenGui")
screenGui.Name = "DuskRemoteProbe"
screenGui.ResetOnSpawn = false
screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
screenGui.Parent = getGuiParent()

local frame = Instance.new("Frame")
frame.Name = "Window"
frame.Size = UDim2.fromOffset(620, 602)
frame.Position = UDim2.new(0.5, -310, 0.5, -301)
frame.BackgroundColor3 = Color3.fromRGB(18, 20, 28)
frame.BorderSizePixel = 0
frame.Active = true
frame.Parent = screenGui

local corner = Instance.new("UICorner")
corner.CornerRadius = UDim.new(0, 10)
corner.Parent = frame

local topBar = Instance.new("Frame")
topBar.Name = "TopBar"
topBar.Size = UDim2.new(1, 0, 0, 36)
topBar.BackgroundColor3 = Color3.fromRGB(26, 30, 42)
topBar.BorderSizePixel = 0
topBar.Parent = frame
local topCorner = Instance.new("UICorner")
topCorner.CornerRadius = UDim.new(0, 10)
topCorner.Parent = topBar

local title = Instance.new("TextLabel")
title.Text = "Dusk Remote Probe"
title.Font = Enum.Font.GothamBold
title.TextSize = 16
title.TextColor3 = Color3.fromRGB(235, 242, 255)
title.BackgroundTransparency = 1
title.Position = UDim2.fromOffset(12, 0)
title.Size = UDim2.new(1, -60, 1, 0)
title.TextXAlignment = Enum.TextXAlignment.Left
title.Parent = topBar

local closeButton = Instance.new("TextButton")
closeButton.Text = "X"
closeButton.Font = Enum.Font.GothamBold
closeButton.TextSize = 16
closeButton.TextColor3 = Color3.fromRGB(235, 242, 255)
closeButton.BackgroundTransparency = 1
closeButton.Position = UDim2.new(1, -36, 0, 4)
closeButton.Size = UDim2.fromOffset(28, 28)
closeButton.Parent = topBar
closeButton.MouseButton1Click:Connect(function()
    screenGui:Destroy()
end)

local dragging, dragStart, startPos
topBar.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 then
        dragging = true
        dragStart = input.Position
        startPos = frame.Position
        input.Changed:Connect(function()
            if input.UserInputState == Enum.UserInputState.End then
                dragging = false
            end
        end)
    end
end)
UserInputService.InputChanged:Connect(function(input)
    if dragging and input.UserInputType == Enum.UserInputType.MouseMovement then
        local delta = input.Position - dragStart
        frame.Position = UDim2.new(
            startPos.X.Scale, startPos.X.Offset + delta.X,
            startPos.Y.Scale, startPos.Y.Offset + delta.Y
        )
    end
end)

local function makeButton(text, x, width, callback, accent, y)
    local button = Instance.new("TextButton")
    button.Text = text
    button.Font = Enum.Font.GothamSemibold
    button.TextSize = 12
    button.TextColor3 = Color3.fromRGB(235, 242, 255)
    button.BackgroundColor3 = accent and Color3.fromRGB(46, 110, 220) or Color3.fromRGB(34, 39, 54)
    button.BorderSizePixel = 0
    button.Position = UDim2.fromOffset(x, y or 44)
    button.Size = UDim2.fromOffset(width, 28)
    button.Parent = frame
    local btnCorner = Instance.new("UICorner")
    btnCorner.CornerRadius = UDim.new(0, 6)
    btnCorner.Parent = button
    button.MouseButton1Click:Connect(function()
        local ok, err = pcall(callback)
        if not ok then
            log("Error: " .. tostring(err))
        end
    end)
    return button
end

makeButton("Scan", 8, 70, function()
    scanRemotes(true)
end, true)
makeButton("Getters", 84, 76, probeGetters, false)
makeButton("BP/Coin", 166, 76, probeBattlepass, true)
makeButton("XP Test", 248, 76, xpBoostTest, true)
makeButton("Stop", 330, 56, function()
    state.runToken += 1
    state.running = false
    log("Stopped.")
    setStatus("Stopped.")
end, false)
makeButton("Copy", 392, 56, function()
    local text = table.concat(state.logLines, "\n")
    local ok = false
    if type(setclipboard) == "function" then
        ok = pcall(setclipboard, text)
    elseif type(getgenv) == "function" then
        local genv = getgenv()
        if type(genv) == "table" and type(rawget(genv, "setclipboard")) == "function" then
            ok = pcall(rawget(genv, "setclipboard"), text)
        end
    end
    setStatus(ok and "Log copied." or "Clipboard not available.")
end, false)
makeButton("Clear", 454, 56, function()
    state.logLines = {}
    refreshLog()
    setStatus("Log cleared.")
end, false)

liveButton = makeButton("Live: OFF", 516, 96, function()
    state.live = not state.live
    if state.live then
        if not ensureHook() then
            state.live = false
            liveButton.Text = "Live: OFF"
            log("Live logger needs hookmetamethod; static scan still works.")
            return
        end
        liveButton.Text = "Live: ON"
        log("Live logger enabled.")
    else
        liveButton.Text = "Live: OFF"
        log("Live logger disabled.")
    end
end, false)

makeButton("Profile", 8, 76, function()
    log("Profile now: " .. readProfileStats())
end, false, 172)

local watchButton
watchButton = makeButton("Watch: OFF", 90, 96, function()
    toggleProfileWatch(watchButton)
end, false, 172)

pathBox = Instance.new("TextBox")
pathBox.PlaceholderText = "Remote path, e.g. ReplicatedStorage.Remotes.Inventory.GiveXP"
pathBox.Text = ""
pathBox.Font = Enum.Font.Code
pathBox.TextSize = 12
pathBox.TextColor3 = Color3.fromRGB(235, 242, 255)
pathBox.PlaceholderColor3 = Color3.fromRGB(130, 140, 165)
pathBox.BackgroundColor3 = Color3.fromRGB(28, 32, 45)
pathBox.BorderSizePixel = 0
pathBox.Position = UDim2.fromOffset(8, 80)
pathBox.Size = UDim2.fromOffset(444, 28)
pathBox.ClearTextOnFocus = false
pathBox.TextXAlignment = Enum.TextXAlignment.Left
pathBox.Parent = frame
local pathCorner = Instance.new("UICorner")
pathCorner.CornerRadius = UDim.new(0, 6)
pathCorner.Parent = pathBox

local fireButton = Instance.new("TextButton")
fireButton.Text = "Fire"
fireButton.Font = Enum.Font.GothamSemibold
fireButton.TextSize = 12
fireButton.TextColor3 = Color3.fromRGB(235, 242, 255)
fireButton.BackgroundColor3 = Color3.fromRGB(46, 110, 220)
fireButton.BorderSizePixel = 0
fireButton.Position = UDim2.fromOffset(458, 80)
fireButton.Size = UDim2.fromOffset(74, 28)
fireButton.Parent = frame
local fireCorner = Instance.new("UICorner")
fireCorner.CornerRadius = UDim.new(0, 6)
fireCorner.Parent = fireButton
fireButton.MouseButton1Click:Connect(function()
    local ok, err = pcall(function() sendFromInputs(false) end)
    if not ok then log("Error: " .. tostring(err)) end
end)

local invokeButton = Instance.new("TextButton")
invokeButton.Text = "Invoke"
invokeButton.Font = Enum.Font.GothamSemibold
invokeButton.TextSize = 12
invokeButton.TextColor3 = Color3.fromRGB(235, 242, 255)
invokeButton.BackgroundColor3 = Color3.fromRGB(46, 110, 220)
invokeButton.BorderSizePixel = 0
invokeButton.Position = UDim2.fromOffset(538, 80)
invokeButton.Size = UDim2.fromOffset(74, 28)
invokeButton.Parent = frame
local invokeCorner = Instance.new("UICorner")
invokeCorner.CornerRadius = UDim.new(0, 6)
invokeCorner.Parent = invokeButton
invokeButton.MouseButton1Click:Connect(function()
    local ok, err = pcall(function() sendFromInputs(true) end)
    if not ok then log("Error: " .. tostring(err)) end
end)

argsBox = Instance.new("TextBox")
argsBox.PlaceholderText = "Args: \"Name\", 600, true  (comma separated Luau values)"
argsBox.Text = ""
argsBox.Font = Enum.Font.Code
argsBox.TextSize = 12
argsBox.TextColor3 = Color3.fromRGB(235, 242, 255)
argsBox.PlaceholderColor3 = Color3.fromRGB(130, 140, 165)
argsBox.BackgroundColor3 = Color3.fromRGB(28, 32, 45)
argsBox.BorderSizePixel = 0
argsBox.Position = UDim2.fromOffset(8, 114)
argsBox.Size = UDim2.fromOffset(604, 28)
argsBox.ClearTextOnFocus = false
argsBox.TextXAlignment = Enum.TextXAlignment.Left
argsBox.Parent = frame
local argsCorner = Instance.new("UICorner")
argsCorner.CornerRadius = UDim.new(0, 6)
argsCorner.Parent = argsBox

statusLabel = Instance.new("TextLabel")
statusLabel.Text = "Ready."
statusLabel.Font = Enum.Font.Gotham
statusLabel.TextSize = 12
statusLabel.TextColor3 = Color3.fromRGB(160, 174, 200)
statusLabel.BackgroundTransparency = 1
statusLabel.Position = UDim2.fromOffset(10, 146)
statusLabel.Size = UDim2.new(1, -20, 0, 20)
statusLabel.TextXAlignment = Enum.TextXAlignment.Left
statusLabel.Parent = frame

logBox = Instance.new("TextBox")
logBox.Text = ""
logBox.Font = Enum.Font.Code
logBox.TextSize = 13
logBox.TextColor3 = Color3.fromRGB(220, 230, 245)
logBox.BackgroundColor3 = Color3.fromRGB(12, 14, 20)
logBox.BorderSizePixel = 0
logBox.Position = UDim2.fromOffset(8, 208)
logBox.Size = UDim2.fromOffset(604, 386)
logBox.MultiLine = true
logBox.TextWrapped = true
logBox.ClearTextOnFocus = false
logBox.TextEditable = false
logBox.TextXAlignment = Enum.TextXAlignment.Left
logBox.TextYAlignment = Enum.TextYAlignment.Top
logBox.Parent = frame
local logCorner = Instance.new("UICorner")
logCorner.CornerRadius = UDim.new(0, 6)
logCorner.Parent = logBox

log("Dusk Remote Probe loaded.")
log("1) Scan -> list all remotes")
log("2) Getters -> read-only probe of RemoteFunctions")
log("3) BP/Coin -> probe battlepass/coin remotes (rate limited)")
log("4) XP Test -> fire GiveXP with small values, log GetPlayerLevel + profile XP/Prestige/Coins")
log("5) Live: ON -> capture your own FireServer/InvokeServer calls")
log("6) Profile / Watch -> read-only GetFullInventory snapshot (Watch logs only changed XP/Prestige/Coins fields)")
scanRemotes(false)
