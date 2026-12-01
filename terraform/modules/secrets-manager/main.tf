#GENERATE THE JWT SIGNING SECRET
#(shared between auth-service and cart-service - auth signs token, cart verifies them)

resource "random_password" "jwt_secret" {

  length  = 40
  special = false
}

#----------------------------------------------------------------------------------------------------------

#SECRET MANAGER SECRET (container for the app's runtime secrets)

resource "aws_secretsmanager_secret" "this" {

  name = "${var.project_name}/${var.environment}/app-secrets"

  description = "Runtime secrets for ${var.project_name} (${var.environment})"

  tags = {
    Project     = var.project_name
    Environment = var.environment
  }
}

#-----------------------------------------------------------------------------------------------------------------

#SECRET VERSION (the actual JSON content, in one place used by both services)

resource "aws_secretsmanager_secret_version" "this" {

  secret_id = aws_secretsmanager_secret.this.id

  secret_string = jsonencode({
    DB_HOST     = var.db_host
    DB_PORT     = var.db_port
    DB_NAME     = var.db_name
    DB_USER     = var.db_username
    DB_PASSWORD = var.db_password
    JWT_SECRET  = random_password.jwt_secret.result
  })
}

# Metadata-only secret for Alertmanager notification credentials.
# Its value is populated separately in AWS Secrets Manager so credentials
# never enter Terraform configuration or Terraform state.
resource "aws_secretsmanager_secret" "alertmanager_notifications" {
  name        = "${var.project_name}/${var.environment}/alertmanager-notifications"
  description = "Gmail SMTP and Slack webhook credentials for Vauras Alertmanager (${var.environment})"

  tags = {
    Project     = var.project_name
    Environment = var.environment
    Purpose     = "alertmanager-notifications"
  }
}