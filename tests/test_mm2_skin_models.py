"""Exercise actual replicated-visual lookup and sanitized cloning, without network calls."""
import subprocess
import tempfile
import unittest
from pathlib import Path
from test_mm2_skin_gallery import production_source, extract, LUAU

MOCKS=r'''
local function typeof(v) return type(v)=="table" and v._type or type(v) end
local Vector3={new=function(x,y,z) return {X=x,Y=y,Z=z} end}
local function frame(x)
    return {X=x,ToObjectSpace=function(self,other) return frame(other.X-self.X) end}
end
local all={}
local methods={}
function methods:IsA(class)
    return class==self.ClassName or (class=="BasePart" and (self.ClassName=="Part" or self.ClassName=="MeshPart"))
        or (class=="LuaSourceContainer" and self.ClassName=="Script")
        or (class=="JointInstance" and self.ClassName=="Weld")
        or (class=="Constraint" and self.ClassName=="AlignPosition")
end
function methods:IsDescendantOf(parent)
    local object=self.Parent
    while object do if object==parent then return true end;object=object.Parent end
    return false
end
function methods:GetChildren()
    local children={}
    for _,o in ipairs(all) do if o.Parent==self then children[#children+1]=o end end
    return children
end
function methods:GetDescendants()
    local children={}
    for _,o in ipairs(all) do if o:IsDescendantOf(self) then children[#children+1]=o end end
    return children
end
function methods:FindFirstChild(name)
    for _,o in ipairs(self:GetChildren()) do if o.Name==name then return o end end
end
function methods:FindFirstChildWhichIsA(class,recursive)
    for _,o in ipairs(recursive and self:GetDescendants() or self:GetChildren()) do if o:IsA(class) then return o end end
end
function methods:Destroy()
    for _,o in ipairs(self:GetDescendants()) do o.Parent=nil;o.destroyed=true end
    self.Parent=nil;self.destroyed=true
end
local function object(class,name,parent)
    local o=setmetatable({_type="Instance",ClassName=class,Name=name or class,Parent=parent,Archivable=true,CFrame=frame(0)}, {__index=methods})
    all[#all+1]=o
    return o
end
local Instance={new=function(class) return object(class) end}
local ReplicatedStorage=object("Folder","ReplicatedStorage")
'''

class SkinModelTests(unittest.TestCase):
    def run_case(self,body,clone=False):
        s=production_source()
        production=extract(s,"    local function skinVisualIndex()","    local function readLiveWeapons()")
        if clone:
            production+="local SkinModel={}\n"+extract(s,"    function SkinModel.cloneVisual(","    local RARITY_RANK =")
        with tempfile.TemporaryDirectory(prefix="mm2-models-") as folder:
            p=Path(folder)/"check.luau";p.write_text(MOCKS+production+body)
            result=subprocess.run([LUAU,str(p)],capture_output=True,text=True,timeout=15)
        self.assertEqual(result.returncode,0,result.stdout+result.stderr)

    def test_catalog_key_resolves_actual_replicated_model(self):
        self.run_case(r'''
local assets=object("Folder","Assets",ReplicatedStorage)
local model=object("Model","NewKnife",assets)
object("MeshPart","Handle",model)
local entry=skinLiveModel({},"NewKnife","New Knife","rbxassetid://3",skinVisualIndex())
assert(entry and entry.d==model and entry.h==model and entry.img=="rbxassetid://3")
''')

    def test_explicit_instance_and_name_metadata_are_resolved(self):
        self.run_case(r'''
local model=object("Tool","ActualModel",ReplicatedStorage)
object("Part","Handle",model)
local index=skinVisualIndex()
assert(skinLiveModel({Model=model},"Other","Other","",index).d==model)
assert(skinLiveModel({WeaponModel="ActualModel"},"Other","Other","",index).d==model)
''')

    def test_images_and_inventory_ids_are_never_treated_as_models(self):
        self.run_case(r'''
local entry=skinLiveModel({Image=12345,ImageId=12345,ItemID=12345},"Missing","Missing","rbxassetid://12345",{})
assert(entry==nil)
''')

    def test_wrong_instance_class_and_empty_models_are_unavailable(self):
        self.run_case(r'''
local label=object("ImageLabel","NewKnife",ReplicatedStorage)
assert(not skinLiveModel({Model=label},"NewKnife","NewKnife","",skinVisualIndex()))
local empty=object("Model","Empty",ReplicatedStorage)
assert(not skinLiveModel({Model=empty},"Empty","Empty","",{}))
''')

    def test_nonarchivable_model_or_root_cannot_create_clickable_preview(self):
        self.run_case(r'''
local model=object("Model","NewGun",ReplicatedStorage)
local root=object("Part","Handle",model)
model.Archivable=false
assert(not skinLiveModel({Model=model},"NewGun","NewGun","",{}))
model.Archivable=true;root.Archivable=false
assert(not skinLiveModel({Model=model},"NewGun","NewGun","",{}))
''')

    def test_cloned_tool_keeps_sibling_geometry_and_strips_code_and_forces(self):
        self.run_case(r'''
local wrapper=object("Tool","NewGun")
local root=object("MeshPart","Handle",wrapper);root.CFrame=frame(10)
local sibling=object("Part","Barrel",wrapper);sibling.CFrame=frame(13)
local code=object("Script","Code",root)
local force=object("AlignPosition","Force",root)
local oldWeld=object("Weld","Old",root)
local remote=object("RemoteEvent","Remote",root)
local mesh=object("SpecialMesh","Mesh",root)
local source={Clone=function() return wrapper end}
local visual=SkinModel.cloneVisual(source)
assert(visual==root and not root.Parent and not root.destroyed and wrapper.destroyed)
assert(sibling.Parent==root and not sibling.destroyed and mesh.Parent==root)
assert(code.destroyed and force.destroyed and oldWeld.destroyed and remote.destroyed)
local weld=sibling:FindFirstChildWhichIsA("Weld")
assert(weld and weld.Part0==root and weld.Part1==sibling and weld.C0.X==3)
for _,part in ipairs({root,sibling}) do
    assert(not part.Anchored and not part.CanCollide and not part.CanTouch and not part.CanQuery and part.Massless)
end
''',clone=True)

    def test_basepart_clone_and_failed_clone_cleanup(self):
        self.run_case(r'''
local root=object("Part","Handle")
assert(SkinModel.cloneVisual({Clone=function() return root end})==root)
assert(not SkinModel.cloneVisual({Clone=function() return nil end}))
local wrapper=object("Model","Empty")
assert(not SkinModel.cloneVisual({Clone=function() return wrapper end}))
assert(wrapper.destroyed)
local bad=object("Folder","Handle")
local tool=object("Tool","Wrong");bad.Parent=tool
assert(not SkinModel.cloneVisual({Clone=function() return tool end}))
assert(tool.destroyed and bad.destroyed)
''',clone=True)

    def test_build_dispatches_instance_models_and_rejects_missing_data(self):
        self.run_case(r'''
local source=object("Part","Source")
local root=object("MeshPart","Handle")
function source:Clone() return root end
assert(SkinModel.build({},source)==root)
assert(not SkinModel.build({},nil))
assert(not SkinModel.build({},"rbxassetid://12345"))
''',clone=True)
