#!/usr/bin/env bash
# Download the public source files into ./data/raw (git-ignored).
#   EBA 2025 EU-wide Transparency Exercise (final edition of the exercise)
#   GLEIF LEI records for every bank in the EBA sample
set -euo pipefail
cd "$(dirname "$0")/.."

EBA_BASE="https://www.eba.europa.eu/assets/TE2025/Full_database/883401"
EBA_DIR="data/raw/eba/transparency_2025"
GLEIF_DIR="data/raw/gleif"
mkdir -p "$EBA_DIR" "$GLEIF_DIR"

# tr_oth = capital, leverage, P&L, balance sheet (used by the curated layer)
# tr_cre / tr_mrk / tr_sov = credit risk, market risk, sovereign exposures (landed raw only)
for f in tr_oth.csv tr_cre.csv tr_mrk.csv tr_sov.csv SDD.xlsx TR_Metadata.xlsx; do
  if [[ -s "$EBA_DIR/$f" && -z "${FORCE:-}" ]]; then
    echo "EBA $f already downloaded (FORCE=1 to refresh)"
    continue
  fi
  echo "Downloading EBA $f"
  curl -fsSL --retry 3 -o "$EBA_DIR/$f.part" "$EBA_BASE/$f" && mv "$EBA_DIR/$f.part" "$EBA_DIR/$f"
done

if [[ -s "$GLEIF_DIR/lei_records.csv" && -z "${FORCE:-}" ]]; then
  echo "GLEIF lei_records.csv already downloaded (FORCE=1 to refresh)"
else
  echo "Fetching GLEIF reference data"
  python3 scripts/fetch_gleif.py "$EBA_DIR/tr_oth.csv" "$GLEIF_DIR/lei_records.csv"
fi

ESEF_DIR="data/raw/esef"
if [[ -s "$ESEF_DIR/esef_filings.csv" && -z "${FORCE:-}" ]]; then
  echo "ESEF annual reports already downloaded (FORCE=1 to refresh)"
else
  echo "Fetching ESEF annual reports from filings.xbrl.org (listed banks only, several minutes)"
  python3 scripts/fetch_esef.py "$EBA_DIR/tr_oth.csv" "$ESEF_DIR"
fi

ls -lh "$EBA_DIR" "$GLEIF_DIR" "$ESEF_DIR"
