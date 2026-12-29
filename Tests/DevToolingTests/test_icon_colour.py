from pathlib import Path
import re
import unittest


ROOT = Path(__file__).resolve().parents[2]


class IconColourTests(unittest.TestCase):
    def found(self, path, pattern):
        match = re.search(pattern, path.read_text(encoding="utf-8"))
        self.assertIsNotNone(match, path.name)
        return match.group(1)

    def constant(self, name, pattern):
        return self.found(ROOT / "Scripts/generate-icons.swift", rf'let {name}(?:: CGFloat)? = {pattern}')

    def test_the_app_draws_with_the_colours_of_the_icons(self):
        mark = ROOT / "Sources/OmniWM/UI/Brand/OmniWMBrandMark.swift"
        page = self.constant("pageHex", r'"#([0-9A-F]{6})"')
        tile = self.constant("tileHex", r'"#([0-9A-F]{6})"')
        strength = self.constant("neighbourStrength", r"([0-9.]+)")

        self.assertEqual(self.found(mark, r"pageRGB: UInt32 = 0x([0-9A-F]{6})"), page, "run make icons")
        self.assertEqual(self.found(mark, r"tileRGB: UInt32 = 0x([0-9A-F]{6})"), tile)
        self.assertEqual(self.found(mark, r"neighbourStrength: CGFloat = ([0-9.]+)"), strength)


if __name__ == "__main__":
    unittest.main()
