output "raw_bucket" {
  value = google_storage_bucket.raw.name
}

output "lake" {
  value = google_dataplex_lake.finance.name
}

output "analyst_service_account" {
  value = google_service_account.analyst.email
}

output "steward_service_account" {
  value = google_service_account.steward.email
}

output "glossary" {
  value = local.glossary_path
}

output "data_scans" {
  value = concat(
    [
      google_dataplex_datascan.dq_reporting_entity.data_scan_id,
      google_dataplex_datascan.dq_supervisory_metric.data_scan_id,
      google_dataplex_datascan.dq_capital_kpis.data_scan_id,
      google_dataplex_datascan.dq_balance_sheet.data_scan_id,
    ],
    [for s in google_dataplex_datascan.profile : s.data_scan_id],
  )
}
