#!/usr/bin/env python3
"""Choose the next iOS build number without changing project files.

Ported from windshift-core/ios/WindshiftiOS/scripts/next-build-number.py so the
Bramble fork can number TestFlight builds the same way: read the highest build
number App Store Connect already has for the bundle id, take the max with the
local archives, and add one.
"""

import argparse
import json
import plistlib
import re
import subprocess
import sys
from pathlib import Path
from urllib.error import URLError
from urllib.parse import urlencode, urlsplit
from urllib.request import HTTPRedirectHandler, Request, build_opener

HOST = "api.appstoreconnect.apple.com"
JWT = re.compile(r"[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+")


class NoRedirects(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def auth_token(args):
    result = subprocess.run(
        ["xcrun", "altool", "--generate-jwt", "--apiKey", args.key_id,
         "--apiIssuer", args.issuer, "--p8-file-path", str(args.key_path)],
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=30,
    )
    tokens = [line.strip() for line in result.stdout.splitlines() if JWT.fullmatch(line.strip())]
    if result.returncode or len(tokens) != 1:
        raise ValueError("Xcode couldn't generate an App Store Connect token.")
    return tokens[0]


def records(path, query, token):
    url = f"https://{HOST}{path}?{urlencode(query)}"
    opener = build_opener(NoRedirects())
    while url:
        parts = urlsplit(url)
        if parts.scheme != "https" or parts.netloc != HOST:
            raise ValueError("Unexpected App Store Connect pagination URL.")
        request = Request(url, headers={"Authorization": f"Bearer {token}", "Accept": "application/json"})
        with opener.open(request, timeout=30) as response:
            result = json.load(response)
        yield from result["data"]
        url = result.get("links", {}).get("next")


def remote_versions(bundle_id, token):
    apps = list(records("/v1/apps", {"filter[bundleId]": bundle_id, "fields[apps]": "bundleId"}, token))
    if len(apps) != 1:
        raise ValueError(f"Expected one App Store Connect app for {bundle_id}; found {len(apps)}.")
    for build in records("/v1/builds", {"filter[app]": apps[0]["id"], "fields[builds]": "version", "limit": 200}, token):
        yield build["attributes"]["version"]


def local_versions(bundle_id, release_dir):
    xcode_archives = Path.home() / "Library/Developer/Xcode/Archives"
    for base, pattern in ((release_dir, "run.*/*.xcarchive"), (xcode_archives, "*/*.xcarchive")):
        for archive in base.glob(pattern):
            try:
                with (archive / "Info.plist").open("rb") as info:
                    app = plistlib.load(info).get("ApplicationProperties", {})
            except (OSError, ValueError):
                continue
            if app.get("CFBundleIdentifier") == bundle_id and app.get("CFBundleVersion"):
                yield app["CFBundleVersion"]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--key-path", type=Path, required=True)
    parser.add_argument("--key-id", required=True)
    parser.add_argument("--issuer", required=True)
    parser.add_argument("--bundle-id", required=True)
    parser.add_argument("--release-dir", type=Path, required=True)
    args = parser.parse_args()
    try:
        remote = max((int(version.split(".")[0]) for version in remote_versions(args.bundle_id, auth_token(args))), default=0)
        local = max((int(version.split(".")[0]) for version in local_versions(args.bundle_id, args.release_dir)), default=0)
    except (URLError, ValueError, OSError, KeyError, subprocess.TimeoutExpired) as error:
        sys.exit(f"Couldn't determine the next build number: {error} Use BUILD_NUMBER to override.")
    print(max(remote, local) + 1)


if __name__ == "__main__":
    main()
