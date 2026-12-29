--!strict
-- The settings both apps run with during a comparison, in a temporary folder of their own.
-- Only what has to differ from the defaults, so that a cut key has few places to break this.
-- The harness fills in the display where it says MAIN_DISPLAY. Where the two apps name a setting
-- differently, a line ending in "-- OmniHW" or "-- OmniPages" goes only to that app.
local settings: OmniWMSettings = {
    general = {
        animationsEnabled = false,
        hotkeysEnabled = false,
        hud = false,
        ipcEnabled = true,
        showSecureInputExplanation = false,
    },
    hotkeys = {},
    -- Everything floats, so your own windows are left where they are; only the test windows tile.
    appRules = {
        { id = "0F2B6C1E-0000-4000-8000-000000000001", bundleId = "", titleRegex = ".*", layout = "float" },
        { id = "0F2B6C1E-0000-4000-8000-000000000002", bundleId = "com.hanswug.omnipages.compare", layout = "tile" },
    },
    workspaces = {
        {
            id = "0F2B6C1E-0000-4000-8000-000000000011",
            name = "1",
            layoutType = "niri",
            monitorAssignment = { type = "main" },
        },
        {
            id = "0F2B6C1E-0000-4000-8000-000000000012",
            name = "2",
            layoutType = "niri",
            monitorAssignment = { type = "secondary" },
        },
    },
    workspaceBar = { enabled = false },
    statusBar = { enabled = false },
    hiddenBar = { enabled = false }, -- OmniHW
    quakeTerminal = { enabled = false }, -- OmniHW
    overview = { enabled = false },
    gestures = { scrollEnabled = false },
    mouseWarp = { enabled = false }, -- OmniHW
    sizing = { presets = { 0.25, 0.3333333333333333, 0.5, 0.6666666666666666, 0.75 } }, -- OmniPages
    borders = { focusFeedback = "off" },
    scratchpads = { labels = {}, autoHide = true, autoMove = true },
    gaps = {
        size = 8,
        fullscreenUsesOuterGaps = true,
        outer = { left = 8, right = 8, top = 46, bottom = 8 },
    },
    niri = {
        visibleContainerCount = 2,
        containerPrimarySpanPresets = { 0.25, 0.3333333333333333, 0.5, 0.6666666666666666, 0.75 }, -- OmniHW
        defaultContainerPrimarySpan = "auto",
        shrinkToFit = true, -- OmniHW
        edgeGaps = false,
    },
    workspacePaddingPresets = {
        {
            name = "Narrow",
            displays = {
                {
                    id = "0F2B6C1E-0000-4000-8000-000000000021",
                    monitorName = "MAIN_DISPLAY",
                    monitorDisplayUUID = "00000000-0000-0000-0000-000000000000",
                    left = 240,
                    right = 240,
                    top = 46,
                    bottom = 8,
                },
            },
        },
        {
            name = "Low",
            displays = {
                {
                    id = "0F2B6C1E-0000-4000-8000-000000000022",
                    monitorName = "MAIN_DISPLAY",
                    monitorDisplayUUID = "00000000-0000-0000-0000-000000000000",
                    left = 8,
                    right = 8,
                    top = 300,
                    bottom = 8,
                },
            },
        },
    },
    monitorOrientationOverrides = {},
}
return settings
