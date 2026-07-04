#!/usr/bin/env bash
#
# apply.sh - Apply the Custom RS2 API Bridge patch to the 2004Scape project
#
# Usage:
#   cd /path/to/2004Scape
#   bash /path/to/patches/custom-rs2-bridge/apply.sh
#
# This script will:
#   1. Create engine/public/client/custom-rs2.js (the bridge script)
#   2. Create engine/view/custom-rs2.ejs (the HTML page template)
#   3. Patch engine/src/web.ts to add the /custom-rs2.cgi route
#
# To undo the patch:
#   bash /path/to/patches/custom-rs2-bridge/apply.sh --undo
#

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"

# ---------------------------------------------------------------------------
# Files
# ---------------------------------------------------------------------------
BRIDGE_JS="$PROJECT_DIR/engine/public/client/custom-rs2.js"
VIEW_EJS="$PROJECT_DIR/engine/view/custom-rs2.ejs"
WEB_TS="$PROJECT_DIR/engine/src/web.ts"

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
info()  { echo -e "\033[1;32m[INFO]\033[0m $*"; }
warn()  { echo -e "\033[1;33m[WARN]\033[0m $*"; }
error() { echo -e "\033[1;31m[ERROR]\033[0m $*"; }

check_project() {
    if [ ! -f "$WEB_TS" ]; then
        error "Could not find engine/src/web.ts in '$PROJECT_DIR'."
        error "Make sure you run this script from the project root or adjust the path."
        exit 1
    fi
}

# ---------------------------------------------------------------------------
# Install
# ---------------------------------------------------------------------------
do_install() {
    info "Creating bridge script..."
    mkdir -p "$(dirname "$BRIDGE_JS")"
    cat > "$BRIDGE_JS" << 'BRIDGE_EOF'
/**
 * custom-rs2.js - Game State API Bridge for the 2004Scape Web Client
 *
 * This module extends the original Client class with a comprehensive
 * game state exposure API, making player data accessible from browser
 * extensions via window.getGameState(), postMessage(), and individual getters.
 *
 * Usage:
 *   import { Client } from './custom-rs2.js';
 *   new Client(nodeid, lowmem, members);
 *
 * === MINIFIED PROPERTY NAME MAPPINGS (hardcoded) ===
 * Discovered via runtime debug dump on 2026-07-04
 *
 * Skills (Int32Array length=25):
 *   _x = effective levels, by = base levels, ey = XP
 * Chat (Array/Int32Array length=100):
 *   cz = chat text, bz = chat username, az = chat type numbers
 * Players (Array length=2048):
 *   Kx = player objects array
 * NPCs (Array length=16384):
 *   nu = NPC objects array
 * Inventory/Component items (Int32Array length=500):
 *   oy = item IDs, py = item counts, qy = metadata, sy = metadata
 * Username: Qv (string)
 * Combat level: Ky (number)
 * Run energy: Ty (number, 0-100)
 * Location: Fu = regionX, Gu = regionZ, Hu = regionX2, Iu = regionZ2
 * Map base: au = baseX, bu = baseZ
 * Camera: Ow = cameraX, Pw = cameraY, Qw = cameraZ
 * Player options: Vx (Array length=5)
 * Extra arrays: Px (length=2048), Mx (Int32Array)
 */

import { Client as OriginalClient } from './client.js';

// ---------------------------------------------------------------------------
// Skill name constants (matching the Java Skill class)
// ---------------------------------------------------------------------------
const SKILL_NAMES = [
    'attack', 'defence', 'strength', 'hitpoints', 'ranged',
    'prayer', 'magic', 'cooking', 'woodcutting', 'fletching',
    'fishing', 'firemaking', 'crafting', 'smithing', 'mining',
    'herblore', 'agility', 'thieving', 'slayer', '-unused-',
    'runecraft', '-unused-', '-unused-', '-unused-', '-unused-'
];

const SKILL_COUNT = 25;

// ---------------------------------------------------------------------------
// HARDCODED property name map (discovered via runtime debugging)
// These are the minified property names used by the current client.js bundle.
// If client.js is rebuilt with different minification, these will need updating.
// ---------------------------------------------------------------------------
const PROP_MAP = {
    // Skills (Int32Array length=25)
    statEffectiveLevel: '_x',
    statBaseLevel: 'by',
    statXP: 'ey',

    // Chat (length=100)
    chatText: 'cz',
    chatUsername: 'bz',
    chatType: 'az',

    // Players (Array length=2048)
    players: 'Kx',

    // Player index arrays (length=2048)
    playerIndices: 'Px',
    playerIntArray: 'Mx',

    // NPCs (Array length=16384)
    npc: 'nu',

    // Inventory/component item data (Int32Array length=500)
    inventoryIds: 'oy',
    inventoryCounts: 'py',
    inventoryMeta1: 'qy',
    inventoryMeta2: 'sy',

    // Username
    username: 'Qv',

    // Combat level
    combatLevel: 'Ky',

    // Run energy (0-100)
    runEnergy: 'Ty',

    // Location/region coordinates
    regionX: 'Fu',
    regionZ: 'Gu',
    regionX2: 'Hu',
    regionZ2: 'Iu',

    // Map base
    mapBaseX: 'au',
    mapBaseZ: 'bu',

    // Camera
    camX: 'Ow',
    camY: 'Pw',
    camZ: 'Qw',

    // Player options
    playerOptions: 'Vx',
};

// ---------------------------------------------------------------------------
// Build game state from hardcoded property mappings
// ---------------------------------------------------------------------------
function buildGameState(client) {
    const p = PROP_MAP;
    const state = {
        player: null,
        skills: null,
        inventory: { items: [], totalCount: 0 },
        equipment: { items: [] },
        location: null,
        camera: null,
        combat: null,
        chat: [],
        settings: null,
        ingame: client.ingame || false,
        timestamp: Date.now()
    };

    if (!state.ingame) {
        return state;
    }

    // --- Player Info from the players array ---
    const playersArr = client[p.players];
    if (playersArr && playersArr.length > 0) {
        // Find the local player (usually index 0)
        const localPlayerObj = playersArr[0];
        if (localPlayerObj) {
            const objKeys = Object.keys(localPlayerObj);
            state.player = {
                username: client[p.username] || 'Unknown',
                combatLevel: client[p.combatLevel] || 0,
                gender: null,
                skulled: false,
                appearance: null,
                colours: null,
            };

            // Position from region + map base
            const regionX = client[p.regionX] || 0;
            const regionZ = client[p.regionZ] || 0;
            const baseX = client[p.mapBaseX] || 0;
            const baseZ = client[p.mapBaseZ] || 0;
            state.location = {
                x: baseX + (regionX - baseX),
                y: 0,
                z: baseZ + (regionZ - baseZ),
                regionX: regionX,
                regionZ: regionZ,
                baseX: baseX,
                baseZ: baseZ,
            };

            // Extract available properties from player object
            const usernameProp = objKeys.find(k => typeof localPlayerObj[k] === 'string' && localPlayerObj[k].length > 0 && localPlayerObj[k].length < 30);
            const combatProp = objKeys.find(k => typeof localPlayerObj[k] === 'number' && localPlayerObj[k] > 0 && localPlayerObj[k] < 200);

            if (usernameProp) {
                state.player.username = localPlayerObj[usernameProp];
            }
            if (combatProp) {
                state.player.combatLevel = localPlayerObj[combatProp];
            }

            // Look for animation/emote data on player object
            const animProp = objKeys.find(k => typeof localPlayerObj[k] === 'number' && localPlayerObj[k] > 0 && localPlayerObj[k] < 20000 && k.length <= 2);
            if (animProp) {
                state.player.animation = localPlayerObj[animProp];
            }
        }
    }

    // --- Skills ---
    const levels = client[p.statEffectiveLevel];
    const bases = client[p.statBaseLevel];
    const xps = client[p.statXP];
    if (levels) {
        state.skills = {};
        for (let i = 0; i < SKILL_COUNT; i++) {
            const name = SKILL_NAMES[i];
            if (name.startsWith('-')) continue;
            state.skills[name] = {
                currentLevel: levels[i] || 0,
                baseLevel: bases ? (bases[i] || 0) : (levels[i] || 0),
                xp: xps ? (xps[i] || 0) : 0,
            };
        }
    }

    // --- Chat Messages ---
    const texts = client[p.chatText];
    const names = client[p.chatUsername];
    const types = client[p.chatType];
    if (texts) {
        for (let i = 0; i < 100; i++) {
            if (texts[i] && texts[i].length > 0) {
                state.chat.push({
                    type: types ? types[i] : 0,
                    username: names ? (names[i] || '') : '',
                    text: texts[i],
                    index: i
                });
            }
        }
    }

    // --- Camera ---
    state.camera = {
        x: client[p.camX] || 0,
        y: client[p.camY] || 0,
        z: client[p.camZ] || 0,
    };

    // --- Combat ---
    if (levels) {
        state.combat = {
            currentHp: levels[3] || 0,    // hitpoints index
            maxHp: bases ? (bases[3] || levels[3] || 0) : (levels[3] || 0),
            prayerPoints: levels[5] || 0,  // prayer index
            runEnergy: client[p.runEnergy] || null,
        };
    } else if (client[p.runEnergy] !== undefined) {
        state.combat = {
            runEnergy: client[p.runEnergy],
        };
    }

    // --- Inventory ---
    const invIds = client[p.inventoryIds];
    const invCounts = client[p.inventoryCounts];
    if (invIds) {
        const items = [];
        let totalCount = 0;
        // Component items are stored in slots 0-27 for inventory tab
        for (let i = 0; i < 28; i++) {
            const id = invIds[i] || 0;
            const count = invCounts ? (invCounts[i] || 1) : 1;
            if (id > 0) {
                items.push({ id, count, slot: i });
                totalCount += count;
            }
        }
        state.inventory = { items, totalCount };
    }

    // --- Location (detailed) ---
    if (!state.location) {
        const regionX = client[p.regionX] || 0;
        const regionZ = client[p.regionZ] || 0;
        const baseX = client[p.mapBaseX] || 0;
        const baseZ = client[p.mapBaseZ] || 0;
        state.location = {
            x: baseX + (regionX - baseX),
            y: 0,
            z: baseZ + (regionZ - baseZ),
            regionX, regionZ, baseX, baseZ,
        };
    }

    return state;
}

// ---------------------------------------------------------------------------
// Client instance registry
// ---------------------------------------------------------------------------
let clientInstance = null;
const stateBridgeInstances = new WeakMap();

// ---------------------------------------------------------------------------
// Extended Client class
// ---------------------------------------------------------------------------
class CustomClient extends OriginalClient {
    constructor(...args) {
        super(...args);
        clientInstance = this;
        this._initGameStateAPI();
    }

    _initGameStateAPI() {
        this.__cachedState = null;
        this.__lastUpdate = 0;
        this.__updateInterval = 600; // ms between refreshes

        // Expose to window
        this._exposeToWindow();

        // Set up postMessage listener
        this._setupPostMessage();

        // Start periodic cache refresh
        this._startCacheRefresh();

        // Register for cleanup
        stateBridgeInstances.set(this, true);
    }

    // -----------------------------------------------------------------------
    // MAIN API: getGameState()
    // -----------------------------------------------------------------------
    getGameState() {
        const now = performance.now();
        if (this.__cachedState && now - this.__lastUpdate < this.__updateInterval) {
            return this.__cachedState;
        }
        return this._refreshGameState();
    }

    _refreshGameState() {
        this.__cachedState = buildGameState(this);
        this.__lastUpdate = performance.now();
        return this.__cachedState;
    }

    // Force refresh on next call
    _invalidateCache() {
        this.__lastUpdate = 0;
    }

    // -----------------------------------------------------------------------
    // Individual data getters
    // -----------------------------------------------------------------------
    getPlayerSkills() {
        const state = this.getGameState();
        return state.skills || {};
    }

    getInventory() {
        const state = this.getGameState();
        return state.inventory || { items: [] };
    }

    getEquipment() {
        const state = this.getGameState();
        return state.equipment || { items: [] };
    }

    getCombatInfo() {
        const state = this.getGameState();
        return state.combat || {};
    }

    getLocation() {
        const state = this.getGameState();
        return state.location || {};
    }

    getPlayerInfo() {
        const state = this.getGameState();
        return state.player || {};
    }

    getChatMessages() {
        const state = this.getGameState();
        return state.chat || [];
    }

    // -----------------------------------------------------------------------
    // Window exposure
    // -----------------------------------------------------------------------
    _exposeToWindow() {
        const self = this;

        // Main API
        window.getGameState = () => self.getGameState();

        // Individual getters
        window.getPlayerSkills = () => self.getPlayerSkills();
        window.getInventory = () => self.getInventory();
        window.getEquipment = () => self.getEquipment();
        window.getCombatInfo = () => self.getCombatInfo();
        window.getLocation = () => self.getLocation();
        window.getPlayerInfo = () => self.getPlayerInfo();
        window.getChatMessages = () => self.getChatMessages();

        // Cache control
        window.invalidateGameStateCache = () => self._invalidateCache();

        // Reference to the client instance
        window.__rs2Client = self;

        // --- Clean namespace API ---
        window.rs2 = {
            // State
            getGameState: () => self.getGameState(),

            // Individual getters
            getPlayerSkills: () => self.getPlayerSkills(),
            getInventory: () => self.getInventory(),
            getEquipment: () => self.getEquipment(),
            getCombatInfo: () => self.getCombatInfo(),
            getLocation: () => self.getLocation(),
            getPlayerInfo: () => self.getPlayerInfo(),
            getChatMessages: () => self.getChatMessages(),

            // Cache control
            invalidateCache: () => self._invalidateCache(),

            // Client reference
            client: self,

            // Debug: show hardcoded property map
            getPropertyMap: () => ({ ...PROP_MAP }),

            // Debug: force refresh of game state
            rediscoverProperties: () => {
                self.__cachedState = null;
                return self.getGameState();
            },

            // DEBUG: dump all client instance properties to console
            debug: () => self._debugDump(),

            // Version info
            version: '1.0.0',
            buildDate: '2026-07-04',

            // Get API metadata
            getInfo: () => ({
                version: '1.0.0',
                description: '2004Scape Custom RS2 Game State API Bridge',
                methods: [
                    'getGameState()', 'getPlayerSkills()', 'getInventory()',
                    'getEquipment()', 'getCombatInfo()', 'getLocation()',
                    'getPlayerInfo()', 'getChatMessages()', 'invalidateCache()',
                    'getPropertyMap()', 'rediscoverProperties()', 'debug()'
                ],
                postMessageCommands: [
                    'REQUEST_GAME_STATE', 'REQUEST_PLAYER_SKILLS',
                    'REQUEST_INVENTORY', 'REQUEST_EQUIPMENT',
                    'REQUEST_COMBAT_INFO', 'REQUEST_LOCATION',
                    'REQUEST_CHAT_MESSAGES', 'INVALIDATE_CACHE'
                ]
            })
        };

        console.log('[RS2-API] Game state API initialized and exposed to window.');
        console.log('[RS2-API] Use window.rs2.getGameState() or window.getGameState() to retrieve game data.');
        console.log('[RS2-API] API version 1.0.0 | Build 2026-07-04');
    }

    // -----------------------------------------------------------------------
    // postMessage listener
    // -----------------------------------------------------------------------
    _setupPostMessage() {
        this.__messageHandler = (event) => {
            const data = event.data;

            if (!data || typeof data !== 'object') {
                // Simple string commands
                if (event.data === 'REQUEST_GAME_STATE') {
                    event.source?.postMessage({
                        type: 'GAME_STATE_RESPONSE',
                        data: this.getGameState()
                    }, '*');
                }
                return;
            }

            // Object-based commands
            switch (data.type) {
                case 'REQUEST_GAME_STATE':
                    event.source?.postMessage({
                        type: 'GAME_STATE_RESPONSE',
                        data: this.getGameState(),
                        requestId: data.requestId || null
                    }, '*');
                    break;

                case 'REQUEST_PLAYER_SKILLS':
                    event.source?.postMessage({
                        type: 'PLAYER_SKILLS_RESPONSE',
                        data: this.getPlayerSkills(),
                        requestId: data.requestId || null
                    }, '*');
                    break;

                case 'REQUEST_INVENTORY':
                    event.source?.postMessage({
                        type: 'INVENTORY_RESPONSE',
                        data: this.getInventory(),
                        requestId: data.requestId || null
                    }, '*');
                    break;

                case 'REQUEST_EQUIPMENT':
                    event.source?.postMessage({
                        type: 'EQUIPMENT_RESPONSE',
                        data: this.getEquipment(),
                        requestId: data.requestId || null
                    }, '*');
                    break;

                case 'REQUEST_COMBAT_INFO':
                    event.source?.postMessage({
                        type: 'COMBAT_INFO_RESPONSE',
                        data: this.getCombatInfo(),
                        requestId: data.requestId || null
                    }, '*');
                    break;

                case 'REQUEST_LOCATION':
                    event.source?.postMessage({
                        type: 'LOCATION_RESPONSE',
                        data: this.getLocation(),
                        requestId: data.requestId || null
                    }, '*');
                    break;

                case 'REQUEST_CHAT_MESSAGES':
                    event.source?.postMessage({
                        type: 'CHAT_MESSAGES_RESPONSE',
                        data: this.getChatMessages(),
                        requestId: data.requestId || null
                    }, '*');
                    break;

                case 'INVALIDATE_CACHE':
                    this._invalidateCache();
                    event.source?.postMessage({
                        type: 'CACHE_INVALIDATED',
                        requestId: data.requestId || null
                    }, '*');
                    break;
            }
        };

        window.addEventListener('message', this.__messageHandler);
    }

    // -----------------------------------------------------------------------
    // Cache refresh timer (600ms game tick)
    // -----------------------------------------------------------------------
    _startCacheRefresh() {
        // We use requestAnimationFrame for efficient periodic updates
        let lastTick = 0;

        const tick = (timestamp) => {
            if (timestamp - lastTick >= this.__updateInterval) {
                lastTick = timestamp;
                // Pre-warm the cache
                if (this.ingame) {
                    this._refreshGameState();
                }
            }
            this.__animFrameId = requestAnimationFrame(tick);
        };

        this.__animFrameId = requestAnimationFrame(tick);
    }

    // -----------------------------------------------------------------------
    // Debug: dump all properties for discovery
    // -----------------------------------------------------------------------
    _debugDump() {
        console.log('=== RS2-API: Client Instance Debug ===');
        console.log('ingame:', this.ingame);

        // Collect all own + prototype property names
        const allProps = new Set();
        let proto = this;
        while (proto && proto !== Object.prototype) {
            const names = Object.getOwnPropertyNames(proto);
            for (const n of names) {
                if (n !== '__propMap' && n !== '__cachedState' && n !== '__lastUpdate' && n !== '__updateInterval' && n !== '__messageHandler' && n !== '__animFrameId') {
                    allProps.add(n);
                }
            }
            proto = Object.getPrototypeOf(proto);
        }

        // Group by type — also detect TypedArrays (Int32Array etc.)
        const groups = {
            numbers: [], strings: [], booleans: [],
            arrays: [], typedArrays: [], objects: [],
            functions: [], others: []
        };

        const isTypedArray = (v) => v && typeof v === 'object' && v.constructor && /^Int|Float|Uint8/.test(v.constructor.name);

        for (const key of allProps) {
            const val = this[key];
            const type = typeof val;
            try {
                if (val === null) {
                    groups.others.push(`${key} = null`);
                } else if (Array.isArray(val)) {
                    const sample = val.length > 0 ? ` [${val.slice(0, 3).map(v => typeof v === 'number' ? v : typeof v === 'string' ? `"${v.substring(0, 20)}"` : typeof v).join(', ')}${val.length > 3 ? ',...' : ''}]` : ' []';
                    groups.arrays.push(`${key} (length=${val.length})${sample}`);
                } else if (isTypedArray(val)) {
                    const arr = val;
                    const sample = arr.length > 0 ? ` [${Array.from(arr.slice(0, 5)).join(', ')}${arr.length > 5 ? ',...' : ''}]` : ' []';
                    groups.typedArrays.push(`${key} (${arr.constructor.name}, length=${arr.length})${sample}`);
                } else if (type === 'number') {
                    groups.numbers.push(`${key} = ${val}`);
                } else if (type === 'string') {
                    groups.strings.push(`${key} = "${val.substring(0, 50)}"`);
                } else if (type === 'boolean') {
                    groups.booleans.push(`${key} = ${val}`);
                } else if (type === 'object') {
                    const constructor = val.constructor ? val.constructor.name : 'unknown';
                    groups.objects.push(`${key} (${constructor})`);
                } else if (type === 'function') {
                    groups.functions.push(key);
                } else {
                    groups.others.push(`${key} = ${val}`);
                }
            } catch (e) {
                groups.others.push(`${key} = [error: ${e.message}]`);
            }
        }

        // Print organized
        const printGroup = (title, items) => {
            if (items.length > 0) {
                console.log(`  ${title} (${items.length}):`);
                for (const item of items) { console.log(`    ${item}`); }
            }
        };

        console.log('\n--- REGULAR ARRAYS ---');
        for (const item of groups.arrays) { console.log(`  ${item}`); }

        console.log('\n--- TYPED ARRAYS (Int32Array etc.) ---');
        for (const item of groups.typedArrays) { console.log(`  ${item}`); }

        console.log('\n--- NUMBERS ---');
        for (const item of groups.numbers) { console.log(`  ${item}`); }

        printGroup('STRINGS', groups.strings);
        printGroup('BOOLEANS', groups.booleans);
        printGroup('OBJECTS', groups.objects);
        printGroup('FUNCTIONS', groups.functions);
        printGroup('OTHERS', groups.others);

        console.log('\n=== End Debug ===');
        console.log(`Total properties: ${allProps.size}`);
        return allProps;
    }

    // -----------------------------------------------------------------------
    // Cleanup
    // -----------------------------------------------------------------------
    destroy() {
        if (this.__messageHandler) {
            window.removeEventListener('message', this.__messageHandler);
            this.__messageHandler = null;
        }
        if (this.__animFrameId) {
            cancelAnimationFrame(this.__animFrameId);
            this.__animFrameId = null;
        }
        delete window.getGameState;
        delete window.getPlayerSkills;
        delete window.getInventory;
        delete window.getEquipment;
        delete window.getCombatInfo;
        delete window.getLocation;
        delete window.getPlayerInfo;
        delete window.getChatMessages;
        delete window.invalidateGameStateCache;
        if (window.__rs2Client === this) { delete window.__rs2Client; }
        if (window.rs2 && window.rs2.client === this) { delete window.rs2; }
        this.__cachedState = null;
        stateBridgeInstances.delete(this);
        if (clientInstance === this) { clientInstance = null; }
        console.log('[RS2-API] Game state API cleaned up.');
    }
}

// ---------------------------------------------------------------------------
// Auto-cleanup on page unload
// ---------------------------------------------------------------------------
window.addEventListener('beforeunload', () => {
    if (clientInstance && typeof clientInstance.destroy === 'function') {
        clientInstance.destroy();
    }
});

// ---------------------------------------------------------------------------
// Export the extended Client class (replaces the original)
// ---------------------------------------------------------------------------
export { CustomClient as Client };
export { clientInstance, stateBridgeInstances };
BRIDGE_EOF
    info "Created $BRIDGE_JS"

    info "Creating EJS view template..."
    mkdir -p "$(dirname "$VIEW_EJS")"
    cat > "$VIEW_EJS" << 'EJS_EOF'
<!DOCTYPE html>
<html>

<head>
    <title>2004Scape Game - Custom RS2 API Bridge</title>

    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=0.7">

    <style>
        html { touch-action: manipulation; }
        body, td, p { font-family: Arial, Helvetica, sans-serif; font-size: 12px; color: white; }
        body { margin: 0px 0px; overflow: auto; background-color: black; }
        #game { padding-left: 0; padding-right: 0; margin-left: auto; margin-right: auto; display: block; }
        canvas {
            width: 765px; height: 503px; display: block;
            -webkit-touch-callout: none; -webkit-user-select: none;
            -khtml-user-select: none; -moz-user-select: none; -ms-user-select: none;
            user-select: none; outline: none;
            -webkit-tap-highlight-color: rgba(255, 255, 255, 0);
            z-index: -1; image-rendering: pixelated;
        }
        html:-webkit-full-screen { background-color: black !important; }
        .centered { text-align: center; }
        .green { text-decoration: none; color: #04A800; }
        .yellow { color: #FFFF00; }
        #controls { margin-top: 3px; margin-bottom: 10px; }
        #controls > a, #controls select, #controls optgroup, #controls optgroup > option {
            font-family: Arial, Helvetica, sans-serif; font-size: 12px;
        }
        #api-status {
            display: inline-block; color: #04A800; font-family: Arial, Helvetica, sans-serif;
            font-size: 11px; margin-left: 8px; padding: 1px 6px;
            border: 1px solid #04A800; border-radius: 3px; cursor: help;
        }
        #api-status.active { background-color: rgba(4, 168, 0, 0.15); }
        @keyframes blink { 50% { opacity: 0.5; } }
        .blink { animation: blink 1.5s linear infinite; }
        select { text-decoration: none; background-color: black; color: #04A800; border: none; }
        #mobilekeyboard-container { display: none; }
    </style>

    <script>
        function isTouchDevice() {
            return (('ontouchstart' in window) || (navigator.maxTouchPoints > 0) || (navigator.msMaxTouchPoints > 0));
        }
        function isMobile() {
            if (/Android|webOS|iPhone|iPad|iPod|BlackBerry|Windows Phone|Mobile/i.test(navigator.userAgent)) return true;
            return isTouchDevice();
        }
        function toggleFullscreen() {
            if (document.fullscreenElement || document.webkitFullscreenElement || document.mozFullScreenElement || document.msFullscreenElement) {
                if (document.exitFullscreen) document.exitFullscreen();
                else if (document.webkitExitFullscreen) document.webkitExitFullscreen();
                else if (document.mozCancelFullScreen) document.mozCancelFullScreen();
                else if (document.msExitFullscreen) document.msExitFullscreen();
            } else {
                let element = document.getElementById('canvas');
                if (element.requestFullscreen) element.requestFullscreen();
                else if (element.webkitRequestFullscreen) element.webkitRequestFullscreen();
                else if (element.mozRequestFullScreen) element.mozRequestFullScreen();
                else if (element.msRequestFullscreen) element.msRequestFullscreen();
            }
        }
        function saveScreenshot() {
            document.getElementById('screenshot').download = 'screenshot-' + Math.floor(Date.now() / 1000) + '.png';
            document.getElementById('screenshot').href = document.getElementById('canvas').toDataURL('image/png').replace(/^data:image\/[^;]/, 'data:application/octet-stream');
        }
        function hideControls() {
            document.getElementById('controls').style.display = 'none';
            document.getElementById('hide-message').style.display = '';
            countDown = 0; hideMessage();
            localStorage.setItem('hideControls', true);
        }
        let timer, countDown = 0, countDownMax = 10;
        function hideMessage() {
            if (countDown >= countDownMax) { document.getElementById('hide-message').style.display = 'none'; return; }
            document.getElementById('count-down').textContent = (countDownMax - countDown) + 's';
            countDown++; timer = setTimeout(hideMessage, 1000);
        }
        function showControls() {
            clearTimeout(timer);
            document.getElementById('controls').style.display = '';
            document.getElementById('hide-message').style.display = 'none';
            localStorage.removeItem('hideControls');
        }
        document.addEventListener('keydown', function (e) {
            if ((e.ctrlKey || e.metaKey) && e.altKey) { if (e.code === 'KeyI') { e.preventDefault(); showControls(); } }
        });
        function loadSettings() {
            setFilter((localStorage.getItem('filtering') == 'true') ? 'pixelated' : 'auto');
            if (isMobile()) {
                const keyboardChoiceContainerElement = document.getElementById('mobilekeyboard-container');
                const keyboardChoiceElement = document.getElementById('mobilekeyboard');
                keyboardChoiceContainerElement.style.display = 'inline-block';
                let mobilekeyboard = localStorage.getItem('mobileKeyboardMode');
                if (mobilekeyboard === 'canvas') keyboardChoiceElement.value = 'canvas';
                else if (mobilekeyboard === 'native') keyboardChoiceElement.value = 'native';
                else keyboardChoiceElement.value = 'hybrid';
            } else {
                let size = localStorage.getItem('canvasSize');
                if (size) setSize(size);
                let controls = localStorage.getItem('hideControls');
                if (controls === 'true') hideControls();
            }
        }
        function setKeyboardChoice(ev) {
            const target = document.getElementById('mobilekeyboard').value;
            localStorage.setItem('mobileKeyboardMode', target);
            alert('Please reload the page to apply the changes.');
        }
        function setSize(size) {
            let canvas = document.getElementById('canvas');
            if (size == null) size = document.getElementById('size').value;
            switch (size) {
                default:
                case '1': case '2': case '3':
                    canvas.style.width = (765 * parseInt(size)) + 'px';
                    canvas.style.height = (503 * parseInt(size)) + 'px';
                    canvas.style.maxWidth = 'none'; break;
                case 'auto':
                    canvas.style.width = '100%'; canvas.style.height = 'auto'; break;
            }
            document.getElementById('size').value = size;
            localStorage.setItem('canvasSize', size);
        }
        function setFilter(type) {
            let canvas = document.getElementById('canvas');
            let filterSelect = 'auto';
            switch (type) {
                default:
                case 'dropdown':
                    filterSelect = document.getElementById('filtering').value;
                    localStorage.setItem('filtering', filterSelect == 'auto' ? false : true); break;
                case 'pixelated': case 'auto':
                    filterSelect = type; document.getElementById('filtering').value = type; break;
            }
            canvas.style.imageRendering = filterSelect;
        }
        function updateApiStatus() {
            const el = document.getElementById('api-status');
            if (typeof window.getGameState === 'function') {
                el.textContent = 'API: Active'; el.className = 'active';
                el.title = 'Game state API is ready. Use window.getGameState() from console or extensions.';
            } else {
                el.textContent = 'API: Waiting...'; el.className = '';
                el.title = 'Game state API not yet initialized.';
                setTimeout(updateApiStatus, 1000);
            }
        }
    </script>
</head>

<body>
    <center>
        <div id="game">
            <canvas id="canvas" width="765" height="503">
                Your browser is not capable of running our web client.
            </canvas>
        </div>

        <div class="centered" id="controls">
            <select id="size" name="size" onchange="setSize();">
                <optgroup>
                <option value="1" id="1">1x Size</option>
                <option value="2" id="2">2x Size</option>
                <option value="3" id="3">3x Size</option>
                <option value="auto" id="auto">Auto Sizing</option>
                </optgroup>
            </select> |
            <select id="filtering" name="filtering" onchange="setFilter('dropdown');">
                <optgroup>
                <option value="auto" id="auto">Auto Scaling</option>
                <option value="pixelated" id="pixelated">Pixel Scaling</option>
                </optgroup>
            </select> |
            <span id="mobilekeyboard-container">
                <select id="mobilekeyboard" name="mobilekeyboard" onchange="setKeyboardChoice();">
                    <optgroup>
                    <option value="hybrid" id="hybrid">Hybrid keyboard</option>
                    <option value="canvas" id="canvas">Canvas keyboard</option>
                    <option value="native" id="native">Native keyboard</option>
                    </optgroup>
                </select> |
            </span>
            <a class="green" href="#" id="fullscreen" onclick="toggleFullscreen();">Go Fullscreen</a> |
            <a class="green" href="#" id="screenshot" onclick="saveScreenshot();">Take screenshot</a> |
            <a class="green" href="#" id="hide" onclick="hideControls();">Hide controls</a>
            <span id="api-status" title="Game state API status">API: Initializing...</span>
        </div>
        <div id="hide-message" style="display: none;">
            <p class="green blink">Controls have been hidden press ctrl+alt+i to unhide.</p>
            <p class="green" id="count-down"></p>
        </div>

        <div class="centered" style="margin-top: 6px; font-size: 11px; color: #666;">
            <span>Custom RS2 API Bridge | </span>
            <span class="green">window.getGameState()</span>
            <span> | postMessage API available</span>
        </div>
    </center>

    <script>
        const canvas = document.getElementById('canvas');
        if (canvas) {
            const ctx = canvas.getContext('2d');
            ctx.fillStyle = 'black';
            ctx.fillRect(0, 0, canvas.width, canvas.height);
            ctx.fillStyle = 'white';
            ctx.font = 'bold 20px Arial';
            ctx.textAlign = 'center';
            ctx.fillText('Loading...', canvas.width / 2, canvas.height / 2);
        }
    </script>

    <script type="module">
        import { Client } from './client/custom-rs2.js';
        (() => { new Client(<%= nodeid %>, <%= lowmem %>, <%= members %>); })();
        loadSettings();
        setTimeout(updateApiStatus, 500);
    </script>
</body>

</html>
EJS_EOF
    info "Created $VIEW_EJS"

    info "Patching web.ts..."
    if grep -q '/custom-rs2.cgi' "$WEB_TS"; then
        warn "web.ts already contains the /custom-rs2.cgi route — skipping patch."
    else
        # Apply the patch using the unified diff file
        PATCH_FILE="$SCRIPT_DIR/web.ts.patch"
        if command -v patch &> /dev/null; then
            patch --forward -p1 -d "$PROJECT_DIR/engine" < "$PATCH_FILE"
            info "Patched $WEB_TS using patch(1)"
        else
            # Fallback: try git apply
            (cd "$PROJECT_DIR/engine" && git apply --ignore-whitespace "$PATCH_FILE" 2>/dev/null) || {
                warn "Neither 'patch' nor 'git apply' available. Attempting sed fallback..."
                # Insert the /custom-rs2.cgi route after the /rs2.cgi block,
                # right before the /worldmap.jag check.
                sed -i '/^        } else if (url\.pathname === '\''\/worldmap\.jag'\'') {/{
                    i\        } else if (url.pathname === '\''\/custom-rs2.cgi'\'') {
                    i\            const plugin = tryParseInt(url.searchParams.get('\''plugin'\''), 0);
                    i\            const lowmem = tryParseInt(url.searchParams.get('\''lowmem'\''), 0);
                    i\
                    i\            return new Response(
                    i\                await ejs.renderFile('\''view/custom-rs2.ejs'\'', {
                    i\                    nodeid: Environment.node.id,
                    i\                    lowmem,
                    i\                    members: Environment.node.members
                    i\                }),
                    i\                {
                    i\                    headers: {
                    i\                        '\''Content-Type'\'': '\''text/html'\''
                    i\                    }
                    i\                }
                    i\            );
                }' "$WEB_TS"
                info "Patched $WEB_TS using sed fallback"
            }
        fi
    fi

    echo ""
    info "=== Custom RS2 API Bridge installed successfully ==="
    info "Start your server and visit: http://localhost/custom-rs2.cgi"
    info "To revert: bash $0 --undo"
}

# ---------------------------------------------------------------------------
# Uninstall
# ---------------------------------------------------------------------------
do_uninstall() {
    info "Removing bridge script..."
    rm -f "$BRIDGE_JS"
    info "Removed $BRIDGE_JS"

    info "Removing EJS view template..."
    rm -f "$VIEW_EJS"
    info "Removed $VIEW_EJS"

    info "Reverting web.ts..."
    if grep -q '/custom-rs2.cgi' "$WEB_TS"; then
        # Try patch -R for reverse patch
        PATCH_FILE="$SCRIPT_DIR/web.ts.patch"
        if command -v patch &> /dev/null; then
            patch --reverse -p1 -d "$PROJECT_DIR/engine" < "$PATCH_FILE" && {
                info "Reverted $WEB_TS using patch(1)"
            }
        elif git -C "$PROJECT_DIR/engine" rev-parse --git-dir &> /dev/null; then
            git -C "$PROJECT_DIR/engine" checkout -- src/web.ts && {
                info "Reverted $WEB_TS using git checkout"
            }
        else
            warn "Could not auto-revert web.ts. Please manually remove the /custom-rs2.cgi block."
        fi
    else
        warn "web.ts does not contain the /custom-rs2.cgi route — nothing to revert."
    fi

    echo ""
    info "=== Custom RS2 API Bridge uninstalled ==="
}

# ---------------------------------------------------------------------------
# Helper: pull a git repository
# ---------------------------------------------------------------------------
pull_repo() {
    local repo_path="$1"
    local label="$2"

    if git -C "$repo_path" rev-parse --git-dir &> /dev/null 2>&1; then
        local branch
        branch=$(git -C "$repo_path" rev-parse --abbrev-ref HEAD 2>/dev/null || echo "unknown")
        info "Pulling $label ($branch)..."
        git -C "$repo_path" pull origin "$branch" && {
            info "$label updated successfully."
            return 0
        } || {
            warn "$label pull had issues. Resolve them manually, then re-run: bash $0 install"
            return 1
        }
    else
        warn "$repo_path is not a git repository — skipping pull."
        return 0
    fi
}

# ---------------------------------------------------------------------------
# Update — undo, pull latest from git, then re-apply
# ---------------------------------------------------------------------------
do_update() {
    local engine_repo="$PROJECT_DIR/engine"
    local server_repo="$PROJECT_DIR"
    local content_repo="$PROJECT_DIR/content"

    echo ""
    info "=== Step 1: Undo the custom patch ==="
    do_uninstall

    echo ""
    info "=== Step 2: Pull latest from all repos ==="

    pull_repo "$engine_repo" "Engine-TS"
    pull_repo "$content_repo" "Content"
    pull_repo "$server_repo" "Server"

    echo ""
    info "=== Step 3: Re-apply the custom patch ==="
    do_install

    echo ""
    info "=== Update complete ==="
    info "If there were merge conflicts in web.ts, resolve them manually,"
    info "then run: bash $0 install"
}

# ---------------------------------------------------------------------------
# Status — show whether the patch is currently applied
# ---------------------------------------------------------------------------
do_status() {
    echo ""
    if [ -f "$BRIDGE_JS" ]; then
        info "Bridge script:    INSTALLED ($BRIDGE_JS)"
    else
        info "Bridge script:    NOT INSTALLED"
    fi
    if [ -f "$VIEW_EJS" ]; then
        info "View template:    INSTALLED ($VIEW_EJS)"
    else
        info "View template:    NOT INSTALLED"
    fi
    if grep -q '/custom-rs2.cgi' "$WEB_TS" 2>/dev/null; then
        info "web.ts route:     INSTALLED"
    else
        info "web.ts route:     NOT INSTALLED"
    fi
    echo ""
}

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------
case "${1:-install}" in
    install|--install)
        check_project
        do_install
        ;;
    undo|--undo|uninstall|--uninstall)
        check_project
        do_uninstall
        ;;
    update|--update)
        check_project
        do_update
        ;;
    status|--status)
        check_project
        do_status
        ;;
    *)
        echo "Usage: $0 [install|undo|update|status]"
        echo ""
        echo "Commands:"
        echo "  install  (default) Apply the custom bridge patch"
        echo "  undo                Revert the custom bridge patch"
        echo "  update              Undo patch, git pull both repos, re-apply patch"
        echo "  status              Show whether the patch is currently applied"
        exit 1
        ;;
esac
