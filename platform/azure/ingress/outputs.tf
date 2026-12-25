output "ingress_class" {
  value       = "traefik"
  description = "Ingress class apps use."
}

output "storage_class" {
  value       = kubernetes_storage_class_v1.retain.metadata[0].name
  description = "Storage class apps use."
}
