# Outfitter for Garry's Mod

Wear Workshop player models on a multiplayer server. This [classic-box fork](https://github.com/classic-box/outfitter) uses the classic Derma window and embedded Steam Workshop browser.

## Installation

Extract the addon into `garrysmod/addons/outfitter`. Check that `lua/autorun/outfitter.lua`, `materials` and `resource` sit directly under the addon folder. For a Git installation, use the `dev` branch after applying the update. Replace any previous copy so removed autorun scripts cannot load alongside the new files.

Install matching versions on the server and clients. The server can require the fork's [Workshop item](https://steamcommunity.com/sharedfiles/filedetails/?id=3847537889) with `outfitter_workshop_enabled 1` once that item contains the same release. The Git checkout includes its Lua dependencies.

## Wearing an outfit

1. Open Outfitter from the context menu or run `outfitter_open`. Paste a Workshop link or ID, or use **Open Workshop**.
2. Review dependencies if the item has any. Pick a model to preview it. Right-click a model for its path, textures, and other details. Red rows explain why a model was rejected.
3. Click **Submit** to share the outfit. Other players' download and visibility settings determine who sees it. The skin and bodygroup controls follow the model you preview, including selections from History.
4. Save the outfit with the persistence button to restore it on join. Use **Cancel** to take it off. Saving with no outfit clears the saved choice.

Chat commands include `!outfit <id>`, `!outfit <model number>`, `!outfit send`, `!outfit save` and `!outfit cancel`. Use `!outfitter <search terms>` to search the Workshop. See [PAC3 integration](doc/pac3_part.md) for using a saved outfit in a PAC3 part.

## HTTP URL feature

Paste a direct link to a GMA you trust. A download contacts its host and can reveal your IP address. For other players' URLs, Outfitter checks [gurl](https://github.com/Metastruct/gurl) unless you explicitly enable untrusted downloads. Without gurl, the default settings block those URLs. A link you enter yourself is allowed for your own outfit.

Choose **Everyone**, **Friends only**, or **Manual** in settings. The first automatic download shows a 15-second warning. Press Escape during the countdown to switch to manual mode. For a manual download, hold C, right-click a player and select the Outfitter download option.

To share a compressed GMA, put it in `garrysmod/data` and run `outfitter_compress "example.gma"`. Upload the copy from `garrysmod/data/outfitter_compressed`. The file keeps the `.gma` extension. Both the HTTP response and the declared unpacked size must fit the configured limit. LZMA files need a known unpacked length and cannot unpack to more than 512 MiB.

## ConVars

### Client

| ConVar | Default | Description |
|--------|---------|-------------|
| `outfitter_enabled` | `1` | Toggle outfit showing on/off |
| `outfitter_download_notifications` | `0` | Show download progress notifications |
| `outfitter_sounds` | `1` | Play informational sounds |
| `outfitter_hands` | `1` | Guess hands for playermodels |
| `outfitter_animfix_oldmethod` | `0` | Use fullupdate for local player animations (legacy fix) |
| `outfitter_distance_mode` | `-1` | Distance mode: -1=server preference, 0=force disable, 1=force enable |
| `outfitter_distance` | `2047` | Max distance (in units) for outfit downloads |
| `outfitter_nohighperf` | `0` | Disable high performance mode |
| `outfitter_use_autoblacklist` | `0` | Auto-blacklist outfits that crash you |
| `outfitter_allow_dependencies` | `1` | Mount selected workshop dependencies with outfits |
| `outfitter_extra_safe_downloading` | `0` | Extra safe / paranoid download mode |
| `nsfw` | `1` | Allow NSFW content (Steam text filter can still block) |
| `outfitter_download_strip_lua` | `1` | Strip Lua files from downloaded GMAs (exploit protection) |
| `outfitter_allow_http` | `1` | Whose outfits to download from [outside the Workshop](#http-url-feature): `0` = manual, `1` = everyone, `2` = friends only |
| `outfitter_allow_unsafe_http` | `0` | Load outfits from untrusted URLs (may leak IP) |
| `outfitter_unsafe` | `0` | Skip some local model checks for this session |
| `outfitter_friendsonly` | `0` | Block outfits from non-friends |
| `outfitter_failsafe` | `0` | Ticked automatically if crash detected after applying outfit |
| `outfitter_maxsize` | `70` | Max download size (MB) for an outfit + selected dependencies |
| `outfitter_gui_focusdim` | `0` | Dim GUI when mouse leaves the window |
| `outfitter_debug_cefcheck` | `1` | Use the Steam overlay when the embedded browser is unsupported |
| `outfitter_player_menu` | `1` | Show a menu item on each player to open their outfit workshop page |
| `outfitter_disable_decompress_helper` | `1` | Disable external decompression helper |
| `outfitter_dbg` | `0` | Print debug info to console |
| `outfitter_dbg_tosv` | `0` | Send debug messages to server console |
| `outfitter_dbg_test_noserver` | `0` | `1` = ignore outfits the server networks for you (old behaviour, see [Outfits set by the server](#outfits-set-by-the-server)) |

### Server

| ConVar | Default | Flags | Description |
|--------|---------|-------|-------------|
| `_outfitter_version` | `0.13.20260801` | `FCVAR_NOTIFY` | Outfitter version number |
| `outfitter_workshop_enabled` | `0` | `FCVAR_ARCHIVE` | Require Workshop item `3847537889` on connecting clients |
| `outfitter_sv_distance` | `1` | `FCVAR_REPLICATED, FCVAR_ARCHIVE, FCVAR_NOTIFY` | Server-side distance check suggestion |
| `outfitter_dbg` | `1` | | Server debug level |
| `outfitter_dbg_tosv` | `0` | | Debug messages to server console |

### Commands

| Command | Description |
|---------|-------------|
| `outfitter` / `outfitter_cmd` | Search the Workshop or use `outfitter_cmd` for selection and submission |
| `outfitter_open` | Open the outfit selection GUI |
| `outfitter_about` | Open about/credits dialog |
| `outfitter_blacklist_clear` | Clear the crash blacklist |
| `outfitter_blacklist_dump` | Dump the crash blacklist |
| `outfitter_bodygroups_list` | List bodygroups for current/specified model |
| `outfitter_bodygroups_set` | Set bodygroups (e.g. `HeadAttachment=0,Backpack=2`) |
| `outfitter_skin_set` | Set skin number |
| `outfitter_compress` | Make a compressed copy of a .gma in `garrysmod/data` for [sharing it by URL](#http-url-feature) |
| `outfitter_camera_toggle` | Toggle thirdperson camera |
| `outfitter_testmode` | (Admin) Spawn bots with test outfits |
| `outfitter_status` | Show per-player download and visibility status locally, or networked outfits in the server console |
| `outfitter_dump` | `outfitter_status` with per-player details (original model, skin, bodygroups, load state), plus the crash blacklist, autowear, blocklist and history |


### Outfits set by the server

The local client also wears outfits sent by `outfitter.SHNetworkOutfit`. It ignores echoes of submissions it made in the last 30 seconds. Set `outfitter_dbg_test_noserver 1` or return `false` from the client hook `OutfitterFromServer` to keep local control.

See [developer notes](DEVELOPERS.md) for APIs, testing and upstream integration. Report fork-specific problems to [classic-box](https://github.com/classic-box/outfitter/issues). Include the Workshop ID and relevant console output. Remove private URLs or tokens from diagnostics before sharing them.

### Credits

[Meta Construct](https://metastruct.net), the contributors to [Metastruct/outfitter](https://github.com/Metastruct/outfitter), and the contributors listed in the in-game credits.

### License

The addon and all contributions to it are licensed to Meta Construct for use as seen fit (including selling [under a more permissive license](https://creativecommons.org/licenses/by-nd/4.0/)) to ensure further development (including relicensing the whole addon and all contributions under a more permissive license such as [AGPL/MIT](https://choosealicense.com/) in the future). Meta Construct may also transfer (not duplicate) its rights.

The addon is licensed under [Creative Commons Attribution-NonCommercial-NoDerivatives 4.0 International Public License]( https://creativecommons.org/licenses/by-nc-nd/4.0/).


### Contributing

By committing you put your code under the license above.

Alternatively, declare your contributions under [Unlicense](http://unlicense.org). We will attempt to honor attribution the best we can.
