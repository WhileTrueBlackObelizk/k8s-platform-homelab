variable "cluster_name" {
  type        = string
  description = "Name of the local kind cluster."
  default     = "homelab"

  validation {
    condition     = can(regex("^[a-z0-9]([-a-z0-9]*[a-z0-9])?$", var.cluster_name))
    error_message = "cluster_name must be a lowercase DNS label."
  }
}

variable "node_image" {
  type        = string
  description = "kindest/node image. The default matches a kind v0.33 image line."
  default     = "kindest/node:v1.34.11"
}

variable "http_port" {
  type        = number
  description = "Host port mapped to ingress-nginx HTTP (container port 80)."
  default     = 8080

  validation {
    condition     = var.http_port > 1023 && var.http_port < 65536
    error_message = "http_port must be an unprivileged TCP port."
  }
}

variable "https_port" {
  type        = number
  description = "Host port mapped to ingress-nginx HTTPS (container port 443)."
  default     = 8443

  validation {
    condition     = var.https_port > 1023 && var.https_port < 65536
    error_message = "https_port must be an unprivileged TCP port."
  }
}

variable "argocd_chart_version" {
  type        = string
  description = "argo-cd Helm chart version (app version v3.6.6)."
  default     = "10.20.12"
}

variable "ingress_nginx_chart_version" {
  type        = string
  description = "ingress-nginx Helm chart version."
  default     = "4.15.1"
}

variable "metrics_server_chart_version" {
  type        = string
  description = "metrics-server Helm chart version. kind needs this for the HPA. k3s already includes metrics-server."
  default     = "3.14.0"
}
