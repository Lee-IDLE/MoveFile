#!/usr/bin/env python3
"""TC-93: native crash capture stays wrapped, and debug hooks stay debug-only.

CrashRecorder must install itself around the previous default handler and
call that handler. The fd/debug channel may be registered only inside
BuildConfig.DEBUG. The A7 developer section may appear only inside kDebugMode.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RECORDER = ROOT / "app/android/app/src/main/kotlin/com/folderdownload/app/CrashRecorder.kt"
MAIN = ROOT / "app/android/app/src/main/kotlin/com/folderdownload/app/MainActivity.kt"
SETTINGS = ROOT / "app/lib/android/screens/settings_screen.dart"
WINDOWS = ROOT / "app/lib/windows/main_screen.dart"


class CheckError(Exception):
    pass


def die(message: str) -> None:
    print(f"FAIL: {message}", file=sys.stderr)
    raise SystemExit(1)


def strip_comments(text: str) -> str:
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.S)
    return re.sub(r"//.*?$", "", text, flags=re.M)


def _match_close(text: str, open_at: int, open_ch: str, close_ch: str) -> int:
    depth = 0
    for index in range(open_at, len(text)):
        char = text[index]
        if char == open_ch:
            depth += 1
        elif char == close_ch:
            depth -= 1
            if depth == 0:
                return index + 1
    raise CheckError(f"unbalanced {open_ch}{close_ch}")


def guarded_spans(text: str, guard: str) -> list[tuple[int, int]]:
    spans: list[tuple[int, int]] = []
    for match in re.finditer(re.escape(guard), text):
        index = match.end()
        while index < len(text) and text[index].isspace():
            index += 1
        if text.startswith("...", index):
            index += 3
            while index < len(text) and text[index].isspace():
                index += 1
        if index >= len(text):
            raise CheckError(f"{guard} has no body")
        if text[index] == "{":
            spans.append((match.start(), _match_close(text, index, "{", "}")))
        elif text[index] == "[":
            spans.append((match.start(), _match_close(text, index, "[", "]")))
        else:
            spans.append((match.start(), _statement_end(text, index)))
    return spans


def _statement_end(text: str, start: int) -> int:
    paren = bracket = brace = 0
    for index in range(start, len(text)):
        char = text[index]
        if char == "(":
            paren += 1
        elif char == ")":
            paren -= 1
        elif char == "[":
            bracket += 1
        elif char == "]":
            bracket -= 1
        elif char == "{":
            brace += 1
        elif char == "}":
            brace -= 1
        elif char in ",;" and paren == bracket == brace == 0:
            return index + 1
    raise CheckError("kDebugMode statement did not end")


def outside(text: str, spans: list[tuple[int, int]]) -> str:
    kept: list[str] = []
    cursor = 0
    for start, end in spans:
        kept.append(text[cursor:start])
        cursor = end
    kept.append(text[cursor:])
    return "".join(kept)


def assert_wraps_previous(text: str) -> None:
    if "setDefaultUncaughtExceptionHandler" not in text:
        raise CheckError("CrashRecorder does not install a default handler")
    if "getDefaultUncaughtExceptionHandler" not in text:
        raise CheckError("CrashRecorder does not keep the previous handler")
    if not re.search(r"\w+\??\.uncaughtException\s*\(", text):
        raise CheckError("CrashRecorder does not call the previous handler")


def assert_debug_channel(text: str) -> None:
    spans = guarded_spans(text, "if (BuildConfig.DEBUG)")
    if "fd/debug" not in text:
        raise CheckError("fd/debug channel is not registered")
    if "fd/debug" in outside(text, spans):
        raise CheckError("fd/debug is registered outside BuildConfig.DEBUG")


def assert_debug_section(path: str, text: str, needle: str) -> None:
    spans = guarded_spans(text, "if (kDebugMode)")
    if not spans:
        raise CheckError(f"{path} has no kDebugMode guard")
    if needle not in text:
        raise CheckError(f"{path} is missing {needle}")
    if needle in outside(text, spans):
        raise CheckError(f"{path} shows {needle} outside kDebugMode")


def self_test() -> None:
    wrapped = """
    val previous = Thread.getDefaultUncaughtExceptionHandler()
    Thread.setDefaultUncaughtExceptionHandler { thread, error ->
        previous?.uncaughtException(thread, error)
    }
    """
    assert_wraps_previous(wrapped)
    try:
        assert_wraps_previous(wrapped.replace("previous?.uncaughtException(thread, error)", "Unit"))
    except CheckError:
        pass
    else:
        die("self-test did not reject a handler that drops the previous one")

    debug = """
    if (BuildConfig.DEBUG) {
        MethodChannel(messenger, "fd/debug")
    }
    """
    assert_debug_channel(debug)
    try:
        assert_debug_channel(debug + '\nMethodChannel(messenger, "fd/debug")\n')
    except CheckError:
        pass
    else:
        die("self-test did not reject an unguarded fd/debug channel")

    screen = """
    if (kDebugMode) ...[
      SectionCard(title: '개발자'),
    ]
    """
    assert_debug_section("settings", screen, "개발자")
    try:
        assert_debug_section("settings", screen + "\nSectionCard(title: '개발자'),\n", "개발자")
    except CheckError:
        return
    die("self-test did not reject an unguarded developer section")


def main() -> None:
    self_test()
    for path in (RECORDER, MAIN, SETTINGS, WINDOWS):
        if not path.is_file():
            die(f"missing {path}")
    try:
        assert_wraps_previous(strip_comments(RECORDER.read_text(encoding="utf-8")))
        assert_debug_channel(strip_comments(MAIN.read_text(encoding="utf-8")))
        assert_debug_section(
            "settings_screen.dart",
            strip_comments(SETTINGS.read_text(encoding="utf-8")),
            "개발자",
        )
        assert_debug_section(
            "main_screen.dart",
            strip_comments(WINDOWS.read_text(encoding="utf-8")),
            "Dart 오류 발생",
        )
    except CheckError as error:
        die(str(error))
    print("PASS crash recorder wraps the previous handler; debug hooks are debug-only")


if __name__ == "__main__":
    main()
