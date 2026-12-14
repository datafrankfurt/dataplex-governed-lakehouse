terraform {
  required_version = ">= 1.6"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = ">= 8.0, < 9.0"
    }
    time = {
      source  = "hashicorp/time"
      version = ">= 0.11"
    }
  }
}

provider "google" {
  project = var.project_id
  region  = var.region

  default_labels = {
    domain     = "finance"
    managed-by = "terraform"
    repo       = "dataplex-governed-lakehouse"
  }
}
