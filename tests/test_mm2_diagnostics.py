"""Exercise the Luau startup bindings and UI message checks without a game client."""

from pathlib import Path
import unittest

from test_mm2_skin_gallery import LUAU, LuauTestCase, extract, production_source


SOURCE = production_source()
DISCONNECT = extract(SOURCE, "local function getDisconnectReason()",
                     "local function attemptKickRejoin()")
GUI_MOCK = r'''
local LocalPlayer = { Parent = true }
local Enum = { ConnectionError = { OK = "OK" } }
local gui = { text = "", code = "OK" }
function gui:GetUiMessage() return self.text end
function gui:GetErrorCode() return self.code end
local game = {}
function game:GetService(name)
    if name == "GuiService" then return gui end
    if name == "CoreGui" then return self.core end
    error(name)
end
'''


@unittest.skipUnless(Path(LUAU).is_file(), "Set LUAU_BIN to the Luau interpreter")
class DiagnosticRegressionTests(LuauTestCase):
    def test_info_message_is_not_a_disconnect(self):
        self.run_luau(GUI_MOCK + DISCONNECT + r'''
gui.text = "Welcome"
assert(getDisconnectReason() == nil)
''')

    def test_connection_error_requires_a_nonempty_message(self):
        self.run_luau(GUI_MOCK + DISCONNECT + r'''
gui.code = "DisconnectTimeout"
assert(getDisconnectReason() == nil)
gui.text = "Lost connection"
assert(getDisconnectReason() == "error: Lost connection")
''')

    def test_prompt_fallback_when_gui_service_read_fails(self):
        self.run_luau(GUI_MOCK + DISCONNECT + r'''
function gui:GetUiMessage() error("unavailable") end
local label = { Visible = true, Text = "Disconnected" }
function label:IsA(kind) return kind == "TextLabel" end
local prompt = { GetDescendants = function() return {label} end }
game.core = { FindFirstChild = function(_, name)
    if name == "RobloxPromptGui" then return prompt end
end }
assert(getDisconnectReason() == "prompt: Disconnected")
''')

    def test_fallback_assignments_stay_in_the_chunk(self):
        startup = extract(SOURCE, "local setHiddenProperty,", "local function fetchRemoteSource(")
        self.run_luau(r'''
local function dummy() end
local function getgenv()
    return {sethiddenproperty=dummy, gethiddenproperty=dummy, firetouchinterest=dummy}
end
do
''' + startup + r'''
    assert(setHiddenProperty == dummy and getHiddenProperty == dummy and fireTouchInterest == dummy)
end
assert(sethiddenproperty == nil and gethiddenproperty == nil and firetouchinterest == nil)
''')
