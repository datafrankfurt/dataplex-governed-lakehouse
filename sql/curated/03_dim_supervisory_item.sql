-- Item dictionary derived from the facts. The unit is inferred from the
-- label; check it against SDD.xlsx (EBA data dictionary) for new items.
TRUNCATE TABLE finance_curated.dim_supervisory_item;

INSERT INTO finance_curated.dim_supervisory_item
SELECT
  item_code,
  ANY_VALUE(item_label) AS item_label,
  ANY_VALUE(template_sheet) AS template_sheet,
  IF(REGEXP_CONTAINS(UPPER(ANY_VALUE(item_label)), r'RATIO'), 'RATIO', 'EUR_MN') AS unit,
  CURRENT_TIMESTAMP() AS loaded_at
FROM finance_curated.fct_supervisory_metric
GROUP BY item_code;
