import json
import re
import unittest
from pathlib import Path

CATALOG = Path(__file__).resolve().parent.parent / "OfflineTranslatorPOC/Localizable.xcstrings"

class LocalizationCatalogTests(unittest.TestCase):
    def test_every_interface_locale_has_complete_safe_messages(self):
        catalog = json.loads(CATALOG.read_text())
        expected = {"en", "zh-Hans", "zh-Hant", "ja", "ko", "fr", "de", "es", "pt", "tr", "ru", "ar", "th", "it", "vi", "ms", "id", "fil", "hi", "pl", "cs", "nl", "km", "my", "fa", "gu", "ur", "te", "mr", "he", "bn", "ta", "uk"}
        self.assertEqual(len(expected), 33)
        self.assertEqual(catalog["sourceLanguage"], "zh-Hans")
        for key, entry in catalog["strings"].items():
            with self.subTest(message=key):
                self.assertEqual(set(entry["localizations"]), expected, "Each selected UI language must translate every message")
                formats = sorted(re.findall(r"%(?:\.\d+)?(?:ld|@|f)", key))
                for code, localization in entry["localizations"].items():
                    value = localization["stringUnit"]["value"]
                    self.assertTrue(value.strip(), f"{code}: a visible UI label cannot be empty")
                    self.assertEqual(sorted(re.findall(r"%(?:\.\d+)?(?:ld|@|f)", value)), formats, f"{code}: retain format placeholders so errors/counts remain safe")
                    self.assertNotIn("%", re.sub(r"%(?:\.\d+)?(?:ld|@|f)", "", value), f"{code}: unexpected format specifiers must not reach printf")
                    if key.startswith("1. "):
                        self.assertEqual(value.count("\n"), 2, f"{code}: permission steps must remain readable")
                    if "python3 scripts/hymt-runtime.py start" in key:
                        self.assertIn("python3 scripts/hymt-runtime.py start", value, "Do not translate the executable command")

if __name__ == "__main__":
    unittest.main()
