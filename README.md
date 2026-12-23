# Dusk MM2

Client-side MM2 UI script with the visual Skinchanger.

## Loadstring

Run the current script directly:

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/zxypablo11/Dusk-MM2/main/mm2.lua"))()
```

Or run the loader:

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/zxypablo11/Dusk-MM2/main/loader.lua"))()
```

The loader fetches the latest `mm2.lua` from `main` with a cache-busting parameter.

The Skinchanger applies visuals to the held weapon and to the weapon displays attached to your own character (DisplayRefKnife / DisplayRefGun).

The Skinchanger has separate Knife and Gun tabs with image cards and independent name searches. Click a card to apply and enable its local preview. The first Standard card stays in the results and restores only that weapon type. Knife and Gun selections are saved independently and restored by Auto Rejoin, including Standard selections. The grid reuses visible cards while scrolling and follows the selected UI theme. The embedded catalog contains 383 visual models. Additional live catalog entries resolve matching replicated weapon models by catalog key, display name or explicit model metadata. These models are cloned locally, stripped of scripts and force/constraint objects, and welded as visual-only parts. Entries containing only an image or inventory ID stay out of the clickable gallery until a real model is available. A live catalog alias with the same weapon name reuses its embedded visual model.

Tool details also follow the selected skin: hotbar/backpack icon, item attributes, sound overrides and custom hold animation.

The Auto End Round toggle is inside Auto Farm on the Main tab. A full coin bag starts the XP sequence. It flings a living sheriff when a gun is needed, collects the dropped gun, equips it and fires the Blatant shot at the murderer. An already available gun skips the sheriff step. Death or 60 seconds without finishing the sequence switches to repeatedly flinging the murderer while the round remains active. An active sheriff contact phase stops at the sequence's 60-second deadline, then finishes cleanup before the murderer fallback begins.
Misc tab: Anti AFK and Auto Rejoin toggles.
The client-side Elite attribute is applied automatically without a toggle.

Settings includes a selectable Winter preset in the existing appearance dropdown. Snow animates only while Winter is selected. Switching to another preset restores its original colours and the previous regular style settings. Midnight remains the default. Old saved Winter overrides are migrated only when their colours match the old Winter palette.

Silent Aim now hooks the gun's Shoot remote and rewrites the target CFrame directly onto the murderer with movement prediction.
Auto End Round also handles death/lobby state while an active round and a living murderer remain.

Auto Farm stops every farm mode when Humanoid health/state, the Alive attribute or round-role death reports a dead character. Death cancels travel and coin touch, removes BodyVelocity and restores collisions. The same map-position gate also stops normal modes after a lobby teleport, including when cached roles still say alive. Gaps between map floors retain movement permission only for the same map and root.

All fling actions now use the BodyThrust contact routine adapted from [LemresyFlinger](https://github.com/lemresy/LemresyFlinger/blob/main/Main.lua) by Lemresy, integrated directly with the existing buttons and Auto End. There is no chat prefix, chat listener or remote fling module call. The force is (12500, 0, 12500) with application location (-10, 5, 10). Normal and murderer targets use centered contact without outside offsets. The initial horizontal pose is set once, then position updates preserve the rotation created by BodyThrust. Core contact parts on both characters are temporarily collidable and the local humanoid uses Physics while the force runs. Each attempt starts with cleared previous references and motion, creates a fresh force, and destroys it before returning home. Cleanup restores collisions, camera and humanoid gait settings and settles residual motion before another attempt. Attempts have a 200-frame/eight-second bound and respect the Auto End XP deadline. Failed cleanup is retained for recovery before the next attempt. If the local player dies during an attempt, contact stops and cleanup preserves any server lobby teleport instead of returning to the old map.

Choose Safe Mode in Auto Farm's Farm Mode dropdown. In the lobby the character stands and moves normally. Entry requires a living character actually above the current map floor or near its round spawn markers. After the round spawn the character lies horizontally beneath the map, hovers six studs below each coin and travels between coins from below. It skips coins within 35 horizontal studs of the murderer and routes that pass within 28 studs. Movement checks continue during travel, so an approaching murderer cancels the route. When no safe coin is available, it waits at its current position beneath the map. Disabling farming or changing modes restores the character and collisions. Returning to the lobby cancels active travel, releases hover and restores movement without teleporting back to an old map position.

Safe Mode maintains its planned underground height and horizontal pose during movement and idle periods. Brief rotation or small position corrections retain the existing return point. Interrupted movement freezes at the last commanded height. A full bag with Auto End disabled waits underground for the next round. Annoy, target teleport, Dodge Knife and AntiVoid pause their position changes while Safe Mode owns the character. Auto End can still take over for its XP and round-end sequence.

Nearest + XP Farm uses the same full-bag sequence as Auto End Round. Both share one state machine so they do not issue competing movement or fling actions. The sequence waits for server role and weapon changes, with the 60-second murderer-fling fallback measured from its start.

Safe Mode coin pickup retries root-to-coin firetouchinterest attempts at six studs below the coin, using 0 then 1 after 0.06 seconds. It respects the Collected attribute and temporarily skips unconfirmed pickups after the retry budget is exhausted.

Auto Rejoin queues a reload script through queue_on_teleport/queueonteleport before teleporting, so the loader runs again after the rejoin. The queued chunk passes the selected Mode and currently enabled toggles (AutoFarm, AutoEndRound, SilentAim, Skinchanger pick, AutoRejoin, ...) via getgenv().DuskMM2Restore and the script re-applies them on startup. Older queued SafeFarm values migrate to the Safe Mode dropdown selection.

Auto Farm pacing and kick protection: farm movement now runs through safeFarmTravel in hops (max 90 studs, 0.3s pause between hops) at 34 studs/s (32 in Safe Mode, down from 70), removes the old instant CFrame jumps and 5000-speed tweens, waits 2.5s after each spawn, enforces a random 1.1s+ pause between coins, aborts when the character moves faster than 110 studs/s, and throttles lobby reset tweens. Auto Rejoin now also watches GuiService error messages, the RobloxPromptGui disconnect prompt and LocalPlayer removal, retries TeleportToPlaceInstance up to 5 times on a kick/disconnect and queues the reload script before each attempt.

Standalone Remote Probe script: `dusk_remote_probe.lua` is a separate executor script (not part of mm2.lua) with its own draggable window. Load it with `loadstring(game:HttpGet("https://raw.githubusercontent.com/zxypablo11/Dusk-MM2/main/dusk_remote_probe.lua", true))()`. It scans remotes, probes getter RemoteFunctions read-only, probes Battlepass/Coin remotes with common argument templates, runs an XP boost test against GiveXP + GetPlayerLevel, logs live FireServer/InvokeServer traffic, and has a path/args sender for Fire and Invoke.

Chams, Auto Farm and Silent Aim fixes: roles are now synced from `ReplicatedStorage.Modules.CurrentRoundClient.PlayerData` (with `Remotes.Gameplay.GetCurrentPlayerData` fallback and weapon-tag scanning), `IsAlive` falls back to the `Alive` attribute/humanoid state instead of trusting stale role tables, and highlights always initialize their fill/outline/depth properties with murderer red, sheriff/hero blue, innocent green and dead grey. Coin scanning finds `CoinContainer`/`CurrentMap` coins plus tagged `ServerCoinPart` parts with `CoinID`/`Collected` attributes, no longer crashes on a missing character or container, and keeps the hop/cooldown farm pacing. Silent Aim now uses the real `GunRaycastAttachment` shot origin with `GunShoulderAttachment`/HRP fallbacks, 0.16s server-cooldown pacing, supports Shoot/ShootGun FireServer and InvokeServer via `__namecall`, skips exploit callers with `checkcaller`, and falls back to `gun.Activated` when metamethod hooks are unavailable.

Executor robustness fixes: OasisUI and the helper module are now loaded through a guarded fetch helper that rejects non-string `game:HttpGet` results, falls back to executor request APIs and tries alternate OasisUI URLs instead of crashing `loadstring`; the helper module load is optional so its failure no longer blocks the UI. `BodyVelocity`, `DestroyBody`, character reset and the invisibility toggle no longer index `LocalPlayer.Character` without a nil check. Silent Aim and the separate probe live logger avoid nested Instance method calls inside their `__namecall` hooks, which could overwrite the pending namecall method on executors like Potassium. Silent Aim forwards shots directly without a scanner or live logger in the MM2 UI. The standalone probe logs calls after `oldNamecall` returns, fixes the `makeArgsPack` template crash, retries `GetPlayerLevel` with the player-name argument and reports an empty remote path clearly.
Probe follow-up: after the 22:03 log showed `GetPlayerLevel` returning `1, nil, false` while `GetFullInventory(LocalPlayer.Name)` reported `NewXP=21631` and `Prestige=4`, the probe now snapshots profile stat fields (XP, level, prestige, coins, etc.) from `GetFullInventory` before/after each XP Test step and before/after the BP/Coin run. The XP Test also fires a bare `GiveXP(600)` payload. This makes real XP/coin deltas visible even if `GetPlayerLevel` ignores the server-side profile
Probe profile watch: the 22:10 XP Test log proved that client-fired `GiveXP` (1/10/100/600, bare and with player name) and `LevelUp` leave `XP=0`, `NewXP=21631` and `Prestige=4` unchanged, while `GetPlayerLevel` stays `1, nil, false`. The probe now has a read-only `Profile` button and a `Watch` toggle that snapshots `GetFullInventory(LocalPlayer.Name)` every 1.5s and logs `[PROFILE] changed: ...` when XP/Prestige/Coins fields change, so legitimate round-end XP gains can be correlated with Live FireServer traffic.
Probe live/watch cleanup: the 22:13 log showed the Live logger drowning in the probe's own `GetFullInventory` Watch calls and Watch firing on `PlayTime` changes every minute. Probe-initiated `InvokeServer`/`FireServer` calls now increment an internal call depth so the Live hook skips them, `PlayTime` is excluded from stat snapshots, and `[PROFILE] changed` logs only a compact diff (e.g. `XP: 0 -> 100`) instead of the full line.

Fling target resolution: `Fling Murderer`/`Fling Sheriff` and Auto End Round now build a deduplicated candidate list with the actual Knife/Gun holder first, then canonicalized role-table entries (including `SelectedRole`), then the fetched fallback name even when stale role entries exist. Centered contact also recognizes lowercase `SelectedRole` values and knife holders, so the real murderer cannot be skipped by stale role data.

Hidden touch-fling pulse: while the local character is in centered contact with the target, each contact cycle launches it two studs behind the target along the saved home-to-target direction and applies the Touch Fling velocity pulse (`direction * 10000 + (0, 10000, 0)`, RenderStepped wait, restore original velocity, Stepped wait, alternating `±0.1` vertical step), then pins `CFrame` back to the contact frame before the next Heartbeat. The pulse writes both `AssemblyLinearVelocity` and legacy `Velocity` so modern physics sees the spike, and the local character is never left flying on its own. Cleanup zeroes both `AssemblyLinearVelocity` and legacy `Velocity`/`AssemblyAngularVelocity`, so the local character does not keep flying or slide after the fling.

Fling movement unblock and duration: attempts run up to 200 iterations/eight seconds so contact and the touch-fling pulse have time to launch the target, while cleanup holds the character for only 3 settle frames instead of the old 1.5s watch loop. Every target is centered at its exact root position instead of using ±4 Stud offsets. Hidden-property release no longer treats readable engine defaults as owned handles, so a failed read can no longer leave `pendingState` stuck and freeze every later fling attempt before contact.

## Offline tests

Install Python and the official Luau CLI. From the repository root, set `LUAU_BIN` to the interpreter path and run the tests. For example, in PowerShell with Luau extracted to `C:\Tools\Luau` run the following commands.

```powershell
$env:LUAU_BIN = 'C:\Tools\Luau\luau.exe'
python -m unittest discover -s tests -p 'test_mm2_*.py' -v
& 'C:\Tools\Luau\luau-compile.exe' --null mm2.lua
```

The tests execute source blocks extracted from `mm2.lua` against offline Roblox and OasisUI mocks. They cover farm movement and cancellation, round-end transitions, XP flow, fling cleanup and retries, Winter theme changes, skin decoding, gallery callbacks and virtualization, independent skin restoration, stale asynchronous loads and shot forwarding after scanner removal. They do not execute the full script, contact game servers or verify live collection, hits or physics replication.
