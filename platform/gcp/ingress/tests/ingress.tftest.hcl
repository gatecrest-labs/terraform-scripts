mock_provider "google" {
  mock_data "google_container_cluster" {
    defaults = {
      endpoint    = "192.0.2.1"
      master_auth = [{ cluster_ca_certificate = "ZXhhbXBsZQ==" }]
    }
  }
}
mock_provider "helm" {}
mock_provider "kubernetes" {}

variables {
  project_id   = "example-project"
  cluster_name = "gatecrest"
  region       = "us-central1"
  ingress_ip   = "10.60.0.10"
}

run "entry_point_is_internal_only" {
  command = plan

  assert {
    condition     = yamldecode(helm_release.traefik.values[0]).service.annotations["networking.gke.io/load-balancer-type"] == "Internal"
    error_message = "The load balancer must be internal."
  }
  assert {
    condition     = yamldecode(helm_release.traefik.values[0]).service.spec.loadBalancerIP == "10.60.0.10"
    error_message = "The load balancer must use the reserved address."
  }
  assert {
    condition     = yamldecode(helm_release.traefik.values[0]).service.spec.externalTrafficPolicy == "Local"
    error_message = "Apps need the user's real address for lockouts and audit logs."
  }
  assert {
    condition     = helm_release.traefik.timeout == 900
    error_message = "A new cluster needs longer than the default to add a node and load balancer."
  }
  assert {
    condition     = yamldecode(helm_release.traefik.values[0]).ports.web.http.redirections.entryPoint.to == "websecure"
    error_message = "HTTP must redirect to HTTPS."
  }
  assert {
    condition     = yamldecode(helm_release.traefik.values[0]).tlsStore.default.defaultCertificate.secretName == "gatecrest-tls"
    error_message = "Traefik must serve the user's certificate."
  }
  assert {
    condition     = kubernetes_storage_class_v1.retain.reclaim_policy == "Retain"
    error_message = "Disks must survive an app being destroyed."
  }
}

run "public_looking_address_is_rejected" {
  command = plan

  variables {
    ingress_ip = "203.0.113.5"
  }

  expect_failures = [var.ingress_ip]
}

run "example_project_is_rejected" {
  command = plan

  variables {
    project_id = "your-gcp-project-id"
  }

  expect_failures = [var.project_id]
}
