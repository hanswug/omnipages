# SPDX-License-Identifier: GPL-2.0-only
"""Scripts/migrate_settings.py: it cuts only what was dropped, once, or nothing at all."""

import contextlib
import io
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "Scripts"))
import migrate_settings  # noqa: E402

SETTINGS = """--!strict
local settings: OmniWMSettings = {
    general = {
        hyperKeyModifiers = "Control+Option+Shift+Command",
        systemHyperTrigger = "None",
    },
    -- a comment naming hoverPreviewsEnabled stays
    hotkeys = { { id = "a", binding = "Hyper+1" } },
    workspaceBar = {
        enabled = true,
        hoverPreviewsEnabled = true,
        height = 24,
        xOffset = -(3840 / 6) // 2,
    },
}
return settings
"""

SHELL = """return {
    profiles = {
        default = {
            workspaceBar = { height = 32, hoverPreviewsEnabled = false },
            widgets = { island = { hoverPreview = true } },
        },
    },
}
"""


SIZES = """local settings: OmniWMSettings = {
    dwindle = {
        resizeStepPercent = 10,
        smartSplit = false,
    },
    niri = {
        containerPrimarySpanPresets = {
            0.25,
            0.5,
        },
        resizeStepPercent = 5,
        infiniteLoop = false,
    },
}
return settings
"""

SHARED_SIZES = """local settings: OmniWMSettings = {
    dwindle = {
        smartSplit = false,
    },
    niri = {
        infiniteLoop = false,
    },
    sizing = {
        presets = {
            0.25,
            0.5,
        },
        stepPercent = 5,
    },
}
return settings
"""


PRESET_KEYS = {
    "cycleWindowPrimarySpanForward": "Control+Option+Equal",
    "cycleWindowPrimarySpanBackward": "Control+Option+Minus",
    "cycleWindowSecondarySpanForward": "Control+Option+Command+Equal",
    "cycleWindowSecondarySpanBackward": "Control+Option+Command+Minus",
}


def hotkeys(*bindings, other="Control+Option+B"):
    """A settings file with the four preset entries, unassigned unless said otherwise."""
    rows = [("balanceSizes", other)]
    rows += [(command, bindings[at] if at < len(bindings) else "Unassigned") for at, command in enumerate(PRESET_KEYS)]
    entries = "".join(
        f'''        {{
            binding = "{binding}",
            id = "{command}",
        }},
'''
        for command, binding in rows
    )
    return f'''return {{
    general = {{
        hyperKeyModifiers = "Control+Option+Shift+Command",
    }},
    hotkeys = {{
{entries}    }},
}}
'''


class MigrateSettingsTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.folder = Path(temporary.name)
        self.settings = self.folder / "settings.luau"
        self.shell = self.folder / "shell" / "shell.luau"
        self.shell.parent.mkdir()
        self.settings.write_text(SETTINGS)
        self.settings.chmod(0o600)
        self.shell.write_text(SHELL)

    def migrate(self, *options):
        with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
            return migrate_settings.main([*options, str(self.folder)])

    def test_cuts_only_the_dropped_fields_and_keeps_the_old_text(self):
        self.assertEqual(self.migrate(), 0)
        self.assertEqual(
            self.settings.read_text(),
            SETTINGS.replace('        systemHyperTrigger = "None",\n', "")
            .replace("        hoverPreviewsEnabled = true,\n", "")
            .replace("height = 24", "height = 32"),
        )
        self.assertEqual(self.shell.read_text(), SHELL)
        self.assertEqual((self.folder / "settings.luau.before-migration").read_text(), SETTINGS)
        self.assertEqual(self.settings.stat().st_mode & 0o777, 0o600)

    def test_a_second_run_changes_nothing(self):
        self.migrate()
        first = self.settings.read_text()
        self.assertEqual(self.migrate(), 0)
        self.assertEqual(self.settings.read_text(), first)
        self.assertFalse((self.folder / "settings.luau.before-migration.2").exists())

    def moved(self, text):
        if self.shell.exists():
            self.shell.unlink()
        self.settings.write_text(text)
        output = io.StringIO()
        with contextlib.redirect_stdout(output), contextlib.redirect_stderr(output):
            code = migrate_settings.main(["--no-backup", str(self.folder)])
        return code, self.settings.read_text(), output.getvalue()

    def test_moves_the_sizes_into_their_own_table_with_the_text_of_each_value(self):
        code, text, output = self.moved(SIZES)

        self.assertEqual(code, 0, output)
        self.assertEqual(text, SHARED_SIZES)
        self.assertIn("moved niri.containerPrimarySpanPresets to sizing.presets", output)
        self.assertIn("kept 5 from niri.resizeStepPercent, which differs from the 10 of dwindle.resizeStepPercent", output)

    def test_moving_twice_changes_nothing(self):
        _, first, _ = self.moved(SIZES)
        _, second, output = self.moved(first)

        self.assertEqual(second, first)
        self.assertIn("Nothing to change.", output)

    def test_a_step_only_dwindle_had_moves_too_even_on_one_line(self):
        code, text, output = self.moved("return { dwindle = { smartSplit = false, resizeStepPercent = 10 } }\n")

        self.assertEqual(code, 0, output)
        self.assertEqual(text, "return { dwindle = { smartSplit = false, }, sizing = { stepPercent = 10 } }\n")

    def test_refuses_old_sizes_beside_a_sizing_table(self):
        mixed = "return { niri = { resizeStepPercent = 5 }, sizing = { stepPercent = 7 } }\n"
        code, text, output = self.moved(mixed)

        self.assertEqual(code, 1, output)
        self.assertEqual(text, mixed)

    def test_binds_the_four_preset_keys_where_the_entries_have_none(self):
        code, text, output = self.moved(hotkeys())

        self.assertEqual(code, 0, output)
        self.assertEqual(text, hotkeys(*PRESET_KEYS.values()))
        self.assertIn("bound cycleWindowPrimarySpanForward to Control+Option+Equal", output)
        _, again, output = self.moved(text)
        self.assertEqual(again, text)
        self.assertIn("Nothing to change.", output)

    def test_leaves_a_preset_command_that_has_a_key_of_its_own(self):
        code, text, output = self.moved(hotkeys("Option+J"))

        self.assertEqual(code, 0, output)
        self.assertEqual(text, hotkeys("Option+J", *list(PRESET_KEYS.values())[1:]))
        self.assertIn("cycleWindowPrimarySpanForward stays on Option+J", output)

    def test_refuses_when_another_command_has_one_of_the_chords_however_spelled(self):
        for taken in ("Control+Option+Equal", "Option+LeftControl+=", "Hyper+Equal"):
            with self.subTest(taken):
                before = hotkeys(other=taken)
                if taken.startswith("Hyper"):
                    before = before.replace("Control+Option+Shift+Command", "Control+Option")
                code, text, output = self.moved(before)

                self.assertEqual(code, 1, output)
                self.assertEqual(text, before)
                self.assertIn("is taken by balanceSizes", output)

    def test_takes_out_the_shortcut_entries_of_commands_that_are_gone(self):
        text = """return {
    hotkeys = {
        {
            binding = "Unassigned",
            id = "setWindowMark",
        },
        {
            binding = "Hyper+1",
            id = "toggleScratchpad.1",
        },
        { binding = "Hyper+M", id = "removeWindowMark" },
    },
}
"""
        migrated, said = migrate_settings.retire(text, ["setWindowMark", "removeWindowMark"])

        self.assertEqual(migrated, """return {
    hotkeys = {
        {
            binding = "Hyper+1",
            id = "toggleScratchpad.1",
        },
    },
}
""")
        self.assertEqual(said, [
            "removed the shortcut entry of setWindowMark",
            "removed the shortcut entry of removeWindowMark, which was on Hyper+M",
        ])
        self.assertEqual(migrate_settings.retire(migrated, ["setWindowMark", "removeWindowMark"]), (migrated, []))

    def test_takes_out_keyboard_modes_and_their_keys(self):
        text = """return {
    hotkeys = {
        {
            binding = "Option+H",
            id = "focus.left",
            modeKey = "H",
        },
    },
    keyboardModes = {},
}
"""
        migrated, removed = migrate_settings.migrate(text, migrate_settings.STEPS["round 2"]["settings"])
        self.assertEqual([key for key, _ in removed], ["hotkeys.modeKey", "keyboardModes"])
        self.assertNotIn("modeKey", migrated)
        self.assertNotIn("keyboardModes", migrated)
        self.assertIn('binding = "Option+H"', migrated)

    def test_takes_out_the_quake_terminal_table_and_its_shortcut(self):
        before = """return {
    hotkeys = {
        {
            binding = "Option+Grave",
            id = "toggleQuakeTerminal",
        },
        {
            binding = "Hyper+1",
            id = "toggleScratchpad.1",
        },
    },
    quakeTerminal = {
        enabled = true,
        heightPercent = 40,
    },
}
"""
        code, text, output = self.moved(before)

        self.assertEqual(code, 0, output)
        self.assertEqual(
            text,
            """return {
    hotkeys = {
        {
            binding = "Hyper+1",
            id = "toggleScratchpad.1",
        },
    },
}
""",
        )
        self.assertIn("removed quakeTerminal", output)
        self.assertIn("removed the shortcut entry of toggleQuakeTerminal, which was on Option+Grave", output)
        _, again, output = self.moved(text)
        self.assertEqual(again, text)
        self.assertIn("Nothing to change.", output)

    def test_takes_out_workspace_slide_and_swipe_settings(self):
        before = """return {
    general = {
        animationsEnabled = true,
        slideWorkspaceSwitches = true,
    },
    gestures = {
        scrollEnabled = true,
        workspaceSwipeAxis = "vertical",
        workspaceSwipeEdgeBehavior = "cycle",
        workspaceSwipeEnabled = true,
        workspaceSwipeFingerCount = 3,
        workspaceSwipeSensitivity = 1.5,
    },
}
"""
        code, text, output = self.moved(before)

        self.assertEqual(code, 0, output)
        self.assertEqual(
            text,
            """return {
    general = {
        animationsEnabled = true,
    },
    gestures = {
        scrollEnabled = true,
    },
}
""",
        )
        self.assertIn("removed general.slideWorkspaceSwitches", output)
        self.assertIn("removed gestures.workspaceSwipeEnabled", output)
        _, again, output = self.moved(text)
        self.assertEqual(again, text)
        self.assertIn("Nothing to change.", output)

    def test_takes_out_shared_edge_previews_setting(self):
        before = """return {
    niri = {
        infiniteLoop = false,
        showSharedEdgePreviews = true,
    },
}
"""
        code, text, output = self.moved(before)

        self.assertEqual(code, 0, output)
        self.assertEqual(
            text,
            """return {
    niri = {
        infiniteLoop = false,
    },
}
""",
        )
        self.assertIn("removed niri.showSharedEdgePreviews", output)
        _, again, output = self.moved(text)
        self.assertEqual(again, text)
        self.assertIn("Nothing to change.", output)

    def test_takes_out_settings_locked_by_pages(self):
        before = """return {
    dwindle = {
        singleWindowFit = "1280x720",
        smartSplit = true,
    },
    focus = {
        clickFocusWithoutScrolling = true,
        followsMouse = false,
    },
    monitorDwindleOverrides = {
        {
            id = "11111111-1111-1111-1111-111111111111",
            monitorName = "Side",
            singleWindowFit = "fill",
        },
    },
    monitorNiriOverrides = {
        {
            allowOverscroll = true,
            alwaysCenterSingleColumn = true,
            centerFocusedColumn = "always",
            defaultContainerPrimarySpan = "app",
            fitToVisibleContainerCount = false,
            id = "22222222-2222-2222-2222-222222222222",
            monitorName = "Main",
            overscrollVisibleStripPercent = 15,
            singleWindowFit = "container_primary_span",
            visibleContainerCount = 3,
        },
        {
            centerFocusedColumn = "never",
            id = "33333333-3333-3333-3333-333333333333",
            monitorName = "RemovedOnly",
        },
    },
    niri = {
        allowOverscroll = true,
        alwaysCenterSingleColumn = true,
        centerFocusedColumn = "onOverflow",
        defaultContainerPrimarySpan = 0.5,
        edgeGaps = true,
        fitToVisibleContainerCount = true,
        infiniteLoop = false,
        keepExistingWindowWidth = true,
        keepSizeOnUnstack = true,
        keepSizesOnDisplayMove = true,
        keepSizesOnSettingsChange = true,
        keepStripEndsOnScreen = true,
        overscrollVisibleStripPercent = 10,
        shrinkToFit = true,
        singleWindowFit = "fill",
        visibleContainerCount = 2,
    },
}
"""
        code, text, output = self.moved(before)

        self.assertEqual(code, 0, output)
        self.assertEqual(
            text,
            """return {
    dwindle = {
        smartSplit = true,
    },
    focus = {
        followsMouse = false,
    },
    monitorDwindleOverrides = {
        {
            id = "11111111-1111-1111-1111-111111111111",
            monitorName = "Side",
        },
    },
    monitorNiriOverrides = {
        {
            defaultContainerPrimarySpan = "app",
            id = "22222222-2222-2222-2222-222222222222",
            monitorName = "Main",
            visibleContainerCount = 3,
        },
        {
            id = "33333333-3333-3333-3333-333333333333",
            monitorName = "RemovedOnly",
        },
    },
    niri = {
        defaultContainerPrimarySpan = 0.5,
        edgeGaps = true,
        infiniteLoop = false,
        visibleContainerCount = 2,
    },
}
""",
        )
        self.assertIn("removed dwindle.singleWindowFit", output)
        self.assertIn("removed niri.keepExistingWindowWidth", output)
        self.assertIn("removed focus.clickFocusWithoutScrolling", output)
        self.assertIn("removed monitorDwindleOverrides.singleWindowFit", output)
        self.assertIn("removed monitorNiriOverrides.centerFocusedColumn", output)
        self.assertNotIn("defaultContainerPrimarySpan", output)
        self.assertIn("removed niri.shrinkToFit", output)
        _, again, output = self.moved(text)
        self.assertEqual(again, text)
        self.assertIn("Nothing to change.", output)

    def test_takes_out_edge_peek_settings(self):
        before = """return {
    monitorNiriOverrides = {
        {
            edgePeekPercent = 5,
            id = "22222222-2222-2222-2222-222222222222",
            monitorName = "Main",
            visibleContainerCount = 3,
        },
        {
            edgePeekPercent = 0,
            id = "33333333-3333-3333-3333-333333333333",
            monitorName = "PeekOnly",
        },
    },
    niri = {
        edgeGaps = true,
        edgePeekPercent = 2.5,
        infiniteLoop = false,
    },
}
"""
        code, text, output = self.moved(before)

        self.assertEqual(code, 0, output)
        self.assertEqual(
            text,
            """return {
    monitorNiriOverrides = {
        {
            id = "22222222-2222-2222-2222-222222222222",
            monitorName = "Main",
            visibleContainerCount = 3,
        },
        {
            id = "33333333-3333-3333-3333-333333333333",
            monitorName = "PeekOnly",
        },
    },
    niri = {
        edgeGaps = true,
        infiniteLoop = false,
    },
}
""",
        )
        self.assertIn("removed monitorNiriOverrides.edgePeekPercent", output)
        self.assertIn("removed niri.edgePeekPercent", output)
        _, again, output = self.moved(text)
        self.assertEqual(again, text)
        self.assertIn("Nothing to change.", output)

    def test_takes_out_mouse_warp_and_the_screen_arrangement(self):
        before = """return {
    mouseWarp = {
        constrainToArrangement = false,
        enabled = false,
        margin = 1,
    },
    niri = {
        edgeGaps = true,
    },
    routing = {
        arrangements = {
            {
                id = "22222222-2222-2222-2222-222222222222",
                monitors = { { gridColumn = 0, gridRow = 0, monitorName = "Main" } },
            },
        },
        mode = "custom",
    },
}
"""
        code, text, output = self.moved(before)

        self.assertEqual(code, 0, output)
        self.assertEqual(
            text,
            """return {
    niri = {
        edgeGaps = true,
    },
}
""",
        )
        self.assertIn("removed mouseWarp", output)
        self.assertIn("removed routing", output)
        _, again, output = self.moved(text)
        self.assertEqual(again, text)
        self.assertIn("Nothing to change.", output)

    def test_takes_out_the_leftover_gesture_settings(self):
        before = """return {
    gestures = {
        fingerCount = 3,
        overviewGestureEnabled = 1,
        overviewGestureFingerCount = 1,
        windowMoveEnabled = 1,
        windowMoveFingerCount = 1,
        windowMoveSensitivity = 1,
        windowResizeEnabled = 1,
        windowResizeFingerCount = 1,
        windowGestureSensitivity = 1,
        scrollEnabled = true,
    },
}
"""
        code, text, output = self.moved(before)

        self.assertEqual(code, 0, output)
        self.assertEqual(
            text,
            """return {
    gestures = {
        fingerCount = 3,
        scrollEnabled = true,
    },
}
""",
        )
        self.assertIn("removed gestures.windowMoveEnabled", output)
        self.assertIn("removed gestures.overviewGestureEnabled", output)
        _, again, output = self.moved(text)
        self.assertEqual(again, text)
        self.assertIn("Nothing to change.", output)

    def test_takes_out_the_full_width_and_window_level_settings(self):
        before = """return {
    workspaceBar = {
        fullWidth = false,
        fullWidthIgnoresDock = false,
        fullWidthNotchMode = "rightOfNotch",
        height = 24,
        windowLevel = "popup",
    },
    monitorBarOverrides = { { monitorName = "Side", fullWidth = true, windowLevel = "normal" } },
}
"""
        code, text, output = self.moved(before)

        self.assertEqual(code, 0, output)
        self.assertEqual(
            text,
            """return {
    workspaceBar = {
        height = 24,
    },
    monitorBarOverrides = { { monitorName = "Side", } },
}
""",
        )
        _, again, output = self.moved(text)
        self.assertEqual(again, text)
        self.assertIn("Nothing to change.", output)

    def test_without_backup_leaves_no_copy(self):
        self.assertEqual(self.migrate("--no-backup"), 0)
        self.assertEqual(list(self.folder.rglob("*.before-migration*")), [])

    def test_refuses_a_file_it_cannot_read_and_writes_nothing(self):
        for text in (
            'local bar = { hoverPreviewsEnabled = false }\nreturn { profiles = { default = { workspaceBar = bar } } }\n',
            "return { workspaceBar = { hoverPreviewsEnabled = not true } }\n",
            "return { workspaceBar = { hoverPreviewsEnabled = true }\n",
        ):
            self.shell.write_text(text)
            self.assertEqual(self.migrate(), 1, text)
            self.assertEqual(self.settings.read_text(), SETTINGS)
            self.assertEqual(self.shell.read_text(), text)

    def test_refuses_an_unfamiliar_settings_file_even_with_nothing_to_cut(self):
        self.shell.unlink()
        for text in ("", "return require(\"other\")\n", "local a = {}\nreturn b\n"):
            self.settings.write_text(text)
            self.assertEqual(self.migrate(), 1, text)

    def test_refuses_a_folder_without_settings(self):
        self.settings.unlink()
        self.assertEqual(self.migrate(), 1)

    def run_with_output(self, *options):
        output = io.StringIO()
        with contextlib.redirect_stdout(output), contextlib.redirect_stderr(output):
            code = migrate_settings.main([*options, str(self.folder)])
        return code, output.getvalue()

    def test_moves_bar_values_from_default_and_profile_layers_and_reports_unmoved(self):
        settings_before = """--!strict
local settings: OmniWMSettings = {
    -- keep this comment
    workspaceBar = {
        -- bar comment stays
        accentColor = {
            alpha = 1,
            blue = 0,
            green = 0,
            red = 1,
        },
        enabled = true,
        height = 24, -- height comment stays
    },
}
return settings
"""
        default_shell = """-- shipped defaults
return {
    workspaceBar = {
        autoHide = true,
        height = 26,
        hoverPreviewsEnabled = true,
    },
}
"""
        user_shell = """return {
    workspaceBar = {
        height = 28,
    },
    profiles = {
        default = {
            theme = "mine",
            workspaceBar = {
                barFill = { alpha = 0.5, blue = 0, green = 0, red = 0 },
                height = 30,
                revealModifier = "option",
                systemStatsButton = { enabled = true },
                textColor = { alpha = 1, blue = 0.5, green = 1, red = 1 },
            },
            widgets = {},
        },
    },
}
"""
        self.settings.write_text(settings_before)
        default_path = self.folder / "shell" / "default" / "shell.luau"
        default_path.parent.mkdir(parents=True)
        default_path.write_text(default_shell)
        self.shell.write_text(user_shell)

        code, output = self.run_with_output()

        self.assertEqual(code, 0, output)
        after = self.settings.read_text()
        parsed = migrate_settings.Table(after)
        self.assertEqual(parsed.values[("workspaceBar", "height")], "30")
        self.assertEqual(parsed.values[("workspaceBar", "autoHide")], "true")
        self.assertEqual(parsed.values[("workspaceBar", "revealModifier")], '"option"')
        self.assertEqual(
            parsed.values[("workspaceBar", "textColor")],
            "{ alpha = 1, blue = 0.5, green = 1, red = 1 }",
        )
        self.assertNotIn(("workspaceBar", "accentColor"), parsed.values)
        self.assertNotIn(("workspaceBar", "hoverPreviewsEnabled"), parsed.values)
        self.assertIn("-- keep this comment", after)
        self.assertIn("-- bar comment stays", after)
        self.assertIn("-- height comment stays", after)
        self.assertIn("workspaceBar.barFill = { alpha = 0.5, blue = 0, green = 0, red = 0 }", output)
        self.assertIn("workspaceBar.systemStatsButton = { enabled = true }", output)
        self.assertNotIn("hoverPreviewsEnabled was not moved", output)
        self.assertEqual(self.shell.read_text(), user_shell)
        self.assertEqual((self.folder / "settings.luau.before-migration").read_text(), settings_before)
        marker = self.folder / "bar-values-moved"
        self.assertTrue(marker.is_file())
        self.assertEqual(marker.read_bytes(), b"")

    def test_bar_move_runs_once_even_after_editing_settings_by_hand(self):
        self.settings.write_text("return {\n    workspaceBar = {\n        height = 24,\n    },\n}\n")
        shell_text = 'return {\n    profiles = { default = { workspaceBar = { height = 30 } } },\n}\n'
        self.shell.write_text(shell_text)

        code, output = self.run_with_output("--no-backup")
        self.assertEqual(code, 0, output)
        self.assertIn("height = 30", self.settings.read_text())
        self.assertEqual(self.shell.read_text(), shell_text)
        self.assertTrue((self.folder / "bar-values-moved").is_file())

        edited = self.settings.read_text().replace("height = 30", "height = 40")
        self.settings.write_text(edited)

        code, output = self.run_with_output("--no-backup")
        self.assertEqual(code, 0, output)
        self.assertEqual(self.settings.read_text(), edited)
        self.assertIn("Nothing to change.", output)

    def test_bar_move_writes_marker_even_when_nothing_differed(self):
        settings_text = "return {\n    workspaceBar = {\n        height = 30,\n    },\n}\n"
        shell_text = "return {\n    profiles = { default = { workspaceBar = { height = 30 } } },\n}\n"
        self.settings.write_text(settings_text)
        self.shell.write_text(shell_text)

        code, output = self.run_with_output("--no-backup")
        self.assertEqual(code, 0, output)
        self.assertEqual(self.settings.read_text(), settings_text)
        self.assertIn("Nothing to change.", output)
        self.assertTrue((self.folder / "bar-values-moved").is_file())

    def test_no_shell_folder_leaves_settings_unchanged_and_writes_no_marker(self):
        self.shell.unlink()
        self.shell.parent.rmdir()
        settings_text = "return {\n    workspaceBar = {\n        height = 24,\n    },\n}\n"
        self.settings.write_text(settings_text)

        code, output = self.run_with_output("--no-backup")
        self.assertEqual(code, 0, output)
        self.assertEqual(self.settings.read_text(), settings_text)
        self.assertIn("Nothing to change.", output)
        self.assertFalse((self.folder / "bar-values-moved").exists())

    def test_bar_move_refusals_write_nothing_and_no_marker(self):
        base_settings = "return {\n    workspaceBar = {\n        height = 24,\n    },\n}\n"
        base_shell = "return {\n    profiles = { default = { workspaceBar = { height = 30 } } },\n}\n"
        cases = [
            (
                "shell not plain data",
                base_settings,
                'local bar = { height = 30 }\nreturn { profiles = { default = { workspaceBar = bar } } }\n',
                None,
            ),
            (
                "default shell not plain data",
                base_settings,
                base_shell,
                'return require("defaults")\n',
            ),
            (
                "non-default profile",
                base_settings,
                'return {\n    profile = "work",\n    profiles = { work = { workspaceBar = { height = 30 } } },\n}\n',
                None,
            ),
            (
                "top-level monitorBarOverrides",
                base_settings,
                "return {\n    monitorBarOverrides = { Main = { height = 30 } },\n    profiles = { default = { workspaceBar = { height = 30 } } },\n}\n",
                None,
            ),
            (
                "profile monitorBarOverrides",
                base_settings,
                "return {\n    profiles = { default = { monitorBarOverrides = {}, workspaceBar = { height = 30 } } },\n}\n",
                None,
            ),
            (
                "settings without workspaceBar",
                "return {\n    general = { enabled = true },\n}\n",
                base_shell,
                None,
            ),
        ]
        default_path = self.folder / "shell" / "default" / "shell.luau"
        for label, settings_text, shell_text, default_text in cases:
            with self.subTest(label):
                self.settings.write_text(settings_text)
                self.shell.write_text(shell_text)
                if default_text is not None:
                    default_path.parent.mkdir(parents=True, exist_ok=True)
                    default_path.write_text(default_text)
                elif default_path.exists():
                    default_path.unlink()

                code, output = self.run_with_output()
                self.assertEqual(code, 1, output)
                self.assertEqual(self.settings.read_text(), settings_text)
                self.assertEqual(self.shell.read_text(), shell_text)
                self.assertFalse((self.folder / "bar-values-moved").exists())
                self.assertEqual(list(self.folder.rglob("*.before-migration*")), [])

    def test_a_theme_that_sets_bar_values_is_left_to_a_person(self):
        settings = "return {\n    workspaceBar = { height = 24 },\n}\n"
        self.settings.write_text(settings)
        self.shell.write_text('return { profiles = { default = { theme = "mine" } } }\n')
        theme = self.folder / "shell" / "themes" / "mine.luau"
        theme.parent.mkdir(parents=True, exist_ok=True)
        theme.write_text("return { workspaceBar = { height = 40 } }\n")

        code, output = self.run_with_output()

        self.assertEqual(code, 1, output)
        self.assertEqual(self.settings.read_text(), settings)
        self.assertFalse((self.folder / "bar-values-moved").exists())

    def test_moves_bar_fill_background_colour_and_second_run_is_unchanged(self):
        self.settings.write_text("return {\n    workspaceBar = {\n        height = 24,\n    },\n}\n")
        self.shell.write_text(
            'return {\n    profiles = { default = { theme = "slate", workspaceBar = { barFill = "background" } } },\n}\n'
        )
        theme = self.folder / "shell" / "default" / "themes" / "slate.luau"
        theme.parent.mkdir(parents=True, exist_ok=True)
        theme.write_text(
            'return { light = { background = "#ffffff" }, dark = { background = "#336699" } }\n'
        )

        code, output = self.run_with_output("--no-backup")

        self.assertEqual(code, 0, output)
        after = self.settings.read_text()
        parsed = migrate_settings.Table(after)
        self.assertEqual(
            parsed.values[("workspaceBar", "backgroundColor")],
            "{ alpha = 1, blue = 0.6, green = 0.4, red = 0.2 }",
        )
        self.assertNotIn("barFill", output)

        code, output = self.run_with_output("--no-backup")
        self.assertEqual(code, 0, output)
        self.assertEqual(self.settings.read_text(), after)
        self.assertIn("Nothing to change.", output)

    def test_moves_bar_fill_background_colour_with_alpha_suffix(self):
        self.settings.write_text("return {\n    workspaceBar = {\n        height = 24,\n    },\n}\n")
        self.shell.write_text(
            'return {\n    profiles = { default = { theme = "slate", workspaceBar = { barFill = "background/0.8" } } },\n}\n'
        )
        theme = self.folder / "shell" / "themes" / "slate.luau"
        theme.parent.mkdir(parents=True, exist_ok=True)
        theme.write_text(
            'return { light = { background = "#ffffff" }, dark = { background = "#336699" } }\n'
        )

        code, output = self.run_with_output("--no-backup")

        self.assertEqual(code, 0, output)
        parsed = migrate_settings.Table(self.settings.read_text())
        self.assertEqual(
            parsed.values[("workspaceBar", "backgroundColor")],
            "{ alpha = 0.8, blue = 0.6, green = 0.4, red = 0.2 }",
        )
        self.assertNotIn("barFill", output)

    def test_bar_fill_user_theme_wins_over_default_theme(self):
        self.settings.write_text("return {\n    workspaceBar = {\n        height = 24,\n    },\n}\n")
        self.shell.write_text(
            'return {\n    profiles = { default = { theme = "slate", workspaceBar = { barFill = "background" } } },\n}\n'
        )
        default_theme = self.folder / "shell" / "default" / "themes" / "slate.luau"
        default_theme.parent.mkdir(parents=True, exist_ok=True)
        default_theme.write_text(
            'return { light = { background = "#ffffff" }, dark = { background = "#0000ff" } }\n'
        )
        user_theme = self.folder / "shell" / "themes" / "slate.luau"
        user_theme.parent.mkdir(parents=True, exist_ok=True)
        user_theme.write_text(
            'return { light = { background = "#ffffff" }, dark = { background = "#ff0000" } }\n'
        )

        code, output = self.run_with_output("--no-backup")

        self.assertEqual(code, 0, output)
        parsed = migrate_settings.Table(self.settings.read_text())
        self.assertEqual(
            parsed.values[("workspaceBar", "backgroundColor")],
            "{ alpha = 1, blue = 0, green = 0, red = 1 }",
        )
        self.assertNotIn("barFill", output)

    def test_bar_fill_other_role_is_reported_as_not_moved(self):
        settings = "return {\n    workspaceBar = {\n        height = 24,\n    },\n}\n"
        self.settings.write_text(settings)
        self.shell.write_text(
            'return {\n    profiles = { default = { theme = "slate", workspaceBar = { barFill = "surface" } } },\n}\n'
        )
        theme = self.folder / "shell" / "themes" / "slate.luau"
        theme.parent.mkdir(parents=True, exist_ok=True)
        theme.write_text(
            'return { light = { background = "#ffffff" }, dark = { background = "#336699", surface = "#112233" } }\n'
        )

        code, output = self.run_with_output("--no-backup")

        self.assertEqual(code, 0, output)
        self.assertEqual(self.settings.read_text(), settings)
        self.assertIn('workspaceBar.barFill = "surface" was not moved', output)

    def test_bar_fill_missing_theme_or_non_plain_theme_is_reported_as_not_moved(self):
        settings = "return {\n    workspaceBar = {\n        height = 24,\n    },\n}\n"
        marker = self.folder / "bar-values-moved"
        theme_path = self.folder / "shell" / "themes" / "broken.luau"
        cases = [
            (
                "missing theme",
                'return {\n    profiles = { default = { theme = "missing", workspaceBar = { barFill = "background" } } },\n}\n',
                None,
            ),
            (
                "native theme",
                'return {\n    profiles = { default = { theme = "native", workspaceBar = { barFill = "background" } } },\n}\n',
                None,
            ),
            (
                "theme not plain data",
                'return {\n    profiles = { default = { theme = "broken", workspaceBar = { barFill = "background" } } },\n}\n',
                'return require("palette")\n',
            ),
        ]
        for label, shell_text, theme_text in cases:
            with self.subTest(label):
                if marker.exists():
                    marker.unlink()
                if theme_path.exists():
                    theme_path.unlink()
                self.settings.write_text(settings)
                self.shell.write_text(shell_text)
                if theme_text is not None:
                    theme_path.parent.mkdir(parents=True, exist_ok=True)
                    theme_path.write_text(theme_text)

                code, output = self.run_with_output("--no-backup")

                self.assertEqual(code, 0, output)
                self.assertEqual(self.settings.read_text(), settings)
                self.assertIn('workspaceBar.barFill = "background" was not moved', output)

    def test_only_a_chosen_text_colour_is_carried(self):
        white = "{ alpha = 1, blue = 1, green = 1, red = 1 }"
        black = "{ alpha = 1, blue = 0, green = 0, red = 0 }"
        cases = [
            ("#262627", white, False),
            ("#262627", black, True),
            ("#F0F0EA", black, False),
            ("#F0F0EA", white, True),
            (None, white, False),
        ]
        theme = self.folder / "shell" / "themes" / "mine.luau"
        theme.parent.mkdir(parents=True, exist_ok=True)
        for background, text, carried in cases:
            with self.subTest(background=background, text=text):
                (self.folder / "bar-values-moved").unlink(missing_ok=True)
                self.settings.write_text("return {\n    workspaceBar = { height = 24 },\n}\n")
                fill = 'barFill = "background", ' if background else ""
                self.shell.write_text(
                    'return { profiles = { default = { theme = "mine", workspaceBar = { '
                    + fill + "textColor = " + text + " } } } }\n"
                )
                theme.write_text(f'return {{ dark = {{ background = "{background}" }} }}\n' if background else "return {}\n")

                code, output = self.run_with_output()

                self.assertEqual(code, 0, output)
                parsed = migrate_settings.Table(self.settings.read_text())
                self.assertEqual(("workspaceBar", "textColor") in parsed.values, carried, output)


if __name__ == "__main__":
    unittest.main()
