# Governance model

The operating model behind the lakehouse. It is deliberately small, so that a bank can adopt it in weeks and extend it.

## Roles

| Role | Responsibility | In this repo |
|---|---|---|
| **Data owner** | Accountable for a data domain. Approves access to Confidential and Restricted data, signs off definitions. | `data_owner` in the governance aspect |
| **Data steward** | Maintains glossary terms, metadata and quality rules. First contact for data issues. | `data_steward` aspect field; `demo-steward` persona with Fine-Grained Reader |
| **Data engineer** | Builds and runs pipelines from raw to curated. No access to Restricted columns by default. | Terraform and SQL in this repo |
| **Data consumer / analyst** | Uses curated data for reports and analysis. | `demo-analyst` persona |

### RACI for the main governance processes

| Process | Owner | Steward | Engineer | Consumer |
|---|---|---|---|---|
| Define or change a glossary term | A | R | C | C |
| Classify a new column | A | R | C | I |
| Grant access to Restricted data | A | C | I | R (requests) |
| Add or change a data quality rule | A | R | R | C |
| Investigate a failed quality rule | I | A | R | I |
| Onboard a new source into the raw zone | C | C | R/A | I |

## Classification scheme

| Level | Meaning | Examples here | Technical control |
|---|---|---|---|
| **Public** | Already published or freely licensed | EBA facts, GLEIF reference data | Dataset IAM only |
| **Internal** | Derived or internal data, harmless if leaked but not for publication | `rpt_bank_capital_kpis` | Dataset IAM only |
| **Confidential** | Business-sensitive, need-to-know | Internal rating, internal credit limit | Policy tag `Confidential`, optional masking |
| **Restricted** | Personal data (GDPR) or highly sensitive | Relationship manager name and e-mail | Policy tag `Restricted` |

Why only two policy tags: a policy tag denies access to *everyone* without the Fine-Grained Reader role on it.
Tagging Public columns would block legitimate readers and create access request noise. The table-level
classification is therefore metadata (governance aspect), and enforcement starts at Confidential.

## Metadata standard

Every curated table must have:

- a description and column descriptions (in the Terraform schema files),
- the `governance` aspect: owner, steward, source system, refresh frequency, classification, regulatory reference, retention, licence,
- a glossary link for every business-relevant column,
- at least one data quality scan before it is used in a report.

Critical data elements (CDEs) get the `critical-data-element` aspect and at least one completeness and one validity rule.

## Data quality

- Rules are code (`terraform/data_quality.tf`) and are reviewed like code.
- Dimensions follow the usual set: completeness, validity, uniqueness, consistency, accuracy, freshness, volume.
- Thresholds: 100% for structural rules (keys, formats), lower for rules where gaps are legitimate (for example 95% CET1 reporting).
- Results are published to the catalog (visible to every user of the table) and exported to `finance_governance.dq_results` for trend reporting.
- A failure on a regulatory rule (for example CET1 below 4.5%) is a finding to investigate with the owner, not something the pipeline "fixes".

## Regulatory context

The setup touches the principles supervisors look for in bank data management:

- **BCBS 239** (risk data aggregation and reporting): ownership, definitions, CDEs, accuracy and completeness controls, lineage.
- **GDPR**: personal data identified, classified and access-restricted.
- **ECB IReF / BIRD**: LEI as the common entity identifier, consistent definitions between source data and reports.

This repo is a technical starting point, not a compliance assessment.
