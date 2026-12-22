"""Run the real MM2 theme and snow block against offline OasisUI/Roblox mocks."""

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
local function signal()
    local handlers = {}
    return {
        Connect = function(_, fn)
            local item = {fn=fn, Connected=true}
            function item:Disconnect() self.Connected = false end
            handlers[#handlers + 1] = item
            return item
        end,
        Fire = function(_, ...)
            for _, item in ipairs(table.clone(handlers)) do
                if item.Connected then item.fn(...) end
            end
        end,
    }
end
local Color3 = {fromRGB=function(r, g, b) return string.format("rgb(%d,%d,%d)", r, g, b) end}
local Vector2 = {new=function(x, y) return {X=x, Y=y} end}
local UDim2 = {
    fromScale=function(x, y) return {X=x, Y=y} end,
    fromOffset=function(x, y) return {X=x, Y=y} end,
}
local UDim = {new=function(scale, offset) return {Scale=scale, Offset=offset} end}
local Enum = {KeyCode={LeftControl="LeftControl"}}
local game = {PlaceId=142823291}
local size = {}
local savedPalette = nil
local legacyTokens = false
local savedOverrides = {}
local instances = {}
local Instance = {new=function(kind)
    local item = {ClassName=kind, Visible=true}
    instances[#instances + 1] = item
    return item
end}
local Random = {new=function()
    return {NextNumber=function(_, low, high) return (low + high) / 2 end}
end}
local RunService = {RenderStepped=signal()}
local Theme = {
    Palette="Sapphire", Current={}, Changed=signal(),
    PaletteKeys={
        "Accent", "AccentAlt", "Background", "BackgroundAlt", "Surface", "SurfaceHover",
        "Elevated", "ElevatedHover", "Stroke", "Divider", "Text", "TextDim", "TextMuted",
        "OnAccent", "Success", "Warning", "Danger",
    },
    StyleDefaults={
        WindowTransparency=0.06, SurfaceTransparency=0.3, ElevatedTransparency=0.15,
        StrokeTransparency=0.55, Radius=12, ElementRadius=8, Font="Ubuntu", AnimSpeed=1,
        Gradient=true, GradientRotation=45, AnimatedTitle=true,
    },
    Presets={Order={"Sapphire", "Midnight", "Ocean", "Paper"}},
}
for _, name in ipairs(Theme.Presets.Order) do
    local palette = {}
    for _, key in ipairs(Theme.PaletteKeys) do palette[key] = name .. "." .. key end
    Theme.Presets[name] = palette
end
function Theme.Set(patch)
    for key, value in pairs(patch) do Theme.Current[key] = value end
    Theme.Changed:Fire(patch)
end
function Theme.UsePalette(name)
    local palette = Theme.Presets[name]
    if type(palette) ~= "table" or name == "Order" then return false end
    Theme.Palette = name
    Theme.Set(table.clone(palette))
    return true
end
local OasisUI = {Theme=Theme}
function OasisUI:SetTheme(name) return Theme.UsePalette(name) end
function OasisUI:SetThemeValues(patch) Theme.Set(patch) end
local capturedChoices
function OasisUI:CreateWindow(def)
    assert(def.ThemeOverrides == nil, "A global override would repaint every preset")
    assert(self.Theme.Presets.Winter, "Winter must register before Settings is built")
    capturedChoices = table.clone(self.Theme.Presets.Order)
    self.Theme.Current = table.clone(self.Theme.StyleDefaults)
    self:SetTheme(savedPalette or def.Theme)
    if legacyTokens then self:SetThemeValues(table.clone(self.Theme.Presets.Winter)) end
    self:SetThemeValues(savedOverrides)
    local window = {
        Visible=true, Root={Visible=true}, Topbar={AbsoluteSize={X=580}},
        Maid={items={}}, SettingsTab={Modules={}, Children={}},
    }
    function window.Maid:Give(item) self.items[#self.items + 1] = item; return item end
    function window.Maid:Clean()
        for _, item in ipairs(self.items) do item:Disconnect() end
        self.items = {}
    end
    function window:SetInterface() end
    function window:Modules() return {} end
    function window:GetScale() return 1 end
    function window:Destroy() self.Destroyed=true; self.Maid:Clean() end
    return window
end
local function instanceNamed(name)
    for _, item in ipairs(instances) do
        if item.Name == name then return item end
    end
    error("Missing instance " .. name)
end
local function assertOriginal(name)
    assert(Theme.Palette == name)
    for _, key in ipairs(Theme.PaletteKeys) do
        assert(Theme.Current[key] == Theme.Presets[name][key], "Incorrect original colour " .. key)
    end
end
'''


class ThemeBehaviorTests(unittest.TestCase):
    def run_luau(self, checks, setup=""):
        source = (ROOT / "mm2.lua").read_text(encoding="utf-8-sig")
        start = source.index("local WINTER_THEME = {")
        block = source[start:source.index("local Tabs = {", start)]
        script = MOCKS + "\n" + setup + "\n" + block + "\n" + checks
        with tempfile.TemporaryDirectory(prefix="mm2-theme-test-") as temporary:
            path = Path(temporary) / "test.luau"
            path.write_text(script, encoding="utf-8")
            result = subprocess.run(
                [LUAU, str(path)], capture_output=True, text=True, timeout=10,
            )
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_winter_in_existing_dropdown_without_changing_midnight_default(self):
        self.run_luau(r'''
assert(table.find(capturedChoices, "Winter"), "Winter missing from the existing dropdown")
assertOriginal("Midnight")
for key, value in pairs(Theme.StyleDefaults) do assert(Theme.Current[key] == value, key) end
assert(instanceNamed("Snowfall").Visible == false)
''')

    def test_winter_snow_stops_when_switching_back_to_original_presets(self):
        self.run_luau(r'''
local snow, flake = instanceNamed("Snowfall"), instanceNamed("Snowflake")
RunService.RenderStepped:Fire(0.1)
assert(flake.Position == nil, "Snow animated on Midnight")
for _, name in ipairs({"Paper", "Ocean", "Midnight"}) do
    assert(OasisUI:SetTheme("Winter"))
    assert(snow.Visible == true)
    assert(Theme.Current.Font == "Nunito" and Theme.Current.Radius == 14)
    RunService.RenderStepped:Fire(0.1)
    assert(flake.Position ~= nil, "Winter snow did not animate")
    local lastPosition = flake.Position
    assert(OasisUI:SetTheme(name))
    assertOriginal(name)
    for key, value in pairs(Theme.StyleDefaults) do assert(Theme.Current[key] == value, key) end
    assert(snow.Visible == false)
    RunService.RenderStepped:Fire(0.1)
    assert(flake.Position == lastPosition, "Snow kept animating outside Winter")
end
''')

    def test_normal_custom_style_survives_a_winter_round_trip(self):
        self.run_luau(r'''
OasisUI:SetThemeValues({Font="Roboto", Radius=18, SurfaceTransparency=0.7})
OasisUI:SetTheme("Winter")
OasisUI:SetThemeValues({Radius=3})
OasisUI:SetTheme("Paper")
assertOriginal("Paper")
assert(Theme.Current.Font == "Roboto")
assert(Theme.Current.Radius == 18)
assert(Theme.Current.SurfaceTransparency == 0.7)
''')

    def test_legacy_winter_overrides_are_removed_preserving_custom_style(self):
        self.run_luau(r'''
assertOriginal("Ocean")
assert(Theme.Current.Font == "Roboto", "Migration overwrote a custom font")
assert(Theme.Current.Radius == Theme.StyleDefaults.Radius)
assert(Theme.Current.SurfaceTransparency == Theme.StyleDefaults.SurfaceTransparency)
assert(instanceNamed("Snowfall").Visible == false)
''', 'savedPalette="Ocean"; legacyTokens=true; savedOverrides={Font="Roboto"}')

    def test_saved_custom_theme_is_not_mistaken_for_legacy_winter(self):
        self.run_luau(r'''
assert(Theme.Palette == "Paper")
assert(Theme.Current.Accent == "custom-accent")
assert(Theme.Current.Font == "Roboto" and Theme.Current.Radius == 19)
assert(instanceNamed("Snowfall").Visible == false)
''', 'savedPalette="Paper"; savedOverrides={Accent="custom-accent", Font="Roboto", Radius=19}')

    def test_saved_winter_restores_snow_and_uses_defaults_when_leaving(self):
        self.run_luau(r'''
assert(Theme.Palette == "Winter" and instanceNamed("Snowfall").Visible == true)
OasisUI:SetTheme("Paper")
assertOriginal("Paper")
for key, value in pairs(Theme.StyleDefaults) do assert(Theme.Current[key] == value, key) end
assert(instanceNamed("Snowfall").Visible == false)
''', 'savedPalette="Winter"')

    def test_imported_style_is_preserved_when_leaving_winter(self):
        self.run_luau(r'''
OasisUI:SetTheme("Winter")
-- Theme.Import sets Palette then fires the imported token patch, just as OasisUI does.
Theme.Palette = "Ocean"
local imported = table.clone(Theme.Presets.Ocean)
imported.Font = "Roboto"
imported.Radius = 17
Theme.Set(imported)
assertOriginal("Ocean")
assert(Theme.Current.Font == "Roboto" and Theme.Current.Radius == 17)
assert(Theme.Current.SurfaceTransparency == Theme.StyleDefaults.SurfaceTransparency)
assert(instanceNamed("Snowfall").Visible == false)
''')

    def test_hidden_window_and_destroy_release_snow_updates(self):
        self.run_luau(r'''
OasisUI:SetTheme("Winter")
local flake = instanceNamed("Snowflake")
Window.Visible = false
RunService.RenderStepped:Fire(0.1)
assert(flake.Position == nil)
Window.Visible = true
Window.Root.Visible = false
RunService.RenderStepped:Fire(0.1)
assert(flake.Position == nil)
Window.Root.Visible = true
RunService.RenderStepped:Fire(0.1)
assert(flake.Position ~= nil)
local lastPosition = flake.Position
local connections = table.clone(Window.Maid.items)
Window:Destroy()
for _, connection in ipairs(connections) do assert(connection.Connected == false) end
RunService.RenderStepped:Fire(0.1)
assert(flake.Position == lastPosition, "Snow callback survived window destruction")
''')


if __name__ == "__main__":
    unittest.main()
