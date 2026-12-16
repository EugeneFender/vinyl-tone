"""Run with a booted iOS simulator, Xcode and ffmpeg. Only synthetic loopback audio."""
import http.server
import os
from pathlib import Path
import platform
import re
import subprocess
import threading
import time
import plistlib
import tempfile

ROOT = Path(__file__).resolve().parents[1]
BUNDLE = "app.vinyltone.tests.networkdsp"
DEVICE = os.environ.get("SIMULATOR_UDID", "booted")
FORMATS = {"aac": ("aac", "audio/aac"), "m4a": ("aac", "audio/mp4"), "mp3": ("libmp3lame", "audio/mpeg"), "flac": ("flac", "audio/flac")}


def run(*args):
    subprocess.run(args, cwd=ROOT, check=True)


class AudioServer(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        ext = self.path.rsplit(".", 1)[-1]
        if ext not in FORMATS or self.path != "/tone." + ext:
            return self.send_error(404)
        data = self.server.tracks[ext]
        size = len(data)
        start, end = 0, size - 1
        request = self.headers.get("Range")
        if request:
            match = re.fullmatch(r"bytes=(\d+)-(\d*)", request)
            if not match:
                return self.send_error(416)
            start, end = int(match[1]), min(int(match[2] or end), end)
            if start > end:
                return self.send_error(416)
        self.send_response(206 if request else 200)
        self.send_header("Content-Type", FORMATS[ext][1])
        self.send_header("Accept-Ranges", "bytes")
        self.send_header("Content-Length", str(end - start + 1))
        if request:
            self.send_header("Content-Range", f"bytes {start}-{end}/{size}")
        self.end_headers()
        try:
            self.wfile.write(data[start:end + 1])
        except (ConnectionResetError, BrokenPipeError):
            pass


def main(out):
    app = out / "NetworkDSP.app"
    app.mkdir()
    (app / "Info.plist").write_bytes(plistlib.dumps(dict(
        CFBundleIdentifier=BUNDLE, CFBundleExecutable="NetworkDSP", CFBundleVersion="1",
        CFBundlePackageType="APPL", UILaunchScreen={}, NSAppTransportSecurity={"NSAllowsLocalNetworking": True})))
    sdk = ("xcrun", "--sdk", "iphonesimulator")
    target = ("-target", f"{platform.machine()}-apple-ios17.0-simulator")
    objects = []
    for name in ("VinylDSP", "TubeStage"):
        obj = out / (name + ".o")
        run(*sdk, "clang", *target, "-O2", "-c", f"Sources/{name}.c", "-o", obj)
        objects.append(obj)
    run(*sdk, "swiftc", *target, "-parse-as-library", "-import-objc-header", "Sources/VinylDSP.h",
        "Tests/NetworkDSP.swift", *objects, "-o", app / "NetworkDSP")
    with http.server.ThreadingHTTPServer(("127.0.0.1", 0), AudioServer) as server:
        server.tracks = {}
        for ext, (codec, _) in FORMATS.items():
            path = out / ("tone." + ext)
            run("ffmpeg", "-loglevel", "error", "-f", "lavfi", "-i",
                "sine=frequency=997:sample_rate=48000:duration=60", "-ac", "2", "-c:a", codec,
                *(["-movflags", "+faststart"] if ext == "m4a" else []), path)
            server.tracks[ext] = path.read_bytes()
        threading.Thread(target=server.serve_forever, daemon=True).start()
        sim = ("xcrun", "simctl")
        run(*sim, "install", DEVICE, app)
        try:
            container = subprocess.check_output((*sim, "get_app_container", DEVICE, BUNDLE, "data"), text=True).strip()
            marker = Path(container) / "Documents" / "results"
            marker.unlink(missing_ok=True)
            run(*sim, "launch", DEVICE, BUNDLE, str(server.server_port), *FORMATS)
            for _ in range(60):
                time.sleep(1)
                if marker.exists() and len(marker.read_text().splitlines()) == len(FORMATS):
                    break
            result = marker.read_text() if marker.exists() else "timeout"
            print(result)
            if result.count(" passed ") != len(FORMATS):
                raise SystemExit(1)
        finally:
            run(*sim, "uninstall", DEVICE, BUNDLE)
            server.shutdown()


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as folder:
        main(Path(folder))
