#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Move a config folder along when OmniPages drops or renames settings.

    python3 Scripts/migrate_settings.py [--no-backup] FOLDER

FOLDER holds settings.luau and, maybe, shell/, which is only read. The settings file rejects keys it
doesn't know, so a build that dropped one only starts on a migrated copy. Dropped
fields are cut out, renamed ones move with the text of their value and a new key
goes on a shortcut entry that has none; every other byte stays. Running it twice
changes nothing. A file that names such a key but isn't plain data is refused, and then
nothing at all is written. Each changed file keeps its old text beside it, because
going back to an older build needs that build's own settings.
"""

import argparse
import math
import os
import re
import shutil
import sys
from pathlib import Path

# What each round of the cuts dropped. A later round adds a line of its
# own. "*" stands for any key.
STEPS = {
    "round 1": {
        "settings": [
            ("general", "systemHyperTrigger"),
            ("workspaceBar", "hoverPreviewsEnabled"),
        ],
        # shell/shell.luau, and the shell.luau and themes of each style.
        "shell": [
            ("workspaceBar", "hoverPreviewsEnabled"),
            ("profiles", "*", "workspaceBar", "hoverPreviewsEnabled"),
        ],
    },
    "round 2": {
        # Keyboard modes: their table, and the key a shortcut had inside a mode.
        "settings": [("keyboardModes",), ("hotkeys", "*", "modeKey")],
        "shell": [],
        # Commands that are gone, so their shortcut entries go.
        "commands": [
            "setWindowMark",
            "removeWindowMark",
            "focusDownOrLeft",
            "focusUpOrRight",
            "focusWindowTop",
            "focusWindowBottom",
            "focusWindowDownOrTop",
            "focusWindowUpOrBottom",
            *(f"focusColumn.{index}" for index in range(9)),
            *(f"focusWindowInColumn.{number}" for number in range(1, 10)),
            "moveWindowDown",
            "moveWindowUp",
            "consumeWindowIntoColumn",
            "expelWindowFromColumn",
            *(f"moveColumnToIndex.{number}" for number in range(1, 10)),
            "alignColumn.left",
            "alignColumn.center",
            "alignColumn.right",
            "centerColumn",
            "centerVisibleColumns",
            "closeFocusedWindow",
            *(f"preselect.{side}" for side in ("left", "right", "up", "down")),
            "preselectClear",
            "openCommandPalette.commands",
            "palette.mode.commands",
            "palette.nextResult",
            "palette.previousResult",
            "toggleShortcutPause",
            "beginPrefix",
            "toggleWindowMode",
            "exitKeyboardMode",
        ],
        # One list of sizes and one step, for columns and Dwindle alike. Where two
        # old keys move to the same new one, the first here that the file has wins.
        "moves": [
            (("niri", "containerPrimarySpanPresets"), ("sizing", "presets")),
            (("niri", "resizeStepPercent"), ("sizing", "stepPercent")),
            (("dwindle", "resizeStepPercent"), ("sizing", "stepPercent")),
        ],
        # The keys the script gave the four preset commands.
        "bindings": {
            "cycleWindowPrimarySpanForward": "Control+Option+Equal",
            "cycleWindowPrimarySpanBackward": "Control+Option+Minus",
            "cycleWindowSecondarySpanForward": "Control+Option+Command+Equal",
            "cycleWindowSecondarySpanBackward": "Control+Option+Command+Minus",
        },
    },
    "terminal": {
        "settings": [("quakeTerminal",)],
        "shell": [],
        "commands": ["toggleQuakeTerminal"],
    },
    "workspace slides": {
        "settings": [
            ("general", "slideWorkspaceSwitches"),
            ("gestures", "workspaceSwipeEnabled"),
            ("gestures", "workspaceSwipeFingerCount"),
            ("gestures", "workspaceSwipeAxis"),
            ("gestures", "workspaceSwipeSensitivity"),
            ("gestures", "workspaceSwipeEdgeBehavior"),
        ],
        "shell": [],
    },
    "shared edge previews": {
        "settings": [
            ("niri", "showSharedEdgePreviews"),
        ],
        "shell": [],
    },
    "locked by pages": {
        "settings": [
            ("dwindle", "singleWindowFit"),
            ("focus", "clickFocusWithoutScrolling"),
            ("monitorDwindleOverrides", "*", "singleWindowFit"),
            ("monitorNiriOverrides", "*", "allowOverscroll"),
            ("monitorNiriOverrides", "*", "alwaysCenterSingleColumn"),
            ("monitorNiriOverrides", "*", "centerFocusedColumn"),
            ("monitorNiriOverrides", "*", "fitToVisibleContainerCount"),
            ("monitorNiriOverrides", "*", "overscrollVisibleStripPercent"),
            ("monitorNiriOverrides", "*", "singleWindowFit"),
            ("niri", "allowOverscroll"),
            ("niri", "alwaysCenterSingleColumn"),
            ("niri", "centerFocusedColumn"),
            ("niri", "fitToVisibleContainerCount"),
            ("niri", "keepSizeOnUnstack"),
            ("niri", "keepSizesOnDisplayMove"),
            ("niri", "keepSizesOnSettingsChange"),
            ("niri", "keepStripEndsOnScreen"),
            ("niri", "overscrollVisibleStripPercent"),
            ("niri", "shrinkToFit"),
            ("niri", "singleWindowFit"),
        ],
        "shell": [],
    },
    "kept sizes": {
        "settings": [("niri", "keepExistingWindowWidth")],
        "shell": [],
    },
    "edge peeks": {
        "settings": [
            ("monitorNiriOverrides", "*", "edgePeekPercent"),
            ("niri", "edgePeekPercent"),
        ],
        "shell": [],
    },
    # Moving between screens follows the macOS arrangement.
    "mouse warp and own screen arrangement": {
        "settings": [("mouseWarp",), ("routing",)],
        "shell": [],
    },
    # Moving and resizing windows by finger, and the Overview swipe.
    "leftover gestures": {
        "settings": [
            ("gestures", "overviewGestureEnabled"),
            ("gestures", "overviewGestureFingerCount"),
            ("gestures", "windowMoveEnabled"),
            ("gestures", "windowMoveFingerCount"),
            ("gestures", "windowMoveSensitivity"),
            ("gestures", "windowResizeEnabled"),
            ("gestures", "windowResizeFingerCount"),
            ("gestures", "windowGestureSensitivity"),
        ],
        "shell": [],
    },
    # OmniShell and what only it could show or switch. Its own folder, shell/, is left alone.
    "omnishell": {
        "settings": [
            ("island",),
            ("hiddenBar",),
            ("shellPermissions",),
            ("commandPalette", "openExpanded"),
            ("workspaceBar", "inactiveIconOpacity"),
            ("monitorBarOverrides", "*", "inactiveIconOpacity"),
            ("workspaceBar", "showItemBackgrounds"),
            ("monitorBarOverrides", "*", "showItemBackgrounds"),
            ("workspaceBar", "showAccentHighlights"),
            ("monitorBarOverrides", "*", "showAccentHighlights"),
            ("workspaceBar", "notchActiveZoneWidth"),
            ("monitorBarOverrides", "*", "notchActiveZoneWidth"),
            ("workspaceBar", "systemStatsButton"),
            ("monitorBarOverrides", "*", "systemStatsButton"),
            ("workspaceBar", "notificationBadges"),
            ("monitorBarOverrides", "*", "notificationBadges"),
            ("workspaceBar", "notificationBadgeRefreshIntervalSeconds"),
            ("monitorBarOverrides", "*", "notificationBadgeRefreshIntervalSeconds"),
        ],
        "shell": [],
        # An ID that ends in a dot stands for every command that starts with it.
        "commands": [
            "toggleSystemStats",
            "toggleHiddenBarPanel",
            "volumeUp",
            "volumeDown",
            "volumeMute",
            "mediaPlayPause",
            "mediaNext",
            "mediaPrevious",
            "openShellApp.",
            "newShellAppWindow.",
            "toggleShellWidget.",
        ],
    },
    # The bar no longer stretches over the menu bar, and always floats above it. The app
    # accepts these keys, so this only tidies the file.
    "bar settings": {
        "settings": [
            (*table, key)
            for table in (("workspaceBar",), ("monitorBarOverrides", "*"))
            for key in ("fullWidth", "fullWidthIgnoresDock", "fullWidthNotchMode", "windowLevel")
        ],
        "shell": [],
    },
}

TOKEN = re.compile(
    r"""
    (?P<space>\s+)
  | (?P<comment>--\[(?P<level>=*)\[.*?\](?P=level)\]|--(?!\[=*\[)[^\n]*)
  | (?P<string>"(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*'|\[(?P<long>=*)\[.*?\](?P=long)\])
  | (?P<number>\.?\d(?:[eE][+-]|[\w.])*)
  | (?P<name>[A-Za-z_]\w*)
  | (?P<symbol>==|~=|<=|>=|\.\.|[{}\[\]=,;().:+\-*/%^#<>?|&])
    """,
    re.VERBOSE | re.DOTALL,
)


class Refused(Exception):
    pass


def tokens(text):
    found, position = [], 0
    while position < len(text):
        match = TOKEN.match(text, position)
        if not match:
            raise Refused(f"line {line_of(text, position)}: can't read this")
        kind = match.lastgroup
        if kind not in ("space", "comment"):
            found.append((kind, match.group(), match.start(), match.end()))
        position = match.end()
    return found


def line_of(text, position):
    return text.count("\n", 0, position) + 1


class Table:
    """Reads a config table made of literals only, and remembers where each named field is.

    That is `return { ... }`, or as the app writes it `local settings: Type = { ... }`
    followed by `return settings`.
    """

    def __init__(self, text):
        self.text = text
        self.tokens = tokens(text)
        self.at = 0
        self.fields = []  # (path, start, end)
        self.values = {}  # path -> the text of its value
        self.value_spans = {}  # path -> (start, end) of its value
        self.items = []  # (path of the list, start, end) of each table in a list
        self.end = 0  # just past the closing brace of the whole table
        if self.peek() == "local":
            self.take()
            name = self.take()[1]
            if self.peek() == ":":
                self.take()
                self.take()
            self.expect("=")
            self.end = self.table(())
            self.expect("return")
            self.expect(name)
        else:
            self.expect("return")
            self.end = self.table(())
        if self.at != len(self.tokens):
            self.refuse("something follows the returned table")

    def peek(self, ahead=0):
        index = self.at + ahead
        return self.tokens[index][1] if index < len(self.tokens) else None

    def take(self):
        if self.at >= len(self.tokens):
            raise Refused("the file ends early")
        token = self.tokens[self.at]
        self.at += 1
        return token

    def expect(self, word):
        if self.peek() != word:
            self.refuse(f"expected {word!r}")
        return self.take()

    def refuse(self, why):
        position = self.tokens[self.at][2] if self.at < len(self.tokens) else len(self.text)
        raise Refused(f"line {line_of(self.text, position)}: {why}; this is not a plain settings table")

    def table(self, path):
        self.expect("{")
        while self.peek() != "}":
            self.field(path)
            if self.peek() in (",", ";"):
                self.take()
            elif self.peek() != "}":
                self.refuse("expected ',' or '}'")
        return self.take()[3]

    def field(self, path):
        if self.at >= len(self.tokens):
            raise Refused("the file ends early")
        kind, word, start, _ = self.tokens[self.at]
        if kind == "name" and self.peek(1) == "=":
            self.at += 2
            key = word
        elif word == "[":
            self.take()
            key = self.take()[1].strip("\"'")
            self.expect("]")
            self.expect("=")
        else:
            end = self.value(path + (None,))
            if word == "{":
                self.items.append((path, start, end))
            return
        value_start = self.tokens[self.at][2] if self.at < len(self.tokens) else len(self.text)
        end = self.value(path + (key,))
        self.fields.append((path + (key,), start, end))
        self.values[path + (key,)] = self.text[value_start:end]
        self.value_spans[path + (key,)] = (value_start, end)

    def value(self, path):
        if self.peek() == "{":
            return self.table(path)
        end = self.term(path)
        # The settings file may work a number out, such as 3840 / 6.
        while self.peek() in ("+", "-", "*", "/", "%", "^", ".."):
            self.take()
            if self.peek() == "/":
                self.take()
            end = self.term(path)
        return end

    def term(self, path):
        if self.peek() == "-":
            self.take()
        if self.peek() == "(":
            self.take()
            self.value(path)
            return self.expect(")")[3]
        if self.at >= len(self.tokens):
            raise Refused("the file ends early")
        kind, word, _, end = self.tokens[self.at]
        if kind not in ("string", "number") and word not in ("true", "false", "nil"):
            self.refuse(f"{word!r} is not a literal value")
        self.at += 1
        return end


def matches(path, pattern):
    return len(path) == len(pattern) and all(want in ("*", key) for key, want in zip(path, pattern))


def cut(text, start, end):
    """Take out one field with its separator, and its line if nothing else is on it."""
    after = re.compile(r"[ \t]*[,;]?[ \t]*").match(text, end).end()
    line_start = text.rfind("\n", 0, start) + 1
    line_end = re.compile(r"\r?\n|\Z").match(text, after)
    if not text[line_start:start].strip() and line_end:
        return text[:line_start] + text[line_end.end():]
    return text[:start] + text[after:]


def migrate(text, patterns):
    """The text without the dropped fields, and what was cut as (path, line)."""
    if not any(pattern[-1] in text for pattern in patterns):
        return text, []
    found = [
        (path, start, end)
        for path, start, end in Table(text).fields
        if any(matches(path, pattern) for pattern in patterns)
    ]
    removed = [(".".join(filter(None, path)), line_of(text, start)) for path, start, _ in found]
    for _, start, end in sorted(found, key=lambda field: field[1], reverse=True):
        text = cut(text, start, end)
    Table(text)  # What is left must still read.
    return text, removed


def shortcuts(table):
    """Each shortcut entry as (command, its binding, where that is written, where the entry is)."""
    for path, start, end in table.items:
        if path != ("hotkeys",):
            continue
        found = {}
        for field, first, last in table.fields:
            if field[:2] == ("hotkeys", None) and len(field) == 3 and start <= first < last <= end:
                value = table.text[first:last].split("=", 1)[1].strip()
                found[field[2]] = (value.strip("\"'"), last - len(value), last)
        if "id" in found and "binding" in found:
            yield found["id"][0], found["binding"], (start, end)


def retire(text, commands):
    """Take out the shortcut entries of commands that are gone, and say which of them had a key."""
    if not any(command in text for command in commands):
        return text, []
    def is_gone(command):
        return any(command == name or name.endswith(".") and command.startswith(name) for name in commands)

    gone = [entry for entry in shortcuts(Table(text)) if is_gone(entry[0])]
    said = [f"removed the shortcut entry of {command}" for command, _, _ in gone]
    for index, (command, (key, _, _), _) in enumerate(gone):
        if key != "Unassigned":
            said[index] += f", which was on {key}"
    for _, _, (start, end) in sorted(gone, key=lambda entry: entry[2], reverse=True):
        text = cut(text, start, end)
    Table(text)  # What is left must still read.
    return text, said


def move(text, moves):
    """Put the value of each old key under its new one, and say what happened."""
    if not any(old[-1] in text for old, _ in moves):
        return text, []
    table = Table(text)
    present = [(old, new) for old, new in moves if old in table.values]
    if not present:
        return text, []
    tables = {new[0] for _, new in present}
    if taken := sorted(name for name in tables if (name,) in table.values):
        raise Refused(f"there is a {taken[0]} table already and old keys that belong in it")
    said, moved = [], {}
    for old, new in present:
        value = table.values[old]
        if new not in moved:
            moved[new] = (old, value)
            said.append(f"moved {'.'.join(old)} to {'.'.join(new)}")
            continue
        winner, kept = moved[new]
        difference = "" if value == kept else f", which differs from the {value} of {'.'.join(old)}"
        said.append(f"removed {'.'.join(old)} and kept {kept} from {'.'.join(winner)}{difference}")
    spans = [(start, end) for path, start, end in table.fields if path in {old for old, _ in present}]
    for start, end in sorted(spans, reverse=True):
        text = cut(text, start, end)
    for name in sorted(tables):
        text = append(text, name, [(new[1], value) for new, (_, value) in moved.items() if new[0] == name])
    Table(text)  # What is left must still read.
    return text, said


def append(text, name, fields):
    """Add a table of the given fields as the last one of the whole table."""
    table = Table(text)
    brace = table.end - 1
    before = [token for token in table.tokens if token[3] <= brace][-1]
    if before[1] not in ("{", ",", ";"):
        text = text[: before[3]] + "," + text[before[3] :]
        brace += 1
    line_start = text.rfind("\n", 0, brace) + 1
    if text[line_start:brace].strip():
        inline = ", ".join(f"{key} = {value}" for key, value in fields)
        return f"{text[:brace].rstrip()} {name} = {{ {inline} }} {text[brace:]}"
    newline = "\r\n" if "\r\n" in text else "\n"
    indent = text[line_start:brace] + "    "
    lines = [f"{indent}{name} = {{"]
    lines += [f"{indent}    {key} = {value}," for key, value in fields]
    lines += [f"{indent}}},"]
    return text[:line_start] + newline.join(lines) + newline + text[line_start:]


def chord(written, hyper):
    """A shortcut as its key and its modifiers, however it is spelled."""

    def plain(word):
        return word.replace(" ", "").replace("-", "").lower()

    *modifiers, key = [part.strip() for part in written.split("+")]
    held = set()
    for name in map(plain, modifiers):
        if name == "hyper":
            held |= hyper
        else:
            held.add(re.sub("^(left|right)", "", name))
    return {"=": "equal", "-": "minus"}.get(key, plain(key)), frozenset(held)


def bind(text, wanted):
    """Give each command its key where its entry has none; what else happened is said."""
    if not any(command in text for command in wanted):
        return text, [], []
    table = Table(text)
    if ("hotkeys",) not in table.values:
        return text, [], []
    written = table.values.get(("general", "hyperKeyModifiers"), '"Control+Option+Shift+Command"')
    hyper = chord(written.strip("\"'") + "+x", frozenset())[1]
    entries = {command: binding for command, binding, _ in shortcuts(table)}
    said, notes, edits = [], [], []
    for command, key in wanted.items():
        for other, (binding, _, _) in entries.items():
            if other != command and chord(binding, hyper) == chord(key, hyper):
                raise Refused(f"{key} is taken by {other}, so it can't go to {command}")
        if command not in entries:
            notes.append(f"{command} has no entry, so {key} is not bound")
            continue
        binding, start, end = entries[command]
        if binding == "Unassigned":
            edits.append((start, end, f'"{key}"'))
            said.append(f"bound {command} to {key} (line {line_of(text, start)})")
        elif chord(binding, hyper) != chord(key, hyper):
            notes.append(f"{command} stays on {binding}, so {key} is not bound")
    for start, end, value in sorted(edits, reverse=True):
        text = text[:start] + value + text[end:]
    Table(text)  # What is left must still read.
    return text, said, notes


def settings_file(folder):
    settings = folder / "settings.luau"
    if not settings.is_file():
        raise Refused(f"no settings.luau in {folder}")
    return settings


def read_shell(path):
    """A file of the old shell folder, as earlier rounds would have left it. It is only read."""
    try:
        text = path.read_bytes().decode()
        return migrate(text, [pattern for step in STEPS.values() for pattern in step["shell"]])[0]
    except (Refused, UnicodeDecodeError) as error:
        raise Refused(f"{path}: {error}") from error


def backup_path(path):
    candidate = path.with_name(path.name + ".before-migration")
    number = 2
    while candidate.exists():
        candidate = path.with_name(f"{path.name}.before-migration.{number}")
        number += 1
    return candidate


def replace(path, text):
    target = path.resolve()  # A linked file stays a link.
    temporary = target.with_name(f".{target.name}.migrating")
    temporary.write_bytes(text.encode())
    shutil.copymode(target, temporary)
    os.replace(temporary, target)


BAR_KEYS = frozenset({
    "enabled",
    "showLabels",
    "showFloatingWindows",
    "deduplicateAppIcons",
    "hideEmptyWorkspaces",
    "reserveLayoutSpace",
    "autoHide",
    "transparentBackground",
    "solidBlackBackground",
    "position",
    "notchMode",
    "fillLeftOfNotchWidth",
    "height",
    "backgroundOpacity",
    "xOffset",
    "yOffset",
    "accentColor",
    "textColor",
    "backgroundColor",
    "edgeReveal",
    "hideInNativeFullscreen",
    "autoHideRevealDelayMilliseconds",
    "autoHideHideDelayMilliseconds",
    "revealModifier",
    "revealHoldMilliseconds",
})

THEME_COLOR_KEYS = ("accentColor", "textColor")


def _unquote(raw):
    if len(raw) >= 2 and raw[0] in ('"', "'") and raw[-1] == raw[0]:
        return raw[1:-1]
    match = re.fullmatch(r"\[(=*)\[(.*)\]\1\]", raw, re.DOTALL)
    if match:
        return match.group(2)
    return None


def direct_fields(table, prefix):
    if prefix not in table.values or not table.values[prefix].startswith("{"):
        return {}
    return {
        path[-1]: value
        for path, value in table.values.items()
        if len(path) == len(prefix) + 1 and path[:-1] == prefix and path[-1] is not None
    }


def insert_fields(text, table_path, fields):
    """Add fields at the end of the named table."""
    if not fields:
        return text
    table = Table(text)
    brace = table.value_spans[table_path][1] - 1
    before = [token for token in table.tokens if token[3] <= brace][-1]
    if before[1] not in ("{", ",", ";"):
        text = text[: before[3]] + "," + text[before[3] :]
        brace += 1
    line_start = text.rfind("\n", 0, brace) + 1
    if text[line_start:brace].strip():
        inline = ", ".join(f"{key} = {value}" for key, value in fields)
        return f"{text[:brace].rstrip()} {inline} {text[brace:]}"
    newline = "\r\n" if "\r\n" in text else "\n"
    indent = text[line_start:brace] + "    "
    lines = [f"{indent}{key} = {value}," for key, value in fields]
    return text[:line_start] + newline.join(lines) + newline + text[line_start:]


def active_theme(user_table, default_table, profile):
    theme = "native"
    for table, path in ((default_table, ("theme",)), (user_table, ("theme",)), (user_table, ("profiles", profile, "theme"))):
        if table is not None and path in table.values:
            theme = _unquote(table.values[path])
    return theme


def _format_number(value):
    if value == 0:
        return "0"
    if value == 1:
        return "1"
    return repr(value)


def channels(table_text):
    try:
        table = Table("return " + table_text)
        return tuple(float(table.values[(key,)]) for key in ("red", "green", "blue", "alpha"))
    except (Refused, KeyError, ValueError):
        return None


def is_automatic_text(text_color, background):
    """Whether it is the colour NativeBar.readableText gives on this background (dark if None)."""
    text = channels(text_color)
    if text is None:
        return False
    behind = channels(background) if background else None
    light = behind is not None and 0.299 * behind[0] + 0.587 * behind[1] + 0.114 * behind[2] > 0.6
    return text == ((0.0, 0.0, 0.0, 1.0) if light else (1.0, 1.0, 1.0, 1.0))


def resolve_bar_fill(raw_value, theme, user_path, default_path):
    """Turn barFill = "background" (or "background/A") into a settings colour table."""
    spec = _unquote(raw_value)
    if spec is None or not theme or theme == "native":
        return None
    if spec == "background":
        alpha = 1.0
    elif spec.startswith("background/"):
        try:
            alpha = float(spec.split("/", 1)[1])
        except ValueError:
            return None
        if not math.isfinite(alpha) or not (0.0 <= alpha <= 1.0):
            return None
    else:
        return None

    theme_file = None
    for folder in (user_path.parent, default_path.parent):
        candidate = folder / "themes" / f"{theme}.luau"
        if candidate.is_file():
            theme_file = candidate
            break
    if theme_file is None:
        return None

    try:
        theme_table = Table(theme_file.read_bytes().decode())
    except (OSError, UnicodeDecodeError, Refused):
        return None

    raw_color = theme_table.values.get(("dark", "background"))
    if raw_color is None:
        return None
    hex_color = _unquote(raw_color)
    if hex_color is None:
        return None
    match = re.fullmatch(r"#([0-9a-fA-F]{2})([0-9a-fA-F]{2})([0-9a-fA-F]{2})", hex_color)
    if not match:
        return None

    red, green, blue = (int(part, 16) / 255 for part in match.groups())
    return (
        f"{{ alpha = {_format_number(alpha)}, blue = {_format_number(blue)}, "
        f"green = {_format_number(green)}, red = {_format_number(red)} }}"
    )


def refuse_theme_bar(user_table, default_table, profile, user_path, default_path):
    """A theme can set bar values too. Nobody's does, so that case is left to a person."""
    theme = active_theme(user_table, default_table, profile)
    for folder in (user_path.parent, default_path.parent):
        file = folder / "themes" / f"{theme}.luau"
        if file.is_file() and re.search(r"\bworkspaceBar\b", file.read_text()):
            raise Refused(f"{file}: the theme sets workspaceBar values")


def move_bar_values(settings_text, user_text, default_text, settings_path, user_path, default_path):
    """Move effective workspaceBar values from shell.luau into settings.luau."""
    try:
        user_table = Table(user_text)
    except Refused as error:
        raise Refused(f"{user_path}: {error}") from error
    default_table = None
    if default_text is not None:
        try:
            default_table = Table(default_text)
        except Refused as error:
            raise Refused(f"{default_path}: {error}") from error
    profile = "default"
    if ("profile",) in user_table.values:
        profile = _unquote(user_table.values[("profile",)])
        if profile != "default":
            raise Refused(f'{user_path}: profile is {user_table.values[("profile",)]}, not "default"')
    if ("monitorBarOverrides",) in user_table.values or (
        "profiles",
        profile,
        "monitorBarOverrides",
    ) in user_table.values:
        raise Refused(f"{user_path}: has monitorBarOverrides")
    settings_table = Table(settings_text)
    if ("workspaceBar",) not in settings_table.values or not settings_table.values[("workspaceBar",)].startswith("{"):
        raise Refused(f"{settings_path}: no workspaceBar table")

    refuse_theme_bar(user_table, default_table, profile, user_path, default_path)
    theme = active_theme(user_table, default_table, profile)

    merged = {}
    if default_table is not None:
        merged.update(direct_fields(default_table, ("workspaceBar",)))
    merged.update(direct_fields(user_table, ("workspaceBar",)))
    merged.update(direct_fields(user_table, ("profiles", profile, "workspaceBar")))

    existing = direct_fields(settings_table, ("workspaceBar",))
    said, notes = [], []
    edits = []  # (start, end, replacement_or_None)
    to_add = []

    carried_background = None
    if "barFill" in merged:
        carried_background = resolve_bar_fill(merged["barFill"], theme, user_path, default_path)
    # A text colour that is what the bar picks by itself was nobody's choice. Carried over, it would
    # stay white when a light colour is picked later.
    if "textColor" in merged and is_automatic_text(merged["textColor"], carried_background):
        del merged["textColor"]

    for key, value in merged.items():
        if key == "barFill":
            resolved = resolve_bar_fill(value, theme, user_path, default_path)
            if resolved is not None:
                key, value = "backgroundColor", resolved
        one_line = re.sub(r"\s*\r?\n\s*", " ", value)
        if key not in BAR_KEYS:
            notes.append(f"workspaceBar.{key} = {one_line} was not moved")
            continue
        if key in existing:
            if existing[key] != value:
                start, end = settings_table.value_spans[("workspaceBar", key)]
                edits.append((start, end, value))
                said.append(f"set workspaceBar.{key} to {one_line}")
        else:
            to_add.append((key, value))
            said.append(f"added workspaceBar.{key} = {one_line}")

    for key in THEME_COLOR_KEYS:
        if key not in merged and key in existing:
            for path, start, end in settings_table.fields:
                if path == ("workspaceBar", key):
                    edits.append((start, end, None))
                    said.append(f"removed workspaceBar.{key} (was line {line_of(settings_text, start)})")

    text = settings_text
    for start, end, replacement in sorted(edits, key=lambda edit: edit[0], reverse=True):
        if replacement is None:
            text = cut(text, start, end)
        else:
            text = text[:start] + replacement + text[end:]

    text = insert_fields(text, ("workspaceBar",), to_add)
    Table(text)  # What is left must still read.
    return text, said, notes


def run(folder, backup=True):
    originals, current, messages, remarks = {}, {}, {}, []
    path = settings_file(folder)
    try:
        text = path.read_bytes().decode()
        Table(text)  # Recognised, whether or not there is something to cut.
        patterns = [pattern for step in STEPS.values() for pattern in step["settings"]]
        migrated, removed = migrate(text, patterns)
        said = [f"removed {key} (was line {line})" for key, line in removed]
        for step in STEPS.values():
            migrated, retired = retire(migrated, step.get("commands", []))
            migrated, moved = move(migrated, step.get("moves", []))
            migrated, bound, notes = bind(migrated, step.get("bindings", {}))
            said += retired + moved + bound
            remarks += [f"{path.name}: {note}" for note in notes]
    except (Refused, UnicodeDecodeError) as error:
        raise Refused(f"{path}: {error}") from error
    originals[path] = text
    current[path] = migrated
    messages[path] = said

    marker = folder / "bar-values-moved"
    user_shell = folder / "shell" / "shell.luau"
    write_marker = False
    if not marker.exists() and user_shell.is_file():
        settings_path = folder / "settings.luau"
        default_shell = folder / "shell" / "default" / "shell.luau"
        default_text = read_shell(default_shell) if default_shell.is_file() else None
        migrated, bar_said, bar_notes = move_bar_values(
            current[settings_path],
            read_shell(user_shell),
            default_text,
            settings_path=settings_path,
            user_path=user_shell,
            default_path=default_shell,
        )
        current[settings_path] = migrated
        messages[settings_path] += bar_said
        remarks += bar_notes
        write_marker = True

    changes = [
        (path, current[path], messages[path])
        for path in originals
        if current[path] != originals[path]
    ]
    for path, migrated, said in changes:
        if backup:
            kept = backup_path(path)
            shutil.copy2(path, kept)
        replace(path, migrated)
        name = path.relative_to(folder)
        for line in said:
            print(f"{name}: {line}")
        if backup:
            print(f"{name}: old text kept in {kept.name}")
    if write_marker:
        marker.write_bytes(b"")
    for remark in remarks:
        print(remark)
    if not changes:
        print("Nothing to change.")
    return len(changes)


def main(arguments=None):
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("folder", type=Path, help="the config folder, for example a copy of ~/.config/omnipages")
    parser.add_argument("--no-backup", action="store_true", help="don't keep the old text beside each changed file")
    options = parser.parse_args(arguments)
    try:
        run(options.folder, backup=not options.no_backup)
    except Refused as error:
        print(f"Refused, nothing written. {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
