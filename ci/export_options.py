"""Generate Xcode automatic signing settings for the registered Sarf app."""
import os
import pathlib
import plistlib
settings = {
    "method": "app-store-connect",
    "destination": "upload",
    "teamID": "UXGVDXFLJ4",
    "signingStyle": "automatic",
    "manageAppVersionAndBuildNumber": False,
    "testFlightInternalTestingOnly": True,
    "uploadSymbols": True,
}
out = pathlib.Path(os.environ["RUNNER_TEMP"]) / "ExportOptions.plist"
out.write_bytes(plistlib.dumps(settings))
