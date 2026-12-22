"""Check that other movement loops yield ownership during a fling."""

import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
LUAU = (os.environ.get("LUAU_BIN") or shutil.which("luau")
        or str(Path(tempfile.gettempdir()) / "codex-luau-0.751" / "luau.exe"))


def extract(source, start, following):
    position = source.index(start)
    return source[position:source.index(following, position)]


MOCKS = r'''
local values, callbacks, threads = { Annoy = true, DodgeKnife = true }, {}, {}
local flingBusy = false
local safeFarmState = { active = false }
local farmMoveState = { generation = 0 }
local now = 100
local os = { clock = function() return now end }
local vectorMeta = {}
vectorMeta.__index = function(v, key)
    if key == "Magnitude" then return math.sqrt(v.X*v.X + v.Y*v.Y + v.Z*v.Z) end
end
vectorMeta.__sub = function(a,b) return setmetatable({X=a.X-b.X,Y=a.Y-b.Y,Z=a.Z-b.Z},vectorMeta) end
vectorMeta.__add = function(a,b) return setmetatable({X=a.X+b.X,Y=a.Y+b.Y,Z=a.Z+b.Z},vectorMeta) end
local function vector(x,y,z) return setmetatable({X=x,Y=y,Z=z},vectorMeta) end
local Vector3 = { new = vector, zero = vector(0,0,0) }
local CFrame = { new = function(x,y,z)
    if type(x) == "table" then return vector(x.X,x.Y,x.Z) end
    return vector(x,y,z)
end }
local function makeRoot()
    return { Parent = true, Position = vector(0,10,0), CFrame = vector(0,10,0), AssemblyLinearVelocity = 123, AssemblyAngularVelocity = 456 }
end
local root = makeRoot()
local character = { FindFirstChild = function(_, name) return name == "HumanoidRootPart" and root or nil end }
character.HumanoidRootPart = root
local LocalPlayer = { Character = character }
local targetRoot = { CFrame = vector(90,30,90) }
local target = { HumanoidRootPart = targetRoot, FindFirstChild = function() return targetRoot end }
local blade = { Position = vector(1,10,0) }
local knife = { Name = "ThrowingKnife", FindFirstChild = function(_, name) return name == "BladePosition" and blade or nil end }
local others = {}
local Players = { LocalPlayer = LocalPlayer, GetPlayers = function() return others end }
local game = { Players = Players }
local workspace = { GetChildren = function() return { knife } end, FindFirstChild = function() return target end }
values.Target = "Target"
local Options = setmetatable({}, { __index = function(_, name) return { GetValue = function() return values[name] end } end })
local task = { spawn = function(fn) threads[#threads+1] = coroutine.create(fn) end, wait = function() coroutine.yield(); return true end }
local function wait() coroutine.yield() end
local function capture(_, config) callbacks[config.Flag or config.Title] = config.Callback end
local Tabs = { Target = { Module = capture }, Main = { Module = capture }, Player = { Module = capture } }
local TargetSection = { Button = capture }
local stepped
local RunService = { Stepped = { Connect = function(_, fn)
    stepped = fn
    return { Disconnect = function() stepped = nil end }
end } }
local antifling
local function resumeThread(index)
    local ok, message = coroutine.resume(threads[index or #threads])
    assert(ok, message)
end
local VOID_Y, MAX_Y, LIMIT_TIME = -500, 5000, 5
local outOfBoundsStart, lastPlatformCFrame = nil, nil
local platformReads = 0
local function getPlatformPosition() platformReads += 1; return vector(5,5,5) end
'''


@unittest.skipUnless(Path(LUAU).is_file(), "Set LUAU_BIN to the Luau interpreter")
class FlingGuardTests(unittest.TestCase):
    def run_luau(self, kind, body):
        source = (ROOT / "mm2.lua").read_text(encoding="utf-8-sig")
        starts = {
            "annoy": ('Tabs.Target:Module({\n    Title = "Loop Go To Target"', 'Tabs.Target:Module({\n    Title = "Fling Sheriff"'),
            "dodge": ('Tabs.Main:Module({\n    Title = "Dodge Thrown Knife"', 'local TeleportsSection = '),
            "antifling": ('Tabs.Player:Module({\n    Title = "Anti Fling"', 'local Trade = '),
        }
        if kind == "antivoid":
            block = source[source.index("while task.wait(0.1) do", source.index("local function getPlatformPosition(")):]
            block = "threads[#threads+1] = coroutine.create(function()\n" + block + "\nend)\n"
        else:
            block = extract(source, *starts[kind])
        script_source = MOCKS + block + body + '\nprint("PASS")\n'
        with tempfile.TemporaryDirectory(prefix="mm2-guards-") as folder:
            path = Path(folder) / "check.luau"
            path.write_text(script_source, encoding="utf-8")
            result = subprocess.run([LUAU, str(path)], capture_output=True, text=True, timeout=15)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("PASS", result.stdout)

    def test_annoy_and_manual_teleport_pause_and_resume(self):
        self.run_luau("annoy", '''
callbacks.Annoy(true)
resumeThread()
local initial = root.CFrame
flingBusy = true
resumeThread()
assert(root.CFrame == initial)
callbacks["Teleport To Target"]()
assert(root.CFrame == initial)
flingBusy = false
resumeThread()
assert(root.CFrame == targetRoot.CFrame)
root.CFrame = initial
callbacks["Teleport To Target"]()
assert(root.CFrame == targetRoot.CFrame)
''')

    def test_annoy_and_manual_teleport_yield_to_active_safe_farm(self):
        self.run_luau("annoy", '''
callbacks.Annoy(true)
resumeThread()
local initial = root.CFrame
safeFarmState.active = true
resumeThread()
callbacks["Teleport To Target"]()
assert(root.CFrame == initial)
safeFarmState.active = false
resumeThread()
assert(root.CFrame == targetRoot.CFrame)
''')

    def test_dodge_does_not_start_during_fling(self):
        self.run_luau("dodge", '''
callbacks.DodgeKnife(true)
resumeThread()
local initial = root.CFrame
flingBusy = true
resumeThread()
assert(root.CFrame == initial)
flingBusy = false
resumeThread()
assert(root.CFrame.Y == 110)
resumeThread()
assert(root.CFrame.Y == 10)
''')

    def test_dodge_does_not_start_or_finish_into_active_safe_farm(self):
        self.run_luau("dodge", '''
callbacks.DodgeKnife(true)
resumeThread()
local initial = root.CFrame
safeFarmState.active = true
resumeThread()
assert(root.CFrame == initial)
safeFarmState.active = false
resumeThread()
assert(root.CFrame.Y == 110)
safeFarmState.active = true
local safeFrame = vector(0, -6, 0)
root.CFrame = safeFrame
resumeThread()
assert(root.CFrame == safeFrame)
''')

    def test_dodge_return_does_not_overwrite_running_or_completed_fling(self):
        for running in (True, False):
            with self.subTest(running=running):
                self.run_luau("dodge", f'''
callbacks.DodgeKnife(true)
resumeThread(); resumeThread()
assert(root.CFrame.Y == 110)
farmMoveState.generation += 1
flingBusy = {str(running).lower()}
local flingPosition = vector(80,40,80)
root.CFrame = flingPosition
resumeThread()
assert(root.CFrame == flingPosition)
''')

    def test_dodge_return_rejects_respawn_or_replaced_root(self):
        for replacement in ("character", "root"):
            with self.subTest(replacement=replacement):
                change = ("LocalPlayer.Character = { FindFirstChild = character.FindFirstChild }"
                          if replacement == "character" else "root = makeRoot()")
                self.run_luau("dodge", '''
callbacks.DodgeKnife(true)
resumeThread(); resumeThread()
local oldRoot, oldFrame = root, root.CFrame
''' + change + '''
local newFrame = root.CFrame
resumeThread()
assert(oldRoot.CFrame == oldFrame and root.CFrame == newFrame)
''')

    def test_antifling_keeps_target_collision_during_fling(self):
        self.run_luau("antifling", '''
local body = { CanCollide = true, IsA = function() return true end }
others = { { Character = { GetDescendants = function() return { body } end } } }
callbacks.AntiFling(true)
flingBusy = true
stepped()
assert(body.CanCollide == true)
flingBusy = false
stepped()
assert(body.CanCollide == false)
''')

    def test_antivoid_forgets_old_timer_and_waits_five_seconds_after_fling(self):
        self.run_luau("antivoid", '''
root.Position = vector(0,-600,0)
local initial = root.CFrame
lastPlatformCFrame = vector(10,20,30)
outOfBoundsStart = 1
flingBusy = true
resumeThread(); resumeThread()
assert(root.CFrame == initial and root.AssemblyLinearVelocity == 123 and outOfBoundsStart == nil)
flingBusy = false
now = 101
resumeThread()
assert(outOfBoundsStart == 101 and root.CFrame == initial)
now = 105.99
resumeThread()
assert(root.CFrame == initial)
now = 106
resumeThread()
assert(root.CFrame.Y == 24 and root.AssemblyLinearVelocity == Vector3.zero)
''')

    def test_antivoid_does_not_capture_fling_location_as_safe_platform(self):
        self.run_luau("antivoid", '''
flingBusy = true
resumeThread(); resumeThread()
assert(platformReads == 0 and lastPlatformCFrame == nil)
flingBusy = false
resumeThread()
assert(platformReads == 1 and lastPlatformCFrame.Y == 5)
''')

    def test_antivoid_yields_to_active_safe_farm_and_clears_old_timer(self):
        self.run_luau("antivoid", '''
safeFarmState.active = true
root.Position = vector(0,-600,0)
local safeFrame = root.CFrame
lastPlatformCFrame = vector(10,20,30)
outOfBoundsStart = 1
resumeThread(); resumeThread()
assert(outOfBoundsStart == nil and root.CFrame == safeFrame)
assert(root.AssemblyLinearVelocity == 123 and platformReads == 0)
root.Position = vector(0,10,0)
resumeThread()
assert(platformReads == 0 and lastPlatformCFrame.Y == 20)
safeFarmState.active = false
resumeThread()
assert(platformReads == 1)
''')


if __name__ == "__main__":
    unittest.main()
