#!/usr/bin/env python3
"""Fetch the latest ESEF annual report (IFRS, xBRL-JSON) for each bank in the EBA sample.

Usage: python3 scripts/fetch_esef.py <tr_oth.csv> <out_dir>

Source: filings.xbrl.org, run by XBRL International ("At present, there are no
restrictions on the ways that the data can be used"). Only listed companies file
ESEF reports, so unlisted banks have no row.

Writes two CSVs to <out_dir>:
  esef_filings.csv  one row per bank: the filing used (id, period end, links)
  esef_facts.csv    every numeric, non-dimensional fact of that filing
                    (concept, period, unit, value): the face of the statements
Standard library only.
"""
import csv
import datetime as dt
import json
import os
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

API = "https://filings.xbrl.org"
# filings.xbrl.org asks API users to identify themselves in the user agent.
HEADERS = {
    "User-Agent": "dataplex-governed-lakehouse (+https://github.com/datafrankfurt/dataplex-governed-lakehouse)",
    "Accept": "application/vnd.api+json, application/json",
}
PAUSE_SECONDS = 1.0
TIME_BUDGET_SECONDS = int(os.environ.get("ESEF_TIME_BUDGET", "2400"))  # stop cleanly after 40 min
BASE_DIMENSIONS = {"concept", "entity", "period", "unit", "language"}

FILING_FIELDS = ["lei", "filing_id", "entity_name", "country", "period_end", "date_added",
                 "json_url", "viewer_url", "package_url", "error_count"]
FACT_FIELDS = ["lei", "filing_id", "concept", "period_start", "period_end", "unit", "value", "decimals"]


def get_json(url):
    req = urllib.request.Request(url, headers=HEADERS)
    for attempt in range(3):
        try:
            with urllib.request.urlopen(req, timeout=120) as resp:
                return json.load(resp)
        except urllib.error.HTTPError as err:
            if err.code == 404:
                return None
            if err.code == 429 or err.code >= 500:
                time.sleep(15 * (attempt + 1))
                continue
            raise
        except urllib.error.URLError:
            time.sleep(15 * (attempt + 1))
        finally:
            time.sleep(PAUSE_SECONDS)
    print(f"  giving up on {url}")
    return None


def absolute(path):
    if not path:
        return ""
    return path if path.startswith("http") else API + path


def latest_filing(lei):
    query = urllib.parse.urlencode({"filter[entity.identifier]": lei, "sort": "-period_end", "page[size]": 10})
    payload = get_json(f"{API}/api/filings?{query}") or {}
    filings = [f for f in payload.get("data", []) if (f.get("attributes") or {}).get("json_url")]
    if not filings:
        return None
    # Several language versions of the same report can exist: keep the latest
    # period, then prefer the one with the fewest validation errors.
    filings.sort(key=lambda f: (f["attributes"].get("period_end") or "",
                                -(f["attributes"].get("error_count") or 0)), reverse=True)
    return filings[0]


def to_date(value, is_end):
    """xBRL-JSON uses midnight at the start of the next day for period ends."""
    stamp = dt.datetime.fromisoformat(value.replace("Z", ""))
    if is_end and stamp.time() == dt.time(0, 0):
        stamp -= dt.timedelta(days=1)
    return stamp.date().isoformat()


def numeric_facts(report, lei, filing_id):
    for fact in (report.get("facts") or {}).values():
        dims = fact.get("dimensions") or {}
        if set(dims) - BASE_DIMENSIONS or "unit" not in dims or "period" not in dims:
            continue  # skip breakdowns (axes) and non-numeric facts
        value = fact.get("value")
        if value is None or not re.fullmatch(r"-?\d+(\.\d+)?", str(value).strip()):
            continue
        period = dims["period"]
        start, end = (period.split("/") + [None])[:2] if "/" in period else (None, period)
        yield {
            "lei": lei,
            "filing_id": filing_id,
            "concept": dims["concept"],
            "period_start": to_date(start, False) if start else "",
            "period_end": to_date(end, True),
            "unit": dims["unit"],
            "value": str(value).strip(),
            "decimals": fact.get("decimals", ""),
        }


def main(eba_csv, out_dir):
    with open(eba_csv, newline="", encoding="utf-8-sig") as f:
        leis = sorted({r["LEI_Code"].strip() for r in csv.DictReader(f)
                       if re.fullmatch(r"[A-Z0-9]{18}[0-9]{2}", (r.get("LEI_Code") or "").strip())})
    print(f"{len(leis)} LEIs to look up on filings.xbrl.org")
    os.makedirs(out_dir, exist_ok=True)

    filings_out = open(os.path.join(out_dir, "esef_filings.csv"), "w", newline="", encoding="utf-8")
    facts_out = open(os.path.join(out_dir, "esef_facts.csv"), "w", newline="", encoding="utf-8")
    fw = csv.DictWriter(filings_out, fieldnames=FILING_FIELDS)
    xw = csv.DictWriter(facts_out, fieldnames=FACT_FIELDS)
    fw.writeheader()
    xw.writeheader()

    found = 0
    started = time.monotonic()
    for i, lei in enumerate(leis, 1):
        if time.monotonic() - started > TIME_BUDGET_SECONDS:
            print(f"Time budget reached after {i - 1} of {len(leis)} LEIs; stopping with what we have.")
            break
        t0 = time.monotonic()
        filing = latest_filing(lei)
        if not filing:
            print(f"  [{i}/{len(leis)}] {lei}: no ESEF filing", flush=True)
            continue
        a = filing["attributes"]
        filing_id = str(a.get("fxo_id") or filing.get("id"))
        report = get_json(absolute(a["json_url"]))
        if not report:
            print(f"  {lei}: filing found but xBRL-JSON not readable")
            continue
        n = 0
        for row in numeric_facts(report, lei, filing_id):
            xw.writerow(row)
            n += 1
        fw.writerow({
            "lei": lei,
            "filing_id": filing_id,
            "entity_name": ((report.get("documentInfo") or {}).get("entityName") or ""),
            "country": a.get("country") or "",
            "period_end": a.get("period_end") or "",
            "date_added": (a.get("date_added") or "")[:10],
            "json_url": absolute(a.get("json_url")),
            "viewer_url": absolute(a.get("viewer_url")),
            "package_url": absolute(a.get("package_url")),
            "error_count": a.get("error_count") if a.get("error_count") is not None else "",
        })
        found += 1
        filings_out.flush()
        facts_out.flush()
        print(f"  [{i}/{len(leis)}] {lei}: period end {a.get('period_end')}, {n} facts, {time.monotonic() - t0:.0f}s", flush=True)

    filings_out.close()
    facts_out.close()
    print(f"ESEF filings found for {found} of {len(leis)} banks (only listed banks file ESEF)")


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    main(*sys.argv[1:])
