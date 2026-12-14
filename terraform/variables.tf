variable "project_id" {
  description = "Google Cloud project that hosts the lakehouse. Use a fresh sandbox project."
  type        = string
}

variable "region" {
  description = "Region for storage, BigQuery, the Dataplex lake and the policy tags. Default is Frankfurt."
  type        = string
  default     = "europe-west3"
}

variable "catalog_location" {
  description = "Location of the business glossary and the custom aspect types. 'global' lets them be used with entries in any region."
  type        = string
  default     = "global"
}

variable "demo_operator" {
  description = "IAM member that runs the demo, for example \"user:you@example.com\". Gets permission to impersonate the analyst and steward demo service accounts."
  type        = string
}

variable "enable_data_masking" {
  description = "Also create a BigQuery dynamic data masking policy on the Confidential policy tag (analysts see a masked value instead of an error)."
  type        = bool
  default     = false
}

variable "glossary_link_delay" {
  description = "Wait after creating the curated tables before linking glossary terms to their columns, so the catalog has picked the tables up."
  type        = string
  default     = "90s"
}
