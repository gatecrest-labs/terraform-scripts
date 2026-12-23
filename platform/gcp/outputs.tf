output "project_id" {
  value       = var.project_id
  description = "GCP project."
}

output "region" {
  value       = var.region
  description = "Region."
}

output "cluster_name" {
  value       = google_container_cluster.this.name
  description = "GKE cluster name."
}

output "kubeconfig_command" {
  value       = "gcloud container clusters get-credentials ${google_container_cluster.this.name} --region ${var.region} --project ${var.project_id}"
  description = "Run this to point kubectl at the cluster."
}

output "registry_url" {
  value       = "${var.region}-docker.pkg.dev/${var.project_id}/${google_artifact_registry_repository.this.repository_id}"
  description = "Where to push app images."
}

output "nat_egress_ip" {
  value       = module.network.nat_egress_ip
  description = "Source address seen by internet destinations."
}

output "pods_cidr" {
  value       = var.pods_cidr
  description = "Source range seen by your systems over VPN. Allow this on FortiManager, Check Point and BIG-IP."
}

output "ingress_ip" {
  value       = module.network.ingress_ip
  description = "Internal address to point app DNS records at."
}

output "vpn_gateway_ips" {
  value       = var.enable_vpn ? module.vpn[0].gateway_ips : null
  description = "Cloud VPN addresses to configure on your firewall."
}

output "vpn_bgp_addresses" {
  value       = var.enable_vpn ? module.vpn[0].bgp_addresses : null
  description = "BGP addresses for each tunnel."
}
