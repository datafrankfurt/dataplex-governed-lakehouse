#!/usr/bin/env python3
"""Build app/data/banks.json for the bank lookup app.

Usage: python3 scripts/build_app_data.py <tr_oth.csv> <lei_records.csv> <out.json>

Uses the same EBA item codes and the same "no breakdown" filter as
sql/curated/04_rpt_bank_capital_kpis.sql, and the GLEIF fields of
dim_reporting_entity. Only public EBA and GLEIF data goes into the file:
the synthetic client_coverage table is never used here.
"""
import csv
import datetime as dt
import json
import os
import re
import sys
from collections import defaultdict
from decimal import Decimal, InvalidOperation

ITEMS = {
    "2520140": "cet1_ratio",
    "2520146": "cet1_ratio_fully_loaded",
    "2520141": "tier1_ratio",
    "2520142": "total_capital_ratio",
    "2520138": "trea_eur_mn",
    "2520905": "leverage_ratio",
    "2521010": "total_assets_eur_mn",
    "2520335": "profit_or_loss_eur_mn",
}
BREAKDOWNS = ("ASSETS_FV", "ASSETS_Stages", "Exposure", "Financial_instruments")


def num(value):
    try:
        return float(Decimal(value.strip())) if value and value.strip() else None
    except InvalidOperation:
        return None


def ref_date(period):
    year, month = int(period[:4]), int(period[4:6])
    nxt = dt.date(year + (month == 12), month % 12 + 1, 1)
    return (nxt - dt.timedelta(days=1)).isoformat()


def main(eba_csv, gleif_csv, out_json):
    facts = defaultdict(dict)   # (lei, date) -> {kpi: value}
    nsa = {}
    with open(eba_csv, newline="", encoding="utf-8-sig") as f:
        for row in csv.DictReader(f):
            lei, item, period = row["LEI_Code"].strip(), row["Item"].strip(), row["Period"].strip()
            if not re.fullmatch(r"[A-Z0-9]{20}", lei) or lei == "X" * 20 or item not in ITEMS or len(period) != 6:
                continue
            if any((row.get(b) or "0").strip() not in ("0", "") for b in BREAKDOWNS):
                continue
            key = (lei, ref_date(period))
            value = num(row["Amount"])
            if value is not None:
                facts[key][ITEMS[item]] = value
            if item == "2520335":
                facts[key]["pl_quarters"] = int(num(row.get("n_quarters")) or 0) or None
            nsa.setdefault(lei, row["NSA"].strip())

    entities = {}
    gleif_date = None
    with open(gleif_csv, newline="", encoding="utf-8") as f:
        for r in csv.DictReader(f):
            gleif_date = gleif_date or r.get("gleif_publish_date")
            entities[r["lei"]] = {
                "name": r["legal_name"],
                "legal_form": r["legal_form_code"],
                "city": r["legal_address_city"],
                "country": r["legal_address_country"],
                "jurisdiction": r["jurisdiction"],
                "status": r["registration_status"],
                "entity_status": r["entity_status"],
                "next_renewal": r["next_renewal_date"],
                "bic": [b for b in r["bic"].split(";") if b],
                "parent_lei": r["ultimate_parent_lei"] or None,
                "parent_name": r["ultimate_parent_name"] or None,
            }

    banks = []
    dates = sorted({d for (_, d) in facts})
    for lei in sorted(nsa):
        periods = [{"date": d, **facts[(lei, d)]} for d in dates if (lei, d) in facts]
        e = entities.get(lei, {})
        banks.append({"lei": lei, "nsa": nsa[lei], "name": e.get("name") or lei, **{k: v for k, v in e.items() if k != "name"},
                      "periods": periods})

    out = {
        "meta": {
            "built_at": dt.datetime.now(dt.timezone.utc).strftime("%Y-%m-%d"),
            "eba_reference_dates": dates,
            "gleif_publish_date": gleif_date,
            "bank_count": len(banks),
            "sources": {
                "eba": "https://www.eba.europa.eu/risk-and-data-analysis/risk-analysis/eu-wide-transparency-exercise",
                "eba_terms": "https://eba.europa.eu/legal-notice",
                "gleif": "https://www.gleif.org/en/lei-data/gleif-golden-copy",
                "gleif_terms": "https://www.gleif.org/en/meta/lei-data-terms-of-use",
            },
        },
        "banks": banks,
    }
    os.makedirs(os.path.dirname(out_json) or ".", exist_ok=True)
    with open(out_json, "w", encoding="utf-8") as f:
        json.dump(out, f, ensure_ascii=False, separators=(",", ":"))
    print(f"Wrote {len(banks)} banks, {len(dates)} reference dates to {out_json}")


if __name__ == "__main__":
    if len(sys.argv) != 4:
        sys.exit(__doc__)
    main(*sys.argv[1:])
