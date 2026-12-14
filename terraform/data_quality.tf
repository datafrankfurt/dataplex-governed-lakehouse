# ---------------------------------------------------------------------------
# Data quality and profiling with Dataplex data scans.
# Scans run on demand (scripts/run_quality_scans.sh); switch the trigger to
# a schedule for production. Results are published to the catalog entry of
# each table and exported to finance_governance.dq_results.
# ---------------------------------------------------------------------------
locals {
  curated_ds  = google_bigquery_dataset.ds["finance_curated"].dataset_id
  bq_resource = "//bigquery.googleapis.com/projects/${var.project_id}/datasets/${local.curated_ds}/tables"
  dq_results  = "//bigquery.googleapis.com/projects/${var.project_id}/datasets/${google_bigquery_dataset.ds["finance_governance"].dataset_id}/tables/dq_results"
  lei_regex   = "^[A-Z0-9]{18}[0-9]{2}$"
}

# The Dataplex service agent runs the scans. It exists once the lake exists.
resource "google_bigquery_dataset_iam_member" "dataplex_agent_dq_export" {
  dataset_id = google_bigquery_dataset.ds["finance_governance"].dataset_id
  role       = "roles/bigquery.dataEditor"
  member     = "serviceAccount:service-${data.google_project.this.number}@gcp-sa-dataplex.iam.gserviceaccount.com"
  depends_on = [google_dataplex_lake.finance]
}

# --- dim_reporting_entity ----------------------------------------------------
resource "google_dataplex_datascan" "dq_reporting_entity" {
  data_scan_id = "dq-dim-reporting-entity"
  location     = var.region
  display_name = "DQ: reporting entities (GLEIF)"
  description  = "Validity, completeness and timeliness of LEI reference data."

  data {
    resource = "${local.bq_resource}/${google_bigquery_table.curated["dim_reporting_entity"].table_id}"
  }

  execution_spec {
    trigger {
      on_demand {}
    }
  }

  timeouts {
    create = "30m"
    update = "30m"
    delete = "20m"
  }

  data_quality_spec {
    catalog_publishing_enabled = true

    post_scan_actions {
      bigquery_export {
        results_table = local.dq_results
      }
    }

    rules {
      name        = "lei-not-null"
      column      = "lei"
      dimension   = "COMPLETENESS"
      threshold   = 1.0
      description = "Every reporting entity has an LEI."
      non_null_expectation {}
    }

    rules {
      name        = "lei-unique"
      column      = "lei"
      dimension   = "UNIQUENESS"
      description = "One row per LEI."
      uniqueness_expectation {}
    }

    rules {
      name        = "lei-format-iso17442"
      column      = "lei"
      dimension   = "VALIDITY"
      threshold   = 1.0
      description = "LEI has 18 alphanumeric characters followed by 2 check digits (ISO 17442)."
      regex_expectation {
        regex = local.lei_regex
      }
    }

    rules {
      name        = "legal-name-present"
      column      = "legal_name"
      dimension   = "COMPLETENESS"
      threshold   = 1.0
      description = "Every LEI could be resolved to a legal name in GLEIF."
      non_null_expectation {}
    }

    rules {
      name        = "country-iso3166"
      column      = "legal_address_country"
      dimension   = "VALIDITY"
      threshold   = 1.0
      ignore_null = true
      description = "Country is a 2-letter ISO 3166-1 code."
      regex_expectation {
        regex = "^[A-Z]{2}$"
      }
    }

    rules {
      name        = "lei-registration-current"
      column      = "registration_status"
      dimension   = "FRESHNESS"
      threshold   = 0.95
      description = "At least 95% of LEIs are ISSUED, i.e. not lapsed. Lapsed LEIs mean outdated reference data."
      set_expectation {
        values = ["ISSUED", "PENDING_TRANSFER", "PENDING_ARCHIVAL"]
      }
    }
  }
}

# --- fct_supervisory_metric --------------------------------------------------
resource "google_dataplex_datascan" "dq_supervisory_metric" {
  data_scan_id = "dq-fct-supervisory-metric"
  location     = var.region
  display_name = "DQ: EBA supervisory facts"
  description  = "Completeness, validity and referential integrity of EBA transparency facts."

  data {
    resource = "${local.bq_resource}/${google_bigquery_table.curated["fct_supervisory_metric"].table_id}"
  }

  execution_spec {
    trigger {
      on_demand {}
    }
  }

  timeouts {
    create = "30m"
    update = "30m"
    delete = "20m"
  }

  data_quality_spec {
    catalog_publishing_enabled = true

    post_scan_actions {
      bigquery_export {
        results_table = local.dq_results
      }
    }

    rules {
      name        = "lei-format-iso17442"
      column      = "lei"
      dimension   = "VALIDITY"
      threshold   = 1.0
      description = "Bank identifier is a valid LEI."
      regex_expectation {
        regex = local.lei_regex
      }
    }

    rules {
      name        = "reference-date-in-exercise"
      column      = "reference_date"
      dimension   = "VALIDITY"
      threshold   = 1.0
      description = "Only the four reference dates of the 2025 exercise appear."
      set_expectation {
        values = ["2024-09-30", "2024-12-31", "2025-03-31", "2025-06-30"]
      }
    }

    rules {
      name        = "item-code-present"
      column      = "item_code"
      dimension   = "COMPLETENESS"
      threshold   = 1.0
      description = "Every fact has an item code."
      non_null_expectation {}
    }

    rules {
      name        = "amount-numeric"
      column      = "amount"
      dimension   = "COMPLETENESS"
      threshold   = 0.9
      description = "At least 90% of facts carry a numeric amount (some items are legitimately blank)."
      non_null_expectation {}
    }

    rules {
      name        = "bank-in-reference-data"
      dimension   = "CONSISTENCY"
      description = "Every bank in the facts exists in dim_reporting_entity (referential integrity)."
      sql_assertion {
        sql_statement = <<-SQL
          SELECT f.lei
          FROM $${data()} AS f
          LEFT JOIN `${var.project_id}.${local.curated_ds}.dim_reporting_entity` AS e USING (lei)
          WHERE e.lei IS NULL
        SQL
      }
    }

    rules {
      name        = "volume-plausible"
      dimension   = "VOLUME"
      description = "The load produced a plausible number of rows (guards against truncated files)."
      table_condition_expectation {
        sql_expression = "COUNT(*) > 10000"
      }
    }
  }
}

# --- rpt_bank_capital_kpis ---------------------------------------------------
resource "google_dataplex_datascan" "dq_capital_kpis" {
  data_scan_id = "dq-rpt-bank-capital-kpis"
  location     = var.region
  display_name = "DQ: bank capital KPIs"
  description  = "Business rules on capital ratios (CRR Article 92)."

  data {
    resource = "${local.bq_resource}/${google_bigquery_table.curated["rpt_bank_capital_kpis"].table_id}"
  }

  execution_spec {
    trigger {
      on_demand {}
    }
  }

  timeouts {
    create = "30m"
    update = "30m"
    delete = "20m"
  }

  data_quality_spec {
    catalog_publishing_enabled = true

    post_scan_actions {
      bigquery_export {
        results_table = local.dq_results
      }
    }

    rules {
      name        = "one-row-per-bank-and-date"
      dimension   = "UNIQUENESS"
      description = "The KPI table has exactly one row per LEI and reference date."
      sql_assertion {
        sql_statement = <<-SQL
          SELECT lei, reference_date
          FROM $${data()}
          GROUP BY lei, reference_date
          HAVING COUNT(*) > 1
        SQL
      }
    }

    rules {
      name        = "cet1-ratio-range"
      column      = "cet1_ratio"
      dimension   = "VALIDITY"
      threshold   = 1.0
      ignore_null = true
      description = "CET1 ratio is a fraction between 0 and 1 (catches percent-vs-decimal unit errors)."
      range_expectation {
        min_value = "0"
        max_value = "1"
      }
    }

    rules {
      name        = "cet1-above-pillar1-minimum"
      column      = "cet1_ratio"
      dimension   = "ACCURACY"
      threshold   = 1.0
      description = "CET1 ratio is at or above the 4.5% Pillar 1 minimum (CRR Art. 92(1)(a)). A failure is a finding to investigate."
      row_condition_expectation {
        sql_expression = "cet1_ratio IS NULL OR cet1_ratio >= 0.045"
      }
    }

    rules {
      name        = "capital-stack-consistent"
      dimension   = "CONSISTENCY"
      threshold   = 1.0
      description = "CET1 <= Tier 1 <= Total capital ratio, as AT1 and Tier 2 cannot be negative."
      row_condition_expectation {
        sql_expression = "cet1_ratio IS NULL OR tier1_ratio IS NULL OR total_capital_ratio IS NULL OR (cet1_ratio <= tier1_ratio + 0.0001 AND tier1_ratio <= total_capital_ratio + 0.0001)"
      }
    }

    rules {
      name        = "trea-positive"
      column      = "total_risk_exposure_amount_eur_mn"
      dimension   = "VALIDITY"
      threshold   = 1.0
      description = "Total risk exposure amount is positive."
      row_condition_expectation {
        sql_expression = "total_risk_exposure_amount_eur_mn IS NULL OR total_risk_exposure_amount_eur_mn > 0"
      }
    }

    rules {
      name        = "leverage-ratio-range"
      column      = "leverage_ratio"
      dimension   = "VALIDITY"
      threshold   = 1.0
      ignore_null = true
      description = "Leverage ratio is a fraction between 0 and 0.5."
      range_expectation {
        min_value = "0"
        max_value = "0.5"
      }
    }

    rules {
      name        = "cet1-reported"
      column      = "cet1_ratio"
      dimension   = "COMPLETENESS"
      threshold   = 0.95
      description = "At least 95% of bank-periods report a CET1 ratio."
      non_null_expectation {}
    }
  }
}

# --- Profiles ----------------------------------------------------------------
resource "google_dataplex_datascan" "profile" {
  for_each = toset(["dim_reporting_entity", "rpt_bank_capital_kpis"])

  data_scan_id = "profile-${replace(each.key, "_", "-")}"
  location     = var.region
  display_name = "Profile: ${each.key}"

  data {
    resource = "${local.bq_resource}/${google_bigquery_table.curated[each.key].table_id}"
  }

  execution_spec {
    trigger {
      on_demand {}
    }
  }

  timeouts {
    create = "30m"
    update = "30m"
    delete = "20m"
  }

  data_profile_spec {
    catalog_publishing_enabled = true
  }
}

# --- rpt_bank_balance_sheet (ESEF annual reports) ----------------------------
resource "google_dataplex_datascan" "dq_balance_sheet" {
  data_scan_id = "dq-rpt-bank-balance-sheet"
  location     = var.region
  display_name = "DQ: bank balance sheets (ESEF)"
  description  = "Accounting identity, timeliness and cross-source reconciliation of annual report figures."

  data {
    resource = "${local.bq_resource}/${google_bigquery_table.curated["rpt_bank_balance_sheet"].table_id}"
  }

  execution_spec {
    trigger {
      on_demand {}
    }
  }

  timeouts {
    create = "30m"
    update = "30m"
    delete = "20m"
  }

  data_quality_spec {
    catalog_publishing_enabled = true

    post_scan_actions {
      bigquery_export {
        results_table = local.dq_results
      }
    }

    rules {
      name        = "one-row-per-bank-and-year"
      dimension   = "UNIQUENESS"
      description = "One balance sheet per LEI and fiscal year end."
      sql_assertion {
        sql_statement = <<-SQL
          SELECT lei, fiscal_year_end
          FROM $${data()}
          GROUP BY lei, fiscal_year_end
          HAVING COUNT(*) > 1
        SQL
      }
    }

    rules {
      name        = "total-assets-reported"
      column      = "total_assets_mn"
      dimension   = "COMPLETENESS"
      threshold   = 0.95
      description = "Total assets is tagged with the standard IFRS concept in at least 95% of reports."
      non_null_expectation {}
    }

    rules {
      name        = "currency-iso4217"
      column      = "currency"
      dimension   = "VALIDITY"
      threshold   = 1.0
      ignore_null = true
      description = "Reporting currency is a 3-letter ISO 4217 code."
      regex_expectation {
        regex = "^[A-Z]{3}$"
      }
    }

    rules {
      name        = "balance-sheet-balances"
      dimension   = "ACCURACY"
      threshold   = 1.0
      description = "Total assets = total liabilities + total equity, within 0.5% (rounding)."
      row_condition_expectation {
        sql_expression = "total_assets_mn IS NULL OR total_liabilities_mn IS NULL OR total_equity_mn IS NULL OR ABS(total_assets_mn - total_liabilities_mn - total_equity_mn) <= 0.005 * ABS(total_assets_mn)"
      }
    }

    rules {
      name        = "report-is-recent"
      column      = "fiscal_year_end"
      dimension   = "FRESHNESS"
      threshold   = 0.9
      description = "At least 90% of annual reports are for a fiscal year ending in the last 24 months."
      row_condition_expectation {
        sql_expression = "fiscal_year_end >= DATE_SUB(CURRENT_DATE(), INTERVAL 24 MONTH)"
      }
    }

    rules {
      name        = "reconciles-to-eba-total-assets"
      dimension   = "CONSISTENCY"
      threshold   = 0.8
      description = "Annual report total assets within 15% of the EBA figure for the same date (EUR reporters). Differences are expected where prudential and accounting consolidation scopes differ; each failure is a reconciliation item to explain."
      row_condition_expectation {
        sql_expression = "currency != 'EUR' OR eba_total_assets_eur_mn IS NULL OR total_assets_mn IS NULL OR ABS(total_assets_mn - eba_total_assets_eur_mn) <= 0.15 * eba_total_assets_eur_mn"
      }
    }

    rules {
      name        = "bank-in-reference-data"
      dimension   = "CONSISTENCY"
      description = "Every bank exists in dim_reporting_entity (referential integrity)."
      sql_assertion {
        sql_statement = <<-SQL
          SELECT b.lei
          FROM $${data()} AS b
          LEFT JOIN `${var.project_id}.${local.curated_ds}.dim_reporting_entity` AS e USING (lei)
          WHERE e.lei IS NULL
        SQL
      }
    }
  }
}
