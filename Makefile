# Usage: make all PROJECT=my-gcp-project [AUTO_APPROVE=1]
PROJECT ?= $(error Set PROJECT, e.g. make all PROJECT=my-gcp-project)
REGION  ?= europe-west3
TF_APPROVE := $(if $(AUTO_APPROVE),-auto-approve,)

.PHONY: all tools infra check-infra fetch load data catalog dq demo destroy

all: infra data catalog dq demo   ## Build everything end to end (stops at the first error)

tools:       ## Fail early if a required CLI is missing
	@terraform version 2>/dev/null | grep -q "^Terraform v" || { echo "ERROR: terraform not found. Install it with: scripts/install_terraform.sh && export PATH=\"\$$HOME/bin:\$$PATH\""; exit 1; }
	@for t in gcloud bq python3; do command -v $$t >/dev/null 2>&1 || { echo "ERROR: $$t not found."; exit 1; }; done
	@python3 -c "import yaml" 2>/dev/null || { echo "ERROR: PyYAML missing. Run: pip install --user -r requirements.txt"; exit 1; }

infra: tools ## Terraform: APIs, bucket, datasets, lake, zones, policy tags, glossary, aspect types, scans
	terraform -chdir=terraform init -input=false
	terraform -chdir=terraform apply -input=false $(TF_APPROVE) -var project_id=$(PROJECT)
	@$(MAKE) --no-print-directory check-infra PROJECT=$(PROJECT)

check-infra: ## Fail fast if `make infra` has not completed
	@gcloud storage buckets describe gs://$(PROJECT)-finance-raw --project $(PROJECT) --format="value(name)" >/dev/null 2>&1 \
	  || { echo "ERROR: bucket gs://$(PROJECT)-finance-raw not found. Run 'make infra PROJECT=$(PROJECT)' first and check it ends with 'Apply complete!'."; exit 1; }
	@bq --project_id=$(PROJECT) show --format=none finance_curated.dim_reporting_entity >/dev/null 2>&1 \
	  || { echo "ERROR: table finance_curated.dim_reporting_entity not found. Run 'make infra PROJECT=$(PROJECT)' first."; exit 1; }
	@echo "Infrastructure found in $(PROJECT)."

fetch:       ## Download EBA + GLEIF files to ./data (skips files already downloaded)
	scripts/fetch_sources.sh

load: check-infra   ## Land files in the raw zone and build curated tables
	scripts/land_and_load.sh $(PROJECT)

data: fetch load

catalog: check-infra   ## Attach governance and CDE aspects to the curated tables
	python3 scripts/apply_catalog_aspects.py $(PROJECT) $(REGION)

dq: check-infra        ## Run data quality and profile scans
	scripts/run_quality_scans.sh $(PROJECT) $(REGION)

demo: check-infra      ## Column-level security: analyst vs. steward
	scripts/demo_column_security.sh $(PROJECT) $(REGION)

destroy:     ## Remove everything Terraform created
	terraform -chdir=terraform destroy -input=false $(TF_APPROVE) -var project_id=$(PROJECT)
