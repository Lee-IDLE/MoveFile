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
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.S)
    return re.sub(r"//.*?$", "", text, flags=re.M)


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
