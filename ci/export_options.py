"""Validate the selected app and create the Xcode export settings. No credentials."""
import os
import pathlib
import plistlib
import re

team = os.environ.get("TEAM_ID", "").strip()
bundle = os.environ.get("BUNDLE_ID", "").strip()
profile = os.environ.get("PROFILE", "").strip()
if not re.fullmatch(r"[A-Z0-9]{10}", team):
    raise SystemExit("Check APPLE_TEAM_ID")
if (not re.fullmatch(r"[a-zA-Z0-9-]+(?:[.][a-zA-Z0-9-]+)+", bundle)
        or "example" in bundle.lower().split(".")):
    raise SystemExit("Set SARF_BUNDLE_ID to the registered Sarf app identifier")
if not profile or any(ord(c) < 32 for c in profile):
    raise SystemExit("Check SARF_PROFILE_NAME")
settings = {
    "method": "app-store-connect",
    "destination": "export",
    "teamID": team,
    "signingStyle": "manual",
    "signingCertificate": "Apple Distribution",
    "provisioningProfiles": {bundle: profile},
    "manageAppVersionAndBuildNumber": False,
    "testFlightInternalTestingOnly": True,
    "uploadSymbols": True,
}
out = pathlib.Path(os.environ["RUNNER_TEMP"]) / "ExportOptions.plist"
out.write_bytes(plistlib.dumps(settings))
