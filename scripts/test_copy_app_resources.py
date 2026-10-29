"""Run the app resource copier against a package with app and test bundles."""

import json
import plistlib
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parent / "copy-app-resources.py"


class CopyAppResourcesTests(unittest.TestCase):
    @unittest.skipUnless(shutil.which("xcrun"), "Requires the Apple catalog compiler")
    def test_uncompiled_catalog_becomes_localized_app_strings(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            products, resources = root / "products", root / "app-resources"
            bundle = products / "Plinth_TextAssets.bundle"
            bundle.mkdir(parents=True)
            (bundle / "Localizable.xcstrings").write_text(
                json.dumps(
                    {
                        "sourceLanguage": "en",
                        "version": "1.0",
                        "strings": {
                            "Reset Exhibition": {
                                "localizations": {
                                    "ja": {
                                        "stringUnit": {
                                            "state": "translated",
                                            "value": "展示をリセット",
                                        }
                                    }
                                }
                            }
                        },
                    }
                )
            )
            manifest = {
                "name": "Plinth",
                "targets": [
                    {"name": "Plinth", "dependencies": [{"byName": ["TextAssets", None]}]},
                    {"name": "TextAssets", "resources": [{"path": "Localizable.xcstrings"}]},
                ],
            }
            result = subprocess.run(
                [sys.executable, str(SCRIPT), str(products), str(resources)],
                input=json.dumps(manifest),
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            copied = resources / bundle.name
            with (copied / "ja.lproj/Localizable.strings").open("rb") as stream:
                self.assertEqual(plistlib.load(stream)["Reset Exhibition"], "展示をリセット")
            self.assertFalse((copied / "Localizable.xcstrings").exists())
            self.assertTrue((bundle / "Localizable.xcstrings").exists())

    def test_app_receives_all_dependency_bundles_and_no_test_bundle(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            products, resources = root / "products", root / "app-resources"
            products.mkdir()
            resources.mkdir()
            for name in ("Plinth_TextAssets", "Plinth_Images", "Plinth_KioskNativeTests"):
                (products / f"{name}.bundle").mkdir()
                (products / f"{name}.bundle" / "item").write_text(name)
            (resources / "Plinth_KioskNativeTests.bundle").mkdir()
            manifest = {
                "name": "Plinth",
                "targets": [
                    {"name": "Plinth", "dependencies": [{"byName": ["Feature", None]}]},
                    {
                        "name": "Feature",
                        "dependencies": [
                            {"byName": ["TextAssets", None]},
                            {"byName": ["Images", None]},
                        ],
                    },
                    {"name": "TextAssets", "resources": [{"path": "Text.xcstrings"}]},
                    {"name": "Images", "resources": [{"path": "Image.png"}]},
                    {"name": "KioskNativeTests", "resources": [{"path": "fixture.mp4"}]},
                ],
            }
            result = subprocess.run(
                [sys.executable, str(SCRIPT), str(products), str(resources)],
                input=json.dumps(manifest),
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            self.assertEqual(
                {path.name for path in resources.iterdir()},
                {"Plinth_TextAssets.bundle", "Plinth_Images.bundle"},
            )
            self.assertEqual(
                (resources / "Plinth_Images.bundle" / "item").read_text(), "Plinth_Images"
            )


if __name__ == "__main__":
    unittest.main()
