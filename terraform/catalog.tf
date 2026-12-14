# ---------------------------------------------------------------------------
# Knowledge Catalog (formerly Dataplex Universal Catalog): aspect types,
# business glossary and term-to-column links.
# ---------------------------------------------------------------------------

# Table-level governance metadata: owner, steward, source, refresh,
# classification. Attached to tables by scripts/apply_catalog_aspects.py.
resource "google_dataplex_aspect_type" "governance" {
  aspect_type_id = "governance"
  location       = var.catalog_location
  display_name   = "Governance"
  description    = "Ownership, source, refresh frequency and classification of a data asset."

  metadata_template = jsonencode({
    name = "governance"
    type = "record"
    recordFields = [
      { name = "data_owner", type = "string", index = 1, constraints = { required = true },
      annotations = { displayName = "Data owner", description = "Accountable business owner (e-mail)." } },
      { name = "data_steward", type = "string", index = 2, constraints = { required = true },
      annotations = { displayName = "Data steward", description = "Responsible for definitions and quality (e-mail)." } },
      { name = "source_system", type = "string", index = 3,
      annotations = { displayName = "Source system" } },
      { name        = "refresh_frequency", type = "enum", index = 4,
        annotations = { displayName = "Refresh frequency" },
        enumValues = [
          { name = "DAILY", index = 1 },
          { name = "MONTHLY", index = 2 },
          { name = "QUARTERLY", index = 3 },
          { name = "ANNUAL", index = 4 },
          { name = "AD_HOC", index = 5 },
      ] },
      { name        = "data_classification", type = "enum", index = 5, constraints = { required = true },
        annotations = { displayName = "Data classification", description = "Highest classification of any column in the asset." },
        enumValues = [
          { name = "PUBLIC", index = 1 },
          { name = "INTERNAL", index = 2 },
          { name = "CONFIDENTIAL", index = 3 },
          { name = "RESTRICTED", index = 4 },
      ] },
      { name = "regulatory_reference", type = "string", index = 6,
      annotations = { displayName = "Regulatory reference" } },
      { name = "retention", type = "string", index = 7,
      annotations = { displayName = "Retention" } },
      { name = "licence", type = "string", index = 8,
      annotations = { displayName = "Licence / terms of use" } },
    ]
  })

  depends_on = [google_project_service.apis]
}

# Column-level flag for critical data elements (BCBS 239 style).
resource "google_dataplex_aspect_type" "critical_data_element" {
  aspect_type_id = "critical-data-element"
  location       = var.catalog_location
  display_name   = "Critical data element"
  description    = "Marks a column as a critical data element (CDE) in the sense of BCBS 239."

  metadata_template = jsonencode({
    name = "critical-data-element"
    type = "record"
    recordFields = [
      { name = "is_cde", type = "bool", index = 1, constraints = { required = true },
      annotations = { displayName = "Critical data element" } },
      { name = "rationale", type = "string", index = 2,
      annotations = { displayName = "Why it is critical" } },
      { name = "bcbs239_principles", type = "string", index = 3,
      annotations = { displayName = "BCBS 239 principles", description = "For example P3 Accuracy and integrity, P4 Completeness." } },
    ]
  })

  depends_on = [google_project_service.apis]
}

# ---------------------------------------------------------------------------
# Business glossary from metadata/glossary.yaml
# ---------------------------------------------------------------------------
resource "google_dataplex_glossary" "finance" {
  glossary_id  = local.glossary_spec.glossary.id
  location     = var.catalog_location
  display_name = local.glossary_spec.glossary.display_name
  description  = local.glossary_spec.glossary.description

  depends_on = [google_project_service.apis]
}

locals {
  glossary_path = "projects/${var.project_id}/locations/${var.catalog_location}/glossaries/${google_dataplex_glossary.finance.glossary_id}"
}

resource "google_dataplex_glossary_category" "cat" {
  for_each     = { for c in local.glossary_spec.categories : c.id => c }
  category_id  = each.key
  glossary_id  = google_dataplex_glossary.finance.glossary_id
  location     = var.catalog_location
  parent       = local.glossary_path
  display_name = each.value.display_name
  description  = each.value.description
}

resource "google_dataplex_glossary_term" "term" {
  for_each     = { for t in local.glossary_spec.terms : t.id => t }
  term_id      = each.key
  glossary_id  = google_dataplex_glossary.finance.glossary_id
  location     = var.catalog_location
  parent       = "${local.glossary_path}/categories/${google_dataplex_glossary_category.cat[each.value.category].category_id}"
  display_name = each.value.display_name
  description  = each.value.description
}

# ---------------------------------------------------------------------------
# "Defined by" links: column -> glossary term.
# Created in the @bigquery entry group because the source is a BigQuery
# table. Waits until the catalog has picked up the new tables.
# ---------------------------------------------------------------------------
locals {
  term_column_links = merge([
    for t in local.glossary_spec.terms : {
      for c in try(t.columns, []) :
      "${t.id}-${substr(md5("${c.table}.${c.column}"), 0, 8)}" => {
        term   = t.id
        table  = c.table
        column = c.column
      }
    }
  ]...)
}

resource "time_sleep" "wait_for_catalog_sync" {
  create_duration = var.glossary_link_delay
  depends_on      = [google_bigquery_table.curated]
}

resource "google_dataplex_entry_link" "column_definition" {
  for_each        = local.term_column_links
  entry_link_id   = each.key
  entry_group_id  = "@bigquery"
  location        = var.region
  entry_link_type = "projects/dataplex-types/locations/global/entryLinkTypes/definition"

  entry_references {
    name = "projects/${var.project_id}/locations/${var.region}/entryGroups/@bigquery/entries/bigquery.googleapis.com/projects/${var.project_id}/datasets/${google_bigquery_dataset.ds["finance_curated"].dataset_id}/tables/${each.value.table}"
    path = "Schema.${each.value.column}"
    type = "SOURCE"
  }

  entry_references {
    name = "projects/${data.google_project.this.number}/locations/${var.catalog_location}/entryGroups/@dataplex/entries/projects/${data.google_project.this.number}/locations/${var.catalog_location}/glossaries/${google_dataplex_glossary.finance.glossary_id}/terms/${google_dataplex_glossary_term.term[each.value.term].term_id}"
    type = "TARGET"
  }

  depends_on = [time_sleep.wait_for_catalog_sync]
}
