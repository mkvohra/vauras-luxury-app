# EKS application observability stack.
# Prometheus scrapes application ServiceMonitors; Grafana queries Prometheus;
# Alertmanager receives alerts evaluated from the configured Prometheus rules.

resource "kubernetes_namespace_v1" "observability" {
  metadata {
    name = "observability"
    labels = {
      "app.kubernetes.io/managed-by" = "terraform"
      project                        = "vauras"
      environment                    = "dev"
    }
  }
}

resource "random_password" "grafana_admin" {
  length           = 32
  special          = false
  override_special = ""
}

resource "kubernetes_secret_v1" "grafana_admin" {
  metadata {
    name      = "vauras-grafana-admin"
    namespace = kubernetes_namespace_v1.observability.metadata[0].name
  }

  data = {
    "admin-user"     = "admin"
    "admin-password" = random_password.grafana_admin.result
  }

  type = "Opaque"
}

resource "helm_release" "kube_prometheus_stack" {
  name       = "vauras-monitoring"
  repository = "https://prometheus-community.github.io/helm-charts"
  chart      = "kube-prometheus-stack"
  version    = "69.8.2"
  namespace  = kubernetes_namespace_v1.observability.metadata[0].name

  create_namespace = false
  atomic           = true
  cleanup_on_fail  = true
  timeout          = 900
  values           = [file("${path.module}/observability-values.yaml")]

  depends_on = [kubernetes_secret_v1.grafana_admin]
}

output "grafana_admin_password" {
  description = "Generated Grafana admin password. Treat this Terraform output/state as sensitive."
  value       = random_password.grafana_admin.result
  sensitive   = true
}
