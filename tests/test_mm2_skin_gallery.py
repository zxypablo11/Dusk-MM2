"""Exercise the production skin gallery catalog and per-kind restoration in Luau."""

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


def production_source():
    return (ROOT / "mm2.lua").read_text(encoding="utf-8-sig")


def extract(source, start, following):
    offset = source.index(start)
    return source[offset:source.index(following, offset)]


def filter_source():
    return extract(production_source(), "function engine:FilteredCatalog(",
                   "function engine:UpdateStatus()")


def clear_source():
    source = production_source()
    return "\n".join((
        extract(source, "function engine:UpdateStatus()",
                "function engine:RefreshPick()"),
        extract(source, "function engine:ClearDisplay(kind)",
                "function engine:ClearDisplays()"),
        extract(source, "function engine:ClearKind(kind)",
                "function engine:Select(key)"),
    ))


def catalog_source():
    source = production_source()
    return "\n".join((
        extract(source, "local RARITY_RANK =",
                "local function readLiveWeapons()"),
        extract(source, "local function buildCatalog(liveWeapons)",
                "local SKIN_EFFECT_CLASSES ="),
    ))


def image_source():
    return extract(production_source(), "local function skinImageContent(",
                   "local function classifyKind(text)")


def default_image_source():
    return extract(production_source(), "function engine:DefaultImage(kind)",
                   "function engine:ClearKind(kind)")


def gallery_items_source():
    return extract(production_source(), "local function skinGalleryItems(controller, kind, query)",
                   "local function skinGalleryWindow(")


def gallery_window_source():
    return extract(production_source(), "local function skinGalleryWindow(",
                   "local function createSkinGallery(")


FILTER_MOCKS = r'''
local engine = {
    kind = "Knife", rarity = "Any", query = "",
    catalog = {
        { key = "k-plain", name = "Aurora", kind = "Knife", rarity = "Godly", chroma = false },
        { key = "k-chroma", name = "Chroma Aurora", kind = "Knife", rarity = "Godly", chroma = true },
        { key = "g-plain", name = "Aurora", kind = "Gun", rarity = "Godly", chroma = false },
        { key = "metadata-needle", name = "Winter [A].%+", kind = "Knife", rarity = "Rare", chroma = false },
        { key = "k-common", name = "Woodland", kind = "Knife", rarity = "Common", chroma = false },
    },
}
local function assertKeys(items, expected)
    assert(#items == #expected, "unexpected result count: " .. tostring(#items))
    for index, key in ipairs(expected) do
        assert(items[index].key == key, "unexpected key at " .. tostring(index))
    end
end
'''


CLEAR_MOCKS = r'''
local knifeOne, knifeTwo, gunOne = {}, {}, {}
local knifeDetailOne, knifeDetailTwo, gunDetailOne = {}, {}, {}
local knifeDisplay, gunDisplay = { kind = "Knife" }, { kind = "Gun" }
local engine = {
    selected = { Knife = "knife-skin", Gun = "gun-skin" },
    byKey = { ["knife-skin"] = { kind = "Knife" }, ["gun-skin"] = { kind = "Gun" } },
    entries = { [knifeOne] = { kind = "Knife" }, [knifeTwo] = { kind = "Knife" },
                [gunOne] = { kind = "Gun" } },
    details = { [knifeDetailOne] = { kind = "Knife" }, [knifeDetailTwo] = { kind = "Knife" },
                [gunDetailOne] = { kind = "Gun" } },
    displays = { Knife = knifeDisplay, Gun = gunDisplay },
    displayTokens = { Knife = 4, Gun = 7 },
    selectionTokens = { Knife = 10, Gun = 20 },
    enabled = true, statusUpdates = 0, galleryUpdates = 0, notifications = {},
    lastPick = "knife-skin",
}
local cleanupCalls = { tools = 0, details = 0, displays = 0 }
local function disconnectEntry(entry)
    assert(engine.selected[entry.kind] == nil, "selection must clear before display cleanup")
    cleanupCalls.displays += 1
    entry.disconnected = true
end
function engine:ClearTool(tool)
    local entry = self.entries[tool]
    assert(entry, "tool cleared more than once")
    assert(self.selected[entry.kind] == nil, "selection must clear before tool cleanup")
    self.entries[tool] = nil
    cleanupCalls.tools += 1
end
function engine:ClearDetail(tool)
    local entry = self.details[tool]
    assert(entry, "detail cleared more than once")
    assert(self.selected[entry.kind] == nil, "selection must clear before detail cleanup")
    self.details[tool] = nil
    cleanupCalls.details += 1
end
function engine:Notify(message) self.notifications[#self.notifications + 1] = message end
engine.gallery = { UpdateSelection = function() engine.galleryUpdates += 1 end }
local statusLabel = nil
'''


DEFAULT_IMAGE_MOCKS = r'''
local function container(tools)
    return { GetChildren = function() return tools end }
end
local function tool(kind, texture, image)
    return { kind = kind, TextureId = texture, GetAttribute = function(_, name)
        assert(name == "Image")
        return image
    end }
end
local LocalPlayer = { Character = nil, backpack = nil }
function LocalPlayer:FindFirstChildOfClass(className)
    assert(className == "Backpack")
    return self.backpack
end
local engine = { details = {} }
function engine:toolKind(item) return item.kind end
'''


class LuauTestCase(unittest.TestCase):
    def run_luau(self, source):
        with tempfile.TemporaryDirectory(prefix="mm2-skin-gallery-") as folder:
            script = Path(folder) / "check.luau"
            script.write_text(source + '\nprint("PASS")\n', encoding="utf-8")
            result = subprocess.run([LUAU, str(script)], capture_output=True,
                                    text=True, timeout=15)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("PASS", result.stdout)


@unittest.skipUnless(Path(LUAU).is_file(), "Set LUAU_BIN to the Luau interpreter")
class SkinGalleryFilterTests(LuauTestCase):
    def check_filter(self, body):
        self.run_luau(FILTER_MOCKS + filter_source() + body)

    def test_kind_filter_keeps_catalog_order_and_legacy_all(self):
        self.check_filter(r'''
assertKeys(engine:FilteredCatalog(), { "k-plain", "k-chroma", "metadata-needle", "k-common" })
engine.kind = "Gun"
assertKeys(engine:FilteredCatalog(), { "g-plain" })
engine.kind = "All"
assertKeys(engine:FilteredCatalog(), { "k-plain", "k-chroma", "g-plain", "metadata-needle", "k-common" })
''')

    def test_search_trims_whitespace_and_ignores_name_case(self):
        self.check_filter(r'''
engine.query = " \t AURORA \r\n "
assertKeys(engine:FilteredCatalog(), { "k-plain", "k-chroma" })
engine.query = "  \t\r\n  "
assertKeys(engine:FilteredCatalog(), { "k-plain", "k-chroma", "metadata-needle", "k-common" })
''')

    def test_search_treats_pattern_punctuation_as_literal_text(self):
        self.check_filter(r'''
for _, query in ipairs({ "[A]", ".", "%", "+", "[", "].%+" }) do
    engine.query = query
    assertKeys(engine:FilteredCatalog(), { "metadata-needle" })
end
engine.query = "Aurora.*"
assertKeys(engine:FilteredCatalog(), {})
''')

    def test_search_matches_displayed_names_without_hidden_metadata(self):
        self.check_filter(r'''
for _, query in ipairs({ "metadata-needle", "knife", "godly" }) do
    engine.query = query
    assertKeys(engine:FilteredCatalog(), {})
end
engine.query = nil
assertKeys(engine:FilteredCatalog(), { "k-plain", "k-chroma", "metadata-needle", "k-common" })
''')

    def test_legacy_rarity_and_chroma_filters_remain_composable(self):
        self.check_filter(r'''
engine.rarity = "Godly"
assertKeys(engine:FilteredCatalog(), { "k-plain" })
engine.rarity = "Chroma"
assertKeys(engine:FilteredCatalog(), { "k-chroma" })
engine.query = "woodland"
assertKeys(engine:FilteredCatalog(), {})
engine.rarity = "Any"
assertKeys(engine:FilteredCatalog(), { "k-common" })
''')

    def test_page_kind_and_query_override_defaults_without_mutation(self):
        self.check_filter(r'''
engine.kind, engine.query = "Knife", "woodland"
assertKeys(engine:FilteredCatalog("Gun", " AURORA "), { "g-plain" })
assert(engine.kind == "Knife" and engine.query == "woodland")
assertKeys(engine:FilteredCatalog(), { "k-common" })
assertKeys(engine:FilteredCatalog("Gun", ""), { "g-plain" })
assertKeys(engine:FilteredCatalog("Knife", ""), { "k-plain", "k-chroma", "metadata-needle", "k-common" })
''')


@unittest.skipUnless(Path(LUAU).is_file(), "Set LUAU_BIN to the Luau interpreter")
class SkinGalleryClearTests(LuauTestCase):
    def check_clear(self, body):
        self.run_luau(CLEAR_MOCKS + clear_source() + r'''
local productionUpdateStatus = engine.UpdateStatus
function engine:UpdateStatus()
    self.statusUpdates += 1
    productionUpdateStatus(self)
end
''' + body)

    def test_clear_knife_restores_every_matching_owner_and_retains_gun(self):
        self.check_clear(r'''
engine:ClearKind("Knife")
assert(engine.selected.Knife == nil and engine.selected.Gun == "gun-skin")
assert(engine.entries[knifeOne] == nil and engine.entries[knifeTwo] == nil)
assert(engine.details[knifeDetailOne] == nil and engine.details[knifeDetailTwo] == nil)
assert(engine.entries[gunOne] and engine.details[gunDetailOne])
assert(engine.displays.Knife == nil and engine.displays.Gun == gunDisplay)
assert(knifeDisplay.disconnected and not gunDisplay.disconnected)
assert(engine.displayTokens.Knife == 5 and engine.displayTokens.Gun == 7)
assert(engine.selectionTokens.Knife == 11 and engine.selectionTokens.Gun == 20)
assert(cleanupCalls.tools == 2 and cleanupCalls.details == 2 and cleanupCalls.displays == 1)
assert(engine.enabled and engine.galleryUpdates >= 1 and engine.statusUpdates >= 1)
''')

    def test_clear_gun_retains_knife_selection_and_rendering(self):
        self.check_clear(r'''
engine:ClearKind("Gun")
assert(engine.selected.Gun == nil and engine.selected.Knife == "knife-skin")
assert(engine.entries[gunOne] == nil and engine.details[gunDetailOne] == nil)
assert(engine.entries[knifeOne] and engine.entries[knifeTwo])
assert(engine.details[knifeDetailOne] and engine.details[knifeDetailTwo])
assert(engine.displays.Gun == nil and engine.displays.Knife == knifeDisplay)
assert(engine.displayTokens.Gun == 8 and engine.displayTokens.Knife == 4)
assert(engine.selectionTokens.Gun == 21 and engine.selectionTokens.Knife == 10)
assert(engine.enabled)
''')

    def test_invalid_kind_is_a_complete_noop(self):
        self.check_clear(r'''
for _, kind in ipairs({ "All", "knife", "", "Unknown", false, 1, {} }) do
    engine:ClearKind(kind)
end
engine:ClearKind(nil)
assert(engine.selected.Knife == "knife-skin" and engine.selected.Gun == "gun-skin")
assert(engine.entries[knifeOne] and engine.entries[knifeTwo] and engine.entries[gunOne])
assert(engine.details[knifeDetailOne] and engine.details[knifeDetailTwo] and engine.details[gunDetailOne])
assert(engine.displays.Knife == knifeDisplay and engine.displays.Gun == gunDisplay)
assert(engine.displayTokens.Knife == 4 and engine.displayTokens.Gun == 7)
assert(engine.selectionTokens.Knife == 10 and engine.selectionTokens.Gun == 20)
assert(cleanupCalls.tools == 0 and cleanupCalls.details == 0 and cleanupCalls.displays == 0)
assert(engine.statusUpdates == 0 and engine.galleryUpdates == 0 and #engine.notifications == 0)
''')

    def test_clear_invalidates_inflight_display_without_an_existing_visual(self):
        self.check_clear(r'''
engine.displays.Knife = nil
engine.entries, engine.details = {}, {}
engine.gallery = nil
local pendingKey, pendingToken = engine.selected.Knife, engine.displayTokens.Knife
local pendingSelectionToken = engine.selectionTokens.Knife
engine:ClearKind("Knife")
assert(engine.selected.Knife ~= pendingKey)
assert(engine.displayTokens.Knife ~= pendingToken)
assert(engine.selectionTokens.Knife ~= pendingSelectionToken)
assert(engine.displayTokens.Gun == 7 and engine.selected.Gun == "gun-skin")
assert(engine.statusUpdates >= 1)
''')

    def test_clear_selection_restores_both_kinds_and_can_repeat(self):
        self.check_clear(r'''
engine:ClearSelection()
assert(next(engine.selected) == nil and next(engine.entries) == nil)
assert(next(engine.details) == nil and next(engine.displays) == nil)
assert(engine.displayTokens.Knife == 5 and engine.displayTokens.Gun == 8)
assert(cleanupCalls.tools == 3 and cleanupCalls.details == 3 and cleanupCalls.displays == 2)
assert(engine.enabled)
engine:ClearSelection()
assert(next(engine.selected) == nil and next(engine.entries) == nil)
assert(next(engine.details) == nil and next(engine.displays) == nil)
assert(engine.displayTokens.Knife == 6 and engine.displayTokens.Gun == 9)
assert(cleanupCalls.tools == 3 and cleanupCalls.details == 3 and cleanupCalls.displays == 2)
''')


@unittest.skipUnless(Path(LUAU).is_file(), "Set LUAU_BIN to the Luau interpreter")
class SkinGalleryCatalogTests(LuauTestCase):
    def check_catalog(self, database, body):
        self.run_luau("local skinDatabase = " + database + "\n" + catalog_source() + body)

    def test_catalog_preserves_embedded_images_when_live_images_are_available(self):
        self.check_catalog(r'''{
    embedded = { t = "Knife", nm = "Aurora", r = "Godly", img = "rbxassetid://1001" },
}''', r'''
local catalog, byKey = buildCatalog({
    embedded = { ItemType = "Knife", ItemName = "Aurora", Image = "rbxassetid://2002" },
})
assert(#catalog == 1 and byKey.embedded == catalog[1])
assert(catalog[1].model == skinDatabase.embedded and catalog[1].source == "embedded")
assert(catalog[1].image == skinImageContent("rbxassetid://1001"))
assert(catalog[1].image ~= "")
''')

    def test_live_images_fill_embedded_gaps_by_key_and_case_insensitive_name(self):
        self.check_catalog(r'''{
    keyed = { t = "Knife", nm = "Aurora", r = "Godly" },
    named = { t = "Gun", nm = "Sunrise", r = "Godly", img = "" },
}''', r'''
local catalog, byKey = buildCatalog({
    keyed = { ItemType = "Knife", ItemName = "Aurora", Image = "rbxassetid://3003" },
    differentKey = { ItemType = "Gun", ItemName = "SUNRISE", ImageId = 4004 },
})
assert(#catalog == 2 and byKey.differentKey == byKey.named)
assert(byKey.keyed.image == skinImageContent("rbxassetid://3003"))
assert(byKey.named.image == skinImageContent(4004))
assert(byKey.keyed.model == skinDatabase.keyed and byKey.named.model == skinDatabase.named)
''')

    def test_live_only_catalog_uses_image_then_image_id_fallback(self):
        self.check_catalog("{}", r'''
local catalog, byKey = buildCatalog({
    first = { ItemType = "Knife", ItemName = "Aurora", Image = 5005, ImageId = 9999 },
    second = { ItemType = "Gun", ItemName = "Sunrise", ImageId = "6006" },
    third = { ItemType = "Knife", ItemName = "Woodland" },
    fourth = { ItemType = "Knife", ItemName = "Glacier", Image = "", ImageId = "7007" },
    fifth = { ItemType = "Gun", ItemName = "Noon", Image = false, ImageId = "", ItemImage = 8008 },
    sixth = { ItemType = "Gun", ItemName = "Midnight", Image = {}, Icon = "rbxassetid://9009" },
})
assert(#catalog == 6)
assert(byKey.fourth.image == skinImageContent("7007"))
assert(byKey.fifth.image == skinImageContent(8008))
assert(byKey.sixth.image == skinImageContent("rbxassetid://9009"))
assert(byKey.first.image == skinImageContent(5005))
assert(byKey.second.image == skinImageContent("6006"))
assert(byKey.third.image == "")
assert(byKey.first.model == nil and byKey.first.source == "live")
''')

    def test_embedded_catalog_sort_and_kind_separation_remain_stable(self):
        self.check_catalog(r'''{
    gun = { t = "Gun", nm = "Aurora", r = "Godly" },
    zed = { t = "Knife", nm = "Zed", r = "Godly" },
    ancient = { t = "Knife", nm = "Ancient", r = "Ancient" },
    alpha = { t = "Knife", nm = "Alpha", r = "Godly" },
    chroma = { t = "Knife", nm = "Aurora", r = "Godly", ch = true },
}''', r'''
local catalog, byKey = buildCatalog({
    duplicate = { ItemType = "Knife", ItemName = "ALPHA", Image = 7007 },
    otherKind = { ItemType = "Gun", ItemName = "Alpha", Rarity = "Godly", ImageId = 8008 },
})
local expected = { "ancient", "alpha", "zed", "otherKind", "gun", "chroma" }
assert(#catalog == #expected and byKey.duplicate == byKey.alpha)
for index, key in ipairs(expected) do assert(catalog[index].key == key) end
assert(byKey.alpha.image == skinImageContent(7007))
assert(byKey.otherKind.kind == "Gun" and byKey.otherKind.image == skinImageContent(8008))
''')


@unittest.skipUnless(Path(LUAU).is_file(), "Set LUAU_BIN to the Luau interpreter")
class SkinGalleryImageTests(LuauTestCase):
    def check_image(self, body):
        self.run_luau(image_source() + body)

    def test_numeric_ids_and_supported_content_urls_are_normalized(self):
        self.check_image(r'''
assert(skinImageContent(12345) == "rbxassetid://12345")
assert(skinImageContent("  12345 \n") == "rbxassetid://12345")
for _, content in ipairs({
    "rbxassetid://12345",
    "rbxthumb://type=Asset&id=12345&w=150&h=150",
    "rbxasset://textures/ui/GuiImagePlaceholder.png",
}) do
    assert(skinImageContent(content) == content)
end
''')

    def test_http_asset_urls_use_their_asset_id(self):
        self.check_image(r'''
local expected = "rbxthumb://type=Asset&id=12345&w=150&h=150"
assert(skinImageContent("https://www.roblox.com/asset/?id=12345") == expected)
assert(skinImageContent("http://www.roblox.com/Thumbs/Asset.ashx?assetId=12345") == expected)
assert(skinImageContent("https://www.roblox.com/Thumbs/Asset.ashx?width=150&AssetId=12345") == expected)
''')

    def test_missing_invalid_or_nonfinite_images_have_no_content(self):
        self.check_image(r'''
for _, value in ipairs({
    false, {}, function() end, 0, -1, 0 / 0, math.huge, -math.huge,
    "", "  \t\n ", "0", "-123", "javascript:123",
    "https://example.com/no-asset",
}) do
    assert(skinImageContent(value) == "", "invalid image produced content")
end
assert(skinImageContent(nil) == "")
''')


@unittest.skipUnless(Path(LUAU).is_file(), "Set LUAU_BIN to the Luau interpreter")
class SkinGalleryDefaultImageTests(LuauTestCase):
    def check_default_image(self, body):
        self.run_luau(DEFAULT_IMAGE_MOCKS + image_source() + default_image_source() + body)

    def test_saved_original_texture_takes_priority_over_active_custom_image(self):
        self.check_default_image(r'''
local knife = tool("Knife", "rbxassetid://9009", "rbxassetid://9010")
engine.details[knife] = { restore = {
    { knife, "Image", "rbxassetid://3003", true },
    { knife, "TextureId", "rbxassetid://1001", false },
} }
LocalPlayer.Character = container({ knife })
assert(engine:DefaultImage("Knife") == "rbxassetid://1001")
assert(knife.TextureId == "rbxassetid://9009" and knife:GetAttribute("Image") == "rbxassetid://9010")
''')

    def test_saved_original_attribute_is_used_when_original_texture_has_no_image(self):
        self.check_default_image(r'''
local knife = tool("Knife", "rbxassetid://9009", "rbxassetid://9010")
local other = tool("Knife", "", "")
engine.details[knife] = { restore = {
    { other, "TextureId", "rbxassetid://1111", false },
    { knife, "TextureId", "rbxassetid://2222", true },
    { knife, "Image", "rbxassetid://3333", false },
    { knife, "TextureId", "", false },
    { knife, "Image", 4004, true },
} }
LocalPlayer.Character = container({ knife })
assert(engine:DefaultImage("Knife") == "rbxassetid://4004")
''')

    def test_backpack_only_image_is_found_without_a_character(self):
        self.check_default_image(r'''
LocalPlayer.Character = nil
LocalPlayer.backpack = container({ tool("Knife", "rbxassetid://5005", "rbxassetid://6006") })
assert(engine:DefaultImage("Knife") == "rbxassetid://5005")
LocalPlayer.backpack = container({ tool("Knife", "", 6006) })
assert(engine:DefaultImage("Knife") == "rbxassetid://6006")
''')

    def test_wrong_kind_is_skipped_and_character_precedes_backpack(self):
        self.check_default_image(r'''
local gun = tool("Gun", "rbxassetid://7007", "")
local knife = tool("Knife", "rbxassetid://8008", "")
LocalPlayer.Character = container({ gun, knife })
LocalPlayer.backpack = container({ tool("Knife", "rbxassetid://9009", "") })
assert(engine:DefaultImage("Knife") == "rbxassetid://8008")
assert(engine:DefaultImage("Gun") == "rbxassetid://7007")
LocalPlayer.Character = container({ gun })
assert(engine:DefaultImage("Knife") == "rbxassetid://9009")
''')

    def test_missing_original_images_return_empty_without_using_custom_image(self):
        self.check_default_image(r'''
assert(engine:DefaultImage("Knife") == "")
local knife = tool("Knife", "rbxassetid://9009", "rbxassetid://9010")
engine.details[knife] = { restore = {} }
LocalPlayer.Character = container({ knife })
assert(engine:DefaultImage("Knife") == "")
engine.details[knife].restore = {
    { knife, "TextureId", "", false }, { knife, "Image", false, true },
}
assert(engine:DefaultImage("Knife") == "")
LocalPlayer.Character = container({ tool("Knife", "invalid", "") })
assert(engine:DefaultImage("Knife") == "")
''')


@unittest.skipUnless(Path(LUAU).is_file(), "Set LUAU_BIN to the Luau interpreter")
class SkinGalleryCardTests(LuauTestCase):
    def check_cards(self, body):
        self.run_luau(FILTER_MOCKS + image_source() + filter_source()
                      + gallery_items_source() + body)

    def test_default_card_is_always_first_and_page_searches_are_independent(self):
        self.check_cards(r'''
local knives = skinGalleryItems(engine, "Knife", " AURORA " )
assertKeys(knives, { false, "k-plain", "k-chroma" })
assert(knives[1].name == "Standard Knife" and knives[1].kind == "Knife")
assert(knives[1].rarity == "Default")
local guns = skinGalleryItems(engine, "Gun", "aurora")
assertKeys(guns, { false, "g-plain" })
assert(guns[1].name == "Standard Gun" and guns[1].kind == "Gun")
assertKeys(skinGalleryItems(engine, "Knife", "missing skin"), { false })
assertKeys(skinGalleryItems(engine, "Gun", "missing skin"), { false })
assert(engine.kind == "Knife" and engine.query == "")
assert(engine.catalog[1].key == "k-plain" and #engine.catalog == 5)
''')

    def test_default_aliases_collapse_into_the_default_card_and_supply_its_image(self):
        self.check_cards(r'''
engine.catalog = {
    { key = "Default_Knife", name = "Original", kind = "Knife", rarity = "Common", image = "" },
    { key = "KnIfE", name = "Original Knife", kind = "Knife", rarity = "Common", image = "rbxassetid://1001" },
    { key = "standard-knife", name = "Original Knife", kind = "Knife", rarity = "Common", image = "rbxassetid://2002" },
    { key = "default-name", name = "Default", kind = "Knife", rarity = "Common", image = "" },
    { key = "legit", name = "Default Darkness", kind = "Knife", rarity = "Rare", image = "" },
    { key = "DefaultGun", name = "Original", kind = "Gun", rarity = "Common", image = "rbxassetid://3003" },
    { key = "legit-gun", name = "Sunrise", kind = "Gun", rarity = "Rare", image = "" },
}
local knives = skinGalleryItems(engine, "Knife", "")
assertKeys(knives, { false, "legit" })
assert(knives[1].image == "rbxassetid://1001")
local guns = skinGalleryItems(engine, "Gun", "")
assertKeys(guns, { false, "legit-gun" })
assert(guns[1].image == "rbxassetid://3003")
assertKeys(skinGalleryItems(engine, "Knife", "sunrise"), { false })
assert(#engine.catalog == 7 and engine.catalog[1].key == "Default_Knife")
''')


@unittest.skipUnless(Path(LUAU).is_file(), "Set LUAU_BIN to the Luau interpreter")
class SkinGalleryWindowTests(LuauTestCase):
    def test_large_catalog_renders_a_bounded_window_covering_the_visible_rows(self):
        self.run_luau(gallery_window_source() + r'''
for _, width in ipairs({ 135, 300, 712, 1600 }) do
    for _, height in ipairs({ 180, 600, 1000 }) do
        for _, offset in ipairs({ -100, 0, 500, 1000000000 }) do
            local count = 10000
            local layout = skinGalleryWindow(count, width, height, offset)
            assert(layout.columns >= 1 and layout.columns <= 6)
            assert(layout.width > 0 and layout.height > 0 and layout.stride > 0)
            assert(layout.first >= 1 and layout.last <= count and layout.first <= layout.last)
            assert(layout.offset >= 0 and layout.offset <= math.max(0, layout.canvas - height))
            local firstVisible = math.floor(layout.offset / layout.stride) * layout.columns + 1
            local lastVisible = math.min(count, (math.floor((layout.offset + height) / layout.stride) + 1) * layout.columns)
            assert(layout.first <= firstVisible and layout.last >= lastVisible)
            local limit = (math.ceil(height / layout.stride) + 4) * layout.columns
            assert(layout.last - layout.first + 1 <= limit, "rendered pool scales with catalog size")
        end
    end
end
''')


if __name__ == "__main__":
    unittest.main()
