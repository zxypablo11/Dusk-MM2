-- Dusk MM2 loader
-- Executes the current hosted mm2.lua from GitHub.

local DUSK_BASE = "https://raw.githubusercontent.com/zxypablo11/Dusk-MM2/main/"
local source = game:HttpGet(DUSK_BASE .. "mm2.lua?v=" .. tostring(os.time()))
local chunk, compileError = loadstring(source, "=Dusk_MM2_mm2")
if not chunk then
    warn("[Dusk] mm2.lua compile failed: " .. tostring(compileError))
    return
end
local ok, runtimeError = pcall(chunk)
if not ok then
    warn("[Dusk] mm2.lua failed: " .. tostring(runtimeError))
end
