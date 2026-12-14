import plistlib
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path


class LaunchAgentTests(unittest.TestCase):
    @unittest.skipUnless(sys.platform == "darwin", "Requires macOS plutil")
    def test_only_mac_app_embeds_agent_in_both_distribution_modes(self) -> None:
        source = Path(__file__).resolve().parent
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            scripts = root / "scripts"
            scripts.mkdir()
            generator = Path(shutil.copy(source / "create-xcode-project.py", scripts))
            for mode in ("--app-store", "--developer-id"):
                subprocess.run([sys.executable, generator, mode], check=True)
                project = root / "Plinth.xcodeproj/project.pbxproj"
                objects = plistlib.loads(project.read_bytes())["objects"]
                targets = [obj for obj in objects.values() if obj["isa"] == "PBXNativeTarget"]
                embedded = [
                    (target["name"], objects[key])
                    for target in targets
                    for key in target["buildPhases"]
                    if objects[key].get("dstPath") == "Contents/Library/LaunchAgents"
                ]
                self.assertEqual([name for name, _ in embedded], ["PlinthApp"])
                phase = embedded[0][1]
                self.assertEqual(str(phase["dstSubfolderSpec"]), "1")
                build_file = objects[phase["files"][0]]
                path = source.parent / objects[build_file["fileRef"]]["path"]
                agent = plistlib.loads(path.read_bytes())
                self.assertEqual(path.stem, agent["Label"])
                self.assertEqual(agent["BundleProgram"], "Contents/MacOS/Plinth")
                self.assertTrue(agent["RunAtLoad"])
                self.assertEqual(agent["KeepAlive"], {"SuccessfulExit": False})
