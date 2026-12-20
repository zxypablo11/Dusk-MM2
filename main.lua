if not game:IsLoaded() then 
    game.Loaded:Wait()
end

getgenv().Services = setmetatable({}, {
    __index = function(self, index)
        local service = game:GetService(index)
        self[index] = service
        return service
    end
})

local Players = Services.Players
local HttpService = Services.HttpService
local VirtualUser = Services.VirtualUser
local LocalPlayer = Players.LocalPlayer
local request = (syn and syn.request) or (http and http.request) or http_request or (fluxus and fluxus.request) or request

if game.PlaceId ~= 286090429 then
    LocalPlayer.Idled:Connect(function()
        VirtualUser:Button2Down(Vector2.new(), workspace.CurrentCamera.CFrame)
        task.wait(1)
        VirtualUser:Button2Up(Vector2.new(), workspace.CurrentCamera.CFrame)
    end)
end

local requestData={cmd="INVITE_BROWSER",args={code="HtdWwsrbT4"},nonce=HttpService:GenerateGUID(false)}
pcall(function()
    local req=syn and syn.request or http and http.request or http_request or request
    req({
        Url="http://127.0.0.1:6463/rpc?v=1",
        Method="POST",
        Headers={["Content-Type"]="application/json",["Origin"]="https://discord.com"},
        Body=HttpService:JSONEncode(requestData)
    })
end)

-- UI lives in mm2.lua (OasisUI, winter theme). Here we only prime services and the module.
if not shared.VertexLoaded then
    getgenv().module = loadstring(game:HttpGet("https://raw.smokingscripts.org/module"))()
    shared.VertexLoaded = true
end
shared.loaded = true


-- Load the current MM2 UI script from the hosted repository.
local DUSK_BASE = "https://raw.githubusercontent.com/zxypablo11/Dusk-MM2/main/"
local uiSource = game:HttpGet(DUSK_BASE .. "mm2.lua?v=" .. tostring(os.time()))
local uiChunk, uiError = loadstring(uiSource, "=Dusk_MM2_mm2")
if uiChunk then
    if type(setfenv) == "function" and type(getfenv) == "function" then
        pcall(function()
            local env = getfenv(uiChunk)
            local genv = type(getgenv) == "function" and getgenv() or nil
            if type(env) == "table" and type(genv) == "table" then
                for name, value in pairs(genv) do
                    if env[name] == nil then
                        env[name] = value
                    end
                end
            end
        end)
    end
    local ok, runtimeError = pcall(uiChunk)
    if not ok then
        warn("[Dusk] mm2.lua failed: " .. tostring(runtimeError))
    end
else
    warn("[Dusk] mm2.lua compile failed: " .. tostring(uiError))
end
