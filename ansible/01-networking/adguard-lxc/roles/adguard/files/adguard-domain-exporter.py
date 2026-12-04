#!/usr/bin/env python3
"""Count AdGuard Home queries per client and domain, for Prometheus.

The AdGuard exporter reports top domains and top clients separately; only the query log
links the two, so this pages it and serves a counter per (client, domain, blocked).
"""

import base64
import json
import os
import ssl
import sys
import threading
import time
import urllib.parse
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

SERVER = os.environ["ADGUARD_SERVERS"].split(",")[0].rstrip("/")
AUTH = "Basic " + base64.b64encode(
    f'{os.environ["ADGUARD_USERNAMES"]}:{os.environ["ADGUARD_PASSWORDS"]}'.encode()).decode()
PORT = int(os.environ.get("DOMAIN_EXPORTER_PORT", "9619"))
INTERVAL = 30
PAGE = 500
# A series unseen this long is dropped, so one-off names do not accumulate for ever.
EXPIRY = 24 * 3600

counts = {}
seen = {}
errors = 0
lock = threading.Lock()


def fetch(older_than):
    query = {"limit": PAGE, "response_status": "all"}
    if older_than:
        query["older_than"] = older_than
    req = urllib.request.Request(
        f"{SERVER}/control/querylog?{urllib.parse.urlencode(query)}",
        headers={"Authorization": AUTH})
    with urllib.request.urlopen(req, timeout=20, context=ssl.create_default_context()) as r:
        return json.load(r)


def stamp(value):
    """Make RFC 3339 times comparable as strings: AdGuard trims trailing zeros."""
    head, _, frac = value.rstrip("Z").partition(".")
    return f"{head}.{frac.ljust(9, '0')}"


def collect(last):
    """Return entries newer than `last`, oldest first, and the newest timestamp seen."""
    fresh, older_than = [], ""
    while True:
        page = fetch(older_than)
        data = page.get("data") or []
        new = [e for e in data if stamp(e["time"]) > last]
        fresh.extend(new)
        # On the first pass only the newest page is read: the past is not backfilled.
        if not last or len(new) < len(data) or not data or not page.get("oldest"):
            break
        older_than = page["oldest"]
    newest = max((stamp(e["time"]) for e in fresh), default=last)
    return reversed(fresh), newest


def loop():
    global errors
    last = ""
    while True:
        try:
            entries, newest = collect(last)
            now = time.time()
            with lock:
                if last:
                    for e in entries:
                        name = (e.get("question") or {}).get("name", "").rstrip(".").lower()
                        if not name:
                            continue
                        key = (e.get("client", ""), name,
                               "true" if e.get("reason", "").startswith("Filtered") else "false")
                        counts[key] = counts.get(key, 0) + 1
                        seen[key] = now
                for key in [k for k, t in seen.items() if now - t > EXPIRY]:
                    del counts[key], seen[key]
            last = newest
        except Exception as exc:
            errors += 1
            print(f"query log read failed: {exc!r}", file=sys.stderr, flush=True)
        time.sleep(INTERVAL)


def esc(value):
    return value.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n")


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path != "/metrics":
            self.send_error(404)
            return
        lines = ["# TYPE adguard_client_domain_queries_total counter"]
        with lock:
            for (client, domain, blocked), n in counts.items():
                lines.append(f'adguard_client_domain_queries_total{{client="{esc(client)}",'
                             f'domain="{esc(domain)}",blocked="{blocked}"}} {n}')
        lines += ["# TYPE adguard_domain_exporter_errors_total counter",
                  f"adguard_domain_exporter_errors_total {errors}"]
        body = ("\n".join(lines) + "\n").encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/plain; version=0.0.4")
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


threading.Thread(target=loop, daemon=True).start()
ThreadingHTTPServer(("", PORT), Handler).serve_forever()
