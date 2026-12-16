# Kubernetes platform homelab

A small homelab for learning Kubernetes: a local cluster, Terraform, Argo CD, one demo application, and Prometheus with Grafana.

Maintained by Suren Frey while training as a Fachinformatiker für Anwendungsentwicklung (IHK exam planned for February 2027).

## Kurzfassung

Das ist ein Lernprojekt für zu Hause. Es zeigt einen lokalen Kubernetes-Cluster mit kind, kurze Hinweise zu k3d und ein Ansible-Playbook, das k3s auf Ubuntu installiert. Terraform legt den kind-Cluster an und installiert ingress-nginx, metrics-server und Argo CD. Unter `gitops/` liegt ein App-of-Apps-Setup: eine Demo-Anwendung (`podinfo`) mit Deployment, Service, Ingress, Probes, Ressourcen-Limits, HPA und NetworkPolicy, plus kube-prometheus-stack und ein Grafana-Dashboard. Ich lerne damit parallel zum Linux-Foundation-Kurs LFS158 und danach Richtung KCNA und CKAD. Die Checkliste unten ist der Lernplan. KCNA und CKAD habe ich nicht abgelegt, und hier läuft keine produktive Last.

## Architecture

```mermaid
flowchart TB
  subgraph laptop [Laptop]
    make[Makefile]
    tf[Terraform]
  end
  subgraph repo [Git repository main]
    root[root Application]
    demo[demo overlay]
    mon[monitoring Application]
  end
  subgraph cluster [kind cluster]
    ing[ingress-nginx]
    ms[metrics-server]
    argo[Argo CD]
    app[podinfo]
    prom[kube-prometheus-stack]
  end
  subgraph box [Ubuntu homelab host]
    ansible[Ansible]
    k3s[k3s]
  end

  make --> tf
  tf --> cluster
  tf --> ing
  tf --> ms
  tf --> argo
  root --> argo
  argo --> demo
  argo --> mon
  demo --> app
  mon --> prom
  app --> ing
  prom --> app
  ansible --> k3s
```

GitHub Actions does not run Terraform. It starts kind, applies `gitops/apps/demo/overlays/dev`, and curls `podinfo` `/healthz`.

## What each part is for

| Path | What it shows |
| --- | --- |
| `terraform/` | kind cluster, then ingress-nginx, metrics-server and Argo CD through the Helm provider |
| `gitops/root-app.yaml` | The one manifest you apply by hand so Argo CD can watch this repo |
| `gitops/bootstrap/` | App-of-apps: the demo Application and the monitoring Application |
| `gitops/apps/demo/` | Kustomize base plus a `dev` overlay (Ingress host and class, `environment=dev` label) |
| `gitops/apps/monitoring/` | Helm values, a ServiceMonitor, and a Grafana dashboard ConfigMap |
| `ansible/` | Install a single-node k3s server on Ubuntu |
| `Makefile` | `up`, `down`, `bootstrap`, `status`, `lint` |
| `.github/workflows/ci.yml` | yamllint, kubeconform, Terraform fmt/validate, ansible-lint, helm template, kind deploy |

The demo process is the public image `ghcr.io/stefanprodan/podinfo:6.17.0`. I did not write that program. The manifests around it are the exercise.

## Prerequisites

For `make up` on a laptop:

- Docker
- [kind](https://kind.sigs.k8s.io/) v0.30 or newer (CI uses v0.33.0)
- Terraform >= 1.5 (CI uses 1.17.3)
- kubectl

`make lint` also needs yamllint, kubeconform, ansible-lint and Helm on `PATH`.

kind, plus ingress-nginx, metrics-server and Argo CD, wants a few GB of RAM. kube-prometheus-stack wants more on top. Give the machine about 4 GB free before `make bootstrap`.

## Quickstart

### Demo app

This is the path CI runs, against a cluster CI creates with kind:

```bash
kubectl apply -k gitops/apps/demo/overlays/dev
kubectl -n demo rollout status deployment/podinfo
kubectl -n demo get deploy/podinfo svc/podinfo ingress/podinfo hpa/podinfo networkpolicy/podinfo
kubectl -n demo port-forward svc/podinfo 9898:9898
curl -fsS http://127.0.0.1:9898/healthz
```

`/healthz` answers when the container is up. The HPA object is created here. It only gets CPU metrics after metrics-server is installed (`make up` does that on kind).

### Local kind cluster

```bash
make up
export KUBECONFIG="$PWD/terraform/kubeconfig"
kubectl get nodes
```

`make up` applies the kind cluster first, then the Helm releases. The Helm provider needs the cluster credentials, and those exist only after the cluster resource is in state.

Then apply the demo overlay as above. With ingress-nginx from Terraform, this also works:

```bash
curl -fsS http://podinfo.localtest.me:8080/healthz
```

`podinfo.localtest.me` resolves to `127.0.0.1`. Host port `8080` is `http_port` in Terraform. The dev overlay sets Ingress class `nginx` and that hostname.

```bash
make down
```

`terraform/kubeconfig` and the Terraform state contain the cluster client key. Both are gitignored. Leave them on the machine.

### GitOps

```bash
make bootstrap
make status
```

`make bootstrap` applies `gitops/root-app.yaml`. Argo CD then syncs `gitops/bootstrap` from the `main` branch of this GitHub repository. A change is visible to Argo CD after it is on `main`. Until then, apply the overlay with kubectl.

The root app syncs two Applications:

- `demo` tracks `gitops/apps/demo/overlays/dev`
- `monitoring` installs kube-prometheus-stack `96.3.0` plus `gitops/apps/monitoring/extras`

Open Argo CD with the initial password the server writes into the cluster (username `admin`):

```bash
kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d; echo
kubectl -n argocd port-forward svc/argocd-server 8443:443
```

The port-forward uses the chart's TLS certificate, so the browser warning is expected in this lab.

### k3d

k3d is a manual alternative. Terraform in this repo targets kind.

```bash
k3d cluster create homelab --port "8080:80@loadbalancer" --k3s-arg "--disable=traefik@server:0"
```

k3d's k3s already includes metrics-server. Install ingress-nginx without the kind node selector, then Argo CD, using the chart versions in `terraform/variables.tf`:

```bash
helm upgrade --install ingress-nginx ingress-nginx \
  --repo https://kubernetes.github.io/ingress-nginx \
  --version 4.15.1 \
  --namespace ingress-nginx --create-namespace
helm upgrade --install argocd argo-cd \
  --repo https://argoproj.github.io/argo-helm \
  --version 10.20.12 \
  --namespace argocd --create-namespace
kubectl apply -f gitops/root-app.yaml
```

k3d publishes LoadBalancer port 80 on host port 8080, so the ingress-nginx Service can stay type LoadBalancer.

### k3s on an Ubuntu host

```bash
cp ansible/inventory.example.ini ansible/inventory.ini
# edit ansible/inventory.ini, then:
ansible-playbook ansible/playbooks/install-k3s.yml
```

The playbook installs pinned k3s `v1.37.3+k3s1`, disables Traefik, and writes `/etc/rancher/k3s/k3s.yaml` mode `600`. Copy that file with sudo, replace `127.0.0.1` with the host address, and keep the copy out of git. Allow TCP `6443` if you use the API from another machine.

k3s already ships metrics-server. For the demo Ingress, install ingress-nginx on the host (port 80 is free because Traefik is disabled):

```bash
helm upgrade --install ingress-nginx ingress-nginx \
  --repo https://kubernetes.github.io/ingress-nginx \
  --version 4.15.1 \
  --namespace ingress-nginx --create-namespace \
  --set controller.hostPort.enabled=true \
  --set controller.service.type=ClusterIP
```

There is no `ingress-ready` node label on this host. That selector belongs to the kind cluster only.

## Terraform variables

Defaults live in `terraform/variables.tf`.

| Variable | Default | Role |
| --- | --- | --- |
| `cluster_name` | `homelab` | kind cluster name. Context is `kind-homelab` |
| `node_image` | `kindest/node:v1.34.11` | Node image from the kind v0.33 line |
| `http_port` | `8080` | Host port mapped to container port 80 |
| `https_port` | `8443` | Host port mapped to container port 443 |
| `argocd_chart_version` | `10.20.12` | argo-cd chart (app v3.6.6) |
| `ingress_nginx_chart_version` | `4.15.1` | ingress-nginx chart |
| `metrics_server_chart_version` | `3.14.0` | metrics-server chart, with `--kubelet-insecure-tls` for kind |

```bash
terraform -chdir=terraform apply -var http_port=8081
```

Prefer `make up`, which passes the two apply steps in order.

The monitoring chart version is `96.3.0` in `gitops/bootstrap/monitoring-app.yaml` and `PROM_CHART_VERSION` in the Makefile. `make lint` checks that those two match, and renders the values file with `helm template`.

## Monitoring

kube-prometheus-stack runs Prometheus, Grafana, Alertmanager, node-exporter and kube-state-metrics. Values in `gitops/apps/monitoring/values.yaml` keep two days of metrics and tell Prometheus to pick up ServiceMonitors that do not carry the Helm release label.

`gitops/apps/monitoring/extras/` adds:

- a ServiceMonitor for `podinfo` port `metrics` (9797) in namespace `demo`
- a ConfigMap `podinfo-dashboard` labeled `grafana_dashboard=1`

The chart's Grafana sidecar loads that ConfigMap from any namespace. The dashboard is titled `podinfo`. Its queries use `http_request_duration_seconds_*`, which podinfo registers on the metrics port. One series includes probe traffic, one excludes `/healthz`, `/readyz` and `/metrics`.

Grafana's admin password is generated at install time and stored only in the cluster:

```bash
kubectl -n monitoring get secret kube-prometheus-stack-grafana \
  -o jsonpath='{.data.admin-password}' | base64 -d; echo
kubectl -n monitoring port-forward svc/kube-prometheus-stack-grafana 3000:80
```

The user is `admin`.

## Makefile

| Target | Action |
| --- | --- |
| `make up` | Terraform: kind cluster, then ingress-nginx, metrics-server, Argo CD |
| `make down` | Terraform destroy |
| `make bootstrap` | `kubectl apply` the Argo CD root Application |
| `make status` | Nodes, Argo CD Applications, demo objects |
| `make lint` | yamllint, kubeconform, terraform fmt/validate, ansible-lint, helm template |

## CI

`.github/workflows/ci.yml` runs on pull requests and on pushes to `main`.

- **lint** installs the tools and runs `make lint`.
- **kind demo** starts kind with `kindest/node:v1.34.11`, applies the dev overlay, waits until the Deployment is ready, and curls `/healthz` through `kubectl port-forward`.

CI does not install Argo CD or kube-prometheus-stack.

## Security

No passwords, kubeconfigs or Terraform state belong in this repository. `.gitignore` excludes `terraform/kubeconfig`, `*.tfstate`, local Ansible inventory and `.kube/`.

Terraform state for this lab contains the kind client certificate and key. It stays on the laptop. A remote backend is a later step, and none is configured here.

Argo CD and Grafana generate their admin passwords inside the cluster. The commands above read those Secrets. They are not written into git.

The demo ServiceAccount does not mount an API token. The container runs as the image user (`app`, non-root), drops all capabilities, and uses a read-only root filesystem. emptyDirs cover `/tmp` and `/data` (podinfo's data path).

The NetworkPolicy allows TCP 9898 from namespace `ingress-nginx`, TCP 9797 from namespace `monitoring`, and DNS to `kube-system`. kind's default CNI (kindnet) and k3s's default CNI (Flannel) do not enforce NetworkPolicy. The object is valid and applied. Enforcement needs a CNI such as Calico or Cilium, which is not installed in this lab.

Secrets in GitOps are not solved here. The next step on the learning list is [Sealed Secrets](https://github.com/bitnami-labs/sealed-secrets) or [SOPS](https://github.com/getsops/sops). Until that exists, secret values stay in the cluster and out of the repo.

## Limits

- One kind node. No HA control plane and no workers.
- `make up` is the path I use on a laptop. CI checks the demo manifests, the linters and `helm template`, and does not apply Terraform.
- kube-prometheus-stack is included so the GitOps and dashboard wiring is real. It is sized with a short retention for a homelab, and it is still heavy.
- The k3s playbook installs one Ubuntu server. It does not add agents.

## Learning log

Syllabus for this lab. Boxes stay empty until I have actually done that study. Starting point: Linux Foundation LFS158, then KCNA, then CKAD. I have not passed KCNA or CKAD.

### LFS158 — Introduction to Kubernetes

- [ ] Control plane and nodes
- [ ] Pods and Deployments
- [ ] Labels, selectors and Services
- [ ] Namespaces
- [ ] Readiness and liveness probes
- [ ] Requests and limits
- [ ] Ingress
- [ ] `kubectl describe`, logs and events

### KCNA — Kubernetes and Cloud Native Associate

- [ ] Cloud-native projects used here: Kubernetes, Helm, Argo CD, Prometheus, Grafana
- [ ] HorizontalPodAutoscaler and metrics-server
- [ ] NetworkPolicy
- [ ] Metrics and a Grafana dashboard
- [ ] GitOps with an app-of-apps
- [ ] Terraform and Ansible as the lab's infrastructure code

### CKAD — Certified Kubernetes Application Developer

- [ ] Kustomize base and overlay
- [ ] Security context, dropped capabilities, read-only root filesystem
- [ ] Service account without a mounted token
- [ ] Jobs and CronJobs
- [ ] Multi-container Pods
- [ ] Sealed Secrets or SOPS for GitOps secrets

### Later, still in this lab

- [ ] A CNI that enforces the NetworkPolicy
- [ ] Remote Terraform state
- [ ] More than one overlay (the repo has `dev` only)

## License

[MIT](LICENSE). Copyright (c) 2026 Suren Frey.
