#!/usr/bin/env python3
"""Looks for traffic to Google in a Chromium network log.

Exit code 0: nothing was sent, 1: something was sent, 2: log not usable.
"""

import argparse
import collections
import json
import re
import sys
from urllib.parse import urlsplit

# Second level country domains such as google.co.uk and google.com.br.
GOOGLE_CC = re.compile(r"(^|\.)google\.((com?|co)\.)?[a-z]{2,3}$")
# Where the log names the other side of a lookup or connection.
HOST_KEYS = ("host", "hostname", "group_id", "group_name", "server_id")
HOST_IN_TEXT = re.compile(r"[a-z0-9_-]+(?:\.[a-z0-9_-]+)+", re.I)


def load_hosts(path):
    with open(path, encoding="utf-8") as f:
        lines = (line.strip().lower() for line in f)
        return {line for line in lines if line and not line.startswith("!")}


def load_log(path):
    with open(path, encoding="utf-8", errors="replace") as f:
        text = f.read()
    try:
        return json.loads(text)
    except json.JSONDecodeError:
        # The browser was killed before it could finish the file.
        return json.loads(text.rstrip().rstrip(",") + "]}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("netlog")
    parser.add_argument("--google-hosts", required=True)
    parser.add_argument("--sockets", help="remote addresses seen by the system")
    args = parser.parse_args()

    google = load_hosts(args.google_hosts)

    def is_google(host):
        host = (host or "").lower().rstrip(".")
        labels = host.split(".")
        return bool(GOOGLE_CC.search(host)) or any(
            ".".join(labels[i:]) in google for i in range(len(labels)))

    try:
        log = load_log(args.netlog)
        names = {v: k for k, v in log["constants"]["logEventTypes"].items()}
        events = log["events"]
    except (OSError, KeyError, json.JSONDecodeError) as error:
        print(f"The network log is not usable: {error}")
        return 2

    urls = {}  # id of a request -> every URL it went to
    sent_ids = set()
    contacted = collections.Counter()
    addresses = set()
    for event in events:
        name = names.get(event["type"], "")
        source = event["source"]["id"]
        params = event.get("params") or {}
        if name == "URL_REQUEST_START_JOB" and "url" in params:
            urls.setdefault(source, []).append(params["url"])
        if "SEND_REQUEST_HEADERS" in name:
            sent_ids.add(source)
        for key in ("address", "remote_address", "peer_address"):
            if isinstance(params.get(key), str):
                addresses.add(params[key])
        for key in HOST_KEYS:
            if isinstance(params.get(key), str):
                for host in HOST_IN_TEXT.findall(params[key]):
                    if is_google(host):
                        contacted[host.lower()] += 1

    if not urls:
        print("The network log contains no requests, so it proves nothing.")
        return 2

    sent, blocked = collections.Counter(), collections.Counter()
    for source, chain in urls.items():
        for url in chain:
            parts = urlsplit(url)
            if is_google(parts.hostname):
                target = sent if source in sent_ids else blocked
                target[f"{parts.hostname}{parts.path}"[:100]] += 1

    print(f"{len(urls)} requests in the log")
    if blocked:
        print(f"\nRequests to Google that never left the browser ({blocked.total()}):")
        for url, count in blocked.most_common():
            print(f"  {count:4}x {url}")
    if args.sockets:
        with open(args.sockets, encoding="utf-8") as f:
            seen = {line.strip() for line in f if line.strip()}
        unknown = sorted(seen - addresses)
        if unknown:
            print("\nConnections the system saw that are not in the log:")
            for address in unknown:
                print(f"        {address}")
    if sent or contacted:
        print(f"\nSENT TO GOOGLE ({sent.total()} requests):")
        for url, count in sent.most_common():
            print(f"  {count:4}x {url}")
        print("Hosts that were looked up or connected to:")
        for host, _ in contacted.most_common():
            print(f"        {host}")
        return 1
    print("\nNothing was sent to Google.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
