"""Exercise the MM2 XP state machine with the production Luau functions."""

import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]
LUAU = (
    os.environ.get("LUAU_BIN")
    or shutil.which("luau")
    or str(Path(tempfile.gettempdir()) / "codex-luau-0.751" / "luau.exe")
)


def extract(source, start, following):
    offset = source.index(start)
    return source[offset:source.index(following, offset)]


MOCKS = r'''
local now = 100
local os = { clock = function() return now end }
local calls = { restore = 0, destroy = 0, reset = 0, equip = 0, shoot = 0, grab = 0, canceled = 0, flings = {} }
local caught = {}
local nativePcall = pcall
local function pcall(fn, ...)
    local result = table.pack(nativePcall(fn, ...))
    if not result[1] then caught[#caught + 1] = result[2] end
    return table.unpack(result, 1, result.n)
end
local root = { Parent = true }
local humanoid = { Health = 100 }
local character = {}
function character:FindFirstChildOfClass() return humanoid end
function character:FindFirstChild(name) return name == "HumanoidRootPart" and root or nil end
local attributes = {}
local LocalPlayer = { Name = "Local", Character = character, GetAttribute = function(_, key) return attributes[key] end }
local roles = { Local = { Role = "Innocent" }, Sheriff = { Role = "Sheriff" }, Murderer = { Role = "Murderer" } }
local sheriffHumanoid, murdererHumanoid = { Health = 100 }, { Health = 100 }
local sheriff = { Name = "Sheriff", Character = { FindFirstChildOfClass = function() return sheriffHumanoid end } }
local murderer = { Name = "Murderer", Character = { FindFirstChildOfClass = function() return murdererHumanoid end } }
local hasGun, gunDrop, sheriffAvailable, murdererAvailable, alive = false, false, true, true, true
local function roleDead(role)
    return role and (role.Dead == true or role.Dead == 1 or role.Dead == "true"
        or role.Killed == true or role.Killed == 1 or role.Killed == "true") or false
end
local function IsAlive() return alive and not roleDead(roles.Local) and attributes.Alive ~= false and humanoid.Health > 0 end
local function findMurdererPlayer() return murdererAvailable and murderer or nil end
local function findSheriffPlayer() return sheriffAvailable and sheriff or nil end
local function playerHasGun(player) assert(player == LocalPlayer); return hasGun end
local function equipGun() calls.equip += 1; return true end
local function ShootMurderer(blatant) assert(blatant == true); calls.shoot += 1 end
local function findGunDrop() return gunDrop end
local function grabDroppedGun(part) assert(part == root); calls.grab += 1; return true end
local function flingTarget(player, allowDead, deadline)
    calls.flings[#calls.flings + 1] = { player = player, allowDead = allowDead, time = now, deadline = deadline }
    return true
end
local function resetCharacter() calls.reset += 1 end
local safeFarmState = { active = true }
local function restoreSafeFarm() calls.restore += 1; safeFarmState.active = false end
local function DestroyBody() calls.destroy += 1 end
local currentTween = { Cancel = function() calls.canceled += 1 end }
local lastTeleportedCoin = {}
local farmMoveState = { generation = 0 }
local flingBusy = false
local values = { AutoEndRound = true, AutoFarm = true, KillM = false, Mode = "Safe Mode" }
local optionWrites = 0
local Options = setmetatable({}, { __index = function(_, name)
    return { GetValue = function() return values[name] end, SetValue = function(_, value) optionWrites += 1; values[name] = value end }
end })
'''


@unittest.skipUnless(Path(LUAU).is_file(), "Set LUAU_BIN to the Luau interpreter")
class XpFlowTests(unittest.TestCase):
    def run_luau(self, body):
        source = (ROOT / "mm2.lua").read_text(encoding="utf-8-sig")
        definitions = extract(source, "local xpFullState = {", "local function findSheriffPlayer()")
        handler = extract(source, "local function handleXpBagFull(", "local function isCoinCollected(")
        script_source = MOCKS + definitions + handler + body
        script_source += '\nassert(#caught == 0, tostring(caught[1]))\nassert(calls.reset == 0, "XP flow reset the character")\nprint("PASS")\n'
        with tempfile.TemporaryDirectory(prefix="mm2-xp-") as folder:
            script = Path(folder) / "check.luau"
            script.write_text(script_source, encoding="utf-8")
            result = subprocess.run([LUAU, str(script)], capture_output=True, text=True, timeout=15)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("PASS", result.stdout)

    def test_start_stops_farming_and_flings_sheriff_before_gun(self):
        self.run_luau('''
assert(handleXpBagFull(character, humanoid, root) == true)
assert(xpFullState.active and not xpFullState.completed)
assert(xpFullState.startedAt == 100 and xpFullState.stage == "fling_sheriff")
assert(calls.restore == 1 and calls.destroy == 1 and calls.canceled == 1)
assert(currentTween == nil and lastTeleportedCoin == nil)
assert(#calls.flings == 1 and calls.flings[1].player == sheriff and calls.flings[1].allowDead == false)
assert(calls.flings[1].deadline == xpFullState.startedAt + 60)
assert(calls.shoot == 0 and calls.grab == 0)
''')

    def test_sheriff_retries_are_bounded_by_interval_without_old_reset(self):
        self.run_luau('''
handleXpBagFull(character, humanoid, root)
now = 101.49
handleXpBagFull(character, humanoid, root)
assert(#calls.flings == 1)
now = 101.5
handleXpBagFull(character, humanoid, root)
assert(#calls.flings == 2)
for _, time in ipairs({ 103, 105, 110, 120, 140, 159.99 }) do
    now = time
    handleXpBagFull(character, humanoid, root)
end
assert(xpFullState.active and not xpFullState.completed and xpFullState.stage == "fling_sheriff")
for _, call in ipairs(calls.flings) do
    assert(call.player == sheriff and not call.allowDead)
    assert(call.deadline == xpFullState.startedAt + 60)
end
''')

    def test_sheriff_then_dropped_gun_then_murderer_shots(self):
        self.run_luau('''
handleXpBagFull(character, humanoid, root)
sheriffHumanoid.Health = 0
sheriffAvailable = false
now = 103
handleXpBagFull(character, humanoid, root)
assert(xpFullState.stage == "wait_gun")
gunDrop = true
now = 104
handleXpBagFull(character, humanoid, root)
assert(calls.grab == 1 and xpFullState.stage == "take_gun")
hasGun = true
gunDrop = false
now = 105
handleXpBagFull(character, humanoid, root)
assert(calls.equip == 1 and calls.shoot == 1 and xpFullState.stage == "kill_murderer")
assert(#calls.flings == 1 and optionWrites == 0 and values.KillM == false)
''')

    def test_existing_gun_skips_sheriff_and_shots_are_throttled(self):
        self.run_luau('''
hasGun = true
handleXpBagFull(character, humanoid, root)
assert(calls.shoot == 1 and #calls.flings == 0)
now = 100.05
handleXpBagFull(character, humanoid, root)
assert(calls.shoot == 1)
now = 100.13
handleXpBagFull(character, humanoid, root)
assert(calls.shoot == 2 and optionWrites == 0)
now = 113
handleXpBagFull(character, humanoid, root)
assert(calls.shoot == 3 and xpFullState.active and not xpFullState.completed)
''')

    def test_no_gun_or_sheriff_waits_until_sixty_second_fallback(self):
        self.run_luau('''
sheriffAvailable = false
handleXpBagFull(character, humanoid, root)
for _, time in ipairs({ 104.1, 108.1, 112.1, 159.99 }) do
    now = time
    handleXpBagFull(character, humanoid, root)
    assert(xpFullState.active and xpFullState.stage == "wait_gun" and #calls.flings == 0)
end
now = 160
handleXpBagFull(character, humanoid, root)
assert(xpFullState.stage == "fallback_murderer" and #calls.flings == 1)
assert(calls.flings[1].player == murderer and calls.flings[1].allowDead == true)
now = 163.99
handleXpBagFull(character, humanoid, root)
assert(#calls.flings == 1)
now = 164
handleXpBagFull(character, humanoid, root)
assert(#calls.flings == 2)
''')

    def test_sixty_second_deadline_applies_to_held_gun_and_latches_fallback(self):
        self.run_luau('''
hasGun = true
handleXpBagFull(character, humanoid, root)
now = 160
handleXpBagFull(character, humanoid, root)
assert(xpFullState.stage == "fallback_murderer" and #calls.flings == 1 and calls.shoot == 1)
hasGun = false
gunDrop = true
now = 164
handleXpBagFull(character, humanoid, root)
assert(xpFullState.stage == "fallback_murderer" and #calls.flings == 2 and calls.grab == 0)
''')

    def test_death_immediately_flings_murderer_even_with_gun(self):
        self.run_luau('''
hasGun = true
humanoid.Health = 0
handleXpBagFull(character, humanoid, root)
assert(xpFullState.stage == "fallback_murderer")
assert(#calls.flings == 1 and calls.flings[1].player == murderer and calls.flings[1].allowDead == true)
assert(calls.shoot == 0 and calls.equip == 0)
''')

    def test_role_or_alive_flag_death_switches_existing_xp_flow_immediately(self):
        self.run_luau('''
handleXpBagFull(character, humanoid, root)
now = 100.25
roles.Local.Killed = true
handleXpBagFull(character, humanoid, root)
assert(xpFullState.stage == "fallback_murderer" and #calls.flings == 2)
assert(calls.flings[2].player == murderer and calls.flings[2].allowDead == true)
clearXpFullState(character)
roles.Local.Killed = false
attributes.Alive = false
now = 102
handleXpBagFull(character, humanoid, root)
assert(calls.flings[#calls.flings].player == murderer)
''')

    def test_missing_character_falls_back_and_streaming_root_waits_for_deadline(self):
        self.run_luau('''
LocalPlayer.Character = nil
handleXpBagFull(nil, nil, nil)
assert(#calls.flings == 1 and calls.flings[1].player == murderer)
assert(xpFullState.stage == "fallback_murderer")
LocalPlayer.Character = character
clearXpFullState(character)
now = 105
handleXpBagFull(character, humanoid, nil)
assert(#calls.flings == 1 and xpFullState.active)
now = 165
handleXpBagFull(character, humanoid, nil)
assert(#calls.flings == 2 and calls.flings[2].player == murderer)
''')

    def test_departed_or_dead_murderer_completes_without_reset(self):
        self.run_luau('''
murdererAvailable = false
handleXpBagFull(character, humanoid, root)
assert(xpFullState.completed and not xpFullState.active and xpFullState.stage == "done")
clearXpFullState(character)
murdererAvailable = true
murdererHumanoid.Health = 0
handleXpBagFull(character, humanoid, root)
assert(xpFullState.completed and not xpFullState.active and xpFullState.stage == "done")
assert(#calls.flings == 0 and calls.shoot == 0)
''')

    def test_new_character_resets_timer_and_does_not_reuse_completed_state(self):
        self.run_luau('''
murdererAvailable = false
handleXpBagFull(character, humanoid, root)
local replacement = { FindFirstChildOfClass = character.FindFirstChildOfClass, FindFirstChild = character.FindFirstChild }
LocalPlayer.Character = replacement
murdererAvailable = true
now = 200
handleXpBagFull(replacement, humanoid, root)
assert(xpFullState.character == replacement and xpFullState.active and not xpFullState.completed)
assert(xpFullState.startedAt == 200 and xpFullState.stage == "fling_sheriff")
''')


if __name__ == "__main__":
    unittest.main()
