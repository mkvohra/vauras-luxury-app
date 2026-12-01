output "grafana_admin_password" {
  description = "Generated Grafana admin password. Treat this Terraform output/state as sensitive."
  value       = random_password.grafana_admin.result
  sensitive   = true
}

output "kube_prometheus_stack_release" {
  value = helm_release.kube_prometheus_stack.name
}

output "tempo_release" {
  value = helm_release.tempo.name
}

output "otel_collector_release" {
  value = helm_release.otel_collector.name
}
