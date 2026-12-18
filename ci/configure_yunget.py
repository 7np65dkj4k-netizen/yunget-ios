#!/usr/bin/env python3
"""Write iOS settings into the upstream yunget-mygo/mygo.json."""
import json
import pathlib
import sys


def main() -> int:
    if len(sys.argv) != 2:
        print("usage: configure_yunget.py <mygo.json>")
        return 2
    p = pathlib.Path(sys.argv[1])
    cfg = json.loads(p.read_text(encoding="utf-8"))

    cfg["name"] = "YunGet"
    cfg["slug"] = "yunget"
    cfg["version"] = "2.8.13"
    cfg["copyright"] = "© 2026 YunGet"
    cfg["publisher"] = "YunGet"
    cfg["license"] = "AGPL-3.0-only"
    cfg["urlSchemes"] = ["yunget"]

    cfg["ios"] = {
        "minimumSystemVersion": "17.0",
        "buildNumber": "123",
        "orientations": ["portrait", "landscape"],
        "infoPlist": {
            "CFBundleDisplayName": "云取",
            "CFBundleName": "YunGet",
            "UIFileSharingEnabled": True,
            "LSSupportsOpeningDocumentsInPlace": True,
            "NSAppTransportSecurity": {"NSAllowsArbitraryLoads": True},
            "NSCameraUsageDescription": "用于扫描二维码或拍摄图片",
            "NSPhotoLibraryUsageDescription": "用于选择图片或保存图片到相册",
            "NSLocalNetworkUsageDescription": "用于访问本地网络中的设备",
        },
    }
    p.write_text(json.dumps(cfg, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(p.read_text(encoding="utf-8"))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
