#!/usr/bin/env python3
"""Checks the ad blocker in a real browser, without any internet traffic.

A local web server plays the visited site, a harmless third party and a few
trackers from the filter list. What counts is which requests really arrive.
The trackers must not be on the HSTS preload list, or they would never arrive.
"""

import argparse
import concurrent.futures
import http.server
import json
import pathlib
import signal
import subprocess
import sys
import tempfile
import threading
import time

PAGE = """<!doctype html><title>test</title>
<script src="/first-party.js"></script>
<img src="http://cdn.harmless.test:{port}/third-party.png">
<img src="http://ad.doubleclick.net:{port}/image.png">
<script src="http://www.googletagmanager.com:{port}/script.js"></script>
<iframe src="http://tpc.googlesyndication.com:{port}/frame.html"></iframe>
<img src="/redirect">
<script>
  new WebSocket("ws://ws.hotjar.com:{port}/websocket");
  fetch("http://ib.adnxs.com:{port}/fetch", {{mode: "no-cors"}}).catch(() => 0);
  navigator.sendBeacon("http://pixel.mathtag.com:{port}/beacon", "x");
</script>
"""
WANTED = {
    "shop.test/": "the page itself",
    "shop.test/first-party.js": "first-party script",
    "shop.test/redirect": "first-party redirect",
    "cdn.harmless.test/third-party.png": "harmless third party",
}
ADS = {
    "ad.doubleclick.net/image.png": "image",
    "www.googletagmanager.com/script.js": "script",
    "tpc.googlesyndication.com/frame.html": "frame",
    "static.criteo.net/after-redirect.png": "target of a redirect",
    "ws.hotjar.com/websocket": "WebSocket",
    "ib.adnxs.com/fetch": "fetch",
    "pixel.mathtag.com/beacon": "beacon",
}


def make_server():
    arrived = set()

    class Handler(http.server.BaseHTTPRequestHandler):

        def do_GET(self):
            host = self.headers.get("Host", "").split(":")[0]
            arrived.add(host + self.path)
            port = self.server.server_address[1]
            if self.path == "/redirect":
                self.send_response(302)
                self.send_header(
                    "Location",
                    f"http://static.criteo.net:{port}/after-redirect.png")
                self.end_headers()
                return
            body = PAGE.format(port=port).encode() if self.path == "/" else b""
            self.send_response(200)
            self.send_header("Content-Type", "text/html")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        do_POST = do_GET

        def log_message(self, *args):
            pass

    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    return server, arrived


def visit(browser, allow_ads, seconds):
    """Opens the test page and returns the requests that reached the server."""
    server, arrived = make_server()
    port = server.server_address[1]
    with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as profile:
        if allow_ads:
            # The same entry the "Ads" switch of the site writes.
            prefs = pathlib.Path(profile, "Default", "Preferences")
            prefs.parent.mkdir()
            exception = {f"http://shop.test:{port},*": {"setting": 1}}
            prefs.write_text(json.dumps({"profile": {"content_settings": {
                "exceptions": {"subresource_filter": exception}}}}))
        process = subprocess.Popen(
            [browser, "--headless=new", f"--user-data-dir={profile}",
             "--no-first-run", "--host-resolver-rules=MAP * 127.0.0.1",
             f"http://shop.test:{port}/"],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        time.sleep(seconds)
        process.send_signal(signal.SIGTERM)
        try:
            process.wait(15)
        except subprocess.TimeoutExpired:
            process.kill()
    server.shutdown()
    return set(arrived)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("browser")
    parser.add_argument("--seconds", type=int, default=10)
    args = parser.parse_args()
    failed = 0

    def report(title, arrived, expected):
        nonlocal failed
        print(title)
        for request, should_arrive in expected.items():
            ok = (request in arrived) == should_arrive
            failed += not ok
            name = {**WANTED, **ADS}[request]
            state = "loaded" if request in arrived else "blocked"
            print(f"  {'ok  ' if ok else 'FAIL'} {state:8} {name} ({request})")

    with concurrent.futures.ThreadPoolExecutor() as pool:
        filtered, allowed = pool.map(
            lambda allow: visit(args.browser, allow, args.seconds),
            (False, True))
    report("Filter on:", filtered,
           {**dict.fromkeys(WANTED, True), **dict.fromkeys(ADS, False)})
    report("Ads allowed for this site:", allowed,
           dict.fromkeys({**WANTED, **ADS}, True))
    print(f"\n{failed} problems" if failed else "\nThe ad blocker works.")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
