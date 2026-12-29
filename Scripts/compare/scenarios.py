# SPDX-License-Identifier: GPL-2.0-only
"""What the comparison does, one short story each.

A step is a CLI command without the leading "command", or one of:
  open N          N test windows, numbered in the order they open
  open stubborn   one that refuses to get lower than 70 % of the screen
  close N         window N goes
  upright         the main screen counts as standing upright from here on
Every scenario starts without windows, in columns, two Visible Containers, no padding,
new windows as their own column beside the focused one. Every step's result is recorded.
"""

SCENARIOS = {
    "pages": [
        "open 5", "focus left", "focus left", "focus left", "focus left", "focus right",
        "focus-column first", "focus-column last",
    ],
    "visible containers": [
        "open 5", "set-visible-containers 1", "set-visible-containers 3", "set-visible-containers 4",
        "set-visible-containers 2",
    ],
    "moving": [
        "open 4", "move left", "move-column left", "move-column right", "move-column-to-first", "move-column-to-last",
    ],
    "stack and tabs": [
        "open 4", "consume-or-expel-window-left", "move up", "move down", "toggle-column-tabbed", "focus up",
        "toggle-column-tabbed", "consume-or-expel-window-right",
    ],
    "sizes": [
        "open 3", "cycle-window-primary-span forward", "cycle-window-primary-span forward",
        "cycle-window-primary-span backward", "consume-or-expel-window-left",
        "cycle-window-secondary-span forward", "cycle-window-secondary-span backward", "reset-window-secondary-span",
        "cycle-size forward",
    ],
    "full and balance": [
        "open 3", "toggle-container-full-primary-span", "toggle-container-full-primary-span", "toggle-fullscreen",
        "toggle-fullscreen", "cycle-window-primary-span forward", "balance-sizes",
    ],
    "padding": [
        "open 3", "set-workspace-padding 1", "set-workspace-padding 2", "cycle-workspace-padding",
        "set-workspace-padding 0",
    ],
    "new windows": [
        "open 3", "focus-column first", "set-new-window-where first", "open", "set-new-window-where last", "open",
        "set-new-window-where left", "open", "set-new-window-where right", "open", "set-new-window-how tabbed", "open",
        "set-new-window-how stacked", "open",
    ],
    "closing": ["open 5", "focus left", "focus left", "close 3", "close 1"],
    "dwindle": [
        "set-workspace-layout dwindle", "open 4", "focus left", "move right", "resize horizontal grow",
        "resize vertical shrink", "balance-sizes", "toggle-fullscreen", "toggle-fullscreen", "swap-split",
        "toggle-split", "move-to-root", "close 2",
    ],
    "switching layout": ["open 3", "set-workspace-layout dwindle", "set-workspace-layout niri"],
    "floating": [
        "open 3", "toggle-focused-window-floating", "center-floating-window", "size-and-center-floating-window",
        "center-floating-window-at-bottom", "toggle-focused-window-floating",
    ],
    "scratchpad": ["open 3", "scratchpad assign 1", "scratchpad toggle 1", "scratchpad toggle 1"],
    # The automatic take-back runs on undo; nothing else would notice losing it. Two that can't share a
    # column, because with one that can, both apps take back or keep by chance.
    "stubborn windows": ["open stubborn", "open stubborn", "consume-or-expel-window-left"],
    # Last, because it changes what the screen is.
    "upright": [
        "upright", "open 4", "focus up", "focus up", "move down", "consume-or-expel-window-left",
        "set-visible-containers 3", "cycle-window-primary-span forward", "toggle-container-full-primary-span",
    ],
}
