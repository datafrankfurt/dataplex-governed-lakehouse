# ---------------------------------------------------------------------------
# BigQuery datasets
#   finance_raw        - files loaded as delivered (all STRING), raw zone
#   finance_curated    - typed, conformed, documented tables, curated zone
#   finance_governance - data quality results and other governance output
# ---------------------------------------------------------------------------
locals {
  datasets = {
    finance_raw = {
      description    = "Raw zone: EBA and GLEIF files loaded as delivered. Not for analysis."
      classification = "public"
    }
    finance_curated = {
      description    = "Curated zone: typed, conformed and documented supervisory and reference data."
      classification = "internal"
    }
    finance_governance = {
      description    = "Governance output: data quality scan results."
      classification = "internal"
    }
  }

  # Curated tables are created here (not by SQL) so that schema, column
  # descriptions and policy tags are under version control. The load SQL
  # only TRUNCATEs and INSERTs, which keeps the policy tags in place.
  curated_tables = {
    dim_reporting_entity   = "Reporting entities (banks) with GLEIF LEI reference data. One row per LEI."
    fct_supervisory_metric = "EBA 2025 Transparency Exercise facts (other templates: capital, leverage, P&L, balance sheet). One row per bank, period, item and breakdown."
    dim_supervisory_item   = "EBA transparency item codes with labels and units."
    rpt_bank_capital_kpis  = "Capital and balance sheet KPIs per bank and reference date. Report-ready."
    fct_annual_report_fact = "Numeric facts from each listed bank's latest ESEF annual report (IFRS consolidated statements, filings.xbrl.org)."
    rpt_bank_balance_sheet = "Headline IFRS balance sheet and P&L per listed bank from its latest ESEF annual report, reconciled to EBA total assets."
    client_coverage        = "SYNTHETIC internal coverage data (relationship manager, internal rating and limit) used to demonstrate column-level security."
  }
}

resource "google_bigquery_dataset" "ds" {
  for_each                   = local.datasets
  dataset_id                 = each.key
  location                   = var.region
  description                = each.value.description
  delete_contents_on_destroy = true

  labels = {
    classification = each.value.classification
  }

  depends_on = [google_project_service.apis]
}

resource "google_bigquery_table" "curated" {
  for_each            = local.curated_tables
  dataset_id          = google_bigquery_dataset.ds["finance_curated"].dataset_id
  table_id            = each.key
  description         = each.value
  deletion_protection = false

  schema = templatefile("${path.module}/schemas/${each.key}.json.tftpl", {
    confidential = google_data_catalog_policy_tag.confidential.id
    restricted   = google_data_catalog_policy_tag.restricted.id
  })
}
