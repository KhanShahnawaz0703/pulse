import os
import time
import urllib.request
import urllib.error
from datetime import datetime, timezone

import boto3

# Settings come from OUTSIDE the code (Terraform will set these)
table = boto3.resource("dynamodb").Table(os.environ["TABLE_NAME"])
urls = os.environ["URLS"].split(",")      # "a,b,c" -> ["a", "b", "c"]
retention_days = int(os.environ["RETENTION_DAYS"])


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
    latency_ms = int((time.monotonic() - start) * 1000)
    return status, latency_ms


def handler(event, context):
    """Lambda rings this bell every time the timer fires."""
    now = datetime.now(timezone.utc).isoformat()
    expires_at = int(time.time()) + retention_days * 24 * 60 * 60
    for url in urls:
        status, latency_ms = check(url)
        table.put_item(Item={
            "url": url,             # 3. your table's partition key name
            "check_at": now,             # 4. your table's sort key name: EXACT spelling!
            "status": status,
            "latency_ms": latency_ms,
            "expires_at": expires_at,
        })
        print(f"{status} {latency_ms}ms {url}")
    return {"checked": len(urls)}   # 5. how many URLs did we check? (which list?)
