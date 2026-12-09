import os
import time
import urllib.request
import urllib.error

from prometheus_client import Gauge, start_http_server

# Settings from outside, with safe defaults
URLS = os.environ.get("URLS", "https://www.google.com").split(",")
INTERVAL = int(os.environ.get("INTERVAL_SECONDS", "30"))
PORT = int(os.environ.get("PORT", "8000"))

# The dials (one per URL, thanks to the "url" label)
UP = Gauge("pulse_up", "1 if the URL returned HTTP 200, else 0", ["url"])
STATUS = Gauge("pulse_http_status", "Last HTTP status code (0 = no connection)", ["url"])
LATENCY = Gauge("pulse_latency_seconds", "Response time of the last check", ["url"])


# JOB: paste your check() function from lambda/checker/handler.py here,
def check(url):
    """Fetch one URL. Return (status, latency in ms)."""
    start = time.monotonic()
    try:
        with urllib.request.urlopen(url, timeout=10) as resp:
            status = resp.status
    except urllib.error.HTTPError as err:
        status = err.code            # 1. the error carries the HTTP code (look up: HTTPError attributes)
    except Exception:
        status = 0               # 2. "no connection at all" (remember curl's 000?)
    latency_s = time.monotonic() - start
    return status, latency_s
#      then change ONE line so latency is returned in SECONDS, not milliseconds.


def main():
    start_http_server(PORT)
    print(f"pulse-exporter listening on :{PORT}, checking {len(URLS)} URLs every {INTERVAL}s", flush=True)
    while True:
        for url in URLS:
            status, latency = check(url)
            UP.labels(url=url).set(1 if status == 200 else 0)        # B1: the healthy status code
            STATUS.labels(url=url).set(status)
            LATENCY.labels(url=url).set(latency)
        time.sleep(INTERVAL)                                               # B2: which setting holds the wait time?


if __name__ == "__main__":
    main()
