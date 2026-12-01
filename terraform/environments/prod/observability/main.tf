# This root is planned only after the external-secrets root has installed
# and registered the ESO CRDs in the EKS API.

# EKS application observability stack.
# Prometheus scrapes application ServiceMonitors; Grafana queries Prometheus;
# Alertmanager receives alerts evaluated from the configured Prometheus rules.

# ESO custom resources are deliberately isolated from the root that installs the ESO CRDs.
resource "kubernetes_manifest" "cluster_secret_store" {
  manifest = {
    apiVersion = "external-secrets.io/v1"
    kind       = "ClusterSecretStore"

    metadata = {
      name = "clusters-secret-store"
    }

    spec = {
      provider = {
        aws = {
          service = "SecretsManager"
          region  = var.aws_region
          auth = {
            jwt = {
              serviceAccountRef = {
                name      = "external-secrets"
                namespace = "kube-system"
              }
            }
          }
        }
      }
    }
  }

  depends_on = [data.terraform_remote_state.external_secrets]
}

resource "kubernetes_namespace_v1" "observability" {
  metadata {
    name = "observability"
    labels = {
      "app.kubernetes.io/managed-by" = "terraform"
      project                        = var.project_name
      environment                    = var.environment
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

# External Secrets Operator retrieves notification credentials from AWS Secrets Manager
# and creates the Kubernetes Secret mounted by Alertmanager.
resource "kubernetes_manifest" "alertmanager_notification_secret" {
  manifest = {
    apiVersion = "external-secrets.io/v1"
    kind       = "ExternalSecret"

    metadata = {
      name      = "vauras-alertmanager-notifications"
      namespace = kubernetes_namespace_v1.observability.metadata[0].name
    }

    spec = {
      refreshInterval = "1h"

      secretStoreRef = {
        kind = "ClusterSecretStore"
        name = "clusters-secret-store"
      }

      target = {
        name           = "vauras-alertmanager-notifications"
        creationPolicy = "Owner"
      }

      data = [
        {
          secretKey = "smtp-password"
          remoteRef = {
            key      = data.terraform_remote_state.secrets_manager.outputs.alertmanager_notification_secret_name
            property = "smtp-password"
          }
        },
        {
          secretKey = "slack-webhook-url"
          remoteRef = {
            key      = data.terraform_remote_state.secrets_manager.outputs.alertmanager_notification_secret_name
            property = "slack-webhook-url"
          }
        }
      ]
    }
  }

  depends_on = [data.terraform_remote_state.external_secrets, kubernetes_manifest.cluster_secret_store]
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

  depends_on = [
    kubernetes_secret_v1.grafana_admin,
    kubernetes_manifest.alertmanager_notification_secret
  ]
}

resource "helm_release" "tempo" {
  name       = "vauras-tempo"
  repository = "https://grafana-community.github.io/helm-charts"
  chart      = "tempo"
  version    = "1.23.3"
  namespace  = kubernetes_namespace_v1.observability.metadata[0].name

  create_namespace = false
  atomic           = true
  cleanup_on_fail  = true
  timeout          = 600
  values           = [file("${path.module}/tempo-values.yaml")]
}

resource "helm_release" "otel_collector" {
  name       = "vauras-otel-collector"
  repository = "https://open-telemetry.github.io/opentelemetry-helm-charts"
  chart      = "opentelemetry-collector"
  version    = "0.113.0"
  namespace  = kubernetes_namespace_v1.observability.metadata[0].name

  create_namespace = false
  atomic           = true
  cleanup_on_fail  = true
  timeout          = 600
  values           = [file("${path.module}/otel-collector-values.yaml")]

  depends_on = [helm_release.tempo]
}
