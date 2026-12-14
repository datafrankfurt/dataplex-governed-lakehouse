-- Numeric, non-dimensional facts from each bank's latest ESEF annual report
-- (IFRS consolidated statements, from filings.xbrl.org).
TRUNCATE TABLE finance_curated.fct_annual_report_fact;

INSERT INTO finance_curated.fct_annual_report_fact
SELECT
  x.lei,
  x.filing_id,
  x.concept,
  SAFE_CAST(NULLIF(x.period_start, '') AS DATE) AS period_start,
  SAFE_CAST(x.period_end AS DATE) AS period_end,
  REGEXP_EXTRACT(x.unit, r'^iso4217:([A-Z]{3})$') AS currency,
  SAFE_CAST(x.value AS NUMERIC) AS value,
  SAFE_CAST(NULLIF(x.decimals, '') AS INT64) AS decimals,
  f.json_url AS source_url,
  CURRENT_TIMESTAMP() AS loaded_at
FROM finance_raw.esef_facts AS x
LEFT JOIN finance_raw.esef_filings AS f
  USING (lei, filing_id)
WHERE REGEXP_CONTAINS(x.unit, r'^iso4217:[A-Z]{3}$')   -- monetary facts only
  AND SAFE_CAST(x.period_end AS DATE) IS NOT NULL
  AND SAFE_CAST(x.value AS NUMERIC) IS NOT NULL
QUALIFY ROW_NUMBER() OVER (PARTITION BY x.lei, x.concept, x.period_start, x.period_end, x.unit ORDER BY x.value) = 1;
