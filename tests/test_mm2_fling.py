"""Offline checks of the actual fling driver and cleanup against simulated frames."""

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


def actual_fling_block():
    start = SOURCE.index("local FLING_COOLDOWN =")
    return SOURCE[start:SOURCE.index("local function flingRole(", start)]


MOCKS = r'''
local now = 100
local os = {clock=function() return now end}
local Vector3 = {}
local vectorMethods = {}
local vectorMeta = {
    __index=function(v, key)
        if key == "Magnitude" then return math.sqrt(v.X*v.X + v.Y*v.Y + v.Z*v.Z) end
        if key == "Unit" then return v * (1 / v.Magnitude) end
        return vectorMethods[key]
    end,
    __add=function(a,b) return Vector3.new(a.X+b.X,a.Y+b.Y,a.Z+b.Z) end,
    __sub=function(a,b) return Vector3.new(a.X-b.X,a.Y-b.Y,a.Z-b.Z) end,
    __mul=function(a,n) return Vector3.new(a.X*n,a.Y*n,a.Z*n) end,
}
function Vector3.new(x,y,z) return setmetatable({_type="Vector3",X=x or 0,Y=y or 0,Z=z or 0},vectorMeta) end
function vectorMethods:Dot(b) return self.X*b.X+self.Y*b.Y+self.Z*b.Z end
Vector3.zero = Vector3.new()
local CFrame = {}
local frameMeta = {}
frameMeta.__index=function(frame,key)
    if key == "LookVector" then return Vector3.new(0,0,-1) end
    if key == "UpVector" then return Vector3.new(0,math.cos(frame.pitch),math.sin(frame.pitch)) end
end
frameMeta.__mul=function(a,b)
    return setmetatable({Position=a.Position+b.Position,pitch=a.pitch+b.pitch},frameMeta)
end
frameMeta.__add=function(a,b) return setmetatable({Position=a.Position+b,pitch=a.pitch},frameMeta) end
function CFrame.new(x,y,z)
    return setmetatable({Position=type(x)=="table" and x or Vector3.new(x,y,z),pitch=0},frameMeta)
end
function CFrame.Angles(x,y,z) return setmetatable({Position=Vector3.zero,pitch=x},frameMeta) end
local function typeof(value) return type(value)=="table" and value._type or type(value) end
local Enum={HumanoidStateType={GettingUp="GettingUp", Physics="Physics"}}
local writes={}
local function makePart(name,position)
    local data={Name=name,Position=position,CFrame=CFrame.new(position),Parent=true,
        AssemblyLinearVelocity=Vector3.zero,AssemblyAngularVelocity=Vector3.zero,
        CanCollide=true,CollisionGroup="Default",Anchored=false,hidden={}}
    data.IsA=function(_,kind) return kind=="BasePart" end
    local part=setmetatable({}, {
        __index=function(_,key) return data[key] end,
        __newindex=function(self,key,value)
            writes[#writes+1]={part=self,key=key,value=value,at=now}
            if key=="CFrame" then data.Position=value.Position end
            data[key]=value
        end,
    })
    return part
end
local function makeCharacter(position)
    local root=makePart("HumanoidRootPart",position)
    local torso=makePart("Torso",position)
    local head=makePart("Head",position+Vector3.new(0,2,0))
    local humanoid={Health=100,PlatformStand=false,AutoRotate=true,Sit=false,WalkSpeed=16,
        JumpPower=50,JumpHeight=7.2,states={}}
    function humanoid:ChangeState(state) self.states[#self.states+1]=state end
    local character={Parent=true,parts={root,torso,head},humanoid=humanoid}
    function character:FindFirstChild(name)
        for _,part in ipairs(self.parts) do if part.Name==name then return part end end
        return nil
    end
    function character:FindFirstChildOfClass(name) return name=="Humanoid" and humanoid or nil end
    function character:GetDescendants() return self.parts end
    return character,humanoid,root
end
local character,humanoid,root=makeCharacter(Vector3.new(0,20,0))
local targetCharacter,targetHumanoid,targetRoot=makeCharacter(Vector3.new(10,20,0))
local LocalPlayer={Name="Local",Character=character,Parent=true}
local target={Name="Target",Character=targetCharacter,Parent=true}
local workspace={CurrentCamera={CFrame=CFrame.new(),CameraSubject=humanoid},Gravity=196.2,FallenPartsDestroyHeight=-500}
local VOID_Y=-500
local farmMoveState={generation=0,collisions={}}
local safeFarmState={active=false}
local currentTween,lastTeleportedCoin,flingBusy=nil,{},false
local flingTarget
local resetCalls={restore=0,destroy=0,collisions=0}
local function restoreSafeFarm() resetCalls.restore+=1; safeFarmState.active=false end
local function DestroyBody() resetCalls.destroy+=1 end
local function restoreFarmCollisions()
    resetCalls.collisions+=1
    for part,canCollide in pairs(farmMoveState.collisions) do part.CanCollide=canCollide end
    table.clear(farmMoveState.collisions)
end
local hiddenWrites={}
local rejectHidden=false
local function sethiddenproperty(part,key,value)
    if rejectHidden then error("hidden property unavailable") end
    hiddenWrites[#hiddenWrites+1]={part=part,key=key,value=value}
    part.hidden[key]=value
end
local function gethiddenproperty(part,key) return part.hidden[key] end
local InstanceHandle={new=function(value) return {value=value} end}
local Options=setmetatable({}, {__index=function() return {GetValue=function() return false end} end})
local function getgenv() return {} end
local moduleCalls=0
local module={fling=function() moduleCalls+=1; error("Remote module must not execute") end}
local beforeFrame,afterFrame=nil,nil
local frames=0
local RunService={Heartbeat={Wait=function()
    frames+=1
    assert(frames<1000,"Fling frame budget exceeded")
    now+=0.1
    if beforeFrame then beforeFrame(frames) end
    if afterFrame then afterFrame(frames) end
end}}
local function near(a,b) assert(math.abs(a-b)<0.00001,tostring(a).." ~= "..tostring(b)) end
local function atHome()
    near(root.Position.X,0); near(root.Position.Y,20); near(root.Position.Z,0)
    near(root.AssemblyLinearVelocity.Magnitude,0)
    near(root.AssemblyAngularVelocity.Magnitude,0)
    assert(not flingBusy and root.hidden.PhysicsRepRootPart==nil)
    assert(root.hidden.PhysicsRepRootRef==nil,"Hidden root handle remains bound after cleanup")
    assert(moduleCalls==0,"Driver delegated to the external fling module")
end
local function hasContact()
    return (root.Position-targetRoot.Position).Magnitude<0.001
        and math.abs(root.CFrame.pitch+math.pi/2)<0.00001
        and root.AssemblyLinearVelocity.Magnitude>1e6
end
'''


@unittest.skipUnless(Path(LUAU).is_file(), "Set LUAU_BIN to the Luau interpreter")
class FlingTests(unittest.TestCase):
    def run_luau(self, body, prefix=""):
        with tempfile.TemporaryDirectory(prefix="mm2-fling-") as folder:
            script=Path(folder)/"check.luau"
            script.write_text(MOCKS+prefix+actual_fling_block()+body+'\nprint("PASS")\n',encoding="utf-8")
            result=subprocess.run([LUAU,str(script)],capture_output=True,text=True,timeout=15)
        self.assertEqual(result.returncode,0,result.stdout+result.stderr)
        self.assertIn("PASS",result.stdout)

    def test_unchanged_target_is_not_success_and_cleans_up(self):
        self.run_luau(r'''
local home=root.CFrame
local contacts=0
beforeFrame=function()
    assert(flingBusy,"Busy ended before cleanup")
    if hasContact() then contacts+=1 end
end
assert(flingTarget(target,false)==false)
assert(contacts>0,"Driver never made direct center contact")
assert(root.CFrame==home,"Cleanup changed the original return frame")
assert(flingLastAt[target]==nil,"No target response must not start success cooldown")
atHome()
''')

    def test_target_velocity_after_contact_is_success(self):
        self.run_luau(r'''
beforeFrame=function()
    assert(flingBusy)
    if hasContact() then targetRoot.AssemblyLinearVelocity=Vector3.new(251,0,0) end
end
assert(flingTarget(target,false)==true)
assert(flingLastAt[target]~=nil)
atHome()
''')

    def test_target_displacement_after_contact_is_success(self):
        self.run_luau(r'''
local responded=false
beforeFrame=function()
    if not responded and hasContact() then
        targetRoot.CFrame=CFrame.new(40,20,0)
        responded=true
    end
end
assert(flingTarget(target,false)==true and responded)
atHome()
''')

    def test_target_death_after_contact_is_success(self):
        self.run_luau(r'''
beforeFrame=function() if hasContact() then targetHumanoid.Health=0 end end
assert(flingTarget(target,false)==true)
atHome()
''')

    def test_target_death_before_contact_is_not_success(self):
        self.run_luau(r'''
beforeFrame=function(frame) if frame==1 then targetHumanoid.Health=0 end end
assert(flingTarget(target,false)==false)
assert(flingLastAt[target]==nil)
atHome()
''')

    def test_preexisting_target_speed_without_new_reaction_is_not_success(self):
        self.run_luau(r'''
targetRoot.AssemblyLinearVelocity=Vector3.new(300,0,0)
local contacts=0
beforeFrame=function() if hasContact() then contacts+=1 end end
assert(flingTarget(target,false)==false and contacts>0)
assert(flingLastAt[target]==nil)
atHome()
''')

    def test_constant_existing_target_flight_is_not_new_fling_success(self):
        self.run_luau(r'''
targetRoot.AssemblyLinearVelocity=Vector3.new(300,0,0)
local contacts=0
beforeFrame=function()
    if hasContact() then contacts+=1 end
    targetRoot.CFrame=CFrame.new(targetRoot.Position+Vector3.new(30,0,0))
end
assert(flingTarget(target,false)==false and contacts>0)
assert(flingLastAt[target]==nil)
atHome()
''')

    def test_precontact_position_jump_does_not_count_as_fling_success(self):
        self.run_luau(r'''
local contacts=0
beforeFrame=function(frame)
    if frame==1 then targetRoot.CFrame=CFrame.new(10010,20,0) end
    if hasContact() then contacts+=1 end
end
assert(flingTarget(target,false)==false and contacts>0)
assert(flingLastAt[target]==nil)
atHome()
''')

    def test_normal_target_walking_after_contact_is_not_success(self):
        self.run_luau(r'''
targetRoot.AssemblyLinearVelocity=Vector3.new(16,0,0)
local contacts=0
beforeFrame=function()
    if hasContact() then contacts+=1 end
    targetRoot.CFrame=CFrame.new(targetRoot.Position+Vector3.new(1.6,0,0))
end
assert(flingTarget(target,false)==false and contacts>0)
assert(flingLastAt[target]==nil)
atHome()
''')

    def test_attempt_deadline_stops_new_contacts_and_still_finishes_cleanup(self):
        self.run_luau(r'''
local deadline=now+0.35
local contacts=0
beforeFrame=function()
    assert(flingBusy)
    if hasContact() then contacts+=1 end
end
assert(flingTarget(target,false,deadline)==false and contacts>0)
local contactWrites=0
for _,write in ipairs(writes) do
    if write.part==root and write.key=="CFrame" and (write.value.Position-targetRoot.Position).Magnitude<0.001 then
        contactWrites+=1
        assert(write.at<deadline,"Driver wrote another center contact after its deadline")
    end
end
assert(contactWrites>0 and now>deadline+1.5)
assert(flingLastAt[target]==nil)
atHome()
''')

    def test_expired_and_invalid_deadlines_do_not_prepare_or_contact(self):
        self.run_luau(r'''
for _,deadline in ipairs({now,now-1,0/0,math.huge,-math.huge,"invalid"}) do
    local previousWrites=#writes
    local previousFrames=frames
    assert(flingTarget(target,false,deadline)==false)
    assert(#writes==previousWrites and frames==previousFrames)
    assert(farmMoveState.generation==0 and resetCalls.restore==0 and resetCalls.destroy==0)
    atHome()
end
''')

    def test_consecutive_unsuccessful_attempts_have_no_vertical_drift(self):
        self.run_luau(r'''
local contacts=0
beforeFrame=function() if hasContact() then contacts+=1 end end
for _=1,3 do
    local home=root.CFrame
    local before=contacts
    assert(flingTarget(target,false)==false)
    assert(contacts>before,"An unsuccessful attempt blocked the next retry")
    assert(root.CFrame==home)
    atHome()
end
''')

    def test_success_cooldown_blocks_an_immediate_second_attempt(self):
        self.run_luau(r'''
beforeFrame=function() if hasContact() then targetRoot.AssemblyLinearVelocity=Vector3.new(251,0,0) end end
assert(flingTarget(target,false)==true)
atHome()
local completedFrames=frames
assert(flingTarget(target,false)==false)
assert(frames==completedFrames,"Success cooldown allowed another physical attempt")
atHome()
''')

    def test_reaction_thresholds_require_more_than_boundary_values(self):
        self.run_luau(r'''
local changed=false
beforeFrame=function()
    if not changed and hasContact() then
        targetRoot.CFrame=CFrame.new(35,20,0)
        targetRoot.AssemblyLinearVelocity=Vector3.new(250,0,0)
        changed=true
    end
end
assert(flingTarget(target,false)==false and changed)
assert(flingLastAt[target]==nil)
atHome()
''')

    def test_error_after_binding_releases_and_returns_home(self):
        self.run_luau(r'''
local contacted=false
beforeFrame=function()
    assert(flingBusy)
    if hasContact() then contacted=true; error("simulated physics failure") end
end
assert(flingTarget(target,false)==false and contacted)
atHome()
assert(not humanoid.PlatformStand and humanoid.AutoRotate)
''')

    def test_respawn_never_moves_or_zeros_replacement_character(self):
        self.run_luau(r'''
local replacement,replacementHumanoid,replacementRoot=makeCharacter(Vector3.new(500,80,500))
replacementRoot.AssemblyLinearVelocity=Vector3.new(1,2,3)
local respawned=false
beforeFrame=function()
    if not respawned and hasContact() then
        LocalPlayer.Character=replacement
        writes={}
        respawned=true
    end
end
assert(flingTarget(target,false)==false and respawned)
for _,write in ipairs(writes) do
    for _,part in ipairs(replacement.parts) do
        assert(write.part~=part,"Old fling wrote to the replacement character")
    end
end
near(replacementRoot.Position.X,500)
near(replacementRoot.Position.Y,80)
near(replacementRoot.AssemblyLinearVelocity.X,1)
assert(root.hidden.PhysicsRepRootPart==nil and root.hidden.PhysicsRepRootRef==nil and not flingBusy)
''')

    def test_hidden_property_failure_still_cleans_up(self):
        self.run_luau(r'''
rejectHidden=true
assert(flingTarget(target,false)==false)
atHome()
''')

    def test_cleanup_restores_both_characters_collision_groups_and_humanoid_flags(self):
        self.run_luau(r'''
local original={}
for _,owner in ipairs({character,targetCharacter}) do
    for index,part in ipairs(owner.parts) do
        part.CanCollide=index==2
        part.CollisionGroup=owner==character and "LocalOriginal" or "TargetOriginal"
        original[part]={collide=part.CanCollide,group=part.CollisionGroup}
    end
end
humanoid.PlatformStand=true
humanoid.AutoRotate=false
humanoid.Sit=true
local contacts=0
beforeFrame=function()
    if hasContact() then
        contacts+=1
        for part in pairs(original) do
            assert(part.CanCollide and part.CollisionGroup=="Default","Contact frame lacks physical collisions")
        end
    end
end
assert(flingTarget(target,false)==false and contacts>0)
for part,saved in pairs(original) do
    assert(part.CanCollide==saved.collide and part.CollisionGroup==saved.group,"Cleanup lost original collision settings")
end
assert(humanoid.PlatformStand and not humanoid.AutoRotate and humanoid.Sit)
atHome()
''')

    def test_safe_farm_noclip_is_restored_before_snapshot_and_contact(self):
        self.run_luau(r'''
root.CanCollide=false
farmMoveState.collisions[root]=true
local contacts=0
beforeFrame=function()
    if hasContact() then
        contacts+=1
        assert(root.CanCollide and targetRoot.CanCollide)
    end
end
assert(flingTarget(target,false)==false and contacts>0)
assert(resetCalls.collisions==1 and root.CanCollide==true)
assert(next(farmMoveState.collisions)==nil)
atHome()
''')

    def test_late_cleanup_impulse_is_settled_while_busy(self):
        self.run_luau(r'''
local contacted,lateImpulse=false,false
local homeFrames=0
beforeFrame=function()
    assert(flingBusy,"Cleanup released ownership before settling")
    if hasContact() then contacted=true end
    if contacted and (root.Position-Vector3.new(0,20,0)).Magnitude<0.001 then
        homeFrames+=1
        if homeFrames==7 then
            lateImpulse=true
            root.CFrame=CFrame.new(100,80,0)
            root.AssemblyLinearVelocity=Vector3.new(500,0,0)
            root.AssemblyAngularVelocity=Vector3.new(0,100,0)
        end
    end
end
assert(flingTarget(target,false)==false and lateImpulse)
assert(homeFrames>7,"Watch phase ended immediately after late impulse")
atHome()
''')

    def test_replaced_root_in_same_character_is_untouched(self):
        self.run_luau(r'''
local replacementRoot=makePart("HumanoidRootPart",Vector3.new(500,80,500))
replacementRoot.AssemblyLinearVelocity=Vector3.new(1,2,3)
local replaced=false
beforeFrame=function()
    if not replaced and hasContact() then
        character.parts[1]=replacementRoot
        root.Parent=nil
        writes={}
        replaced=true
    end
end
assert(flingTarget(target,false)==false and replaced)
for _,write in ipairs(writes) do
    assert(write.part~=replacementRoot,"Cleanup wrote to a replaced HumanoidRootPart")
end
near(replacementRoot.Position.X,500)
near(replacementRoot.AssemblyLinearVelocity.X,1)
assert(not flingBusy and root.hidden.PhysicsRepRootPart==nil and root.hidden.PhysicsRepRootRef==nil)
''')

    def test_wrapper_rejects_reentrant_attempt_during_cleanup(self):
        self.run_luau(r'''
local rejected=0
beforeFrame=function()
    assert(flingBusy)
    assert(flingTarget(target,true)==false)
    rejected+=1
end
assert(flingTarget(target,false)==false)
assert(rejected>0)
atHome()
''')

    def test_allow_dead_only_relaxes_local_health(self):
        self.run_luau(r'''
humanoid.Health=0
assert(not canFling(target,false))
assert(canFling(target,true))
targetHumanoid.Health=0
assert(not canFling(target,true))
assert(not canFling(LocalPlayer,true) and not canFling(nil,true))
''')


if __name__=="__main__":
    unittest.main()
