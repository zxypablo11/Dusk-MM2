"""Run the production Safe Mode round gate against lobby and map transitions."""
import subprocess
import tempfile
import unittest
from pathlib import Path
from test_mm2_farm import MOCKS, FUNCTIONS, SOURCE, LUAU, extract_function


class RoundGateTests(unittest.TestCase):
    def run_case(self, body):
        source=SOURCE.read_text(encoding="utf-8-sig")
        functions="\n".join(extract_function(source,name) for name in FUNCTIONS)
        life=extract_function(source,"roleDead")+"\n"+extract_function(source,"IsAlive").replace("local function IsAlive(","IsAlive = function(",1)
        def block(start,end):
            a=source.index(start)
            return source[a:source.index(end,a)]
        gates=block("function farmRoundState.stop()","local function applySafeFarm(")
        gates+=block("function farmRoundState.allows(","local function findCoin(")
        setup=r'''
local destroyed=0
local function playerHasTool() return false end
local function DestroyBody() destroyed+=1; root.floating=false end
local attrs={Alive=true}
function LocalPlayer:GetAttribute(name) return attrs[name] end
LocalPlayer.Name="Local"
local map={Name="Bank",Parent=workspace}
local lobby={Name="Lobby",Parent=workspace}
local spawns={Name="Spawns",Parent=map,points={}}
function spawns:GetChildren() return self.points end
local currentMap=true
local function TargetModel() return currentMap and spawns or nil end
local function getCoinContainer() return nil end
local function surface(parent)
    local object={Name="Floor",Parent=parent}
    function object:IsDescendantOf(ancestor)
        local p=self
        while p do if p==ancestor then return true end; p=p.Parent end
        return false
    end
    return object
end
local mapFloor,lobbyFloor=surface(map),surface(lobby)
local floor=lobbyFloor
workspace.Raycast=function(_,origin)
    return floor and {Instance=floor,Position=Vector3.new(origin.X,17,origin.Z)} or nil
end
local xpFullState={active=false}
'''
        code="\n".join((MOCKS,setup,life,functions,gates,extract_function(source,"NoclipLoop"),body))
        with tempfile.TemporaryDirectory(prefix="mm2-round-") as folder:
            path=Path(folder)/"test.luau";path.write_text(code)
            result=subprocess.run([LUAU,str(path)],capture_output=True,text=True,timeout=15)
        self.assertEqual(result.returncode,0,result.stdout+result.stderr)

    def test_loaded_map_and_stale_alive_in_lobby_do_not_lower_character(self):
        self.run_case(r'''
assert(not farmRoundState.allows(character,humanoid,root))
NoclipLoop()
near(root.Position.Y,20)
assert(not safeFarmState.active and not humanoid.PlatformStand and root.CanCollide)
assert(#events==0)
''')

    def test_actual_map_spawn_enters_immediately(self):
        self.run_case(r'''
floor=mapFloor
NoclipLoop()
assert(safeFarmState.active and humanoid.PlatformStand and not root.CanCollide)
near(root.Position.Y,11)
assert(farmRoundState.map==map)
''')

    def test_airborne_spawn_marker_allows_round_entry(self):
        self.run_case(r'''
floor=nil
spawns.points={{Position=Vector3.new(0,19,0),IsA=function(_,kind) return kind=="BasePart" end}}
NoclipLoop()
assert(safeFarmState.active)
''')

    def test_lobby_floor_wins_over_nearby_spawn_marker(self):
        self.run_case(r'''
spawns.points={{Position=root.Position,IsA=function() return true end}}
NoclipLoop()
assert(not safeFarmState.active)
''')

    def test_underground_continuity_and_full_bag_remain_active(self):
        self.run_case(r'''
floor=mapFloor;NoclipLoop()
floor=nil;bagFull=true
for _=1,4 do testClock+=0.1;NoclipLoop() end
assert(safeFarmState.active and root.floating)
near(root.Position.Y,11)
''')

    def test_server_lobby_teleport_cancels_tween_without_old_home_warp(self):
        self.run_case(r'''
floor=mapFloor;NoclipLoop()
local oldGeneration=farmMoveState.generation
currentTween=makeMove();local tween=currentTween
root.CFrame=CFrame.new(500,80,500);floor=lobbyFloor
NoclipLoop()
near(root.Position.X,500);near(root.Position.Y,80)
assert(tween.PlaybackState==Enum.PlaybackState.Cancelled and not currentTween)
assert(not safeFarmState.active and not humanoid.PlatformStand and humanoid.AutoRotate)
assert(root.CanCollide and not root.floating and destroyed==1)
assert(farmMoveState.generation>oldGeneration)
''')

    def test_role_death_releases_hover(self):
        self.run_case(r'''
floor=mapFloor;NoclipLoop()
attrs.Alive=false
NoclipLoop()
assert(not safeFarmState.active and root.CanCollide and not root.floating)
''')

    def test_humanoid_death_cannot_start_safe_mode(self):
        self.run_case(r'''
floor=mapFloor;humanoid.Health=0
NoclipLoop()
assert(not safeFarmState.active and #events==0)
''')

    def test_large_server_relocation_without_floor_does_not_reuse_map_permission(self):
        self.run_case(r'''
floor=mapFloor;NoclipLoop()
floor=nil;root.CFrame=CFrame.new(500,80,500)
NoclipLoop()
assert(not safeFarmState.active)
near(root.Position.X,500);near(root.Position.Y,80)
''')

    def test_removed_map_ends_underground_hold(self):
        self.run_case(r'''
floor=mapFloor;NoclipLoop()
currentMap=false;floor=nil
NoclipLoop()
assert(not safeFarmState.active and not root.floating)
''')

    def test_replacement_root_does_not_inherit_underground_permission(self):
        self.run_case(r'''
floor=mapFloor;NoclipLoop()
local newCharacter,newHumanoid,newRoot=makeCharacter(Vector3.new(400,60,0))
LocalPlayer.Character=newCharacter;floor=lobbyFloor
NoclipLoop()
near(newRoot.Position.Y,60)
assert(not safeFarmState.active and newRoot.CanCollide and not newHumanoid.PlatformStand)
''')

    def test_tween_wait_cancels_on_round_exit(self):
        self.run_case(r'''
floor=mapFloor;NoclipLoop()
local move=makeMove();currentTween=move
local generation=farmMoveState.generation
waitHook=function()
    testClock+=0.1;root.CFrame=CFrame.new(500,80,500);floor=lobbyFloor
end
assert(not waitForFarmTween(move,character,25,generation,true,coin))
assert(not safeFarmState.active and not currentTween)
near(root.Position.X,500);near(root.Position.Y,80)
''')

    def test_role_death_beats_a_healthy_humanoid_on_the_map(self):
        self.run_case(r'''
floor=mapFloor;NoclipLoop()
assert(safeFarmState.active and humanoid.Health==100)
roles.Local={Role="Innocent",Dead=true}
NoclipLoop()
assert(not safeFarmState.active and root.CanCollide and not root.floating)
''')

    def test_every_normal_mode_releases_noclip_and_tween_on_death(self):
        for mode in ("Nearest","Randomize","Nearest + XP Farm"):
            with self.subTest(mode=mode):
                self.run_case(r'''
Options.Mode.value="FARM_MODE"
floor=mapFloor
NoclipLoop();BodyVelocity()
assert(not root.CanCollide and root.floating)
local move=makeMove();currentTween=move
attrs.Alive=false
NoclipLoop()
assert(root.CanCollide and not root.floating and not currentTween)
assert(move.PlaybackState==Enum.PlaybackState.Cancelled)
'''.replace("FARM_MODE",mode))

    def test_every_normal_mode_travel_stops_on_role_death_with_health_remaining(self):
        for mode in ("Nearest","Randomize","Nearest + XP Farm"):
            with self.subTest(mode=mode):
                self.run_case(r'''
Options.Mode.value="FARM_MODE"
floor=mapFloor
NoclipLoop();BodyVelocity()
waitHook=function()
    roles.Local={Role="Innocent",Killed=true}
end
assert(not safeFarmTravel(Vector3.new(100,20,0),root,34,false,coin))
assert(#tweenFrames==1 and not currentTween and not root.floating and root.CanCollide)
assert(humanoid.Health==100)
'''.replace("FARM_MODE",mode))

    def test_dead_character_cannot_start_another_coin_hop(self):
        self.run_case(r'''
Options.Mode.value="Nearest"
roles.Local={Role="Innocent",Alive=false}
assert(not safeFarmTravel(Vector3.new(100,20,0),root,34,false,coin))
assert(#tweenFrames==0)
''')

    def test_normal_farm_stops_on_lobby_teleport_even_with_stale_alive_role(self):
        self.run_case(r'''
Options.Mode.value="Nearest";floor=mapFloor
roles.Local={Role="Innocent",Dead=false};attrs.Alive=true
NoclipLoop();BodyVelocity()
local move=makeMove();currentTween=move
root.CFrame=CFrame.new(500,80,500);floor=lobbyFloor
NoclipLoop()
assert(not currentTween and move.PlaybackState==Enum.PlaybackState.Cancelled)
assert(root.CanCollide and not root.floating)
near(root.Position.X,500);near(root.Position.Y,80)
''')

    def test_normal_travel_can_cross_a_gap_after_confirmed_round_spawn(self):
        self.run_case(r'''
Options.Mode.value="Nearest";floor=mapFloor
NoclipLoop()
floor=nil;testClock+=0.1
root.CFrame=CFrame.new(3,20,0)
assert(farmRoundState.allows(character,humanoid,root))
''')
