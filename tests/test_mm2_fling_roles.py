"""Offline checks for fling target candidate resolution."""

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


def actual_fling_role_block():
    start = SOURCE.index("local function flingRole(", SOURCE.index("flingTarget = function"))
    return SOURCE[start:SOURCE.index("Tabs.Target:Module({", start)]


MOCKS = r'''
local LocalPlayer = { Name = "Me", Parent = true }
local function makePlayer(name, tool)
    return { Name = name, tool = tool, Parent = true }
end

local players = {}
local Players = {}
function Players:GetPlayers()
    return players
end
function Players.FindFirstChild(self, name)
    for _, player in ipairs(players) do
        if player.Name == name then return player end
    end
    return nil
end

local roles = {}
local MURDERER_ROLES = { Murderer = true }
local SHERIFF_ROLES = { Sheriff = true, Hero = true }

local function playerHasTool(player, kind)
    return player.tool == kind
end
local function roleNameOf(entry)
    if type(entry) ~= "table" then return nil end
    local raw = entry.Role
    if type(raw) ~= "string" then raw = entry.SelectedRole end
    if type(raw) ~= "string" then return nil end
    local lower = string.lower(raw)
    if lower == "murderer" then return "Murderer" end
    if lower == "sheriff" then return "Sheriff" end
    if lower == "hero" then return "Hero" end
    if lower == "innocent" then return "Innocent" end
    return raw
end

local attempts = {}
local succeeds = {}
local function flingTarget(player, allowDead)
    table.insert(attempts, { name = player.Name, allowDead = allowDead })
    return succeeds[player.Name] == true
end

local function reset(list, roleTable, success)
    players = list
    roles = roleTable or {}
    attempts = {}
    succeeds = success or {}
end

local function attemptedNames()
    local names = {}
    for _, attempt in ipairs(attempts) do table.insert(names, attempt.name) end
    return table.concat(names, ",")
end
'''


@unittest.skipUnless(Path(LUAU).is_file(), "Set LUAU_BIN to the Luau interpreter")
class FlingRoleTests(unittest.TestCase):
    def run_luau(self, body):
        with tempfile.TemporaryDirectory(prefix="mm2-fling-role-") as folder:
            script = Path(folder) / "check.luau"
            script.write_text(MOCKS + actual_fling_role_block() + body + '\nprint("PASS")\n', encoding="utf-8")
            result = subprocess.run([LUAU, str(script)], capture_output=True, text=True, timeout=15)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("PASS", result.stdout)

    def test_knife_holder_preferred_over_stale_role_entry(self):
        self.run_luau(r'''
local me = LocalPlayer
local wrong = makePlayer("Wrong")
local right = makePlayer("Right", "Knife")
reset({ me, wrong, right }, { Wrong = { Role = "Murderer" }, Right = { Role = "Innocent" } }, { Right = true })
assert(flingRole(MURDERER_ROLES, "Wrong", false) == true)
assert(attemptedNames() == "Right", attemptedNames())
assert(attempts[1].allowDead == false)
''')

    def test_sheriff_uses_gun_holder_and_selected_role(self):
        self.run_luau(r'''
local me = LocalPlayer
local gunner = makePlayer("Gunner", "Gun")
local selected = makePlayer("Selected")
reset({ me, selected, gunner }, { Selected = { SelectedRole = "sheriff" } }, { Gunner = true })
assert(flingRole(SHERIFF_ROLES, nil, false) == true)
assert(attemptedNames() == "Gunner", attemptedNames())

reset({ me, selected }, { Selected = { SelectedRole = "sheriff" } }, { Selected = true })
assert(flingRole(SHERIFF_ROLES, nil, false) == true)
assert(attemptedNames() == "Selected", attemptedNames())
''')

    def test_fallback_tried_when_stale_role_candidate_fails(self):
        self.run_luau(r'''
local me = LocalPlayer
local wrong = makePlayer("Wrong")
local target = makePlayer("Target")
reset({ me, wrong, target }, { Wrong = { Role = "Murderer" } }, { Target = true })
assert(flingRole(MURDERER_ROLES, "Target", true) == true)
assert(attemptedNames() == "Wrong,Target", attemptedNames())
assert(attempts[1].allowDead == true and attempts[2].allowDead == true)
''')

    def test_candidates_are_deduplicated_and_self_is_skipped(self):
        self.run_luau(r'''
LocalPlayer.tool = "Knife"
local right = makePlayer("Right", "Knife")
reset({ LocalPlayer, right }, { Right = { Role = "murderer" }, Me = { Role = "Murderer" } }, { Right = true })
assert(flingRole(MURDERER_ROLES, "Right", false) == true)
assert(attemptedNames() == "Right", attemptedNames())
LocalPlayer.tool = nil
''')

    def test_no_candidates_does_not_attempt(self):
        self.run_luau(r'''
local me = LocalPlayer
local other = makePlayer("Other")
reset({ me, other }, { Other = { Role = "Innocent" } }, { Other = true })
assert(flingRole(MURDERER_ROLES, "Missing", false) == false)
assert(#attempts == 0)
assert(flingRole(MURDERER_ROLES, "Me", false) == false)
assert(#attempts == 0)
''')


if __name__ == "__main__":
    unittest.main()
