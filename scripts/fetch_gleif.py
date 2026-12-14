#!/usr/bin/env python3
"""Fetch GLEIF LEI reference data for every bank in the EBA transparency file.

Usage: python3 scripts/fetch_gleif.py data/raw/eba/2025/tr_oth.csv data/raw/gleif/lei_records.csv

Standard library only. Uses the public GLEIF API (no key needed, CC0 data).
The API allows 60 requests per minute, so the script paces itself.
"""
import csv
import json
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

API = "https://api.gleif.org/api/v1"
BATCH = 100          # LEIs per filter request
PAUSE_SECONDS = 1.1  # stay under 60 requests per minute

FIELDS = [
    "lei", "legal_name", "legal_name_language", "legal_form_code", "entity_category",
    "entity_status", "jurisdiction",
    "legal_address_line", "legal_address_city", "legal_address_region",
    "legal_address_postal_code", "legal_address_country",
    "hq_address_line", "hq_city", "hq_postal_code", "hq_country",
    "registration_status", "initial_registration_date", "last_update_date",
    "next_renewal_date", "managing_lou", "corroboration_level", "bic",
    "ultimate_parent_lei", "ultimate_parent_name", "gleif_publish_date",
]


def get(url):
    req = urllib.request.Request(url, headers={"Accept": "application/vnd.api+json"})
    for attempt in range(5):
        try:
            with urllib.request.urlopen(req, timeout=60) as resp:
                return json.load(resp)
        except urllib.error.HTTPError as err:
            if err.code == 404:
                return None
            if err.code == 429 or err.code >= 500:
                time.sleep(10 * (attempt + 1))
                continue
            raise
        finally:
            time.sleep(PAUSE_SECONDS)
    raise RuntimeError(f"Giving up on {url}")


def day(value):
    """'2012-06-05T22:00:00Z' -> '2012-06-05'."""
    return (value or "")[:10]


def first_line(address):
    lines = (address or {}).get("addressLines") or []
    return lines[0] if lines else ""


def flatten(record, publish_date):
    a = record["attributes"]
    e, r = a["entity"], a["registration"]
    legal, hq = e.get("legalAddress") or {}, e.get("headquartersAddress") or {}
    return {
        "lei": a["lei"],
        "legal_name": (e.get("legalName") or {}).get("name", ""),
        "legal_name_language": (e.get("legalName") or {}).get("language", ""),
        "legal_form_code": (e.get("legalForm") or {}).get("id", ""),
        "entity_category": e.get("category") or "",
        "entity_status": e.get("status") or "",
        "jurisdiction": e.get("jurisdiction") or "",
        "legal_address_line": first_line(legal),
        "legal_address_city": legal.get("city") or "",
        "legal_address_region": legal.get("region") or "",
        "legal_address_postal_code": legal.get("postalCode") or "",
        "legal_address_country": legal.get("country") or "",
        "hq_address_line": first_line(hq),
        "hq_city": hq.get("city") or "",
        "hq_postal_code": hq.get("postalCode") or "",
        "hq_country": hq.get("country") or "",
        "registration_status": r.get("status") or "",
        "initial_registration_date": day(r.get("initialRegistrationDate")),
        "last_update_date": day(r.get("lastUpdateDate")),
        "next_renewal_date": day(r.get("nextRenewalDate")),
        "managing_lou": r.get("managingLou") or "",
        "corroboration_level": r.get("corroborationLevel") or "",
        "bic": ";".join(a.get("bic") or []),
        "ultimate_parent_lei": "",
        "ultimate_parent_name": "",
        "gleif_publish_date": publish_date,
    }


def main(eba_csv, out_csv):
    with open(eba_csv, newline="", encoding="utf-8-sig") as f:
        leis = sorted({row["LEI_Code"].strip() for row in csv.DictReader(f) if row.get("LEI_Code")})
    print(f"{len(leis)} distinct LEIs in {eba_csv}")

    rows, links = {}, {}
    for i in range(0, len(leis), BATCH):
        chunk = leis[i:i + BATCH]
        query = urllib.parse.urlencode({"filter[lei]": ",".join(chunk), "page[size]": 200})
        payload = get(f"{API}/lei-records?{query}") or {}
        publish = day(((payload.get("meta") or {}).get("goldenCopy") or {}).get("publishDate"))
        for rec in payload.get("data", []):
            rows[rec["attributes"]["lei"]] = flatten(rec, publish)
            parent_links = rec.get("relationships", {}).get("ultimate-parent", {}).get("links", {})
            links[rec["attributes"]["lei"]] = parent_links.get("lei-record") or parent_links.get("related")
        print(f"  fetched {min(i + BATCH, len(leis))}/{len(leis)}")

    missing = [lei for lei in leis if lei not in rows]
    if missing:
        print(f"WARNING: {len(missing)} LEIs not found in GLEIF: {', '.join(missing[:10])}")

    with_parent = [lei for lei, url in links.items() if url]
    print(f"Resolving ultimate parents for {len(with_parent)} entities (about 1 second each)")
    for lei in with_parent:
        parent = get(links[lei])
        if parent and parent.get("data"):
            p = parent["data"]["attributes"]
            rows[lei]["ultimate_parent_lei"] = p["lei"]
            rows[lei]["ultimate_parent_name"] = p["entity"]["legalName"]["name"]

    with open(out_csv, "w", newline="", encoding="utf-8") as f:
        writer = csv.DictWriter(f, fieldnames=FIELDS)
        writer.writeheader()
        writer.writerows(rows[lei] for lei in leis if lei in rows)
    print(f"Wrote {len(rows)} records to {out_csv}")


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    main(sys.argv[1], sys.argv[2])
