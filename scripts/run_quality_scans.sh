#!/usr/bin/env bash
# Run all data quality and profile scans once and wait for them to finish.
# Usage: scripts/run_quality_scans.sh <project_id> [region]
set -euo pipefail
PROJECT="${1:?usage: $0 <project_id> [region]}"
REGION="${2:-europe-west3}"

SCANS=(dq-dim-reporting-entity dq-fct-supervisory-metric dq-rpt-bank-capital-kpis dq-rpt-bank-balance-sheet
       profile-dim-reporting-entity profile-rpt-bank-capital-kpis)

for scan in "${SCANS[@]}"; do
  echo "Starting $scan"
  gcloud dataplex datascans run "$scan" --location="$REGION" --project="$PROJECT" --format="value(job.name)"
done

echo
echo "Scans are running (usually 2 to 5 minutes). Results:"
echo "  Console: BigQuery > table > Data quality / Data profile tabs"
echo "  SQL:     SELECT * FROM \`$PROJECT.finance_governance.dq_results\` ORDER BY job_start_time DESC"
