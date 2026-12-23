"""Offline regressions using the actual functions extracted from mm2.lua.

Run with Python and --luau /absolute/path/to/luau.exe. Roblox and executor
services are mocked. The full script and its network requests never execute.
"""

import argparse
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import unittest


SOURCE = Path(__file__).resolve().parents[1] / "mm2.lua"
LUAU = (
    os.environ.get("LUAU_BIN")
    or shutil.which("luau")
    or str(Path(tempfile.gettempdir()) / "codex-luau-0.751" / "luau.exe")
)


def extract_function(source, name):
    match = re.search(
        rf"^local function {re.escape(name)}\(.*?^end[ \t]*$",
        source,
        flags=re.MULTILINE | re.DOTALL,
    )
    if match is None:
        raise AssertionError(f"Missing top-level function {name}")
    return match.group(0)


MOCKS = r'''
local testClock = 100
local os = {clock=function() return testClock end}
local Vector3 = {}
local vectorMethods = {}
local vectorMeta = {
    __index = function(v, key)
        if key == "Magnitude" then return math.sqrt(v.X*v.X + v.Y*v.Y + v.Z*v.Z) end
        return vectorMethods[key]
    end,
    __add = function(a, b) return Vector3.new(a.X+b.X, a.Y+b.Y, a.Z+b.Z) end,
    __sub = function(a, b) return Vector3.new(a.X-b.X, a.Y-b.Y, a.Z-b.Z) end,
    __mul = function(a, n) return Vector3.new(a.X*n, a.Y*n, a.Z*n) end,
}
function Vector3.new(x, y, z)
    return setmetatable({_type="Vector3", X=x or 0, Y=y or 0, Z=z or 0}, vectorMeta)
end
function vectorMethods:Dot(other) return self.X*other.X + self.Y*other.Y + self.Z*other.Z end
function vectorMethods:Lerp(other, alpha) return self + (other-self)*alpha end
Vector3.zero = Vector3.new(0, 0, 0)
local function typeof(value)
    return type(value) == "table" and value._type or type(value)
end
local CFrame = {}
local frameMeta = {}
frameMeta.__index = function(frame, key)
    if key == "UpVector" then return Vector3.new(0, math.cos(frame.Pitch or 0), math.sin(frame.Pitch or 0)) end
end
frameMeta.__mul = function(a, b)
    return setmetatable({Position=a.Position+b.Position, Pitch=(a.Pitch or 0)+(b.Pitch or 0)}, frameMeta)
end
function CFrame.new(x, y, z)
    local position = type(x) == "table" and x or Vector3.new(x, y, z)
    return setmetatable({Position=position, Pitch=0}, frameMeta)
end
function CFrame.Angles(pitch, yaw, roll)
    return setmetatable({Position=Vector3.zero, Pitch=pitch}, frameMeta)
end
local Enum = {
    PlaybackState={Playing="Playing", Completed="Completed", Cancelled="Cancelled"},
    HumanoidStateType={GettingUp="GettingUp", Physics="Physics"},
    RaycastFilterType={Exclude="Exclude"},
}
local function option(value)
    return {value=value, GetValue=function(self) return self.value end}
end
local Options = {Mode=option("Safe Mode"), AutoFarm=option(true)}
local farmMoveState = {generation=1, collisions={}}
local safeFarmState = {active=false}
local farmRoundState = {allows=function() return true end,stop=function() end}
local safeCoinCooldowns = {}
local lastTeleportedCoin = nil
local currentTween = nil
local flingBusy = false
local bagFull = false
local SAFE_FARM_COIN_RADIUS = 35
local SAFE_FARM_PATH_RADIUS = 28
local SAFE_FARM_UNDER_OFFSET = 6
local SAFE_FARM_MOVE_SPEED = 25
local FARM_MOVE_SPEED = 25
local FARM_HOP_DISTANCE = 90
local FARM_HOP_PAUSE = 0.3
local murdererPosition = nil
local function getSafeMurdererPosition() return murdererPosition end
local function TrackCoinBag() return bagFull end
local touchResets = 0
local function resetSafeTouchState() touchResets += 1 end
local events = {}
local requireHover = false
local function makeCharacter(position)
    local data = {Position=position, CFrame=CFrame.new(position), CanCollide=true, Parent=true}
    local root = setmetatable({}, {
        __index=function(_, key) return data[key] end,
        __newindex=function(_, key, value)
            if key == "CFrame" then
                if requireHover then
                    assert(data.floating, "Character lowered before hover force existed")
                    assert(data.CanCollide == false, "Character lowered before noclip")
                end
                events[#events+1] = "move"
                data.Position = value.Position
            end
            data[key] = value
        end,
    })
    data.IsA = function(_, kind) return kind == "BasePart" end
    local humanoid = {Health=100, PlatformStand=false, AutoRotate=true, WalkSpeed=16, JumpPower=50, JumpHeight=7.2}
    function humanoid:ChangeState(state) self.state = state end
    local character = {root=root}
    function character:FindFirstChild(name) return name == "HumanoidRootPart" and self.root or nil end
    function character:FindFirstChildOfClass(name) return name == "Humanoid" and humanoid or nil end
    function character:GetDescendants() return {self.root} end
    return character, humanoid, root
end
local character, humanoid, root = makeCharacter(Vector3.new(0, 20, 0))
local LocalPlayer = {Character=character}
local RaycastParams = {new=function() return {} end}
local raycastFloor = nil
local raycasts = 0
local workspace = {Raycast=function(_, origin, direction, params)
    raycasts += 1
    assert(direction.Y < 0 and params.RespectCanCollide)
    assert(params.FilterDescendantsInstances[1] == LocalPlayer.Character)
    return raycastFloor and {Position=Vector3.new(origin.X, raycastFloor, origin.Z)} or nil
end}
local roles = {}
local alive = true
local coinParts = {}
local function IsAlive() return alive end
local function getCoinParts() return coinParts end
local function BodyVelocity()
    events[#events+1] = "hover"
    LocalPlayer.Character:FindFirstChild("HumanoidRootPart").floating = true
end
local function makeCoin(position)
    local coin = {Position=position, Parent=true, attributes={}}
    function coin:IsA(kind) return kind == "BasePart" end
    function coin:FindFirstChild() return nil end
    function coin:GetAttribute(key) return self.attributes[key] end
    return coin
end
local coin = makeCoin(Vector3.new(100, 26, 0))
local waitHook = nil
local waits = 0
local task = {}
function task.wait(duration)
    waits += 1
    assert(waits < 100, "Wait loop failed to terminate")
    assert(waitHook, "Unexpected task.wait")
    waitHook(duration)
end
local function makeMove()
    local move = {PlaybackState=Enum.PlaybackState.Playing}
    function move:Cancel() self.PlaybackState=Enum.PlaybackState.Cancelled end
    return move
end
local tweenFrames = {}
local pendingFrame = nil
local function tween_teleport(frame, speed)
    tweenFrames[#tweenFrames+1] = frame
    pendingFrame = frame
    local move = makeMove()
    move.duration = math.clamp((frame.Position-root.Position).Magnitude / speed,0.15,5)
    currentTween = move
    return move
end
local function completeTween()
    root.CFrame = pendingFrame
    currentTween.PlaybackState = Enum.PlaybackState.Completed
    currentTween = nil
end
local function near(a, b) assert(math.abs(a-b) < 0.00001, tostring(a).." ~= "..tostring(b)) end
'''


FUNCTIONS = (
    "applyFarmNoclip", "restoreFarmCollisions", "isSafeFarmMode",
    "getCoinPosition", "horizontalDistance", "pointSegmentDistance2D",
    "safeCoinPosition", "findCoin", "clearSafeFarmState", "safeFarmHeight", "restoreSafeFarm",
    "applySafeFarm", "isFiniteVector3", "waitForFarmTween",
    "cancelFarmTween", "safeFarmTravel",
)


class FarmRegressions(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.source = SOURCE.read_text(encoding="utf-8-sig")
        cls.functions = "\n\n".join(extract_function(cls.source, name) for name in FUNCTIONS)

    def run_luau(self, body):
        with tempfile.TemporaryDirectory(prefix="mm2-farm-test-") as folder:
            harness = Path(folder) / "farm_regression.luau"
            harness.write_text(MOCKS + "\n" + self.functions + "\n" + body, encoding="utf-8")
            result = subprocess.run(
                [LUAU, str(harness)], capture_output=True, text=True, timeout=10, check=False
            )
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_coin_and_path_safety(self):
        cases = {
            "unknown murderer": "assert(safeCoinPosition(Vector3.new(10,0,0), Vector3.zero, nil))",
            "coin inside radius": "assert(not safeCoinPosition(Vector3.new(20,0,0), Vector3.new(100,0,0), Vector3.zero))",
            "coin radius boundary": "assert(safeCoinPosition(Vector3.new(35,0,0), Vector3.new(60,0,0), Vector3.zero))",
            "vertical separation ignored": "assert(not safeCoinPosition(Vector3.new(20,-1000,0), Vector3.new(100,-1000,0), Vector3.zero))",
            "path crosses murderer": "assert(not safeCoinPosition(Vector3.new(100,0,0), Vector3.zero, Vector3.new(50,0,0)))",
            "path outside radius": "assert(safeCoinPosition(Vector3.new(100,0,0), Vector3.zero, Vector3.new(50,0,28)))",
            "escape away from murderer": "assert(safeCoinPosition(Vector3.new(100,0,0), Vector3.new(10,0,0), Vector3.zero))",
            "escape through murderer blocked": "assert(not safeCoinPosition(Vector3.new(-100,0,0), Vector3.new(10,0,0), Vector3.zero))",
            "zero separation blocked": "assert(not safeCoinPosition(Vector3.new(100,0,0), Vector3.zero, Vector3.zero))",
            "degenerate segment": "near(pointSegmentDistance2D(Vector3.new(3,50,4), Vector3.zero, Vector3.zero), 5)",
        }
        for name, body in cases.items():
            with self.subTest(name=name):
                self.run_luau(body)

    def test_hover_precedes_lowering_and_entry_is_idempotent(self):
        self.run_luau(r'''
requireHover = true
local home = root.CFrame
applySafeFarm(character, humanoid, root)
assert(events[1] == "hover")
near(root.Position.Y, 14)
near(root.CFrame.Pitch, -math.pi/2)
assert(humanoid.PlatformStand and not humanoid.AutoRotate)
assert(safeFarmState.home == home and safeFarmState.active)
assert(farmMoveState.collisions[root] == true and root.CanCollide == false)
applySafeFarm(character, humanoid, root)
near(root.Position.Y, 14)
assert(safeFarmState.home == home)
requireHover = false
restoreSafeFarm()
restoreFarmCollisions()
near(root.Position.Y, 20)
assert(not humanoid.PlatformStand and humanoid.AutoRotate and root.CanCollide)
assert(not safeFarmState.active)
''')

    def test_find_coin_filters_dangerous_routes_and_cooldowns(self):
        self.run_luau(r'''
murdererPosition = Vector3.new(60,20,0)
local nearMurderer = makeCoin(Vector3.new(40,26,0))
local blockedPath = makeCoin(Vector3.new(120,26,0))
local coolingDown = makeCoin(Vector3.new(10,26,-10))
local safeCoin = makeCoin(Vector3.new(0,26,100))
safeCoinCooldowns[coolingDown] = os.clock()+60
coinParts = {nearMurderer, blockedPath, coolingDown, safeCoin}
assert(findCoin(root, "closest") == safeCoin)
assert(findCoin(root, "random") == safeCoin)
coinParts = {nearMurderer, blockedPath, coolingDown}
assert(findCoin(root, "closest") == nil)
safeCoinCooldowns[coolingDown] = os.clock()-1
assert(findCoin(root, "closest") == coolingDown)
''')

    def test_find_coin_preserves_nearest_and_rejects_dead_character(self):
        self.run_luau(r'''
murdererPosition = Vector3.new(60,20,0)
local nearMurderer = makeCoin(Vector3.new(40,26,0))
local safeCoin = makeCoin(Vector3.new(0,26,100))
coinParts = {nearMurderer, safeCoin}
assert(findCoin(root, "closest") == safeCoin)
Options.Mode.value = "Nearest"
assert(findCoin(root, "closest") == nearMurderer)
alive = false
assert(findCoin(root, "closest") == nil)
assert(findCoin(nil, "closest") == nil)
''')

    def test_safe_wait_uses_floor_once_and_restores_state(self):
        self.run_luau(r'''
raycastFloor = 17
local home = root.CFrame
applySafeFarm(character, humanoid, root)
near(root.Position.Y, 11)
for _ = 1, 20 do applySafeFarm(character, humanoid, root) end
near(root.Position.Y, 11)
assert(raycasts == 1 and safeFarmState.home == home)
restoreSafeFarm()
assert(root.CFrame == home and root.CanCollide == true)
assert(humanoid.PlatformStand == false and humanoid.AutoRotate == true)
assert(safeFarmState.lastPosition == nil and safeFarmState.updatedAt == nil)
''')

    def test_rotation_only_never_rebases_or_cancels_current_tween(self):
        self.run_luau(r'''
applySafeFarm(character, humanoid, root)
local home = safeFarmState.home
local move = makeMove()
currentTween = move
lastTeleportedCoin = coin
safeCoinCooldowns[coin] = testClock + 8
root.CFrame = CFrame.new(root.Position)
applySafeFarm(character, humanoid, root)
near(root.Position.Y, 14)
near(root.CFrame.Pitch, -math.pi/2)
assert(currentTween == move and move.PlaybackState == Enum.PlaybackState.Playing)
assert(safeFarmState.home == home and farmMoveState.generation == 1)
assert(lastTeleportedCoin == coin and safeCoinCooldowns[coin] == testClock+8)
assert(raycasts == 1)
''')

    def test_repeated_idle_vertical_corrections_and_tilts_do_not_drift(self):
        self.run_luau(r'''
raycastFloor = 17
applySafeFarm(character, humanoid, root)
local home = safeFarmState.home
near(root.Position.Y, 11)
for step = 1, 30 do
    testClock += 1/60
    root.CFrame = CFrame.new(root.Position.X, 19, root.Position.Z)
        * CFrame.Angles(step%2 == 0 and 0 or -math.pi/2,0,0)
    applySafeFarm(character, humanoid, root)
    near(root.Position.Y, 11)
    near(root.CFrame.Pitch, -math.pi/2)
    assert(safeFarmState.home == home and safeFarmState.holdY == 11)
    assert(farmMoveState.generation == 1 and raycasts == 1)
end
restoreSafeFarm()
assert(root.CFrame == home)
''')

    def test_inflight_vertical_correction_uses_scheduled_height_and_keeps_trip(self):
        self.run_luau(r'''
applySafeFarm(character, humanoid, root)
local home = safeFarmState.home
local move = makeMove()
currentTween = move
safeFarmState.travel = {move=move,fromY=14,toY=22,startedAt=testClock,duration=4}
lastTeleportedCoin = coin
for step = 1, 20 do
    testClock += 0.1
    local expectedY = 14 + step*0.2
    root.CFrame = CFrame.new(root.Position.X, expectedY+8, root.Position.Z)
    root.AssemblyLinearVelocity = Vector3.new(0,100,0)
    root.AssemblyAngularVelocity = Vector3.new(10,10,10)
    applySafeFarm(character, humanoid, root)
    near(root.Position.Y, expectedY)
    near(root.CFrame.Pitch, -math.pi/2)
    near(root.AssemblyLinearVelocity.Magnitude, 0)
    near(root.AssemblyAngularVelocity.Magnitude, 0)
    assert(safeFarmState.home == home and lastTeleportedCoin == coin)
    assert(currentTween == move and move.PlaybackState == Enum.PlaybackState.Playing)
    assert(farmMoveState.generation == 1 and raycasts == 1)
end
''')

    def test_replaced_root_in_same_character_gets_fresh_safe_entry(self):
        self.run_luau(r'''
applySafeFarm(character, humanoid, root)
local originalRoot = root
local replacementCharacter, _, replacementRoot = makeCharacter(Vector3.new(500,80,500))
character.root = replacementRoot
local spawn = replacementRoot.CFrame
applySafeFarm(character, humanoid, replacementRoot)
near(replacementRoot.Position.Y, 74)
assert(safeFarmState.root == replacementRoot and safeFarmState.home == spawn)
applySafeFarm(character, humanoid, replacementRoot)
near(replacementRoot.Position.Y, 74)
restoreSafeFarm()
assert(replacementRoot.CFrame == spawn)
near(originalRoot.Position.Y,14)
''')

    def test_cancelled_and_replaced_tweens_freeze_last_commanded_height(self):
        for interruption in ("move:Cancel(); currentTween = nil", "currentTween = makeMove()"):
            with self.subTest(interruption=interruption):
                self.run_luau(r'''
applySafeFarm(character, humanoid, root)
local home = safeFarmState.home
local move = makeMove()
currentTween = move
safeFarmState.travel = {move=move,fromY=14,toY=22,startedAt=testClock,duration=4}
testClock += 0.2
applySafeFarm(character, humanoid, root)
near(root.Position.Y,14.4)
''' + interruption + r'''
testClock += 3
applySafeFarm(character, humanoid, root)
near(root.Position.Y,14.4)
testClock += 10
applySafeFarm(character, humanoid, root)
near(root.Position.Y,14.4)
assert(safeFarmState.home == home and farmMoveState.generation == 1)
''')

    def test_real_cancelled_trip_releases_plan_without_height_drift(self):
        self.run_luau(r'''
applySafeFarm(character, humanoid, root)
local home = safeFarmState.home
coin.Position = Vector3.new(90,28,0)
local frozenY
waitHook = function(duration)
    assert(duration == nil)
    local travel = safeFarmState.travel
    assert(travel and travel.move == currentTween)
    near(travel.duration,currentTween.duration)
    testClock += 0.1
    frozenY = travel.fromY + (travel.toY-travel.fromY) * 0.1/travel.duration
    root.CFrame = CFrame.new(root.Position.X,frozenY+8,root.Position.Z)
    applySafeFarm(character,humanoid,root)
    near(root.Position.Y,frozenY)
    currentTween:Cancel()
    currentTween = nil
end
assert(not safeFarmTravel(Vector3.new(90,22,0),root,32,true,coin))
assert(safeFarmState.travel == nil and safeFarmState.home == home)
near(safeFarmState.holdY,frozenY)
testClock += 5
applySafeFarm(character,humanoid,root)
near(root.Position.Y,frozenY)
near(root.CFrame.Pitch,-math.pi/2)
''')

    def test_restore_does_not_move_an_unobserved_replacement_root(self):
        self.run_luau(r'''
applySafeFarm(character,humanoid,root)
local _,_,replacement = makeCharacter(Vector3.new(500,80,500))
character.root = replacement
local replacementFrame = replacement.CFrame
replacement.AssemblyLinearVelocity = Vector3.new(1,2,3)
restoreSafeFarm()
assert(replacement.CFrame == replacementFrame)
near(replacement.AssemblyLinearVelocity.Y,2)
assert(not safeFarmState.active and safeFarmState.root == nil)
''')

    def test_relocation_between_hops_invalidates_the_previous_trip(self):
        self.run_luau(r'''
applySafeFarm(character,humanoid,root)
coin.Position = Vector3.new(270,20,0)
waitHook = function(duration)
    if duration == nil then
        completeTween()
    else
        root.CFrame = CFrame.new(500,80,500)
        applySafeFarm(character,humanoid,root)
    end
end
assert(not safeFarmTravel(Vector3.new(270,14,0),root,32,true,coin))
assert(#tweenFrames == 1 and farmMoveState.generation == 2)
near(root.Position.Y,74)
near(safeFarmState.home.Position.Y,80)
''')

    def test_server_spawn_rebases_return_point_and_cancels_old_trip(self):
        self.run_luau(r'''
applySafeFarm(character, humanoid, root)
local move = makeMove()
currentTween = move
local spawn = CFrame.new(200,80,10)
root.CFrame = spawn
raycastFloor = 77
lastTeleportedCoin = coin
applySafeFarm(character, humanoid, root)
assert(move.PlaybackState == Enum.PlaybackState.Cancelled and currentTween == nil)
assert(farmMoveState.generation == 2 and lastTeleportedCoin == nil)
assert(safeFarmState.home == spawn)
near(root.Position.Y, 71)
near(root.CFrame.Pitch, -math.pi/2)
applySafeFarm(character, humanoid, root)
near(root.Position.Y, 71)
restoreSafeFarm()
assert(root.CFrame == spawn)
''')

    def test_safe_respawn_captures_new_character_once(self):
        self.run_luau(r'''
applySafeFarm(character, humanoid, root)
local replacement, replacementHumanoid, replacementRoot = makeCharacter(Vector3.new(500,50,500))
LocalPlayer.Character = replacement
local spawn = replacementRoot.CFrame
applySafeFarm(replacement, replacementHumanoid, replacementRoot)
near(replacementRoot.Position.Y, 44)
applySafeFarm(replacement, replacementHumanoid, replacementRoot)
near(replacementRoot.Position.Y, 44)
assert(safeFarmState.character == replacement and safeFarmState.home == spawn)
restoreSafeFarm()
assert(replacementRoot.CFrame == spawn and replacementRoot.CanCollide)
assert(not replacementHumanoid.PlatformStand and replacementHumanoid.AutoRotate)
''')

    def test_wait_to_round_spawn_then_collect_route_stays_below_floor(self):
        self.run_luau(r'''
local xpFullState = {active=false}
''' + extract_function(self.source, "NoclipLoop") + r'''
alive = false
raycastFloor = 17
NoclipLoop()
near(root.Position.Y, 20)
assert(not safeFarmState.active)
root.CFrame = CFrame.new(200,80,10)
raycastFloor = 77
alive = true
NoclipLoop()
near(root.Position.Y, 71)
coin.Position = Vector3.new(380,77,10)
waitHook = function(duration)
    if duration == nil then
        local before = root.Position
        for frame = 1, 20 do
            root.CFrame = CFrame.new(before:Lerp(pendingFrame.Position, frame/20))
                * CFrame.Angles(-math.pi/2,0,0)
            NoclipLoop()
        end
        completeTween()
    else
        NoclipLoop()
    end
end
assert(safeFarmTravel(Vector3.new(380,71,10), root, 32, true, coin))
for _, frame in ipairs(tweenFrames) do
    near(frame.Position.Y, 71)
    near(frame.Pitch, -math.pi/2)
end
NoclipLoop()
near(root.Position.Y, 71)
assert(safeFarmState.home.Position.Y == 80)
''')

    def test_lobby_idle_guard_keeps_living_character_standing(self):
        setup = r'''
alive = false
farmRoundState.allows=function() return false end
local stops=0
farmRoundState.stop=function() stops+=1 end
local xpFullState = {character=character, active=false, completed=false}
local function clearXpFullState() error("Unexpected XP state reset") end
local Murderer = nil
local function findMurdererPlayer() return nil end
local function DestroyBody() end
'''
        self.run_luau(setup + extract_function(self.source, "AutoFarm") + r'''
AutoFarm()
assert(not safeFarmState.active and not humanoid.PlatformStand and not root.floating)
near(root.Position.Y, 20)
AutoFarm()
assert(stops==2)
near(root.Position.Y, 20)
''')

    def test_noclip_step_hovers_in_round_and_respects_motion_owners(self):
        setup = r'''
alive = true
local xpFullState = {active=false}
'''
        self.run_luau(setup + extract_function(self.source, "NoclipLoop") + r'''
NoclipLoop()
near(root.Position.Y, 14)
assert(root.floating and humanoid.PlatformStand and not root.CanCollide)
local eventCount = #events
flingBusy = true
NoclipLoop()
assert(#events == eventCount)
flingBusy = false
xpFullState.active = true
NoclipLoop()
assert(#events == eventCount)
xpFullState.active = false
Options.AutoFarm.value = false
NoclipLoop()
assert(#events == eventCount)
''')

    def test_tween_interruptions(self):
        cases = {
            "murderer approaches coin": "murdererPosition = coin.Position",
            "murderer approaches path": "murdererPosition = Vector3.new(50, 20, 0)",
            "autofarm disabled": "Options.AutoFarm.value = false",
            "mode changed": "Options.Mode.value = 'Nearest'",
            "generation changed": "farmMoveState.generation += 1",
            "respawn": "LocalPlayer.Character = makeCharacter(Vector3.zero)",
            "character died": "humanoid.Health = 0",
            "bag filled": "bagFull = true",
            "coin removed": "coin.Parent = nil",
            "coin collected": "coin.attributes.Collected = true",
            "fling began": "flingBusy = true",
        }
        for name, mutation in cases.items():
            with self.subTest(name=name):
                self.run_luau("local move = makeMove()\ncurrentTween = move\n"
                    + "waitHook = function() " + mutation + " end\n"
                    + "assert(not waitForFarmTween(move, character, 25, 1, true, coin))\n"
                    + "assert(waits == 1)\n")

    def test_tween_completion_cancel_and_timeout(self):
        self.run_luau(r'''
local move = makeMove()
currentTween = move
waitHook = function()
    move.PlaybackState = Enum.PlaybackState.Completed
    currentTween = nil
end
assert(waitForFarmTween(move, character, 25, 1, true, coin))
move.PlaybackState = Enum.PlaybackState.Cancelled
assert(not waitForFarmTween(move, character, 25, 1, true, coin))
currentTween = move
assert(not waitForFarmTween(move, character, -1, 1, true, coin))
cancelFarmTween(move)
assert(currentTween == nil and move.PlaybackState == Enum.PlaybackState.Cancelled)
''')

    def test_travel_keeps_under_coin_orientation(self):
        self.run_luau(r'''
coin.Position = Vector3.new(270, 26, 0)
waitHook = function(duration)
    if duration == nil then completeTween() end
end
assert(safeFarmTravel(Vector3.new(270,20,0), root, 32, true, coin))
assert(#tweenFrames == 3)
local previous = Vector3.new(0,20,0)
for _, frame in ipairs(tweenFrames) do
    assert((frame.Position-previous).Magnitude <= 90.00001)
    near(frame.Position.Y, 20)
    near(frame.Pitch, -math.pi/2)
    previous = frame.Position
end
near(root.Position.X, 270)
''')

    def test_respawn_during_hop_pause_stops_old_travel(self):
        self.run_luau(r'''
coin.Position = Vector3.new(270,26,0)
local replacement, _, replacementRoot = makeCharacter(Vector3.new(500,50,500))
waitHook = function(duration)
    if duration == nil then
        completeTween()
    else
        near(duration, FARM_HOP_PAUSE)
        LocalPlayer.Character = replacement
    end
end
assert(not safeFarmTravel(Vector3.new(270,20,0), root, 32, true, coin))
assert(#tweenFrames == 1)
near(replacementRoot.Position.X, 500)
near(replacementRoot.Position.Y, 50)
''')

    def test_dropdown_is_the_only_safe_mode_control(self):
        dropdown = re.search(
            r'AutoFarmModule:Dropdown\(\{.*?^\}\)', self.source, re.MULTILINE | re.DOTALL
        )
        self.assertIsNotNone(dropdown)
        self.assertRegex(dropdown.group(0), r'Values\s*=\s*\{[^}]*"Safe Mode"')
        self.assertNotRegex(self.source, r'Flag\s*=\s*"SafeFarm"')
        self.assertNotIn("Options.SafeFarm", self.source)
        self.run_luau(r'''
assert(isSafeFarmMode())
Options.Mode.value = "Nearest"
assert(not isSafeFarmMode())
Options.Mode = nil
assert(not isSafeFarmMode())
''')


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--luau", default=LUAU, help="Luau CLI executable (or LUAU_BIN)")
    parser.add_argument("--source", type=Path, default=SOURCE, help="mm2.lua path")
    args, unittest_args = parser.parse_known_args()
    LUAU, SOURCE = args.luau, args.source.resolve()
    unittest.main(argv=[sys.argv[0], *unittest_args])
