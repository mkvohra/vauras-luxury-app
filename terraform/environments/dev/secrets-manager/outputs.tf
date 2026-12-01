output "secret_arn" {
  value = module.secrets_manager.secret_arn
}

output "secret_name" {
  value = module.secrets_manager.secret_name
}

output "alertmanager_notification_secret_arn" {
  description = "ARN of the Alertmanager notification secret, whose value is managed outside Terraform."
  value       = module.secrets_manager.alertmanager_notification_secret_arn
}


output "alertmanager_notification_secret_name" {
  description = "Name of the environment-scoped Alertmanager notification secret."
  value       = module.secrets_manager.alertmanager_notification_secret_name
}