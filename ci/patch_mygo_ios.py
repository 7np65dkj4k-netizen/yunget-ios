#!/usr/bin/env python3
"""Patch the MyGo CLI and iOS host for an unsigned, broadly compatible IPA.

1. `mygo build -platform ios`: with MYGO_IOS_UNSIGNED=1 the CLI skips profile
   picking and codesign (Sideloadly / AltStore sign the IPA with the user's own
   Apple ID on device side), but still compiles the Go c-archive, the Swift
   host, bundles Info.plist / assets and packs Payload/ into a .ipa.

2. iOS host `callAsyncJavaScript`: the Swift overlay overload autolinks
   `/usr/lib/swift/libswiftWebKit.dylib`, which iOS 17/18 runtimes (and the
   iOS 18 simulator runtime) do not ship, so the app dies in dyld at launch
   ("Library not loaded: /usr/lib/swift/libswiftWebKit.dylib"). Call the
   Objective-C `callAsyncJavaScript:arguments:inFrame:inContentWorld:
   completionHandler:` method through a small @objc protocol shim instead.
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

    host = root / "internal" / "mobile" / "ios" / "Sources" / "MyGoHost" / "Host.swift"
    hsrc = host.read_text(encoding="utf-8")

    old3 = (
        "        w.webView.callAsyncJavaScript(c.body, arguments: [:], in: nil, in: .page) { result in\n"
        "            switch result {\n"
        "            case .success(let v):\n"
        "                Go.send(Event.asyncResult(req: c.req, result: (v as? String) ?? \"\", error: \"\"))\n"
        "            case .failure(let e):\n"
        "                // The exception's own message, as \"SyntaxError: …\", which Eval\n"
        "                // looks for to run a script of statements as a function body;\n"
        "                // the description is WebKit's \"A JavaScript exception occurred\".\n"
        "                let msg = (e as NSError).userInfo[\"WKJavaScriptExceptionMessage\"] as? String\n"
        "                Go.send(Event.asyncResult(req: c.req, result: \"\", error: msg ?? e.localizedDescription))\n"
        "            }\n"
        "        }\n"
    )
    new3 = (
        "        // Call the Objective-C method directly: the Swift overlay overload\n"
        "        // autolinks libswiftWebKit.dylib, which iOS 17/18 runtimes do not ship.\n"
        "        let bridge = unsafeBitCast(w.webView, to: ObjCWebViewCallAsync.self)\n"
        "        bridge.callAsyncJavaScript(c.body, arguments: [:], in: nil, in: .page) { v, e in\n"
        "            if let e {\n"
        "                // The exception's own message, as \"SyntaxError: …\", which Eval\n"
        "                // looks for to run a script of statements as a function body;\n"
        "                // the description is WebKit's \"A JavaScript exception occurred\".\n"
        "                let msg = e.userInfo[\"WKJavaScriptExceptionMessage\"] as? String\n"
        "                Go.send(Event.asyncResult(req: c.req, result: \"\", error: msg ?? e.localizedDescription))\n"
        "            } else {\n"
        "                Go.send(Event.asyncResult(req: c.req, result: (v as? String) ?? \"\", error: \"\"))\n"
        "            }\n"
        "        }\n"
    )
    if hsrc.count(old3) != 1:
        print(f"patch 3 anchor count = {hsrc.count(old3)} (expected 1)")
        return 1
    hsrc = hsrc.replace(old3, new3, 1)

    old4 = "final class Host: NSObject, HostCalls, UNUserNotificationCenterDelegate, UIDocumentPickerDelegate {\n"
    new4 = (
        "/// The Objective-C `callAsyncJavaScript:arguments:inFrame:inContentWorld:completionHandler:`\n"
        "/// of WKWebView, declared here so Swift calls the ObjC method itself rather\n"
        "/// than the WebKit Swift overlay.\n"
        "@objc private protocol ObjCWebViewCallAsync {\n"
        "    @objc(callAsyncJavaScript:arguments:inFrame:inContentWorld:completionHandler:)\n"
        "    func callAsyncJavaScript(_ javaScript: String, arguments: [String: Any], in frame: WKFrameInfo?,\n"
        "                             in contentWorld: WKContentWorld,\n"
        "                             completionHandler: @escaping (Any?, NSError?) -> Void)\n"
        "}\n"
        "\n"
        "final class Host: NSObject, HostCalls, UNUserNotificationCenterDelegate, UIDocumentPickerDelegate {\n"
    )
    if hsrc.count(old4) != 1:
        print(f"patch 4 anchor count = {hsrc.count(old4)} (expected 1)")
        return 1
    hsrc = hsrc.replace(old4, new4, 1)

    host.write_text(hsrc, encoding="utf-8")
    print("patched", host)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
