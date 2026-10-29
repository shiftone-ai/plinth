#!/usr/bin/env python3
"""Verify five real exhibition kinds on an isolated, installed Simulator test app."""

import argparse
import base64
import hashlib
import json
import plistlib
import secrets
import struct
import subprocess
import threading
import urllib.parse
import uuid
import zlib
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import Any, cast

ROOT = Path(__file__).resolve().parent.parent


def png_chunk(kind: bytes, body: bytes) -> bytes:
    return struct.pack("!I", len(body)) + kind + body + struct.pack("!I", zlib.crc32(kind + body))


def fixture_image() -> bytes:
    return (
        b"\x89PNG\r\n\x1a\n"
        + png_chunk(b"IHDR", struct.pack("!IIBBBBB", 4, 2, 8, 2, 0, 0, 0))
        + png_chunk(b"IDAT", zlib.compress((b"\0" + bytes([220, 20, 20]) * 4) * 2))
        + png_chunk(b"IEND", b"")
    )


class SequenceServer(ThreadingHTTPServer):
    def __init__(self) -> None:
        self.paths: list[str] = []
        self.changed = threading.Condition()
        fixtures = ROOT / "Tests/KioskNativeTests/Fixtures"
        self.resources = {
            "/picture.png": ("image/png", fixture_image()),
            "/web": (
                "text/html",
                b'<!doctype html><meta name="viewport" content="width=device-width,initial-scale=1"><h1>Sequence Web</h1>',
            ),
            "/video.mp4": ("video/mp4", (fixtures / "video.mp4").read_bytes()),
            "/hls/index.m3u8": (
                "application/vnd.apple.mpegurl",
                (fixtures / "hls/index.m3u8").read_bytes(),
            ),
            "/hls/segment-00.ts": (
                "video/mp2t",
                (fixtures / "hls/segment-00.ts").read_bytes(),
            ),
        }
        super().__init__(("127.0.0.1", 0), SequenceRequest)


class SequenceRequest(BaseHTTPRequestHandler):
    def do_GET(self) -> None:
        server = cast(SequenceServer, self.server)
        parsed = urllib.parse.urlparse(self.path)
        if parsed.path == "/__wait":
            expected = urllib.parse.parse_qs(parsed.query).get("path", [""])[0]
            with server.changed:
                found = server.changed.wait_for(lambda: expected in server.paths, timeout=25)
            self.respond(200 if found else 408, "text/plain", b"observed")
            return
        with server.changed:
            server.paths.append(parsed.path)
            server.changed.notify_all()
        if resource := server.resources.get(parsed.path):
            self.respond(200, *resource)
        else:
            self.respond(404, "text/plain", b"not found")

    def respond(self, code: int, mime: str, body: bytes) -> None:
        self.send_response(code)
        self.send_header("Content-Type", mime)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Connection", "close")
        self.end_headers()
        try:
            self.wfile.write(body)
        except (BrokenPipeError, ConnectionResetError):
            pass

    def log_message(self, format: str, *args: object) -> None:
        pass


def profile(origin: str, external: bool, rotation: int) -> dict[str, Any]:
    contents = [
        ("web", origin + "/web", {"kind": "after", "seconds": 5}),
        ("image", origin + "/picture.png", {"kind": "after", "seconds": 5}),
        ("video", origin + "/video.mp4", {"kind": "videoEnd"}),
        ("hls", origin + "/hls/index.m3u8", {"kind": "after", "seconds": 6}),
        ("html", "<h1>Sequence HTML</h1>", {"kind": "after", "seconds": 60}),
    ]
    return {
        "schemaVersion": 2,
        "revision": 1,
        "items": [
            {"id": str(uuid.uuid4()), "kind": kind, "content": content, "advance": advance}
            for kind, content, advance in contents
        ],
        "navigation": {"mode": "allowlist", "rules": [], "allowsHTTP": True},
        "interaction": {"allowsScroll": False, "allowsDrag": False},
        "idleTimeout": 120,
        "resetMode": "newVisitorSession",
        "recovery": {"delay": 2, "maximumAttempts": 3},
        "webAdministrationEnabled": False,
        "externalInputMode": "legacy",
        "exhibitionDestination": "externalDisplay" if external else "device",
        "externalDisplayRotation": rotation,
    }


def credential_fixture() -> bytes:
    salt = secrets.token_bytes(32)
    digest = hashlib.pbkdf2_hmac("sha256", b"plinth-sequence-passcode", salt, 600_000, dklen=32)
    return json.dumps(
        {
            "version": 1,
            "rounds": 600_000,
            "salt": base64.b64encode(salt).decode(),
            "digest": base64.b64encode(digest).decode(),
        }
    ).encode()


def run(device: str, generated: Path, output: Path, external: bool, rotation: int) -> int:
    configuration = plistlib.loads(generated.read_bytes())
    target = configuration["KioskMobileUITests"]
    app = Path(target["UITargetAppPath"].replace("__TESTROOT__", str(generated.parent)))
    bundle = plistlib.loads((app / "Info.plist").read_bytes())["CFBundleIdentifier"]
    if not bundle.startswith("ai.shiftone.plinth.tests."):
        raise SystemExit("Build and install an isolated ai.shiftone.plinth.tests.* app first")
    container = Path(
        subprocess.check_output(
            ["xcrun", "simctl", "get_app_container", device, bundle, "data"], text=True
        ).strip()
    )
    service = "ai.shiftone.plinth.tests.media." + str(uuid.uuid4())
    key = "plinth-test-credential-" + service
    owned = generated.parent / ("sequence-media-" + str(uuid.uuid4()) + ".xctestrun")
    server = SequenceServer()
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    credential_created = False
    try:
        origin = "http://127.0.0.1:" + str(server.server_port)
        file = container / "Library/Application Support" / service / "profile.json"
        file.parent.mkdir(parents=True, exist_ok=False)
        file.write_text(json.dumps(profile(origin, external, rotation)))
        subprocess.run(
            [
                "xcrun",
                "simctl",
                "spawn",
                device,
                "defaults",
                "write",
                bundle,
                key,
                "-data",
                credential_fixture().hex(),
            ],
            check=True,
        )
        credential_created = True
        target["EnvironmentVariables"].update(
            PLINTH_MEDIA_SERVICE=service,
            PLINTH_MEDIA_ORIGIN=origin,
            PLINTH_MEDIA_EXTERNAL="1" if external else "0",
        )
        with owned.open("xb") as destination:
            plistlib.dump(configuration, destination)
        with (output / "xcodebuild.log").open("w") as log:
            result = subprocess.run(
                [
                    "xcodebuild",
                    "-quiet",
                    "test-without-building",
                    "-xctestrun",
                    str(owned),
                    "-destination",
                    "platform=iOS Simulator,id=" + device,
                    "-only-testing:KioskMobileUITests/MobileWorkflowUITests/testSeededMediaSequenceDisplaysOnSelectedScreen",
                    "-parallel-testing-enabled",
                    "NO",
                    "-collect-test-diagnostics",
                    "never",
                    "-test-timeouts-enabled",
                    "YES",
                    "-default-test-execution-time-allowance",
                    "120",
                    "-maximum-test-execution-time-allowance",
                    "180",
                    "-resultBundlePath",
                    str(output / "sequence.xcresult"),
                ],
                cwd=ROOT,
                stdout=log,
                stderr=subprocess.STDOUT,
                check=False,
            )
        return result.returncode
    finally:
        server.shutdown()
        thread.join()
        server.server_close()
        (output / "requests.json").write_text(json.dumps(server.paths, indent=2))
        if owned.exists():
            owned.unlink()
        if credential_created:
            subprocess.run(
                ["xcrun", "simctl", "spawn", device, "defaults", "delete", bundle, key],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                check=True,
            )


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("device", help="UDID of a dedicated, booted Simulator")
    parser.add_argument(
        "--xctestrun", type=Path, required=True, help="Existing build-for-testing configuration"
    )
    parser.add_argument(
        "--external",
        action="store_true",
        help="Use the already connected external Simulator display",
    )
    parser.add_argument("--rotation", type=int, choices=[0, 90, 180, 270], default=0)
    parser.add_argument(
        "--output-path", type=Path, help="New directory for logs, screenshots and xcresult"
    )
    options = parser.parse_args()
    if options.rotation and not options.external:
        parser.error("--rotation requires --external")
    output = (options.output_path or ROOT / ".build/sequence-tests" / str(uuid.uuid4())).resolve()
    output.mkdir(parents=True, exist_ok=False)
    result = run(
        options.device, options.xctestrun.resolve(), output, options.external, options.rotation
    )
    print("Sequence test " + ("passed" if result == 0 else "failed") + ": " + str(output))
    raise SystemExit(result)


if __name__ == "__main__":
    main()
