output "release_name" {
  description = "Installed External Secrets Operator Helm release name."
  value       = helm_release.external_secrets.name
}
