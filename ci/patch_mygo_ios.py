#!/usr/bin/env python3
"""Patch the MyGo CLI so `mygo build -platform ios` can emit an unsigned IPA.

Sideloadly / AltStore sign the IPA with the user's own Apple ID on device side,
so CI has no provisioning profile. With MYGO_IOS_UNSIGNED=1 the CLI skips
profile picking and codesign, but still compiles the Go c-archive, the Swift
host, bundles Info.plist / assets and packs Payload/ into a .ipa.
"""
import pathlib
import sys


def main() -> int:
    if len(sys.argv) != 2:
        print("usage: patch_mygo_ios.py <mygo-src-dir>")
        return 2
    root = pathlib.Path(sys.argv[1])
    ios_go = root / "cmd" / "mygo" / "ios.go"
    src = ios_go.read_text(encoding="utf-8")

    old1 = "\tvar prof *profile\n\tif !simulator {\n"
    new1 = (
        "\tunsigned := os.Getenv(\"MYGO_IOS_UNSIGNED\") == \"1\"\n"
        "\tvar prof *profile\n"
        "\tif !simulator && !unsigned {\n"
    )
    if src.count(old1) != 1:
        print(f"patch 1 anchor count = {src.count(old1)} (expected 1)")
        return 1
    src = src.replace(old1, new1, 1)

    old2 = (
        "\t\tif simulator {\n"
        "\t\t\terr = signForSimulator(bundle)\n"
        "\t\t} else {\n"
        "\t\t\terr = prof.sign(opts.work, bundle, c, exts)\n"
        "\t\t}\n"
    )
    new2 = (
        "\t\tif simulator {\n"
        "\t\t\terr = signForSimulator(bundle)\n"
        "\t\t} else if !unsigned {\n"
        "\t\t\terr = prof.sign(opts.work, bundle, c, exts)\n"
        "\t\t}\n"
    )
    if src.count(old2) != 1:
        print(f"patch 2 anchor count = {src.count(old2)} (expected 1)")
        return 1
    src = src.replace(old2, new2, 1)

    ios_go.write_text(src, encoding="utf-8")
    print("patched", ios_go)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
