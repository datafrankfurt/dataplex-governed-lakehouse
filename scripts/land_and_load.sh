#!/usr/bin/env bash
# Land the downloaded files in the raw bucket, load them as-delivered into
# finance_raw (all STRING), then build the curated tables with SQL.
# Usage: scripts/land_and_load.sh <project_id>
set -euo pipefail
cd "$(dirname "$0")/.."

PROJECT="${1:?usage: $0 <project_id>}"
BUCKET="gs://${PROJECT}-finance-raw"
LOAD_DATE="$(date -u +%Y-%m-%d)"
EBA_DIR="data/raw/eba/transparency_2025"
GLEIF_FILE="data/raw/gleif/lei_records.csv"

echo "== 1. Land files in the raw zone ($BUCKET)"
gcloud storage cp "$EBA_DIR"/* "$BUCKET/eba/transparency_2025/" --project "$PROJECT"
gcloud storage cp "$GLEIF_FILE" "$BUCKET/gleif/lei_records/load_date=$LOAD_DATE/lei_records.csv" --project "$PROJECT"

echo "== 2. Load as-delivered into finance_raw"
EBA_OTH_SCHEMA="lei_code:STRING,nsa:STRING,period:STRING,item:STRING,label:STRING,assets_fv:STRING,assets_stages:STRING,exposure:STRING,financial_instruments:STRING,amount:STRING,fin_end_year:STRING,n_quarters:STRING,template_row:STRING,template_column:STRING,sheet:STRING"
bq --project_id="$PROJECT" load --replace --source_format=CSV --skip_leading_rows=1 \
  --allow_quoted_newlines --encoding=UTF-8 \
  finance_raw.eba_tr_oth "$BUCKET/eba/transparency_2025/tr_oth.csv" "$EBA_OTH_SCHEMA"

# Credit risk, market risk and sovereign files are landed for later use.
for t in cre mrk sov; do
  bq --project_id="$PROJECT" load --replace --source_format=CSV --skip_leading_rows=1 \
    --allow_quoted_newlines --autodetect \
    "finance_raw.eba_tr_${t}" "$BUCKET/eba/transparency_2025/tr_${t}.csv" \
    || echo "WARNING: could not load tr_${t}.csv (not needed by the curated layer)"
done

GLEIF_SCHEMA="$(head -1 "$GLEIF_FILE" | tr -d '\r' | sed 's/,/:STRING,/g; s/$/:STRING/')"
bq --project_id="$PROJECT" load --replace --source_format=CSV --skip_leading_rows=1 \
  --allow_quoted_newlines --encoding=UTF-8 \
  finance_raw.gleif_lei_records "$BUCKET/gleif/lei_records/load_date=$LOAD_DATE/lei_records.csv" "$GLEIF_SCHEMA"

echo "== 3. Build curated tables (lineage is captured automatically)"
for sql in sql/curated/*.sql; do
  echo "   $sql"
  bq --project_id="$PROJECT" query --quiet --use_legacy_sql=false < "$sql"
done

bq --project_id="$PROJECT" query --use_legacy_sql=false --format=pretty \
  'SELECT table_id, row_count FROM finance_curated.__TABLES__ ORDER BY table_id'
