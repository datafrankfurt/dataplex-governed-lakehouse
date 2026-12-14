-- EBA transparency facts, typed. Amounts are EUR million, ratios are
-- decimal fractions, exactly as published by EBA.
TRUNCATE TABLE finance_curated.fct_supervisory_metric;

INSERT INTO finance_curated.fct_supervisory_metric
SELECT
  TRIM(lei_code) AS lei,
  NULLIF(TRIM(nsa), '') AS nsa_country_code,
  LAST_DAY(PARSE_DATE('%Y%m', TRIM(period))) AS reference_date,
  TRIM(period) AS period,
  TRIM(item) AS item_code,
  label AS item_label,
  sheet AS template_sheet,
  assets_fv,
  assets_stages,
  exposure,
  financial_instruments,
  SAFE_CAST(NULLIF(TRIM(amount), '') AS NUMERIC) AS amount,
  SAFE_CAST(n_quarters AS INT64) AS n_quarters,
  template_row,
  template_column,
  'eba/transparency_2025/tr_oth.csv' AS source_file,
  CURRENT_TIMESTAMP() AS loaded_at
FROM finance_raw.eba_tr_oth
WHERE TRIM(lei_code) != ''
  AND REGEXP_CONTAINS(TRIM(period), r'^\d{6}$');
