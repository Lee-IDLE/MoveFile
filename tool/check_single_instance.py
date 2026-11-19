#!/usr/bin/env python3
"""TC-101: Windows stays a single process and focuses the existing window.

`app/windows/runner/main.cpp` must take a named mutex. If that mutex already
exists, the second process brings the existing window forward and exits
before it creates another Flutter window.

A second real process focusing the window is 검증 이관.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MAIN = ROOT / "app/windows/runner/main.cpp"
NULL_NAME = {"nullptr", "NULL", "0"}


class CheckError(Exception):
    pass


def die(message: str) -> None:
    print(f"FAIL: {message}", file=sys.stderr)
    raise SystemExit(1)


def strip_comments(text: str) -> str:
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.S)
    return re.sub(r"//.*?$", "", text, flags=re.M)


def _match_close(text: str, open_at: int) -> int:
    depth = 0
    for index in range(open_at, len(text)):
        char = text[index]
        if char == "{":
            depth += 1
        elif char == "}":
            depth -= 1
            if depth == 0:
                return index + 1
    raise CheckError("unbalanced braces")


def function_body(text: str, name: str) -> str | None:
    match = re.search(rf"\b{name}\s*\(", text)
    if match is None:
        return None
    brace = text.find("{", match.end())
    if brace < 0:
        return None
    return text[match.start() : _match_close(text, brace)]


def _split_args(args: str) -> list[str]:
    parts: list[str] = []
    depth = 0
    start = 0
    for index, char in enumerate(args):
        if char in "([{":
            depth += 1
        elif char in ")]}":
            depth -= 1
        elif char == "," and depth == 0:
            parts.append(args[start:index].strip())
            start = index + 1
    parts.append(args[start:].strip())
    return parts


def _mutex_name(text: str) -> str:
    match = re.search(r"CreateMutex(?:Ex)?[WA]?\s*\(([^;]*)\)", text, flags=re.S)
    if match is None:
        raise CheckError("wWinMain must create a mutex")
    args = _split_args(match.group(1))
    if len(args) < 3:
        raise CheckError("CreateMutex is missing a name argument")
    name = args[2].strip()
    if name in NULL_NAME or name in {'L""', '""'}:
        raise CheckError("single-instance mutex must be named, not null or empty")
    literal = re.fullmatch(r'L?"([^"]*)"', name)
    if literal:
        if not literal.group(1):
            raise CheckError("single-instance mutex name is empty")
        return name
    ident = name.lstrip(":").split("[", 1)[0]
    if not re.search(
        rf"\b{re.escape(ident)}\s*(?:\[[^\]]*\])?\s*=\s*L\"[^\"]+\"",
        text,
    ):
        raise CheckError(f"mutex name {ident} is not a non-empty wide string")
    return ident


def _foreground_in(text: str, scope: str) -> bool:
    if re.search(r"\b(?:SetForegroundWindow|BringWindowToTop|SetWindowPos)\b", scope):
        return True
    for name in re.findall(r"\b([A-Za-z_][A-Za-z0-9_]*)\s*\(", scope):
        body = function_body(text, name)
        if body and re.search(
            r"\b(?:SetForegroundWindow|BringWindowToTop|SetWindowPos)\b",
            body,
        ):
            return True
    return False


def assert_single_instance(text: str) -> None:
    code = strip_comments(text)
    entry = function_body(code, "wWinMain")
    if entry is None:
        raise CheckError("wWinMain is missing")
    _mutex_name(code if "CreateMutex" in code else entry)
    if "CreateMutex" not in entry:
        raise CheckError("wWinMain must create the named mutex itself")
    already = entry.find("ERROR_ALREADY_EXISTS")
    if already < 0:
        raise CheckError("wWinMain must treat ERROR_ALREADY_EXISTS as already running")
    create = re.search(r"\bFlutterWindow\b|\.Create\s*\(", entry)
    if create is None:
        raise CheckError("wWinMain never creates a window; the guard cannot see the exit")
    if create.start() < already:
        raise CheckError("the existing-instance check must run before a new window is created")
    branch = entry[already : create.start()]
    returned = re.search(r"\breturn\b|\bExitProcess\s*\(", branch)
    if returned is None:
        raise CheckError("the already-running branch must exit before creating a window")
    focus = branch[: returned.end()]
    if not _foreground_in(code, focus):
        raise CheckError(
            "the already-running branch must bring the existing window forward before exiting"
        )
    if not re.search(r"\b(?:FindWindow[WA]?|EnumWindows)\b", code):
        raise CheckError("the existing window must be found before it is focused")


def self_test() -> None:
    good = """
    constexpr const wchar_t kSingleInstanceMutex[] = L"Local\\\\App.SingleInstance";
    HWND FindExistingWindow() { return ::FindWindowW(kClass, kTitle); }
    int APIENTRY wWinMain() {
      ::CreateMutexW(nullptr, TRUE, kSingleInstanceMutex);
      if (::GetLastError() == ERROR_ALREADY_EXISTS) {
        ::SetForegroundWindow(FindExistingWindow());
        return 0;
      }
      FlutterWindow window(project);
    }
    """
    assert_single_instance(good)
    bad_null = good.replace("kSingleInstanceMutex);", "nullptr);")
    bad_late = """
    constexpr const wchar_t kSingleInstanceMutex[] = L"Local\\\\App.SingleInstance";
    int APIENTRY wWinMain() {
      FlutterWindow window(project);
      ::CreateMutexW(nullptr, TRUE, kSingleInstanceMutex);
      if (::GetLastError() == ERROR_ALREADY_EXISTS) {
        ::SetForegroundWindow(nullptr);
        return 0;
      }
    }
    """
    bad_exit = good.replace("::SetForegroundWindow(FindExistingWindow());", "")
    for sample in (bad_null, bad_late, bad_exit):
        try:
            assert_single_instance(sample)
        except CheckError:
            continue
        die("self-test accepted a main.cpp that does not focus-and-exit")


def main() -> None:
    self_test()
    if not MAIN.is_file():
        die(f"missing {MAIN}")
    try:
        assert_single_instance(MAIN.read_text(encoding="utf-8"))
    except CheckError as error:
        die(str(error))
    print("PASS named mutex focuses the existing window and exits")


if __name__ == "__main__":
    main()
