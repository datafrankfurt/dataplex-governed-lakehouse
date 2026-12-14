# Case study: a governed lakehouse for EU banking data in two weeks

## Situation

Banks in the euro area have more reporting data than ever (FINREP, COREP, AnaCredit, and IReF on the way), and
supervisors expect them to know where every figure comes from, what it means and who is responsible for it
(BCBS 239). On Google Cloud, the tools for this exist: Knowledge Catalog (formerly Dataplex), BigQuery policy
tags, data quality scans and lineage. Many teams use them only partially, because nobody has set up the
operating model around them.

## Goal

Show, on real European supervisory data, what a minimal but complete governance setup looks like, built so that
a bank team can run it, review it and extend it.

## Approach

1. **Structure.** One Dataplex lake per domain (`finance`), a raw zone for data as delivered and a curated zone for typed, documented tables.
2. **Data.** EBA 2025 Transparency Exercise for about 120 EU banks, enriched with GLEIF LEI reference data, plus a synthetic internal table with personal and confidential data.
3. **Meaning.** A business glossary of 24 terms with CRR and ISO references, linked to the columns that implement them.
4. **Accountability.** Owner, steward, source, refresh, classification and regulatory reference on every table, and critical data elements flagged at column level.
5. **Protection.** A four-level classification. Confidential and Restricted columns are enforced with policy tags and demonstrated with an analyst and a steward persona.
6. **Trust.** 26 data quality rules in 4 scans, covering keys, formats, referential integrity, the capital stack and the CRR Pillar 1 minimum, plus data profiles and automatic lineage.
7. **Everything as code.** Terraform, SQL and YAML in Git, so every change to a definition, rule or permission is reviewable.

## Result

- A working environment in `europe-west3` (Frankfurt) that builds from scratch in about 30 minutes and costs a few euros.
- Business users edit definitions and metadata in two YAML files; engineers never hand-edit the catalog.
- The access demo shows the same query returning data for the steward and an access error for the analyst.
- Data quality results are visible on each table in the catalog and stored for trend reporting.

## How this maps to a client engagement

| Week | Activities |
|---|---|
| 1 | Pick one domain and 5 to 10 critical reports. Agree roles, classification scheme and glossary for that scope. Deploy lake, zones and catalog structure. |
| 2 | Curate the in-scope tables, link terms, apply policy tags, implement quality rules for the CDEs, hand over runbook and training to the data team. |

After that, each further domain reuses the same pattern.

## Built by

[datafrankfurt](https://datafrankfurt.de): data consulting in Frankfurt, focused on ECB reporting (BIRD, IReF) and data governance on Google Cloud.
