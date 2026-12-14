#!/usr/bin/env python3
"""Attach governance and critical-data-element aspects to the curated tables.

Usage: python3 scripts/apply_catalog_aspects.py <project_id> [region] [catalog_location]

Reads metadata/table_aspects.yaml and patches the Knowledge Catalog entry of
each BigQuery table through the Dataplex REST API. Needs PyYAML and an
authenticated gcloud CLI. Safe to re-run: aspects are replaced, not duplicated.
"""
import json
import pathlib
import subprocess
import sys
import urllib.error
import urllib.parse
import urllib.request

import yaml

ROOT = pathlib.Path(__file__).resolve().parent.parent
DATASET = "finance_curated"


def token():
    return subprocess.check_output(["gcloud", "auth", "print-access-token"], text=True).strip()


def patch_entry(entry_name, aspects, access_token):
    query = urllib.parse.urlencode(
        [("updateMask", "aspects")] + [("aspectKeys", key) for key in aspects]
    )
    url = f"https://dataplex.googleapis.com/v1/{entry_name}?{query}"
    body = json.dumps({"name": entry_name, "aspects": aspects}).encode()
    req = urllib.request.Request(url, data=body, method="PATCH", headers={
        "Authorization": f"Bearer {access_token}",
        "Content-Type": "application/json",
    })
    try:
        with urllib.request.urlopen(req, timeout=60) as resp:
            return resp.status
    except urllib.error.HTTPError as err:
        sys.exit(f"Failed on {entry_name}: {err.code} {err.read().decode()[:500]}")


def main(project, region="europe-west3", catalog_location="global"):
    spec = yaml.safe_load((ROOT / "metadata" / "table_aspects.yaml").read_text())
    defaults = spec.get("defaults", {})
    governance_key = f"{project}.{catalog_location}.governance"
    cde_key = f"{project}.{catalog_location}.critical-data-element"
    access_token = token()

    for table, cfg in spec["tables"].items():
        entry = (
            f"projects/{project}/locations/{region}/entryGroups/@bigquery/entries/"
            f"bigquery.googleapis.com/projects/{project}/datasets/{DATASET}/tables/{table}"
        )
        aspects = {governance_key: {"data": {**defaults, **cfg["governance"]}}}
        for column, rationale in (cfg.get("critical_data_elements") or {}).items():
            aspects[f"{cde_key}@Schema.{column}"] = {"data": {
                "is_cde": True,
                "rationale": rationale,
                "bcbs239_principles": "P3 Accuracy and integrity; P4 Completeness",
            }}
        patch_entry(entry, aspects, access_token)
        print(f"{table}: {len(aspects)} aspect(s) applied")


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    main(*sys.argv[1:])
