"""Verify stale role/tool data cannot mark a dead character alive."""
import os, shutil, subprocess, tempfile, unittest
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
LUAU=os.getenv("LUAU_BIN") or shutil.which("luau") or str(Path(tempfile.gettempdir())/"codex-luau-0.751"/"luau.exe")
SOURCE=ROOT.joinpath("mm2.lua").read_text(encoding="utf-8-sig")
def block(name,following):
 a=SOURCE.index(name); return SOURCE[a:SOURCE.index(following,a)]
ROLE=block('local function roleDead(entry)','local function normalizeRoleEntry')
ALIVE=block('local function IsAlive(Player, roleTable)','local function _Fetch')
MOCK=r'''
local Enum={HumanoidStateType={Dead="Dead",Running="Running"}}
local function playerHasTool() return true end
local function roleNameOf(entry) return type(entry)=="table" and entry.Role or nil end
local function makePlayer(health,alive,role)
 local humanoid={Health=health,state="Running"};local char={}
 function humanoid:GetState() return self.state end
 function char:FindFirstChildOfClass() return humanoid end
 function char:FindFirstChild(name) return (name=="HumanoidRootPart" or name=="HumanoidCloned") and {} or nil end
 local p={Name="Local",Character=char,attrs={Alive=alive}}
 function p:GetAttribute(name) return self.attrs[name] end
 return p,humanoid
end
'''
class AliveGuardTests(unittest.TestCase):
 def run_case(self,body):
  with tempfile.TemporaryDirectory(prefix="mm2-alive-") as d:
   f=Path(d)/"check.luau";f.write_text(MOCK+ROLE+ALIVE+body)
   r=subprocess.run([LUAU,str(f)],capture_output=True,text=True,timeout=10)
  self.assertEqual(r.returncode,0,r.stdout+r.stderr)
 def test_health_zero_wins_over_tools_and_role(self):
  self.run_case('p,h=makePlayer(0,nil,{Role="Innocent"});assert(not IsAlive(p,{Local={Role="Innocent"}}))')
 def test_alive_false_wins_over_stale_humanoid_and_role(self):
  self.run_case('p,h=makePlayer(100,false,{Role="Innocent"});assert(not IsAlive(p,{Local={Role="Innocent"}}))')
 def test_dead_role_wins_over_health_and_tools(self):
  self.run_case('p,h=makePlayer(100,nil,{Role="Innocent",Dead=true});assert(not IsAlive(p,{Local={Role="Innocent",Dead=true}}))')
 def test_live_character_with_root_remains_alive(self):
  self.run_case('p,h=makePlayer(100,nil,{Role="Innocent"});assert(IsAlive(p,{Local={Role="Innocent"}}))')

 def test_dead_humanoid_state_wins_over_nonzero_health_and_cloned_humanoid(self):
  self.run_case('local p,h=makePlayer(100,true);h.state="Dead";assert(not IsAlive(p,{Local={Role="Innocent"}}))')
 def test_killed_and_nested_role_data_win_over_cloned_humanoid(self):
  for flag in ('true','1','"true"'):
   self.run_case('local p,h=makePlayer(100,true);assert(not IsAlive(p,{PlayerData={Local={Role="Innocent",Killed='+flag+'}}}))')
 def test_role_alive_false_wins_over_stale_attributes(self):
  self.run_case('local p,h=makePlayer(100,true);assert(not IsAlive(p,{Local={Role="Innocent",Alive=false}}))')
