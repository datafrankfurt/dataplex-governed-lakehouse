# Usage: make all PROJECT=my-gcp-project
PROJECT ?= $(error Set PROJECT, e.g. make all PROJECT=my-gcp-project)
REGION  ?= europe-west3

.PHONY: all infra data catalog dq demo destroy

all: infra data catalog dq   ## Build everything end to end

infra:   ## Terraform: APIs, bucket, datasets, lake, zones, policy tags, glossary, aspect types, scans
	terraform -chdir=terraform init -input=false
	terraform -chdir=terraform apply -var project_id=$(PROJECT)

data:    ## Download EBA + GLEIF, land in raw zone, build curated tables
	scripts/fetch_sources.sh
	scripts/land_and_load.sh $(PROJECT)

catalog: ## Attach governance and CDE aspects to the curated tables
	python3 scripts/apply_catalog_aspects.py $(PROJECT) $(REGION)

dq:      ## Run data quality and profile scans
	scripts/run_quality_scans.sh $(PROJECT) $(REGION)

demo:    ## Column-level security: analyst vs. steward
	scripts/demo_column_security.sh $(PROJECT) $(REGION)

destroy: ## Remove everything Terraform created
	terraform -chdir=terraform destroy -var project_id=$(PROJECT)
