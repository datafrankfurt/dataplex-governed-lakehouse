-- One row per bank: headline IFRS balance sheet and P&L from the latest ESEF
-- annual report, in millions of the reporting currency, plus the EBA total
-- assets for the same date so the two sources can be reconciled.
TRUNCATE TABLE finance_curated.rpt_bank_balance_sheet;

INSERT INTO finance_curated.rpt_bank_balance_sheet
WITH filing AS (
  SELECT lei, filing_id, SAFE_CAST(period_end AS DATE) AS fiscal_year_end, viewer_url
  FROM finance_raw.esef_filings
),
facts AS (
  SELECT
    f.lei, f.filing_id, f.fiscal_year_end, f.viewer_url,
    a.concept, a.currency, a.value, a.period_start
  FROM filing AS f
  JOIN finance_curated.fct_annual_report_fact AS a
    ON a.lei = f.lei AND a.filing_id = f.filing_id AND a.period_end = f.fiscal_year_end
  WHERE a.period_start IS NULL                                        -- balance sheet: instant
     OR DATE_DIFF(a.period_end, a.period_start, DAY) BETWEEN 350 AND 380  -- P&L: full year
),
pivot AS (
  SELECT
    lei, filing_id, fiscal_year_end, ANY_VALUE(viewer_url) AS viewer_url,
    ANY_VALUE(IF(concept = 'ifrs-full:Assets', currency, NULL)) AS currency,
    MAX(IF(concept = 'ifrs-full:Assets' AND period_start IS NULL, value, NULL)) AS assets,
    MAX(IF(concept = 'ifrs-full:Liabilities' AND period_start IS NULL, value, NULL)) AS liabilities,
    MAX(IF(concept = 'ifrs-full:Equity' AND period_start IS NULL, value, NULL)) AS equity,
    MAX(IF(concept = 'ifrs-full:EquityAttributableToOwnersOfParent' AND period_start IS NULL, value, NULL)) AS equity_owners,
    MAX(IF(concept = 'ifrs-full:CashAndBankBalancesAtCentralBanks' AND period_start IS NULL, value, NULL)) AS cash_cb,
    MAX(IF(concept = 'ifrs-full:LoansAndAdvancesToCustomers' AND period_start IS NULL, value, NULL)) AS loans_customers,
    MAX(IF(concept = 'ifrs-full:LoansAndAdvancesToBanks' AND period_start IS NULL, value, NULL)) AS loans_banks,
    MAX(IF(concept = 'ifrs-full:DepositsFromCustomers' AND period_start IS NULL, value, NULL)) AS deposits_customers,
    MAX(IF(concept = 'ifrs-full:DepositsFromBanks' AND period_start IS NULL, value, NULL)) AS deposits_banks,
    MAX(IF(concept = 'ifrs-full:ProfitLoss' AND period_start IS NOT NULL, value, NULL)) AS profit_loss
  FROM facts
  GROUP BY lei, filing_id, fiscal_year_end
)
SELECT
  p.lei,
  e.legal_name,
  p.filing_id,
  p.fiscal_year_end,
  p.currency,
  ROUND(p.assets / 1e6, 1) AS total_assets_mn,
  ROUND(p.liabilities / 1e6, 1) AS total_liabilities_mn,
  ROUND(p.equity / 1e6, 1) AS total_equity_mn,
  ROUND(p.equity_owners / 1e6, 1) AS equity_attributable_to_owners_mn,
  ROUND(p.cash_cb / 1e6, 1) AS cash_and_central_bank_balances_mn,
  ROUND(p.loans_customers / 1e6, 1) AS loans_to_customers_mn,
  ROUND(p.loans_banks / 1e6, 1) AS loans_to_banks_mn,
  ROUND(p.deposits_customers / 1e6, 1) AS deposits_from_customers_mn,
  ROUND(p.deposits_banks / 1e6, 1) AS deposits_from_banks_mn,
  ROUND(p.profit_loss / 1e6, 1) AS profit_loss_mn,
  k.total_assets_eur_mn AS eba_total_assets_eur_mn,
  p.viewer_url AS report_viewer_url,
  CURRENT_TIMESTAMP() AS loaded_at
FROM pivot AS p
LEFT JOIN finance_curated.dim_reporting_entity AS e
  ON e.lei = p.lei
LEFT JOIN finance_curated.rpt_bank_capital_kpis AS k
  ON k.lei = p.lei AND k.reference_date = p.fiscal_year_end;
