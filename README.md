# Governed lakehouse starter for EU banking data

**Google Cloud Knowledge Catalog (formerly Dataplex) · BigQuery · Terraform**

A small, complete and reproducible data governance setup built on real European supervisory data. It shows the
governance work banks need before any analytics or AI project: ownership, business definitions, classification,
column-level access control, data quality rules and lineage, all as code.

The data is public: the **EBA 2025 EU-wide Transparency Exercise** (capital, leverage, P&L and balance sheet of
about 120 EU banks), **GLEIF LEI reference data** for the same banks, and the IFRS balance sheets from the listed
banks' **ESEF annual financial reports** (via filings.xbrl.org). A small synthetic "internal" table is
added so that confidential and personal data can be protected in a realistic way.

> Naming: Google renamed *Dataplex Universal Catalog* to **Knowledge Catalog** on 10 April 2026. APIs, `gcloud`
> commands, IAM roles and Terraform resources still use the name `dataplex`, so both names appear in this repo.

---

## What this demonstrates

| Governance capability | How it is implemented | Where |
|---|---|---|
| Domain and zone structure | Dataplex lake `finance` with a **raw** zone (GCS + BigQuery) and a **curated** zone (BigQuery) | `terraform/lake.tf` |
| Business glossary | 25 terms in 5 categories (CET1 ratio, TREA, leverage ratio, total equity, LEI, ESEF report …) with CRR / IFRS / ISO references | `metadata/glossary.yaml` |
| Term-to-column links | Each curated column is "defined by" its glossary term (38 links) | `terraform/catalog.tf` |
| Ownership and metadata | `governance` aspect on every table: owner, steward, source, refresh, classification, regulation, retention, licence | `metadata/table_aspects.yaml` |
| Critical data elements | `critical-data-element` aspect on key columns (BCBS 239 style) | `metadata/table_aspects.yaml` |
| Classification and access | Four-level scheme (Public, Internal, Confidential, Restricted). Policy tags enforce the top two at column level | `terraform/policy_tags.tf` |
| Access demo | Same query as *analyst* (denied) and *steward* (allowed), with one Google account | `scripts/demo_column_security.sh` |
| Data quality | 4 Dataplex quality scans, 26 rules: completeness, validity, uniqueness, consistency, referential integrity, regulatory minimums, accounting identity, cross-source reconciliation | `terraform/data_quality.tf` |
| Profiling | Data profile scans published to the catalog | `terraform/data_quality.tf` |
| Lineage | Automatic lineage from raw to curated tables for every SQL transformation | Data Lineage API |
| Everything as code | Terraform + SQL + small scripts, reviewable in pull requests | whole repo |

## Architecture

```mermaid
flowchart LR
  subgraph Sources["Public sources"]
    EBA["EBA Transparency Exercise 2025<br/>tr_oth / tr_cre / tr_mrk / tr_sov CSV"]
    GLEIF["GLEIF LEI API<br/>legal entity reference data"]
    ESEF["ESEF annual reports<br/>filings.xbrl.org xBRL-JSON"]
  end

  subgraph Lake["Dataplex lake: finance (europe-west3)"]
    subgraph Raw["Raw zone"]
      GCS[("GCS bucket<br/>files as delivered")]
      BQRAW[("finance_raw<br/>all STRING")]
    end
    subgraph Curated["Curated zone"]
      DIM[("dim_reporting_entity")]
      FCT[("fct_supervisory_metric")]
      ITEM[("dim_supervisory_item")]
      KPI[("rpt_bank_capital_kpis")]
      COV[("client_coverage<br/>synthetic, protected")]
      ARF[("fct_annual_report_fact")]
      BS[("rpt_bank_balance_sheet")]
    end
  end

  subgraph Catalog["Knowledge Catalog"]
    GL["Business glossary"]
    ASP["Aspects: governance, CDE"]
    PT["Policy tags: Confidential, Restricted"]
    DQ["Quality and profile scans"]
    LIN["Lineage"]
  end

  EBA --> GCS --> BQRAW
  GLEIF --> GCS
  ESEF --> GCS
  BQRAW --> DIM & FCT & ARF
  ARF & DIM & KPI --> BS
  FCT --> ITEM
  FCT & DIM --> KPI
  DIM --> COV
  GL -. defines .-> KPI & DIM
  PT -. protects .-> COV
  DQ -. checks .-> DIM & FCT & KPI
```

### Curated data model

| Table | Grain | Classification | Notes |
|---|---|---|---|
| `dim_reporting_entity` | one row per LEI | Public | EBA bank list enriched with GLEIF: legal name, legal form, addresses, registration status, ultimate parent |
| `fct_supervisory_metric` | bank × period × item × breakdown | Public | Typed EBA facts. Amounts in EUR million, ratios as fractions |
| `dim_supervisory_item` | one row per item code | Public | Item dictionary with inferred unit |
| `rpt_bank_capital_kpis` | bank × reference date | Internal | CET1, Tier 1, total capital and leverage ratios, TREA, total assets, P&L |
| `fct_annual_report_fact` | bank × concept × period | Public | Numeric, non-dimensional facts of each listed bank's latest ESEF report |
| `rpt_bank_balance_sheet` | bank × fiscal year end | Public | Headline IFRS balance sheet and P&L, in millions of the reporting currency, with the EBA total assets for reconciliation |
| `client_coverage` | one row per LEI | Restricted | **Synthetic** relationship manager, internal rating and credit limit, protected by policy tags |

## Quickstart (about 30 minutes)

Tested end to end on Google Cloud (Cloud Shell, `europe-west3`) in December 2026.

**You need:** a Google Cloud project with billing enabled (a fresh sandbox project is best), the `gcloud` CLI,
Terraform ≥ 1.6, Python 3.9+ and `make`. Your account needs Owner on the project.

```bash
git clone https://github.com/datafrankfurt/dataplex-governed-lakehouse.git
cd dataplex-governed-lakehouse
pip install --user -r requirements.txt
terraform version 2>/dev/null | grep -q "^Terraform v" || { scripts/install_terraform.sh && export PATH="$HOME/bin:$PATH"; }   # Cloud Shell has no Terraform
gcloud auth login && gcloud auth application-default login   # not needed in Cloud Shell

cp terraform/terraform.tfvars.example terraform/terraform.tfvars   # set project_id and demo_operator

make infra   PROJECT=my-project AUTO_APPROVE=1   # lake, zones, datasets, tables, policy tags, glossary, aspect types, scans
make data    PROJECT=my-project                  # download EBA + GLEIF, land raw, build curated tables
make catalog PROJECT=my-project                  # attach governance and CDE aspects
make dq      PROJECT=my-project                  # run quality and profile scans
make demo    PROJECT=my-project                  # column-level security: analyst vs. steward
```

Every step after `infra` first checks that the infrastructure exists and stops with a clear message if not.
`make all PROJECT=my-project AUTO_APPROVE=1` runs everything in one go.

Expected output of `make demo` (wording of the error may differ):

```text
---- as analyst   SELECT lei, legal_name, coverage_desk ...                 -> rows
---- as analyst   SELECT lei, relationship_manager_email, internal_credit_limit_eur_mn ...
     DENIED: Access Denied: ... does not have permission to access policy tag ...
---- as steward   SELECT lei, relationship_manager_email, internal_credit_limit_eur_mn ...  -> rows
```

Set `enable_data_masking = true` in `terraform.tfvars` to show masked values to analysts for Confidential columns
instead of an error.

**Clean up:** `make destroy PROJECT=my-project`, or delete the sandbox project.

## What to look at in the console

1. **Knowledge Catalog → Glossaries →** *Finance and supervisory glossary*: categories, terms, and the columns each term defines.
2. **BigQuery → finance_curated → rpt_bank_capital_kpis**: column descriptions, glossary terms, the governance aspect, CDE flags, the *Data quality* and *Data profile* tabs, and the *Lineage* tab back to the raw files.
3. **BigQuery → client_coverage → Schema**: policy tags on the sensitive columns.
4. **Dataplex → Manage lakes → finance**: raw and curated zones with their assets.
5. **BigQuery → finance_governance.dq_results**: rule results as a table, ready for a DQ dashboard.

## Data quality rules

| Table | Rule | Dimension | Why it matters |
|---|---|---|---|
| dim_reporting_entity | LEI not null, unique, ISO 17442 format | Completeness, uniqueness, validity | LEI is the join key for every report |
| dim_reporting_entity | Legal name resolved in GLEIF | Completeness | Unmatched LEIs mean broken reference data |
| dim_reporting_entity | ≥ 95% of LEIs `ISSUED`, not lapsed | Freshness | Lapsed LEIs carry outdated reference data |
| dim_reporting_entity | Country is ISO 3166-1 alpha-2 | Validity | |
| fct_supervisory_metric | Reference date is one of the 4 exercise dates | Validity | Catches period parsing errors |
| fct_supervisory_metric | Every bank exists in `dim_reporting_entity` | Consistency | Referential integrity |
| fct_supervisory_metric | > 10,000 rows | Volume | Catches truncated downloads |
| rpt_bank_capital_kpis | One row per bank and date | Uniqueness | |
| rpt_bank_capital_kpis | CET1 ratio between 0 and 1 | Validity | Catches percent vs. decimal errors |
| rpt_bank_capital_kpis | CET1 ≥ 4.5% (CRR Art. 92) | Accuracy | A failure is a finding to investigate |
| rpt_bank_capital_kpis | CET1 ≤ Tier 1 ≤ Total capital | Consistency | Capital stack must be monotonic |
| rpt_bank_capital_kpis | TREA > 0, leverage ratio 0 to 50% | Validity | |
| rpt_bank_balance_sheet | Assets = liabilities + equity (±0.5%) | Accuracy | Accounting identity |
| rpt_bank_balance_sheet | Within 15% of EBA total assets (≥ 80% of banks) | Consistency | Cross-source reconciliation; scope differences are explained, not "fixed" |
| rpt_bank_balance_sheet | Fiscal year ended in the last 24 months | Freshness | Stale reports |

The full list, with thresholds, is in [`terraform/data_quality.tf`](terraform/data_quality.tf).

## Cost

Everything runs in `europe-west3` (Frankfurt). The datasets are small (tens of MB), the scans run on demand, and
no compute stays running. A full build and demo should cost a few euros at most. Destroy the project afterwards.
Dataplex discovery on the raw zone is scheduled weekly; disable it in `terraform/lake.tf` if you keep the project.

## Data sources and licences

| Source | Content | Licence |
|---|---|---|
| [EBA EU-wide Transparency Exercise 2025](https://www.eba.europa.eu/risk-and-data-analysis/risk-analysis/eu-wide-transparency-exercise) | Bank-level capital, leverage, P&L, balance sheet, credit and market risk, sovereign exposures; reference dates Sep 2024 to Jun 2025 | Re-use permitted with acknowledgement of the source (EBA) |
| [GLEIF LEI data](https://www.gleif.org/en/lei-data/gleif-golden-copy) via the public API | Legal names, legal forms, addresses, registration status, parent relationships | CC0 1.0 |
| [ESEF annual financial reports](https://filings.xbrl.org/docs/about) via filings.xbrl.org (XBRL International) | IFRS consolidated statements of listed banks, as xBRL-JSON | "No restrictions on the ways that the data can be used"; reports are published by the issuers |

Market data scrapers such as yfinance are deliberately not used: their source's terms do not allow redistribution.

The EBA discontinued the Transparency Exercise after the 2025 edition; bank disclosures now go to the EBA
**Pillar 3 Data Hub**. The 2025 data stays a good, stable demo set, and adding the Pillar 3 Data Hub as a second
source is a natural next step.

`client_coverage` is **synthetic**. Names are placeholders, e-mails use the reserved `example.com` domain and the
ratings and limits are generated from a hash of the LEI. It contains no real bank-internal information.

## EU bank lookup app

[`app/`](app/) is a small static web app, in the DataFrankfurt style, where you type a bank's name or LEI and
see its capital ratios, balance sheet and GLEIF entity data. It is published to GitHub Pages at
**https://datafrankfurt.de/dataplex-governed-lakehouse/** by
[`.github/workflows/bank-lookup-app.yml`](.github/workflows/bank-lookup-app.yml), which rebuilds
`app/data/banks.json` from the public EBA and GLEIF sources (same item codes as the curated SQL). It uses public
data only; the synthetic `client_coverage` table is never published.

Preview locally after `make fetch`:

```bash
python3 scripts/build_app_data.py data/raw/eba/transparency_2025/tr_oth.csv data/raw/gleif/lei_records.csv app/data/banks.json
python3 -m http.server -d app 8000   # open http://localhost:8000
```

## Repository layout

```text
terraform/          lake, zones, datasets, tables, policy tags, glossary, aspect types, entry links, scans
terraform/schemas/  BigQuery table schemas with column descriptions and policy tags
metadata/           glossary.yaml and table_aspects.yaml: the governance content, editable by business users
sql/curated/        raw-to-curated transformations
scripts/            download, load, catalog enrichment, quality scans, access demo
docs/               governance model and case study
app/                EU bank lookup web app (GitHub Pages)
```

## Next steps in a real engagement

- Curate the credit risk template (`tr_cre`) and link the *Non-performing exposure* and *Exposure class* terms.
- Add the EBA Pillar 3 Data Hub and ECB statistics as further sources in the raw zone.
- Schedule the scans, alert on failures, and build a DQ dashboard on `finance_governance.dq_results`.
- Replace the demo service accounts with Google groups (`analysts@`, `stewards@`) from the identity provider.
- Publish `rpt_bank_capital_kpis` as a Knowledge Catalog **data product** with an owner and access request flow.
- Run `terraform plan` in CI on every pull request.

See [`docs/governance-model.md`](docs/governance-model.md) for roles and classification, and
[`docs/case-study.md`](docs/case-study.md) for the client-facing write-up.
