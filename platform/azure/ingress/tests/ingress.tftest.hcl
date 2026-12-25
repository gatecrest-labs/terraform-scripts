mock_provider "azurerm" {
  mock_data "azurerm_kubernetes_cluster" {
    defaults = {
      kube_config = [{
        host                   = "https://192.0.2.1"
        client_certificate     = "ZXhhbXBsZQ=="
        client_key             = "ZXhhbXBsZQ=="
        cluster_ca_certificate = "ZXhhbXBsZQ=="
      }]
    }
  }
}
mock_provider "helm" {}
mock_provider "kubernetes" {}

variables {
  subscription_id = "11111111-1111-1111-1111-111111111111"
  ingress_ip      = "10.70.15.250"
}

run "entry_point_is_internal_only" {
  command = plan

  assert {
    condition     = yamldecode(helm_release.traefik.values[0]).service.annotations["service.beta.kubernetes.io/azure-load-balancer-internal"] == "true"
    error_message = "The load balancer must be internal."
  }
  assert {
    condition     = yamldecode(helm_release.traefik.values[0]).service.annotations["service.beta.kubernetes.io/azure-load-balancer-ipv4"] == "10.70.15.250"
    error_message = "The load balancer must use the reserved address."
  }
  assert {
    condition     = yamldecode(helm_release.traefik.values[0]).service.spec.externalTrafficPolicy == "Local"
    error_message = "Apps need the user's real address for lockouts and audit logs."
  }
  assert {
    condition     = yamldecode(helm_release.traefik.values[0]).ports.web.http.redirections.entryPoint.to == "websecure"
    error_message = "HTTP must redirect to HTTPS."
  }
  assert {
    condition     = kubernetes_storage_class_v1.retain.reclaim_policy == "Retain" && kubernetes_storage_class_v1.retain.parameters.resourceGroup == "gatecrest-data"
    error_message = "Disks must survive an app and the cluster being destroyed."
  }
}

run "public_looking_address_is_rejected" {
  command = plan

  variables {
    ingress_ip = "203.0.113.5"
  }

  expect_failures = [var.ingress_ip]
}

run "example_subscription_is_rejected" {
  command = plan

  variables {
    subscription_id = "00000000-0000-0000-0000-000000000000"
  }

  expect_failures = [var.subscription_id]
}
