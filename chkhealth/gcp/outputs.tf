output "url" {
  description = "Where to open chkHealth once DNS points at the entry point."
  value       = "https://${module.app.hostname}"
}

output "namespace" {
  description = "Kubernetes namespace."
  value       = module.app.namespace
}

output "secret_name" {
  description = "Secret to create with scripts/set-secrets.sh, or null in demo mode."
  value       = module.app.secret_name
}

output "set_secrets_command" {
  description = "Run this after apply."
  value       = module.app.secret_name == null ? "No secrets needed in demo mode." : "scripts/set-secrets.sh ${module.app.namespace} ${module.app.secret_name} ${join(" ", local.secret_keys)}"
}

output "file_secret_name" {
  description = "Secret for scripts/set-secret-file.sh, or null."
  value       = module.app.file_secret_name
}
