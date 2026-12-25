# Developing Outfitter

The entry point is `lua/autorun/outfitter.lua`. Its ordered includes show which files run on each side. The two bundled readers in `lua/includes/modules` are available in both realms. No npm build or amalgamation step is required.

## Integration choices

The merge joins classic-box/dev at `a80fa38` with Metastruct/dev at `881f810`. The latter includes dependency work, HTTP download controls and compression, model inspection, autowear fixes, per-player status and handling for server-assigned outfits.

Keep `gui.lua` and `gui_browser.lua` as the only window and Workshop browser. The newer browser, its quick-view badges, the alternate window selector and the player hover HUD are excluded. The initial HTTP warning remains. Language files ship locally with the addon. The browser does not replace the game's URL handler. The server uses the fork's Workshop ID.

## Code map

| Area | Files in `lua/outfitter` | Responsibility |
| --- | --- | --- |
| Shared state | `sh.lua`, `player_data.lua`, `net.lua` | Payload validation, the NetData transport, change notifications and echo handling |
| Server | `sv.lua` | Permission checks, rate limits, suppression, skins and resource registration |
| Local settings | `settings.lua`, `storage.lua`, `http_policy.lua` | ConVars, saved data, filters and URL consent |
| Downloads | `async.lua`, `workshop.lua`, `dependencies.lua`, `http.lua` | Queues, Steam callbacks, dependency selection and HTTP transfer |
| Assets | `archives.lua`, `gma.lua`, `model.lua` | GMA validation and rebuilding, player model and hand checks, mounting |
| Player state | `cl.lua`, `enforcement.lua`, `animations.lua`, `camera.lua` | Apply the most recent request, restore the server model, update hands and third-person view |
| User interaction | `ui.lua`, `commands.lua`, `notifications.lua`, `gui*.lua`, `browser_base.lua`, `http_warning.lua` | Selection, history, autowear, commands, classic controls and prompts |
| Integrations | `api.lua`, `status.lua`, `logging.lua` | Client API, player menu, diagnostics and debug output |

## Outfit lifecycle

- The client API exposes `outfitter.api.get_current()`, `apply(data)`, `clear()`, `block(model)`, `unblock(model)` and `retry_outfit(player)`. See [api.lua](lua/outfitter/api.lua) for fields. A successful `apply` starts the operation. Downloads can still fail.
- Selection and autowear share `FetchOutfit`. Steam closes its handle when the DownloadUGC callback returns. Rebuild inside that callback and never yield while using its handle. HTTP tasks own their files and may yield between chunks.
- A dependency manifest is a table with `version = 1` and `dependencies` containing Workshop IDs. Resolve the graph once per plan, deduplicate cycles, check selected sizes including the root and mount selected children before their parents. A child failure is reported separately so the main model can still load.
- The wire payload is a positional JSON array of model path, source string and optional manifest. A nil NetData value clears the outfit. Keep the existing `OF`, `OFSkin` and `BodyGroupData` channels and the saved history and autowear keys compatible.
- On the server, call `outfitter.SHNetworkOutfit(player, model, source, manifest)` or pass only the player to clear. Use `player:OutfitSuppress(true, token)` and release with the same token and `false`. Each active suppressor must release its token.
- Return `false` from `CanOutfit(player, model, source)` to veto a request. The client also offers `OutfitterFromServer`, `PreOutfitApply` and `OutfitApply`. The server checks `OutfitterCanSkin` and `SetBodyGroupData`.

## Automated checks

Run from the checkout root with LuaJIT, GLuaLint and StyLua on the path.

```sh
luajit tests/regression.lua server
luajit tests/regression.lua client
glualint --config .glualint.json lint lua tests
glualint --config tests/default.json lint lua tests
stylua --check lua tests
```

The empty second lint config exercises GLuaLint defaults. The tests load each realm in a separate process. They use in-memory archives, a minimal model fixture, simulated engine services and a table store in place of Garry's Mod JSON. They check selection order, skin and bodygroup state, callback lifetimes, download limits, permissions, history, and the window's initial and expanded sizes.

## In-game release checks

1. Install the same build on a dedicated Sandbox server and two clients. Open the window, expand and collapse it, browse or paste a Workshop ID, and inspect both usable and rejected models.
2. Preview and submit a model with dependencies. Check the second client's view, change skin and bodygroups, reopen the window, and verify those choices persist on reconnect after saving.
3. Try a trusted direct GMA and a compressed copy. Test the first-download warning, Escape, manual retry, the size limit and a blocked URL.
4. Check server assignment, clearing, late joins, suppression, respawn, ragdolls, hands and third-person preview. Check the TTT hook in Trouble in Terrorist Town and the optional PAC3 part separately.
