# ---------------------------------------------------------------------------
# Dataplex lake "finance" with a raw and a curated zone.
# The lake is the data-mesh style organising layer: one lake per domain,
# zones per maturity level, assets point at the physical storage.
# ---------------------------------------------------------------------------
resource "google_dataplex_lake" "finance" {
  name         = "finance"
  location     = var.region
  display_name = "Finance"
  description  = "Finance domain: EU bank supervisory disclosures (EBA) and legal entity reference data (GLEIF)."

  labels = {
    data-owner = "finance-data-office"
  }

  depends_on = [google_project_service.apis]
}

resource "google_dataplex_zone" "raw" {
  name         = "raw"
  lake         = google_dataplex_lake.finance.name
  location     = var.region
  type         = "RAW"
  display_name = "Raw"
  description  = "Source files and as-delivered tables. Restricted to data engineering."

  resource_spec {
    location_type = "SINGLE_REGION"
  }

  discovery_spec {
    enabled  = true
    schedule = "0 6 * * 1" # weekly, Monday 06:00 UTC

    csv_options {
      header_rows = 1
      delimiter   = ","
    }
  }
}

resource "google_dataplex_zone" "curated" {
  name         = "curated"
  lake         = google_dataplex_lake.finance.name
  location     = var.region
  type         = "CURATED"
  display_name = "Curated"
  description  = "Typed, documented and quality-checked tables for analysis and reporting."

  resource_spec {
    location_type = "SINGLE_REGION"
  }

  discovery_spec {
    enabled = false
  }
}

resource "google_dataplex_asset" "raw_bucket" {
  name          = "raw-files"
  lake          = google_dataplex_lake.finance.name
  dataplex_zone = google_dataplex_zone.raw.name
  location      = var.region
  display_name  = "Raw files (GCS)"

  resource_spec {
    name = "projects/${var.project_id}/buckets/${google_storage_bucket.raw.name}"
    type = "STORAGE_BUCKET"
  }

  discovery_spec {
    enabled = true

    csv_options {
      header_rows = 1
      delimiter   = ","
    }
  }
}

resource "google_dataplex_asset" "raw_dataset" {
  name          = "raw-tables"
  lake          = google_dataplex_lake.finance.name
  dataplex_zone = google_dataplex_zone.raw.name
  location      = var.region
  display_name  = "Raw tables (BigQuery)"

  resource_spec {
    name = "projects/${var.project_id}/datasets/${google_bigquery_dataset.ds["finance_raw"].dataset_id}"
    type = "BIGQUERY_DATASET"
  }

  discovery_spec {
    enabled = false
  }
}

resource "google_dataplex_asset" "curated_dataset" {
  name          = "curated-tables"
  lake          = google_dataplex_lake.finance.name
  dataplex_zone = google_dataplex_zone.curated.name
  location      = var.region
  display_name  = "Curated tables (BigQuery)"

  resource_spec {
    name = "projects/${var.project_id}/datasets/${google_bigquery_dataset.ds["finance_curated"].dataset_id}"
    type = "BIGQUERY_DATASET"
  }

  discovery_spec {
    enabled = false
  }
}
