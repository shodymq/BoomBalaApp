#!/usr/bin/env python3
"""Android store-binary platform checks: targetSdk, versionCode, 16 KB page size.

Reads only the artifact (.aab or .apk); never prints secrets. Exit 0 = all pass.

Checks (Google Play, 2025-2026 requirements):
  - targetSdkVersion >= MIN_TARGET_SDK (default 36);
  - versionCode is present, > 0 and, when EXPECT_MIN_VERSION_CODE is set,
    strictly greater than it (the last code already uploaded to Play);
  - 16 KB page-size compatibility: every PT_LOAD segment of every native
    library for a 64-bit ABI (arm64-v8a, x86_64) has p_align >= 0x4000 and
    p_offset % 0x4000 == p_vaddr % 0x4000. 32-bit ABIs are reported only:
    Google requires 16 KB support for 64-bit code.
  - APK only: uncompressed .so entries are 16 KB aligned inside the zip
    (equivalent of `zipalign -c -P 16 4`). An AAB is aligned by Play/bundletool.

Usage: check_android_platform.py <artifact> [--aapt2 PATH]
Environment: MIN_TARGET_SDK, EXPECT_MIN_VERSION_CODE.
"""
import os
import re
import struct
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path

PAGE = 0x4000
SIXTY_FOUR = ("arm64-v8a", "x86_64")


def find_aapt2(explicit):
    if explicit:
        return explicit
    sdk = os.environ.get("ANDROID_HOME") or os.environ.get("ANDROID_SDK_ROOT") or str(Path.home() / "Library/Android/sdk")
    found = sorted(Path(sdk).glob("build-tools/*/aapt2"), key=lambda p: [int(x) for x in re.findall(r"\d+", p.parent.name)])
    return str(found[-1]) if found else None


def manifest_values(artifact, aapt2):
    """Return {'minSdk','targetSdk','versionCode'} from an .apk or .aab."""
    with tempfile.TemporaryDirectory() as tmp:
        z = zipfile.ZipFile(artifact)
        if artifact.endswith(".aab"):
            proto = Path(tmp, "proto.apk")
            with zipfile.ZipFile(proto, "w") as out:
                out.writestr("AndroidManifest.xml", z.read("base/manifest/AndroidManifest.xml"))
                out.writestr("resources.pb", z.read("base/resources.pb"))
            target = str(proto)
        else:
            target = artifact
        dump = subprocess.run([aapt2, "dump", "xmltree", "--file", "AndroidManifest.xml", target],
                              capture_output=True, text=True, check=True).stdout
    values, elem = {}, None
    for line in dump.splitlines():
        m = re.match(r"\s*E: (\S+)", line)
        if m:
            elem = m.group(1)
            continue
        a = re.match(r"\s*A: (?:\S*:)?([A-Za-z]+)(?:\(0x[0-9a-f]+\))?=(.*?)(?: \(Raw:.*)?$", line)
        if not a:
            continue
        key, raw = a.group(1), a.group(2).strip('"')
        num = re.search(r"(0x[0-9a-fA-F]+|\d+)\s*$", raw)
        if elem == "uses-sdk" and key in ("minSdkVersion", "targetSdkVersion") and num:
            values["minSdk" if key == "minSdkVersion" else "targetSdk"] = int(num.group(1), 0)
        if elem == "manifest" and key == "versionCode" and num:
            values["versionCode"] = int(num.group(1), 0)
    return values


def load_segments(blob):
    """Yield (p_offset, p_vaddr, p_align) of PT_LOAD segments of an ELF image."""
    if blob[:4] != b"\x7fELF":
        raise ValueError("not an ELF file")
    is64 = blob[4] == 2
    if is64:
        phoff, = struct.unpack_from("<Q", blob, 0x20)
        phentsize, phnum = struct.unpack_from("<HH", blob, 0x36)
    else:
        phoff, = struct.unpack_from("<I", blob, 0x1C)
        phentsize, phnum = struct.unpack_from("<HH", blob, 0x2A)
    for i in range(phnum):
        base = phoff + i * phentsize
        if is64:
            p_type, _flags, p_offset, p_vaddr, _paddr, _filesz, _memsz, p_align = struct.unpack_from("<IIQQQQQQ", blob, base)
        else:
            p_type, p_offset, p_vaddr, _paddr, _filesz, _memsz, _flags, p_align = struct.unpack_from("<IIIIIIII", blob, base)
        if p_type == 1:
            yield p_offset, p_vaddr, p_align


def main(argv):
    if len(argv) < 2:
        print(__doc__)
        return 2
    artifact = argv[1]
    aapt2 = find_aapt2(argv[argv.index("--aapt2") + 1] if "--aapt2" in argv else None)
    if not aapt2:
        print("FAIL: aapt2 not found (install Android SDK build-tools or set ANDROID_HOME)")
        return 1
    failures = 0

    def bad(msg):
        nonlocal failures
        failures += 1
        print("FAIL:", msg)

    def ok(msg):
        print("ok:  ", msg)

    min_target = int(os.environ.get("MIN_TARGET_SDK", "36"))
    values = manifest_values(artifact, aapt2)
    target = values.get("targetSdk")
    if target is None:
        bad("targetSdkVersion not found in the manifest")
    elif target < min_target:
        bad(f"targetSdkVersion {target} < required {min_target}")
    else:
        ok(f"targetSdkVersion {target} (>= {min_target}), minSdkVersion {values.get('minSdk', '?')}")

    code = values.get("versionCode")
    floor = os.environ.get("EXPECT_MIN_VERSION_CODE")
    if not code or code <= 0:
        bad("versionCode missing or not positive")
    elif floor and code <= int(floor):
        bad(f"versionCode {code} is not greater than the last uploaded code {floor}")
    else:
        ok(f"versionCode {code}" + (f" (> {floor})" if floor else " (no previous code supplied: verify it exceeds the last Play upload)"))

    z = zipfile.ZipFile(artifact)
    prefix = "base/lib/" if artifact.endswith(".aab") else "lib/"
    libs = [i for i in z.infolist() if i.filename.startswith(prefix) and i.filename.endswith(".so")]
    if not libs:
        bad("no native libraries found")
    checked = {abi: 0 for abi in SIXTY_FOUR}
    for info in libs:
        abi = info.filename[len(prefix):].split("/")[0]
        try:
            segs = list(load_segments(z.read(info)))
        except ValueError as exc:
            bad(f"{info.filename}: {exc}")
            continue
        weak = [(o, v, a) for o, v, a in segs if a < PAGE or o % PAGE != v % PAGE]
        if abi in SIXTY_FOUR:
            checked[abi] += 1
            if weak:
                bad(f"{info.filename}: PT_LOAD p_align {[hex(a) for _, _, a in weak]} < 0x4000 (not 16 KB compatible)")
        elif weak:
            print(f"info: {info.filename} (32-bit, not required) has p_align < 0x4000")
        if artifact.endswith(".apk") and abi in SIXTY_FOUR and info.compress_type == 0:
            # The alignment padding lives in the LOCAL header's extra field, which differs
            # from the central-directory copy that ZipInfo.extra holds.
            with open(artifact, "rb") as raw:
                raw.seek(info.header_offset + 26)
                name_len, extra_len = struct.unpack("<HH", raw.read(4))
            data_start = info.header_offset + 30 + name_len + extra_len
            if data_start % PAGE:
                bad(f"{info.filename}: stored .so starts at {data_start}, not 16 KB aligned in the APK")
    for abi, n in checked.items():
        if n:
            ok(f"{abi}: {n} native libraries, all PT_LOAD segments 16 KB aligned")
    if not any(checked.values()):
        bad("no 64-bit native libraries to check")

    print("RESULT: PASS (android platform)" if failures == 0 else "RESULT: FAIL (android platform)")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
