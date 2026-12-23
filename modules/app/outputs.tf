output "namespace" {
  description = "Namespace the app runs in."
  value       = var.name
}

output "hostname" {
  description = "Host name the app is served on."
  value       = var.hostname
}

output "service_url" {
  description = "Address other apps in the cluster use."
  value       = "http://${local.service_name}.${var.name}.svc.cluster.local:${var.port}"
}

output "secret_name" {
  description = "Secret the app reads, or null when it needs none."
  value       = local.secret_name
}

output "file_secret_name" {
  description = "Secret holding the app's secret files, or null when it needs none."
  value       = local.file_secret_name
}

output "host_aliases" {
  description = "Extra host names inside the pod."
  value       = var.host_aliases
}
