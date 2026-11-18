#!/usr/bin/env python3
"""Static guard for the Android launch crash.

SafPlugin's constructor casts the host activity to ComponentActivity and
calls registerForActivityResult. MainActivity.configureFlutterEngine always
constructs that plugin, so a FlutterActivity host dies before the first
frame. FlutterFragmentActivity is a FragmentActivity, which is a
ComponentActivity. This script checks that chain without a device.

Requires a prior `flutter build apk --debug` (class file, debug APK, and
manifest-merger report).
"""

from __future__ import annotations

import os
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MAIN = ROOT / "app/android/app/src/main/kotlin/com/folderdownload/app/MainActivity.kt"
SAF = ROOT / "app/android/app/src/main/kotlin/com/folderdownload/app/SafPlugin.kt"
MANIFEST = ROOT / "app/android/app/src/main/AndroidManifest.xml"
CLASS = (
    ROOT
    / "app/build/app/tmp/kotlin-classes/debug/com/folderdownload/app/MainActivity.class"
)
APK = ROOT / "app/build/app/outputs/flutter-apk/app-debug.apk"
MERGER = ROOT / "app/build/app/outputs/logs/manifest-merger-debug-report.txt"


class CheckError(Exception):
    pass


def die(message: str) -> None:
    print(f"FAIL: {message}", file=sys.stderr)
    raise SystemExit(1)


def reject(message: str) -> None:
    raise CheckError(message)


def strip_comments(text: str) -> str:
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.S)
    return re.sub(r"//.*?$", "", text, flags=re.M)


def assert_main_source(text: str) -> None:
    if not re.search(r"class\s+MainActivity\s*:\s*FlutterFragmentActivity\s*\(", text):
        reject(
            "MainActivity must extend FlutterFragmentActivity "
            "(SafPlugin casts the host to ComponentActivity at launch)"
        )
    if re.search(r"class\s+MainActivity\s*:\s*FlutterActivity\s*\(", text):
        reject("MainActivity still extends FlutterActivity")
    if "super.configureFlutterEngine" not in text:
        reject(
            "configureFlutterEngine must call super so GeneratedPluginRegister still runs"
        )


def assert_saf_source(text: str) -> None:
    if not re.search(
        r"\(\s*activity\s+as\s+ComponentActivity\s*\)\s*\.registerForActivityResult",
        text,
    ):
        die(
            "SafPlugin no longer casts to ComponentActivity before "
            "registerForActivityResult; this guard's coupling changed"
        )


def self_test() -> None:
    good = (
        "class MainActivity : FlutterFragmentActivity() {\n"
        "  override fun configureFlutterEngine(flutterEngine: FlutterEngine) {\n"
        "    super.configureFlutterEngine(flutterEngine)\n"
        "  }\n"
        "}\n"
    )
    bad = good.replace("FlutterFragmentActivity", "FlutterActivity")
    commented = (
        "// class MainActivity : FlutterFragmentActivity()\n" + bad
    )
    assert_main_source(strip_comments(good))
    for sample, label in ((bad, "FlutterActivity"), (commented, "commented superclass")):
        try:
            assert_main_source(strip_comments(sample))
        except CheckError:
            continue
        die(f"self-test did not reject {label}")


def javap(*args: str) -> str:
    proc = subprocess.run(
        ["javap", *args],
        check=False,
        capture_output=True,
        text=True,
    )
    if proc.returncode != 0:
        die(f"javap {' '.join(args)} failed:\n{proc.stderr.strip()}")
    return proc.stdout


def win_path(path: str) -> Path:
    return Path(path.replace("\\", "/"))


def jars_from_merger(coord: str) -> list[Path]:
    text = MERGER.read_text(encoding="utf-8", errors="replace")
    hits = re.findall(
        rf"\[{re.escape(coord)}:[^]]+\]\s+(\S+AndroidManifest\.xml)",
        text,
    )
    jars: list[Path] = []
    for hit in hits:
        jar = win_path(hit).parent / "jars" / "classes.jar"
        if jar not in jars:
            jars.append(jar)
    if not jars:
        die(f"manifest merger report has no {coord}")
    missing = [str(jar) for jar in jars if not jar.is_file()]
    if missing:
        die(f"missing classes.jar for {coord}: {missing[0]}")
    return jars


def embedding_jars() -> list[Path]:
    flutter = Path(os.environ.get("FLUTTER_ROOT", "")) if os.environ.get("FLUTTER_ROOT") else None
    if flutter is None or not flutter.is_dir():
        bat = shutil_which_flutter()
        flutter = bat.parent.parent
    stamp = flutter / "bin" / "cache" / "engine.stamp"
    if not stamp.is_file():
        die(f"engine stamp not found: {stamp}")
    engine = stamp.read_text(encoding="utf-8").strip()
    cache = (
        Path(os.environ["USERPROFILE"])
        / ".gradle/caches/modules-2/files-2.1/io.flutter/flutter_embedding_debug"
    )
    jars = [p for p in cache.rglob("*.jar") if engine in str(p)]
    if not jars:
        die(f"flutter_embedding_debug jar for engine {engine} not in gradle cache")
    return jars


def shutil_which_flutter() -> Path:
    import shutil

    found = shutil.which("flutter")
    if not found:
        die("flutter is not on PATH")
    return Path(found)


def main() -> None:
    self_test()
    for path in (MAIN, SAF, MANIFEST, CLASS, APK, MERGER):
        if not path.is_file():
            die(f"missing {path} (run flutter build apk --debug first)")

    try:
        assert_main_source(strip_comments(MAIN.read_text(encoding="utf-8")))
        assert_saf_source(strip_comments(SAF.read_text(encoding="utf-8")))
    except CheckError as error:
        die(str(error))
    classes_root = CLASS.parents[3]
    manifest = MANIFEST.read_text(encoding="utf-8")
    if 'android:name=".MainActivity"' not in manifest:
        die("launcher activity is not .MainActivity")
    if not re.search(
        r'android:name="flutterEmbedding"\s+android:value="2"',
        manifest,
    ):
        die("flutterEmbedding=2 missing")

    class_out = javap("-classpath", str(classes_root), "com.folderdownload.app.MainActivity")
    if "extends io.flutter.embedding.android.FlutterFragmentActivity" not in class_out:
        die(f"compiled MainActivity superclass is wrong:\n{class_out}")
    code = javap(
        "-c",
        "-classpath",
        str(classes_root),
        "com.folderdownload.app.MainActivity",
    )
    if "FlutterFragmentActivity.configureFlutterEngine" not in code:
        die("compiled configureFlutterEngine does not call super")

    src_m = MAIN.stat().st_mtime
    cls_m = CLASS.stat().st_mtime
    apk_m = APK.stat().st_mtime
    if cls_m < src_m:
        die("MainActivity.class is older than MainActivity.kt; rebuild the debug APK")
    if apk_m < cls_m:
        die("app-debug.apk is older than MainActivity.class")

    for jar in embedding_jars():
        out = javap("-classpath", str(jar), "io.flutter.embedding.android.FlutterFragmentActivity")
        if "extends androidx.fragment.app.FragmentActivity" not in out:
            die(f"FlutterFragmentActivity does not extend FragmentActivity in {jar}")

    for jar in jars_from_merger("androidx.fragment:fragment"):
        out = javap("-classpath", str(jar), "androidx.fragment.app.FragmentActivity")
        if "extends androidx.activity.ComponentActivity" not in out:
            die(f"FragmentActivity does not extend ComponentActivity ({jar})")

    for jar in jars_from_merger("androidx.activity:activity"):
        out = javap("-classpath", str(jar), "androidx.activity.ComponentActivity")
        if "registerForActivityResult" not in out:
            die(f"ComponentActivity has no registerForActivityResult ({jar})")

    print("android activity static check PASS")
    print(
        "  MainActivity -> FlutterFragmentActivity -> FragmentActivity -> ComponentActivity"
    )


if __name__ == "__main__":
    main()
