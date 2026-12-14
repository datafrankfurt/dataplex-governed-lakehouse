# ---------------------------------------------------------------------------
# Raw landing bucket (files exactly as delivered by EBA and GLEIF)
# ---------------------------------------------------------------------------
resource "google_storage_bucket" "raw" {
  name                        = "${var.project_id}-finance-raw"
  location                    = var.region
  storage_class               = "STANDARD"
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"
  force_destroy               = true

  versioning {
    enabled = true
  }

  labels = {
    zone           = "raw"
    classification = "public"
  }

  depends_on = [google_project_service.apis]
}
