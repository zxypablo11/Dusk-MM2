"""Run the actual gallery constructor and UI events with Roblox UI substitutes."""

from pathlib import Path
import unittest

from test_mm2_skin_gallery import (LUAU, LuauTestCase, extract, filter_source,
                                   gallery_items_source, gallery_window_source,
                                   image_source, production_source)


def gallery_source():
    return extract(production_source(), "local function createSkinGallery(controller)",
                   "local function registerSkinFlag(")


def config_source():
    return extract(production_source(), "local function registerSkinFlag(",
                   "engine.gallery = createSkinGallery(engine)")


def restore_flags_source():
    return extract(production_source(), "-- Restore flags queued by Auto Rejoin before the teleport.",
                   "local function getPlatformPosition(")


UI_MOCKS = r'''
local connections = {}
local function signal()
    local event = { connections = {} }
    function event:Connect(callback)
        local connection = { Connected = true, callback = callback }
        function connection:Disconnect() self.Connected = false end
        self.connections[#self.connections + 1] = connection
        connections[#connections + 1] = connection
        return connection
    end
    function event:Fire(...)
        for _, connection in ipairs(table.clone(self.connections)) do
            if connection.Connected then connection.callback(...) end
        end
    end
    return event
end
local Vector2 = { new = function(x, y) return { X = x, Y = y } end }
Vector2.zero = Vector2.new(0, 0)
local UDim2 = {
    new = function(xs, xo, ys, yo)
        return { X = { Scale = xs or 0, Offset = xo or 0 }, Y = { Scale = ys or 0, Offset = yo or 0 } }
    end,
    fromOffset = function(x, y) return { X = { Scale = 0, Offset = x }, Y = { Scale = 0, Offset = y } } end,
    fromScale = function(x, y) return { X = { Scale = x, Offset = 0 }, Y = { Scale = y, Offset = 0 } } end,
}
local function color(r, g, b)
    local value = { R = r, G = g, B = b }
    function value:Lerp(other, weight)
        return color(self.R + (other.R - self.R) * weight,
            self.G + (other.G - self.G) * weight, self.B + (other.B - self.B) * weight)
    end
    return value
end
local Color3 = { new = color, fromRGB = function(r, g, b) return color(r / 255, g / 255, b / 255) end }
local Enum = setmetatable({}, { __index = function(container, group)
    local values = setmetatable({}, { __index = function(_, name) return group .. "." .. name end })
    rawset(container, group, values)
    return values
end })
local deferred = {}
local task = { defer = function(callback) deferred[#deferred + 1] = callback end }
local function flushDeferred()
    while #deferred > 0 do table.remove(deferred, 1)() end
end
local Node = {}
local function detach(object, parent)
    if not parent then return end
    for index, child in ipairs(parent.children) do
        if child == object then table.remove(parent.children, index) break end
    end
end
local function node(className, properties)
    local object = {
        children = {}, signals = {},
        properties = { ClassName = className, Name = className, Visible = true,
            Text = "", Image = "", AbsoluteSize = Vector2.new(700, 500),
            CanvasPosition = Vector2.zero, Destroyed = false },
    }
    setmetatable(object, {
        __index = function(self, name)
            if Node[name] then return Node[name] end
            if name == "Activated" or name == "MouseEnter" or name == "MouseLeave" then
                if not self.signals[name] then self.signals[name] = signal() end
                return self.signals[name]
            end
            return self.properties[name]
        end,
        __newindex = function(self, name, value)
            assert(not self.properties.Destroyed, "mutated a destroyed UI object")
            local previous = self.properties[name]
            if previous == value then return end
            if name == "Parent" then
                detach(self, previous)
                if value then value.children[#value.children + 1] = self end
            end
            self.properties[name] = value
            local changed = self.signals["property:" .. name]
            if changed then changed:Fire() end
        end,
    })
    for name, value in pairs(properties or {}) do object[name] = value end
    return object
end
function Node:GetPropertyChangedSignal(name)
    local key = "property:" .. name
    if not self.signals[key] then self.signals[key] = signal() end
    return self.signals[key]
end
function Node:GetChildren() return table.clone(self.children) end
function Node:GetDescendants()
    local result = {}
    local function visit(parent)
        for _, child in ipairs(parent.children) do
            result[#result + 1] = child
            visit(child)
        end
    end
    visit(self)
    return result
end
function Node:Destroy()
    if self.Destroyed then return end
    for _, child in ipairs(table.clone(self.children)) do child:Destroy() end
    for _, event in pairs(self.signals) do
        for _, connection in ipairs(event.connections) do connection:Disconnect() end
    end
    detach(self, self.Parent)
    self.properties.Parent = nil
    self.properties.Destroyed = true
end
local palette = {
    Surface = color(0.1, 0.1, 0.1), SurfaceHover = color(0.2, 0.2, 0.2),
    Accent = color(0.2, 0.7, 1), Stroke = color(0.3, 0.3, 0.3),
    StrokeTransparency = 0.5, SurfaceTransparency = 0.1, TextMuted = color(0.6, 0.6, 0.6),
}
local Theme = { bindings = {}, unbound = {}, refreshes = 0, Font = function() return "MockFont" end }
function Theme.Refresh(object)
    Theme.refreshes += 1
    for property, value in pairs(Theme.bindings[object] or {}) do
        if type(value) == "function" then
            object[property] = value(palette)
        else
            object[property] = palette[value] or value
        end
    end
end
function Theme.Unbind(object) Theme.bindings[object] = nil Theme.unbound[object] = true end
local Util = {}
function Util.New(className, arguments)
    local values = table.clone(arguments)
    local bindings = values.Theme
    values.Theme = nil
    local object = node(className, values)
    if bindings then Theme.bindings[object] = bindings Theme.Refresh(object) end
    return object
end
function Util.Corner(_, parent) return Util.New("UICorner", { Parent = parent }) end
function Util.Stroke(parent) return Util.New("UIStroke", { Parent = parent, Theme = { Color = "Stroke" } }) end
function Util.Label(arguments) return Util.New("TextLabel", arguments) end
function Util.Icon(name, arguments)
    local values = table.clone(arguments)
    values.Image = "icon://" .. name
    return Util.New("ImageLabel", values)
end
local OasisUI = { Util = Util, Theme = Theme, Flags = {} }
local Window = { scale = 1, Maid = { items = {} }, Config = { touches = 0, flags = {} } }
function Window:GetScale() return self.scale end
function Window.Config:Touch() self.touches += 1 end
function Window.Config:Register(name, handle)
    assert(self.flags[name] == nil, "flag registered twice")
    self.flags[name] = handle
end
function Window.Config:Unregister(name, handle)
    if self.flags[name] == handle then self.flags[name] = nil end
end
function Window.Maid:Give(item) self.items[#self.items + 1] = item return item end
function Window.Maid:Clean()
    for index = #self.items, 1, -1 do
        local item = self.items[index]
        if type(item) == "function" then item() else item:Disconnect() end
    end
    table.clear(self.items)
end
local createdTabs = {}
local Tabs = { Skinchanger = {} }
function Tabs.Skinchanger:SubTab(arguments)
    local sub = { arguments = arguments, Page = { Frame = node("Frame"),
        Columns = { node("Frame") }, EmptyLabel = node("TextLabel"), EmptyIcon = node("ImageLabel") } }
    createdTabs[#createdTabs + 1] = sub
    return sub
end
local engine = { catalog = {}, byKey = {}, selected = {}, enabled = false,
    kind = "Knife", rarity = "Any", query = "", calls = { select = {}, clear = {}, enabled = {}, notifications = {} } }
local function addItem(key, name, kind, image)
    local item = { key = key, name = name, kind = kind, rarity = "Godly", image = image or "" }
    engine.catalog[#engine.catalog + 1] = item
    engine.byKey[key] = item
end
addItem("DefaultKnife", "Default Knife", "Knife", "rbxassetid://101")
addItem("DefaultGun", "Default Gun", "Gun", "rbxassetid://102")
addItem("knife-aurora", "Aurora Knife", "Knife", "rbxassetid://1001")
addItem("gun-aurora", "Aurora Gun", "Gun", "rbxassetid://1002")
addItem("knife-ebony", "Ebony Knife", "Knife")
for index = 1, 400 do
    addItem("knife-" .. index, string.format("Knife Finish %03d", index), "Knife", "rbxassetid://" .. (2000 + index))
    addItem("gun-" .. index, string.format("Gun Finish %03d", index), "Gun", "rbxassetid://" .. (3000 + index))
end
function engine:Select(key)
    local item = assert(self.byKey[key])
    self.calls.select[#self.calls.select + 1] = key
    self.selected[item.kind] = key
    self.lastPick = key
    if self.gallery then self.gallery:UpdateSelection() end
end
function engine:SetEnabled(enabled)
    self.calls.enabled[#self.calls.enabled + 1] = enabled
    self.enabled = enabled
    if self.gallery then self.gallery:UpdateSelection() end
end
function engine:ClearKind(kind)
    self.calls.clear[#self.calls.clear + 1] = kind
    self.selected[kind] = nil
    if self.gallery then self.gallery:UpdateSelection() end
end
function engine:Notify(message) self.calls.notifications[#self.calls.notifications + 1] = message end
local function activeCards(view)
    local result = {}
    for _, card in ipairs(view.pool) do
        if card.button.Visible then result[#result + 1] = card end
    end
    return result
end
local function cardFor(view, key)
    for _, card in ipairs(view.pool) do if card.item and card.item.key == key then return card end end
    error("expected card not visible: " .. tostring(key))
end
'''


@unittest.skipUnless(Path(LUAU).is_file(), "Set LUAU_BIN to the Luau interpreter")
class SkinGalleryUiTests(LuauTestCase):
    def check_ui(self, body):
        self.run_luau(UI_MOCKS + image_source() + filter_source()
                      + gallery_items_source() + gallery_window_source() + gallery_source() + r'''
local gallery = createSkinGallery(engine)
engine.gallery = gallery
gallery:Refresh()
local knife, gun = gallery.views.Knife, gallery.views.Gun
''' + body)

    def test_constructor_creates_two_native_tabs_parented_to_their_pages(self):
        self.check_ui(r'''
assert(#createdTabs == 2)
for index, kind in ipairs({ "Knife", "Gun" }) do
    local sub, view = createdTabs[index], gallery.views[kind]
    assert(sub.arguments.Title == kind and sub.arguments.Id == kind)
    assert(sub.arguments.Empty == "")
    assert(view.root.Parent == sub.Page.Frame)
    assert(view.scroll.AutomaticCanvasSize == Enum.AutomaticSize.None)
    assert(not sub.Page.Columns[1].Visible and not sub.Page.EmptyLabel.Visible and not sub.Page.EmptyIcon.Visible)
    assert(view.items[1].key == false and view.items[1].name == "Standard " .. kind)
    assert(#activeCards(view) < 40 and #view.items > 400)
    assert(cardFor(view, false).selected and cardFor(view, false).mark.Text == "DEFAULT")
end
assert(knife.count.Text == "402 SKINS" and gun.count.Text == "401 SKINS")
''')

    def test_selecting_cards_enables_and_standard_resets_only_its_own_kind(self):
        self.check_ui(r'''
cardFor(knife, "knife-aurora").button.Activated:Fire()
assert(engine.enabled and engine.selected.Knife == "knife-aurora")
assert(#engine.calls.enabled == 1 and engine.calls.enabled[1] == true)
assert(cardFor(knife, "knife-aurora").selected and not cardFor(knife, false).selected)
cardFor(gun, "gun-aurora").button.Activated:Fire()
assert(engine.selected.Gun == "gun-aurora" and engine.selected.Knife == "knife-aurora")
assert(#engine.calls.enabled == 1)
cardFor(knife, false).button.Activated:Fire()
assert(engine.selected.Knife == nil and engine.selected.Gun == "gun-aurora")
assert(engine.enabled and engine.calls.clear[1] == "Knife")
assert(cardFor(knife, false).selected and cardFor(gun, "gun-aurora").selected)
cardFor(gun, false).button.Activated:Fire()
assert(engine.selected.Gun == nil and engine.calls.clear[2] == "Gun")
assert(Window.Config.touches == 4)
''')

    def test_search_events_keep_each_page_kind_and_query_independent(self):
        self.check_ui(r'''
knife.search.Text = " AURORA "
assert(#knife.items == 2 and knife.items[2].key == "knife-aurora")
assert(knife.count.Text == "1 SKIN" and #gun.items == 402 and gun.search.Text == "")
gun.search.Text = "finish 123"
assert(#gun.items == 2 and gun.items[2].key == "gun-123")
assert(#knife.items == 2 and knife.items[2].key == "knife-aurora")
knife.search.Text = "no matching skin"
assert(#knife.items == 1 and knife.items[1].key == false and knife.count.Text == "0 SKINS")
assert(#activeCards(knife) == 1 and #activeCards(gun) == 2)
local searchFrame = knife.search.Parent
for _, child in ipairs(searchFrame:GetChildren()) do
    if child.ClassName == "TextButton" then child.Activated:Fire() end
end
assert(knife.search.Text == "" and #knife.items == 403)
assert(gun.search.Text == "finish 123" and #gun.items == 2)
''')

    def test_recycled_card_activation_uses_current_item_and_hidden_cards_do_nothing(self):
        self.check_ui(r'''
local first = knife.pool[1]
local original = first.item
first.button.MouseEnter:Fire()
assert(first.hovered and knife.preview.Text == original.name)
knife.scroll.CanvasPosition = Vector2.new(0, 5000)
assert(knife.pool[1] == first and first.item ~= original and first.item.key ~= false)
assert(not first.hovered and first.image.Image == first.item.image)
local currentKey = first.item.key
first.button.Activated:Fire()
assert(engine.selected.Knife == currentKey and engine.calls.select[1] == currentKey)
local spare = knife.pool[2]
knife.search.Text = "nothing visible"
assert(first.item.key == false and first.button.Visible)
assert(spare.item == nil and not spare.button.Visible and spare.image.Image == "")
local before = #engine.calls.select
local touches = Window.Config.touches
spare.button.Activated:Fire()
assert(#engine.calls.select == before and Window.Config.touches == touches)
''')

    def test_resize_scroll_and_tab_visibility_render_a_bounded_current_window(self):
        self.check_ui(r'''
knife.scroll.AbsoluteSize = Vector2.new(135, 240)
local narrow = activeCards(knife)
assert(#narrow < 10)
for _, card in ipairs(narrow) do assert(card.button.Position.X.Offset == 2) end
Window.scale = 2
knife.scroll.AbsoluteSize = Vector2.new(1400, 1000)
knife.scroll.CanvasPosition = Vector2.new(0, 10000000)
local layout = skinGalleryWindow(#knife.items, 700, 500, knife.scroll.CanvasPosition.Y)
assert(knife.scroll.CanvasPosition.Y == layout.offset)
assert(knife.pool[1].item == knife.items[layout.first])
local current = activeCards(knife)
assert(current[#current].item == knife.items[layout.last] and #current < 40)
createdTabs[1].Page.Frame.Visible = false
createdTabs[1].Page.Frame.Visible = true
assert(#deferred >= 1)
flushDeferred()
assert(knife.pool[1].item == knife.items[layout.first])
''')

    def test_images_fallbacks_and_hover_match_the_current_card(self):
        self.check_ui(r'''
local imageCard = cardFor(knife, "knife-aurora")
assert(imageCard.image.Visible and imageCard.image.Image == "rbxassetid://1001")
assert(not imageCard.fallback.Visible)
local fallback = cardFor(knife, "knife-ebony")
assert(not fallback.image.Visible and fallback.fallback.Visible and fallback.image.Image == "")
imageCard.button.Activated:Fire()
fallback.button.MouseEnter:Fire()
assert(fallback.hovered and knife.preview.Text == "Ebony Knife")
fallback.button.MouseLeave:Fire()
assert(not fallback.hovered and knife.preview.Text == "Selected  /  Aurora Knife")
''')

    def test_unavailable_live_card_cannot_select_enable_or_change_saved_choices(self):
        self.check_ui(r'''
local item = engine.byKey["knife-aurora"]
item.source, item.model = "live", nil
gallery:Refresh()
local card = cardFor(knife, item.key)
assert(card.rarity.Text == "Preview unavailable")
assert(card.image.Visible and card.image.Image == item.image)
card.button.Activated:Fire()
assert(not engine.enabled and next(engine.selected) == nil)
assert(#engine.calls.select == 0 and #engine.calls.enabled == 0 and Window.Config.touches == 0)
assert(engine.calls.notifications[1] == "No visual model is available for Aurora Knife.")
engine:Select("knife-ebony")
engine:Select("gun-aurora")
engine:SetEnabled(true)
card.button.Activated:Fire()
assert(engine.enabled and engine.selected.Knife == "knife-ebony" and engine.selected.Gun == "gun-aurora")
assert(#engine.calls.select == 2 and #engine.calls.enabled == 1 and #engine.calls.notifications == 2)
assert(Window.Config.touches == 0)
''')

    def test_default_image_updates_existing_standard_cards_when_selection_changes(self):
        self.check_ui(r'''
local current = { Knife = "rbxassetid://8008", Gun = "rbxassetid://7007" }
function engine:DefaultImage(kind) return current[kind] end
gallery:UpdateSelection()
local knifeCard, gunCard = cardFor(knife, false), cardFor(gun, false)
assert(knife.items[1].image == current.Knife and knifeCard.image.Image == current.Knife)
assert(gun.items[1].image == current.Gun and gunCard.image.Image == current.Gun)
assert(knifeCard.image.Visible and not knifeCard.fallback.Visible)
current.Knife = "rbxassetid://9009"
gallery:UpdateSelection()
assert(cardFor(knife, false) == knifeCard and knifeCard.image.Image == current.Knife)
assert(gunCard.image.Image == current.Gun)
knife.search.Text = "nothing matches"
assert(knife.items[1].image == current.Knife and knifeCard.image.Image == current.Knife)
''')

    def test_cleanup_unbinds_all_theme_objects_and_disconnects_every_callback(self):
        self.check_ui(r'''
local rootKnife, rootGun = knife.root, gun.root
local savedButtonCallback = knife.pool[2].button.Activated.connections[1].callback
local savedSearchCallback = knife.search:GetPropertyChangedSignal("Text").connections[1].callback
assert(next(Theme.bindings) ~= nil)
Window.Maid:Clean()
assert(not gallery.alive and rootKnife.Destroyed and rootGun.Destroyed)
assert(next(Theme.bindings) == nil and Theme.unbound[rootKnife] and Theme.unbound[rootGun])
for _, connection in ipairs(connections) do assert(not connection.Connected) end
local touches = Window.Config.touches
savedButtonCallback()
savedSearchCallback()
gallery:Refresh()
gallery:Render(knife)
gallery:UpdateSelection()
assert(#engine.calls.select == 0 and Window.Config.touches == touches)
''')

    def test_saved_kind_flags_load_without_changing_the_other_kind_or_touching_config(self):
        self.check_ui(config_source() + r'''
local knifeFlag = assert(OasisUI.Flags.SkinchangerKnife)
local gunFlag = assert(OasisUI.Flags.SkinchangerGun)
assert(knifeFlag:Get() == false and gunFlag:Get() == false)
knifeFlag:Load("knife-aurora")
gunFlag:Load("gun-aurora")
assert(engine.selected.Knife == "knife-aurora" and engine.selected.Gun == "gun-aurora")
assert(knifeFlag:Save() == "knife-aurora" and gunFlag:Save() == "gun-aurora")
assert(Window.Config.touches == 0)
knifeFlag:Load("gun-aurora")
assert(engine.selected.Knife == nil and engine.selected.Gun == "gun-aurora")
assert(engine.calls.clear[1] == "Knife" and knifeFlag:Save() == false)
knifeFlag:Set("knife-ebony")
assert(engine.selected.Knife == "knife-ebony" and Window.Config.touches == 1)
gunFlag:Set(false)
assert(engine.selected.Gun == nil and engine.selected.Knife == "knife-ebony")
assert(Window.Config.touches == 2)
''')

    def test_legacy_single_pick_loads_but_is_not_written_back(self):
        self.check_ui(config_source() + r'''
local legacy = assert(OasisUI.Flags.SkinchangerPick)
OasisUI.Flags.SkinchangerKnife:Load("knife-aurora")
legacy:Load("gun-aurora")
assert(engine.selected.Knife == "knife-aurora" and engine.selected.Gun == "gun-aurora")
assert(legacy:Get() == "gun-aurora" and legacy:Save() == nil)
legacy:Load("missing-key")
assert(engine.selected.Knife == "knife-aurora" and engine.selected.Gun == "gun-aurora")
OasisUI.Flags.SkinchangerEnabled:Load(true)
assert(engine.enabled and Window.Config.touches == 0)
OasisUI.Flags.SkinchangerEnabled:Set(false)
assert(not engine.enabled and Window.Config.touches == 1)
''')

    def test_config_cleanup_removes_its_handles_and_preserves_a_replacement(self):
        self.check_ui(config_source() + r'''
local expected = { "SkinchangerEnabled", "SkinchangerKnife", "SkinchangerGun", "SkinchangerPick" }
local count = 0
for _ in pairs(Window.Config.flags) do count += 1 end
assert(count == #expected)
for _, name in ipairs(expected) do
    assert(Window.Config.flags[name] == OasisUI.Flags[name])
end
local replacement = {}
OasisUI.Flags.SkinchangerKnife = replacement
Window.Maid:Clean()
assert(next(Window.Config.flags) == nil)
assert(OasisUI.Flags.SkinchangerKnife == replacement)
assert(OasisUI.Flags.SkinchangerGun == nil and OasisUI.Flags.SkinchangerEnabled == nil and OasisUI.Flags.SkinchangerPick == nil)
''')

    def test_rejoin_restore_preserves_false_choices_and_enabled_value(self):
        self.check_ui(config_source() + r'''
engine:Select("knife-aurora")
engine:Select("gun-aurora")
engine:SetEnabled(true)
local Options = {}
local restored = {}
for _, name in ipairs({ "SkinchangerKnife", "SkinchangerGun", "SkinchangerEnabled" }) do
    local handle = assert(OasisUI.Flags[name])
    Options[name] = { SetValue = function(_, value)
        restored[name] = value
        handle:Set(value)
    end }
end
local genv = { DuskMM2Restore = {
    { "SkinchangerKnife", false }, { "SkinchangerGun", false }, { "SkinchangerEnabled", false },
} }
local function getgenv() return genv end
''' + restore_flags_source() + r'''
assert(restored.SkinchangerKnife == false and restored.SkinchangerGun == false)
assert(restored.SkinchangerEnabled == false and not engine.enabled)
assert(engine.selected.Knife == nil and engine.selected.Gun == nil)
assert(genv.DuskMM2Restore == nil)
''')

    def test_rejoin_restore_applies_legacy_safe_farm_after_other_flags(self):
        self.run_luau(r'''
local calls = {}
local Options = {
    SkinchangerKnife = { SetValue = function(_, value)
        calls[#calls + 1] = { "SkinchangerKnife", value }
    end },
    SkinchangerGun = { SetValue = function(_, value)
        calls[#calls + 1] = { "SkinchangerGun", value }
    end },
    SkinchangerEnabled = { SetValue = function(_, value)
        calls[#calls + 1] = { "SkinchangerEnabled", value }
    end },
    Mode = { SetValue = function(_, value) calls[#calls + 1] = { "Mode", value } end },
}
local genv = { DuskMM2Restore = {
    false, "malformed", {}, { false, true }, { "UnknownFlag", true },
    { "SkinchangerKnife", false }, { "SkinchangerGun", "gun-aurora" },
    { "SafeFarm", true }, { "SkinchangerEnabled", true }, { "IgnoredNil" },
} }
local function getgenv() return genv end
''' + restore_flags_source() + r'''
assert(#calls == 4 and genv.DuskMM2Restore == nil)
assert(calls[1][1] == "SkinchangerKnife" and calls[1][2] == false)
assert(calls[2][1] == "SkinchangerGun" and calls[2][2] == "gun-aurora")
assert(calls[3][1] == "SkinchangerEnabled" and calls[3][2] == true)
assert(calls[4][1] == "Mode" and calls[4][2] == "Safe Mode")
''')

    def test_rejoin_restore_false_legacy_safe_farm_does_not_override_mode(self):
        self.run_luau(r'''
local mode, count = "Standard", 0
local Options = { Mode = { SetValue = function(_, value) mode = value count += 1 end } }
local genv = { DuskMM2Restore = { { "Mode", "Aggressive Mode" }, { "SafeFarm", false } } }
local function getgenv() return genv end
''' + restore_flags_source() + r'''
assert(mode == "Aggressive Mode" and count == 1 and genv.DuskMM2Restore == nil)
''')


if __name__ == "__main__":
    unittest.main()
