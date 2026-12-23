"""Run the production skin load lifecycle against controlled Luau yields."""

import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]
LUAU = (os.getenv("LUAU_BIN") or shutil.which("luau")
        or str(Path(tempfile.gettempdir()) / "codex-luau-0.751" / "luau.exe"))


def lifecycle_source():
    source = (ROOT / "mm2.lua").read_text(encoding="utf-8-sig")

    def extract(start, following):
        offset = source.index(start)
        return source[offset:source.index(following, offset)]

    return "\n".join((
        extract("function engine:ClearDisplay(kind)",
                "function engine:GetDisplayTransparency()"),
        extract("function engine:SetEnabled(enabled)",
                "function engine:Rescan("),
        extract("function engine:ApplyTool(tool)",
                "    local activeCharacter"),
    ))


MOCKS = r'''
local spawned, builds = {}, {}
local task = {
    spawn = function(callback)
        local worker = coroutine.create(callback)
        spawned[#spawned + 1] = worker
        return worker
    end,
    wait = function() return coroutine.yield("waiting") end,
}
local function step(worker, expected)
    local ok, result = coroutine.resume(worker)
    assert(ok, tostring(result))
    if expected then assert(result == expected, tostring(result)) end
    return coroutine.status(worker)
end
local function signal()
    return { Connect = function(_, callback)
        return { Disconnect = function() end, callback = callback }
    end }
end
local function makePart(name)
    local part = { Name = name, ClassName = "Part", CFrame = 1, Transparency = 0,
        LocalTransparencyModifier = 0, AncestryChanged = signal(), destroyed = false }
    function part:IsA(kind) return kind == "BasePart" or kind == "Part" end
    function part:GetDescendants() return {} end
    function part:GetPropertyChangedSignal() return signal() end
    function part:IsDescendantOf(parent) return self.Parent == parent end
    function part:Destroy()
        assert(not self.destroyed, "visual destroyed more than once")
        self.destroyed, self.Parent = true, nil
    end
    return part
end
local character = { children = {} }
function character:GetChildren() return self.children end
function character:FindFirstChild() return nil end
local LocalPlayer = { Character = character }
local function makeTool(kind)
    local tool = { Name = kind, kind = kind, Parent = character, Grip = 1,
        AncestryChanged = signal(), missingHandle = false }
    tool.handle = makePart(kind .. "Handle")
    tool.handle.Parent = tool
    function tool:IsA(kindName) return kindName == "Tool" end
    function tool:FindFirstChild(name)
        return name == "Handle" and not self.missingHandle and self.handle or nil
    end
    character.children[#character.children + 1] = tool
    return tool
end
local knife, gun = makeTool("Knife"), makeTool("Gun")
local CFrame = { identity = 1 }
local Instance = { new = function() return {} end }
local SKIN_EFFECT_CLASSES = {}
local SkinModel = {}
function SkinModel.build(model)
    local visual = makePart("PendingVisual")
    builds[#builds + 1] = { visual = visual, model = model }
    coroutine.yield("building")
    return visual
end
local engine = {
    enabled = true, selected = { Knife = "A", Gun = "G" },
    selectionTokens = { Knife = 10, Gun = 20 },
    byKey = {
        A = { key = "A", kind = "Knife", name = "Knife A", model = { d = {} } },
        B = { key = "B", kind = "Knife", name = "Knife B", model = { d = {} } },
        G = { key = "G", kind = "Gun", name = "Gun G", model = { d = {} } },
    },
    entries = {}, busy = {}, details = {}, displays = {},
    displayTokens = { Knife = 1, Gun = 3 },
    notifications = {}, updates = 0, hidden = 0, appliedSounds = 0,
    lastPick = "A", suppressPick = false,
}
function engine:toolKind(tool) return tool.kind end
function engine:UpdateStatus() self.updates += 1 end
function engine:Notify(message) self.notifications[#self.notifications + 1] = message end
function engine:RefreshDetails() end
function engine:ApplyDisplay() end
function engine:ApplyHeld() end
function engine:ApplySounds() self.appliedSounds += 1 end
function engine:StopOriginalHold() end
function engine:PlayHold() end
function engine:ClearTool(tool)
    local entry = self.entries[tool]
    if entry then
        self.entries[tool] = nil
        entry.visual:Destroy()
    end
end
function engine:ClearDetail(tool) self.details[tool] = nil end
local function disconnectEntry(entry)
    if entry.visual then entry.visual:Destroy() end
end
local function hideOriginal() engine.hidden += 1 end
'''


HELPERS = r'''
local function startApply(tool)
    local count = #spawned
    engine:ApplyTool(tool)
    assert(#spawned == count + 1, "skin request was unexpectedly suppressed")
    return spawned[#spawned]
end
local function selectApply(key)
    local count = #spawned
    engine:Select(key)
    assert(#spawned == count + 1, "selection did not dispatch its held tool")
    local dispatch = spawned[#spawned]
    assert(step(dispatch) == "dead")
    assert(#spawned == count + 2, "selection did not start a skin request")
    return spawned[#spawned]
end
local function assertCommitted(tool, visual, key)
    local entry = engine.entries[tool]
    assert(entry and entry.visual == visual and entry.skinKey == key, "wrong visual committed")
    assert(visual.Parent == tool.handle and not visual.destroyed)
end
'''


@unittest.skipUnless(Path(LUAU).is_file(), "Set LUAU_BIN to the Luau interpreter")
class SkinAsyncTests(unittest.TestCase):
    def run_lifecycle(self, body):
        source = MOCKS + lifecycle_source() + HELPERS + body + '\nprint("PASS")\n'
        with tempfile.TemporaryDirectory(prefix="mm2-skin-async-") as folder:
            script = Path(folder) / "check.luau"
            script.write_text(source, encoding="utf-8")
            result = subprocess.run([LUAU, str(script)], capture_output=True,
                                    text=True, timeout=15)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("PASS", result.stdout)

    def test_current_request_commits_and_suppresses_duplicate_pending_loads(self):
        self.run_lifecycle(r'''
local pending = startApply(knife)
local ticket = engine.busy[knife]
local count = #spawned
engine:ApplyTool(knife)
assert(#spawned == count and engine.busy[knife] == ticket)
step(pending, "building")
local visual = builds[1].visual
assert(step(pending) == "dead")
assertCommitted(knife, visual, "A")
assert(engine.busy[knife] == nil and engine.hidden == 1 and engine.appliedSounds == 1)
engine:ApplyTool(knife)
assert(#spawned == count, "already applied skin started another load")
''')

    def test_reset_reselect_same_key_rejects_old_build_and_preserves_fresh_busy(self):
        self.run_lifecycle(r'''
local old = startApply(knife)
step(old, "building")
local oldVisual, oldTicket = builds[1].visual, engine.busy[knife]
engine:ClearKind("Knife")
local fresh = selectApply("A")
local freshTicket = engine.busy[knife]
assert(oldTicket ~= freshTicket and engine.selected.Knife == "A")
step(fresh, "building")
local freshVisual = builds[2].visual
assert(step(old) == "dead")
assert(oldVisual.destroyed and engine.entries[knife] == nil and engine.hidden == 0)
assert(engine.busy[knife] == freshTicket, "old cleanup cleared the fresh request")
assert(step(fresh) == "dead")
assertCommitted(knife, freshVisual, "A")
assert(engine.busy[knife] == nil and engine.hidden == 1)
''')

    def test_late_old_build_cannot_replace_already_committed_same_key(self):
        self.run_lifecycle(r'''
local old = startApply(knife)
step(old, "building")
local oldVisual = builds[1].visual
engine:ClearKind("Knife")
local fresh = selectApply("A")
step(fresh, "building")
local freshVisual = builds[2].visual
assert(step(fresh) == "dead")
assertCommitted(knife, freshVisual, "A")
assert(step(old) == "dead")
assert(oldVisual.destroyed and engine.hidden == 1 and engine.appliedSounds == 1)
assertCommitted(knife, freshVisual, "A")
''')

    def test_reset_reselect_before_worker_runs_rejects_previous_generation(self):
        self.run_lifecycle(r'''
local old = startApply(knife)
engine:ClearKind("Knife")
local fresh = selectApply("A")
local ticket = engine.busy[knife]
assert(step(old) == "dead")
assert(#builds == 0 and engine.busy[knife] == ticket)
step(fresh, "building")
assert(step(fresh) == "dead")
assertCommitted(knife, builds[1].visual, "A")
''')

    def test_reset_during_handle_wait_does_not_commit_after_same_key_returns(self):
        self.run_lifecycle(r'''
knife.missingHandle = true
local old = startApply(knife)
step(old, "waiting")
engine:ClearKind("Knife")
local fresh = selectApply("A")
local ticket = engine.busy[knife]
knife.missingHandle = false
assert(step(old) == "dead")
assert(#builds == 0 and engine.busy[knife] == ticket)
step(fresh, "building")
assert(step(fresh) == "dead")
assertCommitted(knife, builds[1].visual, "A")
''')

    def test_reset_one_kind_keeps_other_pending_request_current(self):
        self.run_lifecycle(r'''
local oldKnife, currentGun = startApply(knife), startApply(gun)
step(oldKnife, "building")
step(currentGun, "building")
local knifeVisual, gunVisual = builds[1].visual, builds[2].visual
local gunTicket, gunToken = engine.busy[gun], engine.selectionTokens.Gun
engine:ClearKind("Knife")
assert(engine.enabled and engine.selected.Gun == "G")
assert(engine.selectionTokens.Gun == gunToken and engine.busy[gun] == gunTicket)
assert(step(oldKnife) == "dead" and knifeVisual.destroyed)
assert(step(currentGun) == "dead")
assertCommitted(gun, gunVisual, "G")
assert(engine.entries[knife] == nil and engine.hidden == 1)
''')

    def test_switching_keys_destroys_old_result_without_clearing_new_busy(self):
        self.run_lifecycle(r'''
local old = startApply(knife)
step(old, "building")
local oldVisual = builds[1].visual
local fresh = selectApply("B")
local ticket = engine.busy[knife]
step(fresh, "building")
assert(step(old) == "dead" and oldVisual.destroyed)
assert(engine.busy[knife] == ticket and engine.entries[knife] == nil)
assert(step(fresh) == "dead")
assertCommitted(knife, builds[2].visual, "B")
''')

    def test_disable_reenable_invalidates_both_kinds_without_clearing_choices(self):
        self.run_lifecycle(r'''
local oldKnife, oldGun = startApply(knife), startApply(gun)
step(oldKnife, "building")
step(oldGun, "building")
local knifeToken, gunToken = engine.selectionTokens.Knife, engine.selectionTokens.Gun
engine:SetEnabled(false)
assert(not engine.enabled and engine.selected.Knife == "A" and engine.selected.Gun == "G")
assert(engine.selectionTokens.Knife > knifeToken and engine.selectionTokens.Gun > gunToken)
engine:SetEnabled(true)
local fresh = startApply(knife)
local ticket = engine.busy[knife]
assert(step(oldKnife) == "dead" and builds[1].visual.destroyed)
assert(step(oldGun) == "dead" and builds[2].visual.destroyed)
assert(engine.busy[knife] == ticket and engine.entries[knife] == nil and engine.entries[gun] == nil)
step(fresh, "building")
assert(step(fresh) == "dead")
assertCommitted(knife, builds[3].visual, "A")
''')


if __name__ == "__main__":
    unittest.main()
