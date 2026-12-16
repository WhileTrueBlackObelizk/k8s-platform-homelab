output "kubeconfig_path" {
  description = "Kubeconfig written for this cluster. It contains a client key. Do not commit it."
  value       = kind_cluster.this.kubeconfig_path
}

output "context_name" {
  description = "kubectl context for the cluster, normally kind-<cluster_name>."
  value       = kind_cluster.this.context_name
}

output "demo_url" {
  description = "Demo Ingress once the dev overlay is applied and ingress-nginx is ready."
  value       = "http://podinfo.localtest.me:${var.http_port}"
}
