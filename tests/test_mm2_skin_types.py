"""Exercise skin value decoding and backpack restoration without Roblox/network access."""

import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]
TOOL_DIRECTORY = Path(tempfile.gettempdir()) / "codex-luau-0.751"
LUAU = (os.getenv("LUAU_BIN") or shutil.which("luau")
        or str(TOOL_DIRECTORY / "luau.exe"))
LUAU_ANALYZE = (os.getenv("LUAU_ANALYZE_BIN") or shutil.which("luau-analyze")
                or str(TOOL_DIRECTORY / "luau-analyze.exe"))


def extract(source, start, following):
    offset = source.index(start)
    return source[offset:source.index(following, offset)]


def production_source():
    return (ROOT / "mm2.lua").read_text(encoding="utf-8-sig")


def decoder_source():
    return extract(production_source(), "local function decodeSkinValue(value)",
                   "local function decodeSkinFrame(")


def detail_source():
    source = production_source()
    return "\n".join((
        extract(source, "local function disconnectEntry(entry)",
                "local function hideOriginal("),
        extract(source, "local function restoreBackpack(entry)",
                "local function getCharacterAnimator("),
        extract(source, "function engine:ClearTool(tool)",
                "function engine:ClearDisplay("),
        extract(source, "function engine:ClearDetail(tool)",
                "function engine:RefreshDetails("),
    ))


DECODER_MOCKS = r'''
local function finite(value)
    return type(value) == "number" and value == value and math.abs(value) < math.huge
end
local function number(value)
    assert(finite(value), "expected a finite number")
    return value
end
local Vector3 = { new = function(x, y, z)
    return { X = number(x), Y = number(y), Z = number(z) }
end }
local Color3 = { new = function(r, g, b)
    return { R = number(r), G = number(g), B = number(b) }
end }
local CFrame = { new = function(...)
    local values = table.pack(...)
    assert(values.n == 12, "expected twelve CFrame components")
    for _, value in ipairs(values) do number(value) end
    return values
end }
local NumberRange = { new = function(minimum, maximum)
    assert(number(minimum) <= number(maximum))
    return { Min = minimum, Max = maximum }
end }
local Enum = { Material = { Neon = { Name = "Neon" } } }
local ColorSequenceKeypoint = { new = function(time, color)
    assert(number(time) >= 0 and time <= 1, "keypoint time outside [0, 1]")
    return { Time = time, Value = color }
end }
local NumberSequenceKeypoint = { new = function(time, value, envelope)
    assert(number(time) >= 0 and time <= 1, "keypoint time outside [0, 1]")
    assert(number(envelope) >= 0, "negative envelope")
    return { Time = time, Value = number(value), Envelope = envelope }
end }
local function sequence(kind, points)
    assert(#points >= 2, "sequence requires at least two keypoints")
    assert(points[1].Time == 0 and points[#points].Time == 1, "missing endpoints")
    for index = 2, #points do
        assert(points[index].Time >= points[index - 1].Time, "unordered keypoints")
    end
    return { Kind = kind, Keypoints = points }
end
local ColorSequence = { new = function(points) return sequence("CS", points) end }
local NumberSequence = { new = function(points) return sequence("NS", points) end }
'''


DETAIL_MOCKS = r'''
local caught = {}
local nativePcall = pcall
local function pcall(fn, ...)
    local results = table.pack(nativePcall(fn, ...))
    if not results[1] then caught[#caught + 1] = results[2] end
    return table.unpack(results, 1, results.n)
end
local delayed = {}
local task = { delay = function(seconds, callback)
    delayed[#delayed + 1] = { seconds = seconds, callback = callback }
end }
local function node(children)
    local result = { children = children or {} }
    function result:FindFirstChild(name) return self.children[name] end
    function result:GetChildren()
        local result = {}
        for _, child in pairs(self.children) do result[#result + 1] = child end
        return result
    end
    return result
end
local frame = node()
local backpackUi = node({ BackpackFrame = frame })
local playerGui = node({ BackpackUI = backpackUi })
local LocalPlayer = node({ PlayerGui = playerGui })
local function addRow(name, image, text)
    local icon, label = { Image = image }, { Text = text }
    frame.children[name] = node({ Container = node({ ToolIcon = icon, NameLabel = label }) })
    return icon, label
end
local function makeTool(texture, name)
    local tool = { TextureId = texture, Name = name or "Knife", attributes = {
        ItemName = "Original name", Image = "original-attribute-image", Rarity = "Common",
    } }
    function tool:GetAttribute(name) return self.attributes[name] end
    function tool:SetAttribute(name, value) self.attributes[name] = value end
    return tool
end
local function makeItem(image, name)
    return { model = { img = image }, name = name or "Changed name", rarity = "Godly" }
end
local engine = { enabled = true, details = {}, entries = {}, updates = 0, holds = 0 }
function engine:UpdateStatus() self.updates += 1 end
function engine:RestoreOriginalHold(entry, tool)
    assert(entry ~= nil and tool ~= nil)
    self.holds += 1
end
'''


ANALYZER_STUBS = r'''
--!strict
--!nolint LocalUnused
type Vector3 = { X: number, Y: number, Z: number }
type Color3 = { R: number, G: number, B: number }
type CFrame = { components: {number} }
type NumberRange = { Min: number, Max: number }
type ColorSequenceKeypoint = { Time: number, Value: Color3 }
type NumberSequenceKeypoint = { Time: number, Value: number, Envelope: number }
type ColorSequence = { Keypoints: {ColorSequenceKeypoint} }
type NumberSequence = { Keypoints: {NumberSequenceKeypoint} }
local Vector3: { new: (number, number, number) -> Vector3 } = nil :: any
local Color3: { new: (number, number, number) -> Color3 } = nil :: any
local CFrame: { new: (...number) -> CFrame } = nil :: any
local NumberRange: { new: (number, number) -> NumberRange } = nil :: any
local Enum: { [string]: { [string]: string } } = nil :: any
local ColorSequenceKeypoint: { new: (number, Color3) -> ColorSequenceKeypoint } = nil :: any
local NumberSequenceKeypoint: { new: (number, number, number) -> NumberSequenceKeypoint } = nil :: any
local ColorSequence: { new:
    ((Color3) -> ColorSequence)
    & ((Color3, Color3) -> ColorSequence)
    & (({ColorSequenceKeypoint}) -> ColorSequence)
} = nil :: any
local NumberSequence: { new:
    ((number) -> NumberSequence)
    & ((number, number) -> NumberSequence)
    & (({NumberSequenceKeypoint}) -> NumberSequence)
} = nil :: any
'''


class LuauTestCase(unittest.TestCase):
    def run_luau(self, source):
        with tempfile.TemporaryDirectory(prefix="mm2-skin-") as folder:
            script = Path(folder) / "check.luau"
            script.write_text(source + '\nprint("PASS")\n', encoding="utf-8")
            result = subprocess.run([LUAU, str(script)], capture_output=True,
                                    text=True, timeout=15)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("PASS", result.stdout)


@unittest.skipUnless(Path(LUAU).is_file(), "Set LUAU_BIN to the Luau interpreter")
class SkinDecoderTests(LuauTestCase):
    def check_decoder(self, body):
        self.run_luau(DECODER_MOCKS + decoder_source() + body)

    def test_color_sequence_preserves_endpoint_and_interior_colors(self):
        self.check_decoder(r'''
local decoded = decodeSkinValue({ "CS", { 0, 1, 0, 0 }, { 0.4, 0.2, 0.3, 0.4 }, { 1, 0, 0, 1 } })
assert(decoded.Kind == "CS" and #decoded.Keypoints == 3)
assert(decoded.Keypoints[1].Time == 0 and decoded.Keypoints[3].Time == 1)
assert(decoded.Keypoints[1].Value.R == 1 and decoded.Keypoints[3].Value.B == 1)
local middle = decoded.Keypoints[2]
assert(middle.Time == 0.4 and middle.Value.R == 0.2 and middle.Value.G == 0.3 and middle.Value.B == 0.4)
''')

    def test_number_sequence_preserves_envelopes_and_defaults_omitted_envelope(self):
        self.check_decoder(r'''
local decoded = decodeSkinValue({ "NS", { 0, 2, 0.25 }, { 0.6, 5 }, { 1, 9, 1.5 } })
assert(decoded.Kind == "NS" and #decoded.Keypoints == 3)
assert(decoded.Keypoints[1].Time == 0 and decoded.Keypoints[3].Time == 1)
assert(decoded.Keypoints[1].Value == 2 and decoded.Keypoints[1].Envelope == 0.25)
assert(decoded.Keypoints[2].Time == 0.6 and decoded.Keypoints[2].Envelope == 0)
assert(decoded.Keypoints[3].Value == 9 and decoded.Keypoints[3].Envelope == 1.5)
''')

    def test_malformed_keypoints_return_nil_without_escaping_errors(self):
        self.check_decoder(r'''
for _, encoded in ipairs({
    { "CS", false, { 1, 1, 1, 1 } },
    { "CS", { 0, "red", 0, 0 }, { 1, 1, 1, 1 } },
    { "CS", { 0, 0, 0 }, { 1, 1, 1, 1 } },
    { "NS", false, { 1, 1 } },
    { "NS", { 0, "large" }, { 1, 1 } },
    { "NS", { 0, 1, "wide" }, { 1, 1 } },
    { "NS", { 0, 1, -0.1 }, { 1, 1 } },
}) do
    local ok, decoded = pcall(decodeSkinValue, encoded)
    assert(ok, "keypoint construction escaped the decoder")
    assert(decoded == nil, "malformed keypoint produced a value")
end
''')

    def test_invalid_sequence_time_order_or_endpoints_return_nil(self):
        self.check_decoder(r'''
for _, kind in ipairs({ "CS", "NS" }) do
    for _, times in ipairs({
        { -0.1, 1 }, { 0, 1.1 }, { 0 / 0, 1 }, { 0, 0.8, 0.2, 1 },
        { 0.1, 1 }, { 0, 0.9 }, { 0 }, {},
    }) do
        local encoded = { kind }
        for _, time in ipairs(times) do
            encoded[#encoded + 1] = kind == "CS" and { time, 0, 0, 0 } or { time, 1 }
        end
        local ok, decoded = pcall(decodeSkinValue, encoded)
        assert(ok and decoded == nil, kind .. " accepted invalid sequence times")
    end
end
''')

    def test_scalar_passthrough_and_existing_value_tags(self):
        self.check_decoder(r'''
for _, value in ipairs({ false, true, 0, 23.5, "plain", function() end }) do
    assert(decodeSkinValue(value) == value)
end
assert(decodeSkinValue(nil) == nil)
local vector = decodeSkinValue({ "V", 1, 2, 3 })
assert(vector.X == 1 and vector.Y == 2 and vector.Z == 3)
local color = decodeSkinValue({ "C", 0.1, 0.2, 0.3 })
assert(color.R == 0.1 and color.G == 0.2 and color.B == 0.3)
local frame = decodeSkinValue({ "F", 1, 2, 3, 1, 0, 0, 0, 1, 0, 0, 0, 1 })
assert(frame.n == 12 and frame[1] == 1 and frame[12] == 1)
local range = decodeSkinValue({ "NR", 2, 7 })
assert(range.Min == 2 and range.Max == 7)
assert(decodeSkinValue({ "E", "Material", "Neon" }) == Enum.Material.Neon)
assert(decodeSkinValue({ "E", "Unknown", "Neon" }) == nil)
assert(decodeSkinValue({ "E", "Material", "Unknown" }) == nil)
assert(decodeSkinValue({ "Unknown" }) == nil and decodeSkinValue({}) == nil)
''')


@unittest.skipUnless(Path(LUAU).is_file(), "Set LUAU_BIN to the Luau interpreter")
class BackpackDetailTests(LuauTestCase):
    def check_details(self, body):
        self.run_luau(DETAIL_MOCKS + detail_source() + body
                      + '\nassert(#caught == 0, tostring(caught[1]))\n')

    def test_clear_restores_backpack_image_name_tool_texture_and_attributes(self):
        self.check_details(r'''
local tool = makeTool("original-image")
local icon, label = addRow("slot", "original-image", "Knife")
engine:ApplyDetail(tool, "Knife", "first", makeItem("skin-image"))
local entry = engine.details[tool]
assert(entry and entry.backpackIcons[icon].image == "original-image")
assert(icon.Image == "skin-image" and label.Text == "" and tool.TextureId == "skin-image")
assert(tool:GetAttribute("ItemName") == "Changed name")
assert(tool:GetAttribute("Image") == "skin-image" and tool:GetAttribute("Rarity") == "Godly")
engine:ClearDetail(tool)
assert(engine.details[tool] == nil and next(entry.backpackIcons) == nil)
assert(icon.Image == "original-image" and label.Text == "Knife")
assert(tool.TextureId == "original-image" and tool:GetAttribute("ItemName") == "Original name")
assert(tool:GetAttribute("Image") == "original-attribute-image" and tool:GetAttribute("Rarity") == "Common")
engine:ClearDetail(tool)
''')

    def test_skin_change_restores_original_before_saving_replacement(self):
        self.check_details(r'''
local tool = makeTool("original-image")
local icon, label = addRow("slot", "original-image", "Knife")
engine:ApplyDetail(tool, "Knife", "first", makeItem("first-image"))
local first = engine.details[tool]
engine:ApplyDetail(tool, "Knife", "second", makeItem("second-image", "Second name"))
local second = engine.details[tool]
assert(second ~= first and next(first.backpackIcons) == nil)
assert(second.backpackIcons[icon].image == "original-image")
assert(second.backpackIcons[icon].text == "Knife")
assert(icon.Image == "second-image" and label.Text == "")
engine:ClearDetail(tool)
assert(icon.Image == "original-image" and label.Text == "Knife")
assert(tool.TextureId == "original-image" and tool:GetAttribute("ItemName") == "Original name")
''')

    def test_model_without_image_has_an_empty_restorable_icon_map(self):
        self.check_details(r'''
local tool = makeTool("original-image")
local icon, label = addRow("slot", "original-image", "Knife")
for _, item in ipairs({ makeItem(nil), makeItem(""), makeItem(42) }) do
    engine:ApplyDetail(tool, "Knife", "no-image", item)
    local entry = engine.details[tool]
    assert(entry and type(entry.backpackIcons) == "table" and next(entry.backpackIcons) == nil)
    assert(#delayed == 0 and icon.Image == "original-image" and label.Text == "Knife")
    engine:ClearDetail(tool)
    assert(tool.TextureId == "original-image")
end
''')

    def test_delayed_paint_cannot_repaint_after_detail_is_cleared(self):
        self.check_details(r'''
local tool = makeTool("original-image")
LocalPlayer.children.PlayerGui = nil
engine:ApplyDetail(tool, "Knife", "first", makeItem("skin-image"))
assert(#delayed == 1 and delayed[1].seconds == 0.5)
engine:ClearDetail(tool)
LocalPlayer.children.PlayerGui = playerGui
local icon, label = addRow("late", "original-image", "Knife")
delayed[1].callback()
assert(icon.Image == "original-image" and label.Text == "Knife")
assert(tool.TextureId == "original-image" and engine.details[tool] == nil)
''')

    def test_stale_delayed_paint_cannot_overwrite_a_new_skin(self):
        self.check_details(r'''
local tool = makeTool("original-image")
LocalPlayer.children.PlayerGui = nil
engine:ApplyDetail(tool, "Knife", "first", makeItem("first-image"))
engine:ApplyDetail(tool, "Knife", "second", makeItem("second-image"))
LocalPlayer.children.PlayerGui = playerGui
local icon, label = addRow("late", "original-image", "Knife")
delayed[1].callback()
assert(icon.Image == "original-image" and label.Text == "Knife")
delayed[2].callback()
assert(icon.Image == "second-image" and label.Text == "")
engine:ClearDetail(tool)
assert(icon.Image == "original-image" and label.Text == "Knife")
''')

    def test_delayed_paint_saves_new_icons_and_leaves_unrelated_rows_unchanged(self):
        self.check_details(r'''
local tool = makeTool("original-image")
local firstIcon, firstLabel = addRow("first", "original-image", "Knife")
local otherIcon, otherLabel = addRow("other", "unrelated-image", "Gun")
engine:ApplyDetail(tool, "Knife", "first", makeItem("skin-image"))
local lateIcon, lateLabel = addRow("late", "original-image", "Knife copy")
delayed[1].callback()
assert(firstIcon.Image == "skin-image" and lateIcon.Image == "skin-image")
assert(otherIcon.Image == "unrelated-image" and otherLabel.Text == "Gun")
engine:ClearDetail(tool)
assert(firstIcon.Image == "original-image" and firstLabel.Text == "Knife")
assert(lateIcon.Image == "original-image" and lateLabel.Text == "Knife copy")
assert(otherIcon.Image == "unrelated-image" and otherLabel.Text == "Gun")
''')

    def test_empty_original_texture_requires_a_matching_tool_name(self):
        self.check_details(r'''
local tool = makeTool("")
local icon, label = addRow("knife", "", "Knife")
local otherIcon, otherLabel = addRow("gun", "", "Gun")
engine:ApplyDetail(tool, "Knife", "first", makeItem("skin-image"))
assert(icon.Image == "skin-image" and label.Text == "")
assert(otherIcon.Image == "" and otherLabel.Text == "Gun")
engine:ClearDetail(tool)
assert(icon.Image == "" and label.Text == "Knife" and tool.TextureId == "")
''')

    def test_restore_backpack_keeps_map_identity_and_is_idempotent(self):
        self.check_details(r'''
local icon, label = { Image = "skin-image" }, { Text = "" }
local savedMap = { [icon] = { image = "original-image", label = label, text = "Knife" } }
local entry = { backpackIcons = savedMap }
restoreBackpack(entry)
assert(entry.backpackIcons == savedMap and next(savedMap) == nil)
assert(icon.Image == "original-image" and label.Text == "Knife")
icon.Image, label.Text = "new-image", "New label"
restoreBackpack(entry)
assert(icon.Image == "new-image" and label.Text == "New label")
restoreBackpack({})
''')

    def test_clear_tool_leaves_backpack_restoration_to_detail_owner(self):
        self.check_details(r'''
local tool = makeTool("original-image")
local icon, label = addRow("slot", "original-image", "Knife")
engine:ApplyDetail(tool, "Knife", "first", makeItem("skin-image"))
local detail = engine.details[tool]
engine.entries[tool] = { restore = {}, connections = {}, backpackIcons = {
    [icon] = { image = "wrong-visual-image", label = label, text = "wrong name" },
} }
engine:ClearTool(tool)
assert(engine.entries[tool] == nil and engine.holds == 1 and engine.updates == 1)
assert(engine.details[tool] == detail and detail.backpackIcons[icon] ~= nil)
assert(icon.Image == "skin-image" and label.Text == "")
engine:ClearDetail(tool)
assert(icon.Image == "original-image" and label.Text == "Knife")
''')


@unittest.skipUnless(Path(LUAU_ANALYZE).is_file(),
                     "Set LUAU_ANALYZE_BIN to the Luau analyzer")
class SkinSequenceTypeTests(unittest.TestCase):
    def analyze(self, source):
        with tempfile.TemporaryDirectory(prefix="mm2-skin-types-") as folder:
            script = Path(folder) / "check.luau"
            script.write_text(ANALYZER_STUBS + source, encoding="utf-8")
            return subprocess.run([LUAU_ANALYZE, "--mode=strict", str(script)],
                                  capture_output=True, text=True, timeout=15)

    def test_current_decoder_typechecks_with_overloaded_sequence_constructors(self):
        # Dynamic serialized input needs any, while the production keypoint
        # arrays and constructor call expressions stay exactly as extracted.
        decoder = decoder_source().replace(
            "local function decodeSkinValue(value)",
            "local function decodeSkinValue(value: any): any", 1)
        result = self.analyze(decoder + '\nlocal decoded = decodeSkinValue(nil)\n')
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_direct_pcall_of_overloaded_constructors_reproduces_type_errors(self):
        result = self.analyze(r'''
local colors: {ColorSequenceKeypoint} = {}
local numbers: {NumberSequenceKeypoint} = {}
local colorOk, color = pcall(ColorSequence.new, colors)
local numberOk, number = pcall(NumberSequence.new, numbers)
''')
        output = result.stdout + result.stderr
        self.assertNotEqual(result.returncode, 0, output)
        self.assertIn("TypeError", output)
        self.assertIn("ColorSequenceKeypoint", output)
        self.assertIn("NumberSequenceKeypoint", output)


if __name__ == "__main__":
    unittest.main()
