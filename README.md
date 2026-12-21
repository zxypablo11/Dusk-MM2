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

Tool details also follow the selected skin: hotbar/backpack icon, item attributes, sound overrides and custom hold animation.

Main tab: Auto End Round toggle automatically flings the murderer when the coin bag is full or the local player is dead.
Misc tab: Anti AFK and Auto Rejoin toggles.
The client-side Elite attribute is applied automatically without a toggle.

Silent Aim now hooks the gun's Shoot remote and rewrites the target CFrame directly onto the murderer with movement prediction.
Auto End Round also works after death/lobby state without the alive-only distance window blocking the murderer.

Fling now uses the sustained rep-root method: bind PhysicsRepRootPart, repeated root placement with PlatformStand, high AssemblyLinearVelocity/AssemblyAngularVelocity pulses, and active-round gating for Auto End Round.

Fling now uses the Smoking Scripts module:fling (same call as Vertex) and wraps it with local-state cleanup, target-response detection and a sustained rep-root fallback.

Auto Farm Safe Mode (SafeFarm): lies under the map with PlatformStand, teleports to coins from below, filters out coins near the murderer and paths crossing the murderer, cancels unsafe tweens and restores the player on exit.

XP Farm full-bag flow: when the coin bag is full in Nearest + XP Farm, it checks whether the sheriff is alive and whether a gun is available, flings a living sheriff, grabs the dropped gun, then fires the blatant murderer shot for the bonus XP.

Safe Mode coin pickup now uses the CandyFarm-style 6 stud underfloor depth with repeated root->coin firetouchinterest attempts (0 then 1 after 0.06s), waits for the server to collect, and only then cools the coin down instead of renaming it away immediately.

Fling now binds both PhysicsRepRootPart and PhysicsRepRootRef (when InstanceHandle is available), waits for the module fling without aborting it, treats only >300 velocity or >120 studs displacement as success, and lets the sustained rep-root fallback keep pumping velocity instead of stopping at the first target movement.

Auto Rejoin now queues a reload script through queue_on_teleport/queueonteleport before teleporting, so the loader runs again after the rejoin. The queued chunk passes the currently enabled toggles (Mode, AutoFarm, SafeFarm, AutoEndRound, SilentAim, Skinchanger pick, AutoRejoin, ...) via getgenv().DuskMM2Restore and the script re-applies them on startup.

Auto Farm pacing and kick protection: farm movement now runs through safeFarmTravel in hops (max 90 studs, 0.3s pause between hops) at 34 studs/s (32 in Safe Mode, down from 70), removes the old instant CFrame jumps and 5000-speed tweens, waits 2.5s after each spawn, enforces a random 1.1s+ pause between coins, aborts when the character moves faster than 110 studs/s, and throttles lobby reset tweens. Auto Rejoin now also watches GuiService error messages, the RobloxPromptGui disconnect prompt and LocalPlayer removal, retries TeleportToPlaceInstance up to 5 times on a kick/disconnect and queues the reload script before each attempt.

Remote Scanner tab: statically scans ReplicatedStorage, ReplicatedFirst, Workspace, your character and backpack for RemoteEvent, UnreliableRemoteEvent and RemoteFunction instances, scores them by useful keywords (battlepass, tier, coin, reward, shop, trade, quest, ...), supports text filtering, clipboard copy of the full list, and a Live Remote Logger that hooks __namecall FireServer/InvokeServer to capture argument and return-value summaries per remote. A Remote Sender lets you FireServer or InvokeServer the selected remote with comma separated Luau arguments parsed through loadstring.

Standalone Remote Probe script: `dusk_remote_probe.lua` is a separate executor script (not part of mm2.lua) with its own draggable window. Load it with `loadstring(game:HttpGet("https://raw.githubusercontent.com/zxypablo11/Dusk-MM2/main/dusk_remote_probe.lua", true))()`. It scans remotes, probes getter RemoteFunctions read-only, probes Battlepass/Coin remotes with common argument templates, runs an XP boost test against GiveXP + GetPlayerLevel, logs live FireServer/InvokeServer traffic, and has a path/args sender for Fire and Invoke.

Chams, Auto Farm and Silent Aim fixes: roles are now synced from `ReplicatedStorage.Modules.CurrentRoundClient.PlayerData` (with `Remotes.Gameplay.GetCurrentPlayerData` fallback and weapon-tag scanning), `IsAlive` falls back to the `Alive` attribute/humanoid state instead of trusting stale role tables, and highlights always initialize their fill/outline/depth properties with murderer red, sheriff/hero blue, innocent green and dead grey. Coin scanning finds `CoinContainer`/`CurrentMap` coins plus tagged `ServerCoinPart` parts with `CoinID`/`Collected` attributes, no longer crashes on a missing character or container, and keeps the hop/cooldown farm pacing. Silent Aim now uses the real `GunRaycastAttachment` shot origin with `GunShoulderAttachment`/HRP fallbacks, 0.16s server-cooldown pacing, supports Shoot/ShootGun FireServer and InvokeServer via `__namecall`, skips exploit callers with `checkcaller`, and falls back to `gun.Activated` when metamethod hooks are unavailable.

Executor robustness fixes: OasisUI and the helper module are now loaded through a guarded fetch helper that rejects non-string `game:HttpGet` results, falls back to executor request APIs and tries alternate OasisUI URLs instead of crashing `loadstring`; the helper module load is optional so its failure no longer blocks the UI. `BodyVelocity`, `DestroyBody`, character reset and the invisibility toggle no longer index `LocalPlayer.Character` without a nil check. Silent Aim and the probe live logger now avoid nested Instance method calls inside their `__namecall` hooks (which could overwrite the pending namecall method on executors like Potassium) and log remote calls only after `oldNamecall` returns; the probe also fixes the `makeArgsPack` template crash, retries `GetPlayerLevel` with the player-name argument, and reports an empty remote path clearly.
Probe follow-up: after the 22:03 log showed `GetPlayerLevel` returning `1, nil, false` while `GetFullInventory(LocalPlayer.Name)` reported `NewXP=21631` and `Prestige=4`, the probe now snapshots profile stat fields (XP, level, prestige, coins, etc.) from `GetFullInventory` before/after each XP Test step and before/after the BP/Coin run. The XP Test also fires a bare `GiveXP(600)` payload. This makes real XP/coin deltas visible even if `GetPlayerLevel` ignores the server-side profile
Probe profile watch: the 22:10 XP Test log proved that client-fired `GiveXP` (1/10/100/600, bare and with player name) and `LevelUp` leave `XP=0`, `NewXP=21631` and `Prestige=4` unchanged, while `GetPlayerLevel` stays `1, nil, false`. The probe now has a read-only `Profile` button and a `Watch` toggle that snapshots `GetFullInventory(LocalPlayer.Name)` every 1.5s and logs `[PROFILE] changed: ...` when XP/Prestige/Coins fields change, so legitimate round-end XP gains can be correlated with Live FireServer traffic.
Probe live/watch cleanup: the 22:13 log showed the Live logger drowning in the probe's own `GetFullInventory` Watch calls and Watch firing on `PlayTime` changes every minute. Probe-initiated `InvokeServer`/`FireServer` calls now increment an internal call depth so the Live hook skips them, `PlayTime` is excluded from stat snapshots, and `[PROFILE] changed` logs only a compact diff (e.g. `XP: 0 -> 100`) instead of the full line.
