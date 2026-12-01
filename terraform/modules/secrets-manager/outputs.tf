output "secret_arn" {
  value = aws_secretsmanager_secret.this.arn
}

output "secret_name" {
  value = aws_secretsmanager_secret.this.name
}

output "alertmanager_notification_secret_arn" {
  description = "ARN of the metadata-only Secrets Manager secret containing Alertmanager notification credentials."
  value       = aws_secretsmanager_secret.alertmanager_notifications.arn
}


output "alertmanager_notification_secret_name" {
  description = "Name of the environment-scoped Alertmanager notification secret."
  value       = aws_secretsmanager_secret.alertmanager_notifications.name
}
