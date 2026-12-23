output "url" {
  description = "Where to open the app once DNS points at the entry point."
  value       = "https://${module.app.hostname}"
}

output "namespace" {
  description = "Kubernetes namespace."
  value       = module.app.namespace
}

output "set_secrets_command" {
  description = "Run this after apply."
  value       = "scripts/set-secret-file.sh ${module.app.namespace} ${module.app.file_secret_name} credentials.yaml"
}
