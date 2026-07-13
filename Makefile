AWS_PROFILE ?= terraform-deployer
TF_STATE_BUCKET ?= bounty-tf-state-$(shell whoami)
TF_REGION ?= ap-southeast-1
TF_ROLE_ARN ?= arn:aws:iam::470226123486:role/TerraformDeployRole

TF_BACKEND ?= -backend-config="bucket=$(TF_STATE_BUCKET)" \
              -backend-config="region=$(TF_REGION)" \
              -backend-config="use_lockfile=true" \
              -backend-config="assume_role.role_arn=$(TF_ROLE_ARN)" \
              -backend-config="assume_role.session_name=TerraformBackendSession" \
              -backend-config="profile=$(AWS_PROFILE)"

.PHONY: init plan apply destroy fmt lint docs setup-iam test

setup-iam:
	bash scripts/setup/setup-iam-terraform-deployer.sh

init-prod:
	cd terraform/prod && terraform init $(TF_BACKEND) \
	  -backend-config="key=bounty-infra/prod.tfstate"

plan-prod:   ; cd terraform/prod   && terraform plan -out=tfplan
apply-prod:  ; cd terraform/prod   && terraform apply tfplan
destroy-prod:; cd terraform/prod   && terraform destroy

init-staging:
	cd terraform/staging && terraform init $(TF_BACKEND) \
	  -backend-config="key=bounty-infra/staging.tfstate"

plan-staging:   ; cd terraform/staging && terraform plan -out=tfplan
apply-staging:  ; cd terraform/staging && terraform apply tfplan
destroy-staging:; cd terraform/staging && terraform destroy

fmt:  ; terraform fmt -recursive terraform/
lint: ; cd terraform/prod && terraform validate && cd ../../terraform/staging && terraform validate

docker-up:    ; docker compose -f docker/docker-compose.yml up -d
docker-down:  ; docker compose -f docker/docker-compose.yml down
docker-reset: ; docker compose -f docker/docker-compose.yml down -v

test:
	@echo "Running infrastructure tests..."
	@for f in tests/*.sh; do bash "$$f"; done

help:
	@echo "Targets:"
	@echo "  setup-iam              Tạo IAM user + role (chạy 1 lần)"
	@echo "  init-prod / plan-prod / apply-prod / destroy-prod"
	@echo "  init-staging / plan-staging / apply-staging / destroy-staging"
	@echo "  fmt / lint / test"
	@echo "  docker-up / docker-down / docker-reset"
	@echo "AWS profile: $(AWS_PROFILE)"
	@echo "Override:   make AWS_PROFILE=other-profile plan-prod"
