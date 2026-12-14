-- SYNTHETIC internal data, generated deterministically from the LEI.
-- It exists only to demonstrate classification and column-level security
-- on realistic-looking bank-internal attributes. Names are placeholders,
-- e-mails use the reserved example.com domain.
TRUNCATE TABLE finance_curated.client_coverage;

INSERT INTO finance_curated.client_coverage
WITH seeded AS (
  SELECT
    lei,
    legal_name,
    nsa_country_code,
    ABS(FARM_FINGERPRINT(lei)) AS s1,
    ABS(FARM_FINGERPRINT(CONCAT(lei, '#rating'))) AS s2,
    ABS(FARM_FINGERPRINT(CONCAT(lei, '#limit'))) AS s3
  FROM finance_curated.dim_reporting_entity
),
named AS (
  SELECT
    *,
    ['Max', 'Erika', 'Jonas', 'Lena', 'Paul', 'Sofia', 'Luca', 'Mia', 'Noah', 'Emma'][OFFSET(MOD(s1, 10))] AS first_name,
    ['Mustermann', 'Musterfrau', 'Beispiel', 'Platzhalter', 'Demo', 'Example', 'Sample', 'Testa', 'Modelo', 'Exemple'][OFFSET(MOD(DIV(s1, 10), 10))] AS last_name
  FROM seeded
)
SELECT
  lei,
  legal_name,
  CASE
    WHEN nsa_country_code IN ('DE', 'AT') THEN 'DACH Financial Institutions'
    WHEN nsa_country_code IN ('FR', 'BE', 'NL', 'LU') THEN 'Benelux and France FI'
    WHEN nsa_country_code IN ('IT', 'ES', 'PT', 'GR', 'CY', 'MT') THEN 'Southern Europe FI'
    WHEN nsa_country_code IN ('SE', 'DK', 'FI', 'NO', 'IS') THEN 'Nordics FI'
    ELSE 'CEE and Other FI'
  END AS coverage_desk,
  CONCAT(first_name, ' ', last_name) AS relationship_manager_name,
  LOWER(CONCAT(first_name, '.', last_name, '@example.com')) AS relationship_manager_email,
  ['AA', 'A+', 'A', 'A-', 'BBB+', 'BBB', 'BBB-', 'BB+'][OFFSET(MOD(s2, 8))] AS internal_rating,
  CAST(50 + MOD(s3, 46) * 25 AS NUMERIC) AS internal_credit_limit_eur_mn,
  DATE_SUB(DATE '2025-12-31', INTERVAL MOD(s1, 365) DAY) AS last_review_date,
  TRUE AS is_synthetic,
  CURRENT_TIMESTAMP() AS loaded_at
FROM named;
