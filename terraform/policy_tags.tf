# ---------------------------------------------------------------------------
# Column-level security with policy tags.
#
# The bank-wide classification scheme has four levels
# (Public, Internal, Confidential, Restricted). Public and Internal are
# recorded as metadata (governance aspect) on each table. Only the two
# levels that need *enforcement* become policy tags, because a policy tag
# blocks every reader who lacks the Fine-Grained Reader role on it.
# ---------------------------------------------------------------------------
resource "google_data_catalog_taxonomy" "classification" {
  region                 = var.region
  display_name           = "Data classification"
  description            = "Column-level enforcement of the Confidential and Restricted classification levels."
  activated_policy_types = ["FINE_GRAINED_ACCESS_CONTROL"]

  depends_on = [google_project_service.apis]
}

resource "google_data_catalog_policy_tag" "confidential" {
  taxonomy     = google_data_catalog_taxonomy.classification.id
  display_name = "Confidential"
  description  = "Business-sensitive internal data, e.g. internal ratings and credit limits. Need-to-know."
}

resource "google_data_catalog_policy_tag" "restricted" {
  taxonomy     = google_data_catalog_taxonomy.classification.id
  display_name = "Restricted"
  description  = "Personal data (GDPR) and other highly sensitive data. Stewards and named roles only."
}

# ---------------------------------------------------------------------------
# Two demo personas, as service accounts, so the access demo works with a
# single Google account (impersonation instead of a second login).
# ---------------------------------------------------------------------------
resource "google_service_account" "analyst" {
  account_id   = "demo-analyst"
  display_name = "Demo persona: business analyst"
  description  = "Reads curated data. No access to Confidential or Restricted columns."
  depends_on   = [google_project_service.apis]
}

resource "google_service_account" "steward" {
  account_id   = "demo-steward"
  display_name = "Demo persona: data steward"
  description  = "Reads curated data including Confidential and Restricted columns."
  depends_on   = [google_project_service.apis]
}

locals {
  personas = {
    analyst = google_service_account.analyst.member
    steward = google_service_account.steward.member
  }
}

resource "google_project_iam_member" "persona_job_user" {
  for_each = local.personas
  project  = var.project_id
  role     = "roles/bigquery.jobUser"
  member   = each.value
}

resource "google_bigquery_dataset_iam_member" "persona_curated_viewer" {
  for_each   = local.personas
  dataset_id = google_bigquery_dataset.ds["finance_curated"].dataset_id
  role       = "roles/bigquery.dataViewer"
  member     = each.value
}

resource "google_project_iam_member" "steward_catalog_editor" {
  project = var.project_id
  role    = "roles/dataplex.catalogEditor"
  member  = google_service_account.steward.member
}

resource "google_data_catalog_policy_tag_iam_member" "steward_fine_grained" {
  for_each = {
    confidential = google_data_catalog_policy_tag.confidential.id
    restricted   = google_data_catalog_policy_tag.restricted.id
  }
  policy_tag = each.value
  role       = "roles/datacatalog.categoryFineGrainedReader"
  member     = google_service_account.steward.member
}

resource "google_service_account_iam_member" "operator_impersonates" {
  for_each           = { analyst = google_service_account.analyst.name, steward = google_service_account.steward.name }
  service_account_id = each.value
  role               = "roles/iam.serviceAccountTokenCreator"
  member             = var.demo_operator
}

# ---------------------------------------------------------------------------
# Optional: dynamic data masking. Analysts then see a masked value for
# Confidential columns instead of an access error.
# ---------------------------------------------------------------------------
resource "google_bigquery_datapolicy_data_policy" "confidential_mask" {
  count            = var.enable_data_masking ? 1 : 0
  location         = var.region
  data_policy_id   = "confidential_default_mask"
  policy_tag       = google_data_catalog_policy_tag.confidential.name
  data_policy_type = "DATA_MASKING_POLICY"

  data_masking_policy {
    predefined_expression = "DEFAULT_MASKING_VALUE"
  }
}

resource "google_bigquery_datapolicy_data_policy_iam_member" "analyst_masked_reader" {
  count          = var.enable_data_masking ? 1 : 0
  location       = var.region
  data_policy_id = google_bigquery_datapolicy_data_policy.confidential_mask[0].data_policy_id
  role           = "roles/bigquerydatapolicy.maskedReader"
  member         = google_service_account.analyst.member
}
