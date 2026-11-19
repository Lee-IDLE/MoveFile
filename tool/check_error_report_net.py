#!/usr/bin/env python3
"""TC-88: the error report screen does not collect or send reports.

E1 and the report builder must not call network APIs. Remote crash
collectors (sentry, firebase_crashlytics, and the like) must not be
dependencies. Decision H2: no mailto, launchUrl, or url_launcher on this
path, and no url_launcher dependency.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
REPORT_FILES = (
    ROOT / "app/lib/common/error_report.dart",
    ROOT / "app/lib/common/screens/error_screen.dart",
    ROOT / "app/lib/common/support_config.dart",
)
DEP_FILES = (
    ROOT / "app/pubspec.yaml",
    ROOT / "app/pubspec.lock",
    ROOT / "packages/fd_core/pubspec.yaml",
)
NETWORK = re.compile(
    r"\b(?:HttpClient|WebSocket|InternetAddress|HttpRequest|RawSocket|NetworkInterface|Socket)\b"
    r"|package:http/|dart:io['\"].*\bSocket\b"
)
COLLECTORS = re.compile(
    r"(?i)(?:sentry|firebase_crashlytics|crashlytics|bugsnag|rollbar)"
)
MAILTO = re.compile(r"url_launcher|launchUrl\s*\(|mailto:")
MANIFEST = ROOT / "app/android/app/src/main/AndroidManifest.xml"


class CheckError(Exception):
    pass


def die(message: str) -> None:
    print(f"FAIL: {message}", file=sys.stderr)
    raise SystemExit(1)


def strip_comments(text: str) -> str:
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.S)
    return re.sub(r"//.*?$", "", text, flags=re.M)


def assert_no_network(name: str, text: str) -> None:
    match = NETWORK.search(text)
    if match:
        raise CheckError(f"{name} uses network API {match.group(0)!r}")


def assert_no_collectors(name: str, text: str) -> None:
    match = COLLECTORS.search(text)
    if match:
        raise CheckError(f"{name} depends on remote error collector {match.group(0)!r}")


def assert_no_mailto(name: str, text: str) -> None:
    match = MAILTO.search(text)
    if match:
        raise CheckError(f"{name} opens a mail app via {match.group(0)!r} (H2)")


def self_test() -> None:
    assert_no_network("clean", "import 'dart:io';\nPlatform.operatingSystem;\n")
    try:
        assert_no_network("socket", "final s = WebSocket.connect(url);\n")
    except CheckError:
        pass
    else:
        die("self-test did not reject WebSocket")
    try:
        assert_no_collectors("pub", "sentry_flutter: ^8.0.0\n")
    except CheckError:
        pass
    else:
        die("self-test did not reject sentry")
    try:
        assert_no_mailto("mail", "launchUrl(Uri.parse('mailto:a@b.c'));\n")
    except CheckError:
        return
    die("self-test did not reject mailto")


def main() -> None:
    self_test()
    for path in REPORT_FILES:
        if not path.is_file():
            die(f"missing {path}")
        text = strip_comments(path.read_text(encoding="utf-8"))
        try:
            assert_no_network(path.name, text)
            assert_no_mailto(path.name, text)
        except CheckError as error:
            die(str(error))
    if not MANIFEST.is_file():
        die(f"missing {MANIFEST}")
    try:
        assert_no_mailto(MANIFEST.name, MANIFEST.read_text(encoding="utf-8"))
    except CheckError as error:
        die(str(error))
    for path in DEP_FILES:
        if not path.is_file():
            die(f"missing {path}")
        try:
            text = path.read_text(encoding="utf-8")
            assert_no_collectors(str(path.relative_to(ROOT)), text)
            if path.name == "pubspec.yaml":
                assert_no_mailto(path.name, text)
        except CheckError as error:
            die(str(error))
    print("PASS error report code makes no network request, mailto, or crash collector")


if __name__ == "__main__":
    main()
