#!/usr/bin/env bash
# Column-level security demo: the same query as two personas.
#   demo-analyst : may read curated data, but not Confidential/Restricted columns
#   demo-steward : has Fine-Grained Reader on both policy tags
# Uses service account impersonation, so one Google account is enough.
# Usage: scripts/demo_column_security.sh <project_id> [region]
set -euo pipefail
PROJECT="${1:?usage: $0 <project_id> [region]}"
REGION="${2:-europe-west3}"

run_as() {
  local persona="$1" sql="$2"
  local sa="demo-${persona}@${PROJECT}.iam.gserviceaccount.com"
  local token
  if ! token="$(gcloud auth print-access-token --impersonate-service-account="$sa" 2>/dev/null)"; then
    echo "ERROR: cannot impersonate $sa. Check demo_operator in terraform.tfvars and re-run 'make infra'." >&2
    echo "       New IAM grants can take a minute or two to apply." >&2
    exit 1
  fi
  echo "---- as ${persona} (${sa})"
  echo "     ${sql}"
  curl -s -X POST "https://bigquery.googleapis.com/bigquery/v2/projects/${PROJECT}/queries" \
    -H "Authorization: Bearer ${token}" -H "Content-Type: application/json" \
    -d "$(python3 -c 'import json,sys; print(json.dumps({"query": sys.argv[1], "useLegacySql": False, "location": sys.argv[2], "maxResults": 3}))' "$sql" "$REGION")" \
  | python3 -c '
import json, sys
r = json.load(sys.stdin)
if "error" in r:
    print("     DENIED:", r["error"]["message"][:200])
else:
    names = [f["name"] for f in r["schema"]["fields"]]
    print("     " + " | ".join(names))
    for row in r.get("rows", []):
        print("     " + " | ".join(str(c["v"]) for c in row["f"]))
'
  echo
}

PUBLIC_COLS="SELECT lei, legal_name, coverage_desk FROM finance_curated.client_coverage ORDER BY lei LIMIT 3"
SENSITIVE_COLS="SELECT lei, relationship_manager_email, internal_credit_limit_eur_mn FROM finance_curated.client_coverage ORDER BY lei LIMIT 3"

run_as analyst "$PUBLIC_COLS"
run_as analyst "$SENSITIVE_COLS"
run_as steward "$SENSITIVE_COLS"
