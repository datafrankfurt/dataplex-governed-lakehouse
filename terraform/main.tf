# ---------------------------------------------------------------------------
# APIs
# ---------------------------------------------------------------------------
locals {
  services = [
    "cloudresourcemanager.googleapis.com",
    "iam.googleapis.com",
    "storage.googleapis.com",
    "bigquery.googleapis.com",
    "bigquerydatapolicy.googleapis.com",
    "datacatalog.googleapis.com", # policy tag taxonomies (column-level security)
    "dataplex.googleapis.com",    # lakes, zones, Knowledge Catalog, data scans, glossary
    "datalineage.googleapis.com", # automatic lineage for BigQuery jobs
  ]

  glossary_spec = yamldecode(file("${path.module}/../metadata/glossary.yaml"))
}

resource "google_project_service" "apis" {
  for_each           = toset(local.services)
  service            = each.value
  disable_on_destroy = false
}

data "google_project" "this" {
  project_id = var.project_id
  depends_on = [google_project_service.apis]
}
