-- One row per bank and reference date with the headline capital KPIs.
-- Item codes come from the EBA 2025 Transparency Exercise (tr_oth.csv).
-- Only rows without breakdown (all breakdown columns = '0') are used.
TRUNCATE TABLE finance_curated.rpt_bank_capital_kpis;

INSERT INTO finance_curated.rpt_bank_capital_kpis
WITH headline AS (
  SELECT *
  FROM finance_curated.fct_supervisory_metric
  WHERE item_code IN ('2520140', '2520146', '2520141', '2520142', '2520138', '2520905', '2521010', '2520335')
    AND COALESCE(assets_fv, '0') = '0'
    AND COALESCE(assets_stages, '0') = '0'
    AND COALESCE(exposure, '0') = '0'
    AND COALESCE(financial_instruments, '0') = '0'
)
SELECT
  h.lei,
  ANY_VALUE(e.legal_name) AS legal_name,
  ANY_VALUE(h.nsa_country_code) AS nsa_country_code,
  h.reference_date,
  MAX(IF(h.item_code = '2520140', h.amount, NULL)) AS cet1_ratio,
  MAX(IF(h.item_code = '2520146', h.amount, NULL)) AS cet1_ratio_fully_loaded,
  MAX(IF(h.item_code = '2520141', h.amount, NULL)) AS tier1_ratio,
  MAX(IF(h.item_code = '2520142', h.amount, NULL)) AS total_capital_ratio,
  MAX(IF(h.item_code = '2520138', h.amount, NULL)) AS total_risk_exposure_amount_eur_mn,
  MAX(IF(h.item_code = '2520905', h.amount, NULL)) AS leverage_ratio,
  MAX(IF(h.item_code = '2521010', h.amount, NULL)) AS total_assets_eur_mn,
  MAX(IF(h.item_code = '2520335', h.amount, NULL)) AS profit_or_loss_eur_mn,
  CURRENT_TIMESTAMP() AS loaded_at
FROM headline AS h
LEFT JOIN finance_curated.dim_reporting_entity AS e
  ON e.lei = h.lei
GROUP BY h.lei, h.reference_date;
