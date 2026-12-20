-- Dusk MM2 loader
-- Executes the current hosted mm2.lua from GitHub.

local DUSK_BASE = "https://raw.githubusercontent.com/zxypablo11/Dusk-MM2/main/"
local source = game:HttpGet(DUSK_BASE .. "mm2.lua?v=" .. tostring(os.time()))
local chunk, compileError = loadstring(source, "=Dusk_MM2_mm2")
if not chunk then
    warn("[Dusk] mm2.lua compile failed: " .. tostring(compileError))
    return
end

-- Keep executor globals (sethiddenproperty, firetouchinterest, ...) available to the loaded chunk.
if type(setfenv) == "function" and type(getfenv) == "function" then
    pcall(function()
        local env = getfenv(chunk)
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

local ok, runtimeError = pcall(chunk)
if not ok then
    warn("[Dusk] mm2.lua failed: " .. tostring(runtimeError))
end
