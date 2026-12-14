-- Reporting entities: every bank in the EBA sample, enriched with GLEIF
-- reference data. Banks without a GLEIF match are kept (legal_name NULL)
-- so that the data quality scan reports them instead of hiding them.
TRUNCATE TABLE finance_curated.dim_reporting_entity;

INSERT INTO finance_curated.dim_reporting_entity
WITH eba_banks AS (
  SELECT
    TRIM(lei_code) AS lei,
    ANY_VALUE(TRIM(nsa)) AS nsa_country_code
  FROM finance_raw.eba_tr_oth
  WHERE TRIM(lei_code) != ''
  GROUP BY 1
)
SELECT
  b.lei,
  NULLIF(g.legal_name, '') AS legal_name,
  NULLIF(g.legal_name_language, '') AS legal_name_language,
  NULLIF(g.legal_form_code, '') AS legal_form_code,
  NULLIF(g.entity_category, '') AS entity_category,
  NULLIF(g.entity_status, '') AS entity_status,
  NULLIF(g.jurisdiction, '') AS jurisdiction,
  NULLIF(g.legal_address_line, '') AS legal_address_line,
  NULLIF(g.legal_address_city, '') AS legal_address_city,
  NULLIF(g.legal_address_region, '') AS legal_address_region,
  NULLIF(g.legal_address_postal_code, '') AS legal_address_postal_code,
  NULLIF(g.legal_address_country, '') AS legal_address_country,
  NULLIF(g.hq_address_line, '') AS hq_address_line,
  NULLIF(g.hq_city, '') AS hq_city,
  NULLIF(g.hq_postal_code, '') AS hq_postal_code,
  NULLIF(g.hq_country, '') AS hq_country,
  NULLIF(g.registration_status, '') AS registration_status,
  SAFE_CAST(g.initial_registration_date AS DATE) AS initial_registration_date,
  SAFE_CAST(g.last_update_date AS DATE) AS last_update_date,
  SAFE_CAST(g.next_renewal_date AS DATE) AS next_renewal_date,
  NULLIF(g.managing_lou, '') AS managing_lou,
  NULLIF(g.corroboration_level, '') AS corroboration_level,
  NULLIF(g.bic, '') AS bic,
  NULLIF(g.ultimate_parent_lei, '') AS ultimate_parent_lei,
  NULLIF(g.ultimate_parent_name, '') AS ultimate_parent_name,
  b.nsa_country_code,
  SAFE_CAST(g.gleif_publish_date AS DATE) AS gleif_publish_date,
  CURRENT_TIMESTAMP() AS loaded_at
FROM eba_banks AS b
LEFT JOIN finance_raw.gleif_lei_records AS g
  ON g.lei = b.lei;
