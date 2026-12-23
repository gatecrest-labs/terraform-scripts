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

run "plain_app_is_unchanged" {
  command = plan

  assert {
    condition     = length(kubernetes_deployment_v1.this.spec[0].template[0].spec[0].container) == 1 && length(kubernetes_deployment_v1.this.spec[0].template[0].spec[0].init_container) == 0 && length(kubernetes_deployment_v1.this.spec[0].template[0].spec[0].container[0].volume_mount) == 1
    error_message = "An app with no extras must deploy as before."
  }
  assert {
    condition     = output.service_url == "http://demo.demo.svc.cluster.local:8080"
    error_message = "Service name must not change."
  }
}

run "service_name_is_valid_when_the_app_starts_with_a_digit" {
  command = plan
  variables {
    name = "4thealth"
  }
  assert {
    condition     = kubernetes_service_v1.this.metadata[0].name == "app-4thealth" && output.service_url == "http://app-4thealth.4thealth.svc.cluster.local:8080"
    error_message = "Service names must start with a letter."
  }
}

run "written_files_are_seeded_and_mounted_one_by_one" {
  command = plan
  variables {
    file_mounts = { "/app/users.json" = "{}", "/app/history.db" = "" }
  }
  assert {
    condition     = length(kubernetes_deployment_v1.this.spec[0].template[0].spec[0].init_container) == 1
    error_message = "Files must be seeded before the app starts."
  }
  assert {
    condition     = toset([for m in kubernetes_deployment_v1.this.spec[0].template[0].spec[0].container[0].volume_mount : "${m.mount_path}=${coalesce(m.sub_path, "-")}"]) == toset(["/app/data=-", "/app/users.json=.files/users.json", "/app/history.db=.files/history.db"])
    error_message = "Each written file must be mounted from the data disk."
  }
  assert {
    condition     = kubernetes_config_map_v1.seed[0].data["users.json"] == "{}"
    error_message = "Seed content is missing."
  }
}

run "extra_processes_share_mounts_and_hardening" {
  command = plan
  variables {
    command          = ["gunicorn", "wsgi:app"]
    extra_containers = { collector = { command = ["python", "-m", "app.collector"], env = { RUN_SCHEDULERS = "inline" } } }
    file_mounts      = { "/app/users.json" = "{}" }
  }
  assert {
    condition     = [for c in kubernetes_deployment_v1.this.spec[0].template[0].spec[0].container : c.name] == ["demo", "collector"]
    error_message = "The extra process runs in the same pod."
  }
  assert {
    condition     = alltrue([for c in kubernetes_deployment_v1.this.spec[0].template[0].spec[0].container : length(c.volume_mount) == 2 && c.security_context[0].allow_privilege_escalation == false && c.resources[0].limits["memory"] != ""])
    error_message = "Every process needs the same files and restrictions."
  }
  assert {
    condition     = length(kubernetes_deployment_v1.this.spec[0].template[0].spec[0].container[1].readiness_probe) == 0 && tolist(kubernetes_deployment_v1.this.spec[0].template[0].spec[0].container[0].command) == tolist(["gunicorn", "wsgi:app"])
    error_message = "Only the web process is probed and given the web command."
  }
}

run "settings_secret_files_hosts_and_tcp_probe" {
  command = plan
  variables {
    config_files = { "/app/devices.json" = "{\"devices\":[]}" }
    secret_files = { "/app/smtp_config.json" = "smtp_config.json" }
    host_aliases = { "10.0.0.5" = ["a.example.internal"] }
    probe_type   = "tcp"
  }
  assert {
    condition     = toset([for m in kubernetes_deployment_v1.this.spec[0].template[0].spec[0].container[0].volume_mount : m.mount_path if m.read_only]) == toset(["/app/devices.json", "/app/smtp_config.json"])
    error_message = "Settings and secret files are read-only."
  }
  assert {
    condition     = output.file_secret_name == "demo-files"
    error_message = "Callers need the secret's name."
  }
  assert {
    condition     = one(kubernetes_deployment_v1.this.spec[0].template[0].spec[0].host_aliases).ip == "10.0.0.5"
    error_message = "Host alias missing."
  }
  assert {
    condition     = length(kubernetes_deployment_v1.this.spec[0].template[0].spec[0].container[0].readiness_probe[0].tcp_socket) == 1
    error_message = "TCP probe expected."
  }
}

run "each_process_can_have_its_own_settings" {
  command = plan
  variables {
    extra_containers = { collector = { command = ["run"], env = { RUN_SCHEDULERS = "inline" } } }
  }
  assert {
    condition     = length(kubernetes_deployment_v1.this.spec[0].template[0].spec[0].container[0].env) == 0 && one(kubernetes_deployment_v1.this.spec[0].template[0].spec[0].container[1].env).value == "inline"
    error_message = "Only the extra process gets its own setting."
  }
}

run "databases_are_linked_onto_the_data_disk_before_start" {
  command = plan
  variables {
    command          = ["gunicorn", "wsgi:app"]
    linked_files     = ["/app/history.db"]
    linked_dirs      = ["/app/backups"]
    extra_containers = { collector = { command = ["collect"] } }
  }
  assert {
    condition = (
      slice(kubernetes_deployment_v1.this.spec[0].template[0].spec[0].container[0].command, 4, 9) ==
      tolist(["/app/data", "file:/app/history.db", "dir:/app/backups", "--", "gunicorn"]) &&
      contains(kubernetes_deployment_v1.this.spec[0].template[0].spec[0].container[1].command, "file:/app/history.db")
    )
    error_message = "Every process must link its databases, then run its own command."
  }
}

run "linking_needs_a_command" {
  command = plan
  variables {
    linked_files = ["/app/history.db"]
  }
  expect_failures = [var.linked_files]
}
