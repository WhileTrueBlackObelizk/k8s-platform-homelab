.DEFAULT_GOAL := help

TERRAFORM_DIR := terraform
KUBERNETES_VERSION := 1.34.0
PROM_CHART_VERSION := 96.3.0

.PHONY: help up down bootstrap status lint

help: ## List targets
	@awk 'BEGIN {FS = ":.*##"} /^[a-zA-Z_-]+:.*?##/ {printf "  %-12s %s\n", $$1, $$2}' $(MAKEFILE_LIST)

up: ## Create the kind cluster, then install ingress-nginx, metrics-server and Argo CD
	terraform -chdir=$(TERRAFORM_DIR) init -input=false
	terraform -chdir=$(TERRAFORM_DIR) apply -auto-approve -target=kind_cluster.this
	terraform -chdir=$(TERRAFORM_DIR) apply -auto-approve

down: ## Delete the kind cluster and the Helm releases Terraform created
	terraform -chdir=$(TERRAFORM_DIR) destroy -auto-approve

bootstrap: ## Register the Argo CD root Application (syncs gitops/bootstrap from GitHub main)
	kubectl apply -f gitops/root-app.yaml

status: ## Show nodes, Argo CD apps and the demo workload
	@kubectl get nodes
	@kubectl -n argocd get applications.argoproj.io 2>/dev/null || echo "Argo CD applications are not installed yet."
	@kubectl -n demo get deploy,pods,svc,ingress,hpa,networkpolicy 2>/dev/null || echo "demo namespace is not deployed yet."

lint: ## Run yamllint, kubeconform, terraform fmt/validate, ansible-lint and helm template
	yamllint .
	kubeconform -summary -strict -kubernetes-version $(KUBERNETES_VERSION) \
		-schema-location default \
		-schema-location 'https://raw.githubusercontent.com/datreeio/CRDs-catalog/main/{{.Group}}/{{.ResourceKind}}_{{.ResourceAPIVersion}}.json' \
		$(shell find gitops -type f \( -name '*.yaml' -o -name '*.yml' \) ! -name kustomization.yaml ! -name values.yaml)
	terraform -chdir=$(TERRAFORM_DIR) fmt -check -recursive
	terraform -chdir=$(TERRAFORM_DIR) init -backend=false -input=false
	terraform -chdir=$(TERRAFORM_DIR) validate
	ansible-lint ansible/playbooks/install-k3s.yml
	@grep -q "targetRevision: $(PROM_CHART_VERSION)" gitops/bootstrap/monitoring-app.yaml
	helm repo add prometheus-community https://prometheus-community.github.io/helm-charts --force-update
	helm template kube-prometheus-stack prometheus-community/kube-prometheus-stack \
		--version $(PROM_CHART_VERSION) \
		--namespace monitoring \
		--values gitops/apps/monitoring/values.yaml \
		>/dev/null
