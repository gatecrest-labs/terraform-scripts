mock_provider "kubernetes" {}

variables {
  name            = "demo"
  image           = "registry.example.com/demo:1.0"
  port            = 8080
  hostname        = "demo.example.internal"
  health_path     = "/healthz"
  data_mount_path = "/app/data"
}

run "one_replica_recreate" {
  command = plan

  assert {
    condition     = kubernetes_deployment_v1.this.spec[0].replicas == "1"
    error_message = "Apps keep state in local files, so exactly one replica."
  }
  assert {
    condition     = kubernetes_deployment_v1.this.spec[0].strategy[0].type == "Recreate"
    error_message = "The old pod must stop before the new one starts."
  }
  assert {
    condition     = kubernetes_deployment_v1.this.wait_for_rollout == false
    error_message = "Apply must not hang when the image or secret is missing."
  }
}

run "hardened_pod" {
  command = plan

  assert {
    condition     = kubernetes_deployment_v1.this.spec[0].template[0].spec[0].security_context[0].run_as_non_root == true
    error_message = "Pod must run as non-root."
  }
  assert {
    condition     = kubernetes_deployment_v1.this.spec[0].template[0].spec[0].container[0].security_context[0].allow_privilege_escalation == false
    error_message = "No privilege escalation."
  }
  assert {
    condition     = kubernetes_deployment_v1.this.spec[0].template[0].spec[0].automount_service_account_token == false
    error_message = "Apps do not call the Kubernetes API."
  }
  assert {
    condition     = kubernetes_deployment_v1.this.spec[0].template[0].spec[0].container[0].resources[0].limits["memory"] != ""
    error_message = "Containers need resource limits."
  }
}

run "no_secret_reference_without_keys" {
  command = plan

  assert {
    condition     = length(kubernetes_deployment_v1.this.spec[0].template[0].spec[0].container[0].env_from) == 1
    error_message = "Only the config map should be referenced."
  }
  assert {
    condition     = output.secret_name == null
    error_message = "No secret is expected."
  }
}

run "secret_is_referenced_not_managed" {
  command = plan

  variables {
    secret_keys = ["SECRET_KEY"]
  }

  assert {
    condition     = kubernetes_deployment_v1.this.spec[0].template[0].spec[0].container[0].env_from[1].secret_ref[0].name == "demo-secrets"
    error_message = "The deployment must read the secret the script creates."
  }
  assert {
    condition     = output.secret_name == "demo-secrets"
    error_message = "Callers need the secret name."
  }
}

run "only_ingress_and_listed_clients_get_in" {
  command = plan

  variables {
    allowed_client_namespaces = ["4texecutive"]
  }

  assert {
    condition = toset([
      for f in kubernetes_network_policy_v1.this.spec[0].ingress[0].from :
      f.namespace_selector[0].match_labels["kubernetes.io/metadata.name"]
    ]) == toset(["traefik", "4texecutive"])
    error_message = "Only the ingress and listed namespaces may connect."
  }
  assert {
    condition     = output.service_url == "http://demo.demo.svc.cluster.local:8080"
    error_message = "In-cluster address is wrong."
  }
}

run "a_retained_disk_can_be_reattached" {
  command = plan

  variables {
    data_volume_name = "pvc-1234"
  }

  assert {
    condition     = kubernetes_persistent_volume_claim_v1.this.spec[0].volume_name == "pvc-1234"
    error_message = "The claim must bind the named volume."
  }
}

# GKE Autopilot adds these itself; declaring them stops every plan wanting to remove them.
run "autopilot_defaults_are_declared" {
  command = plan

  assert {
    condition     = kubernetes_deployment_v1.this.spec[0].template[0].spec[0].container[0].resources[0].requests["ephemeral-storage"] == "1Gi" && kubernetes_deployment_v1.this.spec[0].template[0].spec[0].container[0].resources[0].limits["ephemeral-storage"] == "1Gi"
    error_message = "Scratch disk space must be declared."
  }
  assert {
    condition     = one([for t in kubernetes_deployment_v1.this.spec[0].template[0].spec[0].toleration : t.value if t.key == "kubernetes.io/arch"]) == "amd64"
    error_message = "The amd64 toleration must be declared."
  }
}
