provider "kind" {}

# Credentials come from the kind cluster resource. They do not exist on the
# first plan, so `make up` applies the cluster and then the charts.
# client_certificate, client_key and cluster_ca_certificate are PEM text.
provider "helm" {
  kubernetes = {
    host                   = kind_cluster.this.endpoint
    client_certificate     = kind_cluster.this.client_certificate
    client_key             = kind_cluster.this.client_key
    cluster_ca_certificate = kind_cluster.this.cluster_ca_certificate
  }
}
