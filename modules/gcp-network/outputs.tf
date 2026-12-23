output "network_id" {
  value       = google_compute_network.this.id
  description = "VPC ID."
}

output "subnet_id" {
  value       = google_compute_subnetwork.this.id
  description = "Subnet ID."
}

output "pods_range_name" {
  value       = "pods"
  description = "Secondary range name for pods."
}

output "services_range_name" {
  value       = "services"
  description = "Secondary range name for services."
}

output "nat_egress_ip" {
  value       = google_compute_address.nat.address
  description = "Public address for outbound internet traffic."
}

output "ingress_ip" {
  value       = google_compute_address.ingress.address
  description = "Internal address of the app entry point."
}
