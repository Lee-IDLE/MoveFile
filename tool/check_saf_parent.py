#!/usr/bin/env python3
"""Static guard for SAF writes flattening onto the tree root.

A tree URI (`content://…/tree/<id>`) and a document URI
(`content://…/tree/<id>/document/<docId>`) are different. Rebuilding every
parent with getTreeDocumentId resolves the tree root, so nested ensureDir /
createFile land beside the share folder instead of under it.

This does not run DocumentsContract. Device parent resolution stays 검증 이관.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SAF = ROOT / "app/android/app/src/main/kotlin/com/folderdownload/app/SafPlugin.kt"


class CheckError(Exception):
    pass


def die(message: str) -> None:
    print(f"FAIL: {message}", file=sys.stderr)
    raise SystemExit(1)


def strip_comments(text: str) -> str:
    """Remove // and /* */ comments without touching string/char literals.

    A naive `re.sub(r"/\\*.*?\\*/", ...)` swallows everything from a `/*` that
    occurs inside a Kotlin string such as `"*/*"` up to the next real `*/`,
    deleting whole functions (createDir included). Strings, escapes, char
    literals and Kotlin raw strings (\"\"\" ... \"\"\") are copied verbatim.
    Newlines inside block comments are kept so tokens on either side never
    merge; that only makes the checks below stricter, never looser.
    """
    out: list[str] = []
    i = 0
    size = len(text)
    while i < size:
        ch = text[i]
        nxt = text[i + 1] if i + 1 < size else ""
        if ch == "/" and nxt == "/":
            while i < size and text[i] != "\n":
                i += 1
            continue
        if ch == "/" and nxt == "*":
            i += 2
            while i < size and not (text[i] == "*" and i + 1 < size
                                    and text[i + 1] == "/"):
                if text[i] == "\n":
                    out.append("\n")
                i += 1
            if i < size:
                i += 2  # closing */
            continue
        if text.startswith('"""', i):
            end = text.find('"""', i + 3)
            if end < 0:
                out.append(text[i:])
                break
            out.append(text[i:end + 3])
            i = end + 3
            continue
        if ch in ('"', "'"):
            quote = ch
            out.append(ch)
            i += 1
            while i < size:
                current = text[i]
                out.append(current)
                i += 1
                if current == "\\" and i < size:
                    out.append(text[i])
                    i += 1
                elif current == quote:
                    break
            continue
        out.append(ch)
        i += 1
    return "".join(out)


def function_body(text: str, name: str) -> str:
    match = re.search(rf"fun\s+{name}\s*\(", text)
    if match is None:
        raise CheckError(f"missing fun {name}")
    start = text.find("{", match.end())
    if start < 0:
        raise CheckError(f"{name} has no body")
    depth = 0
    for index in range(start, len(text)):
        char = text[index]
        if char == "{":
            depth += 1
        elif char == "}":
            depth -= 1
            if depth == 0:
                return text[start : index + 1]
    raise CheckError(f"{name} body did not close")


def assert_parent_ops(text: str) -> None:
    for name, arg in (
        ("createDir", "parentDocUri"),
        ("createFile", "parentDocUri"),
        ("childDocs", "parentDocUri"),
    ):
        body = function_body(text, name)
        if arg not in body:
            raise CheckError(f"{name} ignores {arg}")
        if "getTreeDocumentId" in body:
            raise CheckError(
                f"{name} calls getTreeDocumentId; that id is the tree root, "
                "so nested documents flatten"
            )
    converter = function_body(text, "asDocumentUri")
    if "getTreeDocumentId" not in converter:
        return
    guarded = (
        "pathSegments" in converter
        or '"document"' in converter
        or "'document'" in converter
    )
    if not guarded:
        raise CheckError(
            "asDocumentUri rebuilds a document URI from getTreeDocumentId "
            "without excluding URIs that already have a document segment"
        )
    if "isTreeUri" in converter and "pathSegments" not in converter:
        raise CheckError(
            "isTreeUri is true for tree-based document URIs; using it to "
            "rebuild from getTreeDocumentId flattens nested writes"
        )
    if not re.search(r"\belse\b", converter):
        raise CheckError("asDocumentUri has no branch that keeps the document URI")


def self_test() -> None:
    good = """
    private fun childDocs(parentDocUri: String): List<Map<String, Any?>> {
        val parent = asDocumentUri(Uri.parse(parentDocUri))
        val docId = DocumentsContract.getDocumentId(parent)
        return emptyList()
    }
    private fun createDir(parentDocUri: String, name: String): String {
        val parent = asDocumentUri(Uri.parse(parentDocUri))
        return DocumentsContract.createDocument(activity.contentResolver, parent, "dir", name).toString()
    }
    private fun createFile(parentDocUri: String, name: String): Map<String, Any?> {
        val parent = asDocumentUri(Uri.parse(parentDocUri))
        return mapOf("uri" to parent.toString())
    }
    private fun asDocumentUri(uri: Uri): Uri {
        val segments = uri.pathSegments
        return if (segments.size == 2 && segments[0] == "tree") {
            DocumentsContract.buildDocumentUriUsingTree(uri, DocumentsContract.getTreeDocumentId(uri))
        } else {
            uri
        }
    }
    """
    assert_parent_ops(good)
    # 회귀: 문자열 리터럴 "*/*" 안의 "/*"는 주석이 아니다. 이전 strip_comments는
    # 그 "/*"부터 뒤의 첫 "*/"까지를 블록 주석으로 지워 createDir를 잃었다.
    literal_case = (
        'val marker = "*/*"\n'
        "// subsequent line comment\n"
        + good
        + "\n/* trailing block comment */\n"
    )
    try:
        assert_parent_ops(strip_comments(literal_case))
    except CheckError as error:
        die(f'self-test: "*/*" literal was stripped as a comment: {error}')
    bad = good.replace(
        """val segments = uri.pathSegments
        return if (segments.size == 2 && segments[0] == "tree") {
            DocumentsContract.buildDocumentUriUsingTree(uri, DocumentsContract.getTreeDocumentId(uri))
        } else {
            uri
        }""",
        "return DocumentsContract.buildDocumentUriUsingTree(uri, DocumentsContract.getTreeDocumentId(uri))",
    )
    try:
        assert_parent_ops(bad)
    except CheckError:
        return
    die("self-test did not reject an unconditional getTreeDocumentId rebuild")


def main() -> None:
    self_test()
    if not SAF.is_file():
        die(f"missing {SAF}")
    try:
        assert_parent_ops(strip_comments(SAF.read_text(encoding="utf-8")))
    except CheckError as error:
        die(str(error))
    print("PASS saf parent URIs are not rewritten to the tree root")


if __name__ == "__main__":
    main()
