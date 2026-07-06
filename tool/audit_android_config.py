#!/usr/bin/env python3
"""Lightweight local audit for Android Firebase/update configuration."""

from __future__ import annotations

import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
APP_BUILD = ROOT / "android" / "app" / "build.gradle.kts"
GOOGLE_SERVICES = ROOT / "android" / "app" / "google-services.json"
PUBSPEC = ROOT / "pubspec.yaml"


def read(path: Path) -> str:
    return path.read_text(encoding="utf-8")


def require(condition: bool, message: str) -> None:
    if not condition:
        raise SystemExit(f"FAIL: {message}")


def main() -> None:
    build = read(APP_BUILD)
    pubspec = read(PUBSPEC)
    google = json.loads(read(GOOGLE_SERVICES))

    app_id_match = re.search(r'applicationId\s*=\s*"([^"]+)"', build)
    require(app_id_match is not None, "applicationId missing from android/app/build.gradle.kts")
    application_id = app_id_match.group(1)

    clients = google.get("client", [])
    require(clients, "google-services.json has no Firebase client entries")
    package_names = {
        client.get("client_info", {})
        .get("android_client_info", {})
        .get("package_name")
        for client in clients
    }
    require(
        application_id in package_names,
        f"applicationId {application_id} does not match google-services.json packages {package_names}",
    )

    version_match = re.search(r"^version:\s*([^+\s]+)\+(\d+)\s*$", pubspec, re.MULTILINE)
    require(version_match is not None, "pubspec.yaml version must be versionName+versionCode")
    version_name, version_code = version_match.groups()
    require(int(version_code) > 0, "versionCode must be positive")

    oauth_clients = clients[0].get("oauth_client", [])
    has_web_client = any(client.get("client_type") == 3 for client in oauth_clients)
    has_android_client = any(client.get("client_type") == 1 for client in oauth_clients)

    print("Android config audit")
    print(f"  applicationId/package: {application_id}")
    print(f"  versionName/versionCode: {version_name}/{version_code}")
    print(f"  Firebase project: {google['project_info']['project_id']}")
    print(f"  Web OAuth client present: {has_web_client}")
    print(f"  Android OAuth client present: {has_android_client}")
    if not has_android_client:
        print(
            "WARN: google-services.json does not include an Android OAuth client. "
            "If Google Sign-In returns ApiException: 10, add SHA-1/SHA-256 "
            "fingerprints in Firebase Console and download a fresh JSON."
        )


if __name__ == "__main__":
    main()
