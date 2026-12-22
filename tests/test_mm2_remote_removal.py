"""Verify scanner removal and execute the unchanged shot hook against mocks."""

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

MOCKS = r'''
local function typeof(value)
    return type(value) == "table" and value._type or type(value)
end
local game = {}
local method = "FireServer"
local ownCaller = false
local silentAimCachedEnabled = true
local silentAimCachedCFrame = {_type="CFrame", Position={_type="Vector3", X=7, Y=8, Z=9}}
local installedHook
local hookInstalls = 0
local calls = {}
local expectedResults = table.pack("first result", nil, false, "last result", nil)
local function original(self, ...)
    calls[#calls + 1] = {self=self, args=table.pack(...)}
    return table.unpack(expectedResults, 1, expectedResults.n)
end
local function hookmetamethod(target, key, callback)
    assert(target == game and key == "__namecall")
    installedHook = callback
    hookInstalls += 1
    return original
end
local function getnamecallmethod() return method end
local function checkcaller() return ownCaller end
local function newcclosure(fn) return fn end
local function remote(name, className)
    return {_type="Instance", Name=name, ClassName=className or "RemoteEvent"}
end
local function verifyResults(results)
    assert(results.n == expectedResults.n, "Return tuple length changed")
    for i=1, results.n do assert(results[i] == expectedResults[i], "Return value changed") end
end
local function verifyForwarded(self, args)
    local countBefore = #calls
    verifyResults(table.pack(installedHook(self, table.unpack(args, 1, args.n))))
    assert(#calls == countBefore + 1, "Call did not forward exactly once")
    local call = calls[#calls]
    assert(call.self == self and call.args.n == args.n, "Receiver or arity changed")
    for i=1, args.n do assert(call.args[i] == args[i], "Forwarded argument changed") end
end
'''


class RemoteRemovalTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.source = (ROOT / "mm2.lua").read_text(encoding="utf-8-sig")

    def run_hook(self, checks, setup=""):
        start = self.source.index("local silentAimHookInstalled = false")
        block = self.source[start:self.source.index("local function isPlayerVisible(", start)]
        script = MOCKS + "\n" + setup + "\n" + block + "\n" + checks
        with tempfile.TemporaryDirectory(prefix="mm2-hook-test-") as temporary:
            path = Path(temporary) / "test.luau"
            path.write_text(script, encoding="utf-8")
            result = subprocess.run([LUAU, str(path)], capture_output=True, text=True, timeout=10)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_remote_tab_and_scanner_references_are_absent(self):
        for removed in ("remoteScan", "RemoteLiveLog", "Tabs.Remotes", "REMOTE SCANNER"):
            self.assertNotIn(removed, self.source)
        self.assertNotRegex(self.source, r'Remotes\s*=\s*Window:Tab')

    def test_game_remote_functions_remain(self):
        for required in (
            "local function findShootRemote(",
            "local function installSilentAimHook()",
            "shootEvent:InvokeServer(origin, targetCFrame)",
            "shootEvent:FireServer(origin, targetCFrame)",
            "Flag = \"SilentAim\"",
        ):
            self.assertIn(required, self.source)

    def test_event_shots_redirect_to_target_cframe_preserving_other_arguments(self):
        self.run_hook(r'''
assert(installSilentAimHook())
local origin = {_type="CFrame"}
local initialTarget = {_type="CFrame"}
for _, eventMethod in ipairs({"FireServer", "Fire"}) do
    method = eventMethod
    for _, className in ipairs({"RemoteEvent", "UnreliableRemoteEvent"}) do
        local event = remote("Shoot", className)
        verifyResults(table.pack(installedHook(event, origin, initialTarget, nil, false, "metadata", nil)))
        local call = calls[#calls]
        assert(call.self == event and call.args.n == 6)
        assert(call.args[1] == origin and call.args[2] == silentAimCachedCFrame)
        assert(call.args[3] == nil and call.args[4] == false)
        assert(call.args[5] == "metadata" and call.args[6] == nil)
    end
end
''')

    def test_function_shots_redirect_to_target_position(self):
        self.run_hook(r'''
assert(installSilentAimHook())
local origin = {_type="Vector3"}
for _, invokeMethod in ipairs({"InvokeServer", "Invoke"}) do
    method = invokeMethod
    for _, remoteName in ipairs({"Shoot", "ShootGun"}) do
        local event = remote(remoteName, "RemoteFunction")
        verifyResults(table.pack(installedHook(event, origin, "old target", nil, false)))
        local call = calls[#calls]
        assert(call.self == event and call.args.n == 4)
        assert(call.args[1] == origin and call.args[2] == silentAimCachedCFrame.Position)
        assert(call.args[3] == nil and call.args[4] == false)
    end
end
''')

    def test_non_shot_namecalls_forward_without_changes(self):
        self.run_hook(r'''
assert(installSilentAimHook())
local args = table.pack({_type="CFrame"}, "second", nil, false, nil)
for _, pair in ipairs({
    {"FireServer", remote("RoundState")},
    {"InvokeServer", remote("GetPlayerData", "RemoteFunction")},
    {"FireServer", remote("ShootGun")},
    {"InvokeServer", remote("UseKnife", "RemoteFunction")},
    {"Fire", remote("Shoot", "BindableEvent")},
    {"FindFirstChild", remote("Shoot")},
    {"Destroy", {_type="Instance", Name="Part", ClassName="Part"}},
    {"InvokeServer", {_type="table", Name="Shoot", ClassName="RemoteFunction"}},
}) do
    method = pair[1]
    verifyForwarded(pair[2], args)
end
''')

    def test_disabled_uncached_own_and_malformed_shots_forward_unchanged(self):
        self.run_hook(r'''
assert(installSilentAimHook())
local event = remote("Shoot")
local args = table.pack({_type="CFrame"}, "second", nil)
silentAimCachedEnabled = false
verifyForwarded(event, args)
silentAimCachedEnabled = true
local cached = silentAimCachedCFrame
silentAimCachedCFrame = nil
verifyForwarded(event, args)
silentAimCachedCFrame = cached
ownCaller = true
verifyForwarded(event, args)
ownCaller = false
for _, badArgs in ipairs({table.pack(), table.pack({_type="CFrame"}), table.pack("text", "target"), table.pack(nil, nil)}) do
    verifyForwarded(event, badArgs)
end
''')

    def test_install_is_idempotent_and_optional_wrapper_is_not_required(self):
        self.run_hook(r'''
assert(installSilentAimHook())
assert(installSilentAimHook())
assert(hookInstalls == 1)
verifyForwarded(remote("GetRoundState"), table.pack())
''', "newcclosure = nil; checkcaller = nil")

    def test_missing_hook_api_fails_without_installing(self):
        self.run_hook(r'''
assert(installSilentAimHook() == false)
assert(hookInstalls == 0 and installedHook == nil)
''', "hookmetamethod = nil")


if __name__ == "__main__":
    unittest.main()
