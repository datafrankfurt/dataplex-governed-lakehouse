#!/usr/bin/env python3
"""Build app/data/banks.json for the bank lookup app.

Usage: python3 scripts/build_app_data.py <tr_oth.csv> <lei_records.csv> <out.json> [esef_dir]

With esef_dir (output of scripts/fetch_esef.py), listed banks also get the
headline IFRS balance sheet from their latest ESEF annual report, using the
same concepts as sql/curated/07_rpt_bank_balance_sheet.sql.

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
ESEF_CONCEPTS = {
    "ifrs-full:Assets": "total_assets",
    "ifrs-full:Liabilities": "total_liabilities",
    "ifrs-full:Equity": "total_equity",
    "ifrs-full:EquityAttributableToOwnersOfParent": "equity_owners",
    "ifrs-full:CashAndBankBalancesAtCentralBanks": "cash_central_banks",
    "ifrs-full:LoansAndAdvancesToCustomers": "loans_customers",
    "ifrs-full:LoansAndAdvancesToBanks": "loans_banks",
    "ifrs-full:DepositsFromCustomers": "deposits_customers",
    "ifrs-full:DepositsFromBanks": "deposits_banks",
    "ifrs-full:ProfitLoss": "profit_loss",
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


def load_esef(esef_dir):
    """lei -> {fiscal_year_end, prior_year_end, currency, viewer_url, current{}, prior{}} in millions."""
    filings = {}
    with open(os.path.join(esef_dir, "esef_filings.csv"), newline="", encoding="utf-8") as f:
        for r in csv.DictReader(f):
            filings[(r["lei"], r["filing_id"])] = r
    out = {}
    with open(os.path.join(esef_dir, "esef_facts.csv"), newline="", encoding="utf-8") as f:
        for r in csv.DictReader(f):
            key = ESEF_CONCEPTS.get(r["concept"])
            filing = filings.get((r["lei"], r["filing_id"]))
            if not key or not filing or not r["unit"].startswith("iso4217:"):
                continue
            fye = filing["period_end"][:10]
            end = dt.date.fromisoformat(r["period_end"])
            start = dt.date.fromisoformat(r["period_start"]) if r["period_start"] else None
            is_flow = key == "profit_loss"
            if is_flow != (start is not None):
                continue
            if is_flow and not 350 <= (end - start).days <= 380:
                continue
            gap = (dt.date.fromisoformat(fye) - end).days
            slot = "current" if gap == 0 else "prior" if 350 <= gap <= 380 else None
            if not slot:
                continue
            bank = out.setdefault(r["lei"], {
                "fiscal_year_end": fye, "prior_year_end": None, "currency": None,
                "viewer_url": filing.get("viewer_url") or None, "current": {}, "prior": {},
            })
            if slot == "prior" and not is_flow:
                bank["prior_year_end"] = r["period_end"]
            if key == "total_assets" and slot == "current":
                bank["currency"] = r["unit"].split(":", 1)[1]
            value = num(r["value"])
            if value is not None:
                bank[slot].setdefault(key, round(value / 1e6, 1))
    return out


def main(eba_csv, gleif_csv, out_json, esef_dir=None):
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

    esef = load_esef(esef_dir) if esef_dir and os.path.exists(os.path.join(esef_dir, "esef_filings.csv")) else {}

    banks = []
    dates = sorted({d for (_, d) in facts})
    for lei in sorted(nsa):
        periods = [{"date": d, **facts[(lei, d)]} for d in dates if (lei, d) in facts]
        e = entities.get(lei, {})
        banks.append({"lei": lei, "nsa": nsa[lei], "name": e.get("name") or lei, **{k: v for k, v in e.items() if k != "name"},
                      "periods": periods, "annual_report": esef.get(lei)})

    out = {
        "meta": {
            "built_at": dt.datetime.now(dt.timezone.utc).strftime("%Y-%m-%d"),
            "eba_reference_dates": dates,
            "gleif_publish_date": gleif_date,
            "esef_bank_count": len([b for b in banks if b.get("annual_report")]),
            "bank_count": len(banks),
            "sources": {
                "eba": "https://www.eba.europa.eu/risk-and-data-analysis/risk-analysis/eu-wide-transparency-exercise",
                "eba_terms": "https://eba.europa.eu/legal-notice",
                "gleif": "https://www.gleif.org/en/lei-data/gleif-golden-copy",
                "gleif_terms": "https://www.gleif.org/en/meta/lei-data-terms-of-use",
                "esef": "https://filings.xbrl.org/docs/about",
            },
        },
        "banks": banks,
    }
    os.makedirs(os.path.dirname(out_json) or ".", exist_ok=True)
    with open(out_json, "w", encoding="utf-8") as f:
        json.dump(out, f, ensure_ascii=False, separators=(",", ":"))
    print(f"Wrote {len(banks)} banks, {len(dates)} reference dates to {out_json}")


if __name__ == "__main__":
    if len(sys.argv) not in (4, 5):
        sys.exit(__doc__)
    main(*sys.argv[1:])
