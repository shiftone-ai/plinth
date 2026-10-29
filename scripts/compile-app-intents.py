#!/usr/bin/env python3
"""Compile the SwiftPM app's App Intents metadata and localized action strings."""

import argparse
import json
import plistlib
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def output(*command: str) -> str:
    return subprocess.check_output(command, text=True).strip()


def compile_intents(products: Path, app: Path) -> None:
    with (app / "Contents/Info.plist").open("rb") as stream:
        info = plistlib.load(stream)
    binary = app / "Contents/MacOS" / info["CFBundleExecutable"]
    resources = app / "Contents/Resources"
    work = products / "Plinth-app-intents"
    work.mkdir(parents=True, exist_ok=True)
    sources = sorted((ROOT / "Sources/Plinth").glob("*.swift"))
    source_list = work / "sources.txt"
    source_list.write_text("".join(f"{source}\n" for source in sources))
    protocols = work / "protocols.json"
    protocols.write_text(json.dumps(["AppIntent"]))
    constants = work / "Plinth.swiftconstvalues"
    constants_list = work / "constants.txt"
    constants_list.write_text(f"{constants}\n")
    architecture = output("xcrun", "lipo", "-archs", str(binary)).split()[0]
    target = f"{architecture}-apple-macos{info['LSMinimumSystemVersion']}"
    sdk = output("xcrun", "--sdk", "macosx", "--show-sdk-path")
    compiler = Path(output("xcrun", "--find", "swiftc"))
    # SwiftPM does not extract App Intent constants. Compile the same sources to
    # a disposable object; the shipped executable is still the SwiftPM product.
    subprocess.run(
        [
            str(compiler),
            "-c",
            "-whole-module-optimization",
            "-module-name",
            "Plinth",
            "-swift-version",
            "6",
            "-default-isolation",
            "MainActor",
            "-warnings-as-errors",
            "-sdk",
            sdk,
            "-target",
            target,
            "-I",
            str(products),
            "-I",
            str(products / "Modules"),
            "-emit-const-values",
            "-const-gather-protocols-list",
            str(protocols),
            "-emit-const-values-path",
            str(constants),
            "-o",
            str(work / "Plinth.o"),
            *map(str, sources),
        ],
        check=True,
    )
    subprocess.run(
        [
            "xcrun",
            "appintentsmetadataprocessor",
            "--toolchain-dir",
            str(compiler.parent.parent.parent),
            "--module-name",
            "Plinth",
            "--sdk-root",
            sdk,
            "--xcode-version",
            output("xcodebuild", "-version").split("Build version ")[1],
            "--platform-family",
            "macOS",
            "--deployment-target",
            info["LSMinimumSystemVersion"],
            "--bundle-identifier",
            info["CFBundleIdentifier"],
            "--output",
            str(resources),
            "--target-triple",
            target,
            "--binary-file",
            str(binary),
            "--source-file-list",
            str(source_list),
            "--swift-const-vals-list",
            str(constants_list),
            "--compile-time-extraction",
            "--deployment-aware-processing",
            "--no-app-shortcuts-localization",
        ],
        check=True,
    )
    subprocess.run(
        [
            "xcrun",
            "xcstringstool",
            "compile",
            str(ROOT / "Resources/AppIntents.xcstrings"),
            "--output-directory",
            str(resources),
        ],
        check=True,
    )


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("products", type=Path, help="SwiftPM products directory")
    parser.add_argument("app", type=Path, help="Assembled app, before code signing")
    arguments = parser.parse_args()
    compile_intents(arguments.products.resolve(), arguments.app.resolve())


if __name__ == "__main__":
    main()
