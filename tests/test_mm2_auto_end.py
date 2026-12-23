"""Behavior checks for extracted MM2 round-end and farm transitions."""

import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]
SOURCE = (ROOT / "mm2.lua").read_text(encoding="utf-8-sig")
LUAU = (
    os.environ.get("LUAU_BIN")
    or shutil.which("luau")
    or str(Path(tempfile.gettempdir()) / "codex-luau-0.751" / "luau.exe")
)


def extract(start, following):
    offset = SOURCE.index(start)
    return SOURCE[offset:SOURCE.index(following, offset)]


AUTO_FARM = extract("local function AutoFarm()", "local function ManageHighlights()")
AUTO_END = extract("local autoEndRoundRun = 0", "local targetOptions = {}")
FLING = extract("flingTarget = function(player, allowDead, deadline)", "local function flingRole(")
CLEAR_XP = extract("local function clearXpFullState(character)", "local function findSheriffPlayer()")
ROLE_DEAD = extract("local function roleDead(entry)", "local function normalizeRoleEntry(entry)")
FARM_UI = extract(
    "local AutoFarmModule = Tabs.Main:Module({",
    'Tabs.Main:Module({\n    Title = "Automatically Grab Gun"',
)

COMMON = r'''
local calls = { restore = 0, destroy = 0, reset = 0, xp = 0, fling = 0, safe = 0 }
local values = { Mode = "Safe Mode", AutoFarm = true, AutoEndRound = true }
local Options = setmetatable({}, { __index = function(_, key)
    return { GetValue = function() return values[key] == nil and false or values[key] end }
end })
local root = { Parent = true, AssemblyLinearVelocity = 2, AssemblyAngularVelocity = 3 }
local humanoid = { Health = 100 }
local character = {}
function character:FindFirstChild(name) if name == "HumanoidRootPart" then return root end end
function character:FindFirstChildOfClass() return humanoid end
local attributes = {}
local LocalPlayer = { Character = character, Name = "Local", GetAttribute = function(_, key) return attributes[key] end }
local roles = { Local = {} }
local Murderer, Sheriff = "Murderer", "Sheriff"
local killerHumanoid = { Health = 100 }
local killer = { Name = "Murderer", Character = { FindFirstChildOfClass = function() return killerHumanoid end } }
local killerAvailable, alive, bagFull = true, true, true
local function findMurdererPlayer() return killerAvailable and killer or nil end
local function getSafeMurdererPosition() return nil end
local function IsAlive() return alive end
local function TrackCoinBag() return bagFull end
local mapAvailable = true
local function TargetModel() return mapAvailable end
local function getCoinContainer() return mapAvailable end
local function getCoinParts() return {} end
local farmRoundState = {allows=function() return true end}

local safeFarmState = { active = true }
local farmMoveState = { generation = 0, collisions = {} }
local xpFullState = { active = false, completed = false, character = character }
local currentTween, lastTeleportedCoin, flingBusy = nil, {}, false
function farmRoundState.stop()
    if currentTween then currentTween:Cancel();currentTween=nil end
    calls.restore+=safeFarmState.active and 1 or 0
    calls.destroy+=1
    safeFarmState.active=false
end
local function restoreSafeFarm() calls.restore += 1; safeFarmState.active = false end
local function DestroyBody() calls.destroy += 1 end
local function resetCharacter() calls.reset += 1 end
local function isSafeFarmMode() return values.Mode == "Safe Mode" end
local function applySafeFarm() calls.safe += 1 end
local function handleXpBagFull() calls.xp += 1; return true end
local function findCoin() return nil end
local function flingRole(_, target, allowDead)
    assert(target == killer.Name and allowDead == true)
    calls.fling += 1
end
local MURDERER_ROLES = { Murderer = true }
local spawned = {}
local task = { spawn = function(fn) spawned[#spawned + 1] = coroutine.create(fn) end, wait = function() coroutine.yield() end }
local AutoFarmModule = { Toggle = function(_, config) values.callback = config.Callback end }
local function resumeWorker()
    local ok, message = coroutine.resume(spawned[#spawned])
    assert(ok, message)
end
local function resetSafeTouchState() end
local function restoreFarmCollisions() end
local safeCoinCooldowns = {}
local function NoclipLoop() end
local Noclipping
local RunService = { Stepped = { Connect = function() return { Disconnect = function() end } end } }
local callbacks = {}
local Tabs = { Main = { Module = function(_, config)
    callbacks.AutoFarm = config.Callback
    return { Dropdown = function(_, dropdown) callbacks.Mode = dropdown.Callback end }
end } }
local function firetouchinterest() end
local caught = {}
local nativePcall = pcall
local function pcall(fn, ...)
    local result = table.pack(nativePcall(fn, ...))
    if not result[1] then caught[#caught + 1] = result[2] end
    return table.unpack(result, 1, result.n)
end
'''

@unittest.skipUnless(Path(LUAU).is_file(), "Set LUAU_BIN to the Luau interpreter")
class AutoEndTests(unittest.TestCase):
    def run_luau(self, body, pieces=()):
        source = COMMON + CLEAR_XP + ROLE_DEAD + "\n".join(pieces) + body
        source += '\nassert(#caught == 0, tostring(caught[1]))\nprint("PASS")\n'
        with tempfile.TemporaryDirectory(prefix="mm2-auto-end-") as folder:
            script = Path(folder) / "check.luau"
            script.write_text(source, encoding="utf-8")
            result = subprocess.run([LUAU, str(script)], capture_output=True, text=True, timeout=15)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("PASS", result.stdout)

    def test_full_bag_waits_for_auto_end_without_reset(self):
        self.run_luau('''
AutoFarm()
assert(calls.reset == 0 and calls.xp == 0)
assert(calls.restore == 0 and calls.destroy == 0 and calls.safe == 0)
''', (AUTO_FARM,))

    def test_full_bag_preserves_normal_reset_and_xp_modes(self):
        self.run_luau('''
values.AutoEndRound = false
values.Mode = "Nearest"
AutoFarm()
assert(calls.reset == 1)
values.Mode = "Nearest + XP Farm"
AutoFarm()
assert(calls.xp == 1 and calls.reset == 1)
''', (AUTO_FARM,))

    def test_safe_full_bag_without_auto_end_keeps_hovering(self):
        self.run_luau('''
values.AutoEndRound = false
values.Mode = "Safe Mode"
for _ = 1, 3 do AutoFarm() end
assert(calls.safe == 3)
assert(calls.reset == 0 and calls.restore == 0 and calls.destroy == 0 and calls.xp == 0)
''', (AUTO_FARM,))

    def test_dead_character_stops_safe_farm_and_clears_body(self):
        self.run_luau('''
alive = false
values.Mode = "Safe Mode"
safeFarmState.active = true
AutoFarm()
assert(calls.restore == 1 and calls.destroy == 1)
assert(calls.safe == 0 and calls.reset == 0)
''', (AUTO_FARM,))

    def test_farm_is_suspended_during_fling_and_resumes_after(self):
        self.run_luau('''
flingBusy = true
AutoFarm()
assert(calls.restore == 0 and calls.destroy == 0 and calls.reset == 0)
flingBusy = false
bagFull = false
AutoFarm()
assert(calls.safe == 1)
''', (AUTO_FARM,))

    def test_auto_end_normalizes_role_death_values(self):
        self.run_luau('''
bagFull = false
roles.Local = { Killed = 0, Dead = "false" }
values.callback(true)
resumeWorker(); resumeWorker()
assert(calls.fling == 0)
roles.Local.Dead = "true"
resumeWorker()
assert(calls.fling == 1)
values.AutoEndRound = false
resumeWorker()
assert(coroutine.status(spawned[#spawned]) == "dead")
''', (AUTO_END,))

    def test_auto_end_detects_full_bag_health_and_alive_attribute(self):
        self.run_luau('''
values.callback(true)
resumeWorker(); resumeWorker()
assert(calls.xp == 1 and calls.fling == 0)
bagFull = false
humanoid.Health = 0
resumeWorker()
assert(calls.fling == 1 and calls.xp == 1)
humanoid.Health = 100
attributes.Alive = false
resumeWorker()
assert(calls.fling == 2 and calls.xp == 1)
''', (AUTO_END,))

    def test_enable_auto_end_clears_old_xp_and_cancels_old_worker(self):
        self.run_luau('''
xpFullState.active = true
xpFullState.completed = true
values.callback(true)
assert(not xpFullState.active and not xpFullState.completed)
resumeWorker()
local old = spawned[1]
values.callback(false)
values.callback(true)
local ok, message = coroutine.resume(old)
assert(ok, message)
assert(coroutine.status(old) == "dead" and calls.fling == 0)
resumeWorker(); resumeWorker()
assert(calls.xp == 1 and calls.fling == 0)
''', (AUTO_END,))

    def test_auto_end_routes_each_farm_mode_through_xp(self):
        self.run_luau('''
values.callback(true)
resumeWorker()
for index, mode in ipairs({ "Safe Mode", "Nearest", "Randomize", "Nearest + XP Farm" }) do
    values.Mode = mode
    resumeWorker()
    assert(calls.xp == index and calls.fling == 0)
end
''', (AUTO_END,))

    def test_worker_continues_active_xp_and_death_preempts_it(self):
        self.run_luau('''
bagFull = false
values.callback(true)
resumeWorker()
xpFullState.active = true
resumeWorker()
assert(calls.xp == 1)
roles.Local.Killed = true
resumeWorker()
assert(calls.fling == 1 and calls.xp == 1 and not xpFullState.active)
''', (AUTO_END,))

    def test_worker_releases_xp_state_when_round_or_murderer_disappears(self):
        self.run_luau('''
values.callback(true)
resumeWorker()
xpFullState.active = true
mapAvailable = false
resumeWorker()
assert(not xpFullState.active and calls.xp == 0)
mapAvailable = true
xpFullState.active = true
killerAvailable = false
resumeWorker()
assert(not xpFullState.active and calls.xp == 0)
killerAvailable = true
xpFullState.active = true
killerHumanoid.Health = 0
resumeWorker()
assert(not xpFullState.active and calls.xp == 0)
''', (AUTO_END,))

    def test_auto_farm_yields_to_worker_even_with_combat_options_enabled(self):
        self.run_luau('''
values.KillM = true
values.KillAll = true
values.AutoShoot = true
Murderer = LocalPlayer.Name
Sheriff = LocalPlayer.Name
for _, mode in ipairs({ "Safe Mode", "Nearest", "Randomize", "Nearest + XP Farm" }) do
    values.Mode = mode
    AutoFarm()
    assert(calls.reset == 0 and calls.xp == 0 and calls.safe == 0)
end
''', (AUTO_FARM,))

    def test_toggle_and_mode_changes_reset_xp_state(self):
        self.run_luau('''
xpFullState.active, xpFullState.completed = true, true
callbacks.AutoFarm(false)
assert(not xpFullState.active and not xpFullState.completed)
xpFullState.active, xpFullState.completed = true, true
callbacks.Mode("Safe Mode")
assert(not xpFullState.active and not xpFullState.completed)
assert(farmMoveState.generation == 2)
''', (FARM_UI,))

    def test_fling_owns_motion_until_cleanup_and_invalidates_old_trip(self):
        self.run_luau('''
local canceled = false
currentTween = { Cancel = function() canceled = true end }
local home = {}
root.CFrame = home
local flingLastAt = {}
local flingRuntime = {}
local captured, cleaned = nil, false
local function canFling() return true end
local function captureFlingState(player)
    assert(player == killer and calls.restore == 1 and calls.destroy == 1)
    assert(root.CFrame == home)
    captured = { character = character, root = root, home = home }
    return captured
end
local function settleFlingState() error("Unexpected emergency cleanup") end
local function cleanupFlingState(state)
    assert(flingBusy and state == captured and state.root == root)
    assert(state.character == character and state.home == home)
    assert(flingTarget(killer, true) == false)
    AutoFarm()
    assert(calls.safe == 0)
    root.CFrame = state.home
    root.AssemblyLinearVelocity = 0
    root.AssemblyAngularVelocity = 0
    cleaned = true
    return true
end
local function runFling(player, allowDead, state)
    assert(player == killer and allowDead == true and state == captured)
    assert(flingBusy and canceled and currentTween == nil and lastTeleportedCoin == nil)
    assert(calls.restore == 1 and calls.destroy == 1 and farmMoveState.generation == 1)
    assert(flingTarget(killer, true) == false)
    AutoFarm()
    assert(calls.safe == 0)
    root.CFrame = {}
    root.AssemblyLinearVelocity = 999
    return true
end
''' + FLING + '''
assert(flingTarget(killer, true) == true)
assert(cleaned and not flingBusy and root.CFrame == home)
assert(root.AssemblyLinearVelocity == 0 and root.AssemblyAngularVelocity == 0)
assert(flingLastAt[killer] ~= nil)
bagFull = false
AutoFarm()
assert(calls.safe == 1)
''', (AUTO_FARM,))



if __name__ == "__main__":
    unittest.main()
