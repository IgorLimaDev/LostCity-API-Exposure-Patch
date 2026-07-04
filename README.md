# Custom RS2 API Bridge Patch

Adds a game state API bridge to the 2004Scape web client, exposing player data through `window.getGameState()`, `window.rs2.*` getters, and `postMessage` commands.

## Files Changed

| File | Action | Purpose |
|------|--------|---------|
| `engine/public/client/custom-rs2.js` | **Created** | The bridge script that extends the original Client class with game state APIs |
| `engine/view/custom-rs2.ejs` | **Created** | HTML page template for the custom bridge page |
| `engine/src/web.ts` | **Modified** | Added routing for `/custom-rs2.cgi` endpoint |

## Quick Install (Linux / macOS / WSL)

```bash
# From the project root directory
bash /path/to/patches/custom-rs2-bridge/apply.sh
```

Then restart your server and visit: `http://localhost/custom-rs2.cgi`

## Updating After a Git Pull

When you want to update the project from GitHub, instead of manually undoing and reapplying:

```bash
bash /path/to/patches/custom-rs2-bridge/apply.sh update
```

This will:
1. **Undo** the patch (removes created files, reverts web.ts)
2. **Pull** all repos (Engine-TS, Content, Server) from their current branches
3. **Re-apply** the patch automatically

If there's a merge conflict in `web.ts`, resolve it manually, then run `bash apply.sh install` to finish.

## Other Commands

```bash
bash apply.sh        # Install the patch
bash apply.sh undo   # Revert the patch
bash apply.sh update # Undo → git pull → re-apply
bash apply.sh status # Check if the patch is applied
```

## Manual Install (any OS)

### 1. Create `engine/public/client/custom-rs2.js`
Copy the contents of the file from this patch directory into `engine/public/client/custom-rs2.js`.

### 2. Create `engine/view/custom-rs2.ejs`
Copy the contents of the file from this patch directory into `engine/view/custom-rs2.ejs`.

### 3. Patch `engine/src/web.ts`
Insert the following route handler **after the `/rs2.cgi` block** and **before the `/worldmap.jag` check**:

```typescript
        } else if (url.pathname === '/custom-rs2.cgi') {
            const plugin = tryParseInt(url.searchParams.get('plugin'), 0);
            const lowmem = tryParseInt(url.searchParams.get('lowmem'), 0);

            return new Response(
                await ejs.renderFile('view/custom-rs2.ejs', {
                    nodeid: Environment.node.id,
                    lowmem,
                    members: Environment.node.members
                }),
                {
                    headers: {
                        'Content-Type': 'text/html'
                    }
                }
            );
        } else if (url.pathname === '/worldmap.jag') {
```

The exact insertion point is right after the closing `);` of the `/rs2.cgi` response block.

## Usage

Once installed and the server is running, open:

```
http://localhost/custom-rs2.cgi
```

The game will load as normal, and the following APIs become available:

### `window.rs2.*` namespace
- `window.rs2.getGameState()` — full game state snapshot
- `window.rs2.getPlayerSkills()` — skill levels and XP
- `window.rs2.getInventory()` — inventory item IDs and counts
- `window.rs2.getCombatInfo()` — HP, prayer, run energy
- `window.rs2.getLocation()` — player position coordinates
- `window.rs2.getPlayerInfo()` — username, combat level
- `window.rs2.getChatMessages()` — chat messages
- `window.rs2.debug()` — dump all client instance properties

### Global functions
- `window.getGameState()` — same as `rs2.getGameState()`
- `window.getPlayerSkills()`, `window.getInventory()`, etc.

### `postMessage` API
Extensions/iframes can send:
- `REQUEST_GAME_STATE`, `REQUEST_PLAYER_SKILLS`, `REQUEST_INVENTORY`, etc.

## Undo

```bash
bash /path/to/patches/custom-rs2-bridge/apply.sh --undo
```

Or manually delete the two created files and remove the `/custom-rs2.cgi` route block from `web.ts`.
