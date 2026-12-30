# GCP (GKE)

> **Partly tested.** On 2026-12-23 the platform, entry point and chkHealth in demo mode were
> deployed. The app was used through `kubectl port-forward`, and HTTPS routing through the entry
> point was checked the same way. On 2026-12-30 4tHealth+, 4tLog and 4tExecutive were running on
> GKE and used through `kubectl port-forward` with no issues. The VPN, the internal load balancer
> address and use with a real Check Point server have **not** been tested. Please report what
> you find. It creates billed resources; see the [warning](../README.md#read-this-first).

This builds on **GKE**, Google's Kubernetes service. (EKS is Amazon's; see [aws.md](aws.md).)

## How it works

You clone this repository to your own computer and run everything from there. Terraform and the
scripts create and manage resources in your GCP project.

| Step | What you do | Folder | How often |
|---|---|---|---|
| 1 | Build the network, cluster and image registry | `platform/gcp` | Once |
| 2 | Connect your network with a VPN (optional for a first test) | `platform/gcp` | Once |
| 3 | Build the entry point, the internal HTTPS front door for all apps | `platform/gcp/ingress` | Once |
| 4 | Build each app's image, deploy the app, point a host name at it | `<app>/gcp` | Per app |

In each folder you copy `terraform.tfvars.example` to `terraform.tfvars`, edit it, and run
Terraform. Each folder keeps its own state.

Apps have no `ingress` folder of their own: they all share the one entry point, and each app's
Terraform adds its own route to it.

**Just want to try it?** Do steps 1, 3 and 4 with demo mode, and
[test from your computer without a VPN](#testing-without-a-vpn).

## What gets created

| Folder | Creates |
|---|---|
| `platform/gcp` | VPC, Cloud NAT with a fixed address, internal address, GKE Autopilot cluster with private nodes, KMS key, Artifact Registry, optional HA VPN |
| `platform/gcp/ingress` | Traefik behind an internal load balancer, and a disk class that keeps disks |
| `chkhealth/gcp` | chkHealth: one pod, one disk, HTTPS through Traefik |
| `4thealth-plus/gcp` | 4tHealth+: one pod (web and collector), one disk |
| `4thealth/gcp` | 4tHealth: one pod, one disk |
| `4tlog/gcp` | 4tLog: one pod (web and collector), one disk |
| `f5health/gcp` | f5Health: one pod, one disk |
| `4texecutive/gcp` | 4tExecutive: one pod, one disk |
| `4tanalyst/gcp` | 4tAnalyst: one pod, one disk |

Billed items include the GKE cluster and its pods, Cloud NAT, external addresses, VPN tunnels,
the load balancer, persistent disks, KMS and image storage. Use the
[GCP pricing calculator](https://cloud.google.com/products/calculator) and set a budget alert.

## Before you start

- A GCP project with billing enabled, where you can create networks, clusters and IAM bindings
  (Owner on a test project is simplest).
- Terraform 1.9+, `gcloud`, `kubectl`, the `gke-gcloud-auth-plugin` and Docker.
- Your public IP address (`curl -s https://checkip.amazonaws.com`).

```bash
gcloud auth login
gcloud auth application-default login
gcloud config set project YOUR_PROJECT_ID
gcloud services enable serviceusage.googleapis.com cloudresourcemanager.googleapis.com
gcloud components install gke-gcloud-auth-plugin kubectl
```

Run every command below from the root of this repository.

## Step 1: build the platform

The platform is built once and shared by every app. If you are reusing a `terraform.tfvars` from
an earlier build, check `deletion_protection`: `false` leaves the new cluster unprotected. Use
`true` for anything you intend to keep.

```bash
cp platform/gcp/terraform.tfvars.example platform/gcp/terraform.tfvars
# Edit it: project_id, authorized_cidrs (your IP/32), onprem_cidrs.
terraform -chdir=platform/gcp init
terraform -chdir=platform/gcp plan
terraform -chdir=platform/gcp apply
terraform -chdir=platform/gcp output
```

The cluster takes a while to create. Keep the outputs; later steps use them.

State is stored on your machine and contains sensitive values, including the VPN key. To keep it
in a bucket instead, copy `backend.tf.example` to `backend.tf` in each folder before `init`.

## Step 2: connect your network

Skip this if you already have Cloud Interconnect or a VPN into this VPC.

Set these in `platform/gcp/terraform.tfvars`, then apply again:

```hcl
enable_vpn   = true
vpn_peer_ip  = "198.51.100.10"  # your firewall's public address
vpn_peer_asn = 65010            # your firewall's BGP ASN
```

```bash
export TF_VAR_vpn_shared_secret="$(openssl rand -base64 32)"
echo "$TF_VAR_vpn_shared_secret"   # enter this on your firewall
terraform -chdir=platform/gcp apply
terraform -chdir=platform/gcp output vpn_gateway_ips
terraform -chdir=platform/gcp output vpn_bgp_addresses
```

Keep the key somewhere safe: you need the same value for every later apply.

On your firewall, create **two** IKEv2 tunnels, one to each cloud gateway address, with BGP on each
using the addresses in `vpn_bgp_addresses`. The cloud ASN is `64514` unless you changed it.

### Firewall rules on your side

| From | To | Port |
|---|---|---|
| Your users | `ingress_ip` | TCP 443 (and 80, which redirects) |
| `pods_cidr` (default `10.61.0.0/16`) | Check Point MDS, SmartEvent and log servers | TCP 443 |
| `pods_cidr` | RADIUS, TACACS+, LDAP, SNMP, as you use them | the usual ports |

**Over VPN your systems see pod addresses, not the NAT address.** Allow `pods_cidr` in firewall
rules and in any trusted-client lists on the management server. `nat_egress_ip` is only what
internet services see.

## Step 3: build the entry point

```bash
$(terraform -chdir=platform/gcp output -raw kubeconfig_command)
cp platform/gcp/ingress/terraform.tfvars.example platform/gcp/ingress/terraform.tfvars
# Edit it: project_id, and ingress_ip from the platform outputs.
terraform -chdir=platform/gcp/ingress init
terraform -chdir=platform/gcp/ingress apply
```

Load a certificate that covers your app names. Use one from your own CA, or for testing only:

```bash
scripts/make-test-cert.sh example.internal
scripts/set-tls.sh certs/tls.crt certs/tls.key
```

## Step 4: applications

| App | GKE support |
|---|---|
| chkHealth | [below](#chkhealth) |
| 4tHealth+ | [below](#4thealth). Tested by port-forward; restart-tested without a FortiManager |
| 4tHealth | [below](#4thealth-1), not yet deployed by anyone |
| 4tLog | [below](#4tlog). Tested by port-forward |
| f5Health | [below](#f5health), not yet deployed by anyone |
| 4tExecutive | [below](#4texecutive). Tested by port-forward |
| 4tAnalyst | [below](#4tanalyst), not yet deployed by anyone |

### chkHealth

Start in demo mode. It uses built-in sample data and needs no Check Point server.

**1. Build and push the image.**

```bash
gcloud auth configure-docker us-central1-docker.pkg.dev
scripts/build-push.sh chkhealth main "$(terraform -chdir=platform/gcp output -raw registry_url)"
```

Change `us-central1` if you use another region. When it succeeds, the last line prints
`Set image = "..."`. If it ends with an error, nothing was uploaded. Confirm the image is there:

```bash
gcloud artifacts docker images list "$(terraform -chdir=platform/gcp output -raw registry_url)" --include-tags
```

**2. Deploy.**

```bash
cp chkhealth/gcp/terraform.tfvars.example chkhealth/gcp/terraform.tfvars
# Edit it: project_id and hostname, and replace the whole image line with the
# value build-push.sh printed. Leave demo_mode = true.
terraform -chdir=chkhealth/gcp init
terraform -chdir=chkhealth/gcp apply
kubectl get pods -n chkhealth --watch
```

**3. Add DNS.** Point your host name (for example `chkhealth.example.internal`) at `ingress_ip`.

**4. Sign in** at `https://your-host-name` as `demo-admin` with the password `gatecrest-demo`.
That password is published, so never put real data in demo mode.

#### Testing without a VPN

The app has only an internal address, so without a VPN or direct connection your browser cannot
reach it. For a test, forward a port from your computer through the Kubernetes API instead. You
can skip step 2, the certificate in step 3, and the DNS record. You still need the rest of step 3,
which creates the disk class the app uses.

```bash
kubectl get pods -n chkhealth        # wait until the pod is Running and READY 1/1
kubectl port-forward -n chkhealth svc/chkhealth 8080:8080
```

Leave that running, open `http://localhost:8080`, and sign in as `demo-admin` with the password
`gatecrest-demo`.

If the sign-in page just reloads, your browser is refusing the sign-in cookie over plain HTTP. Add
this to `chkhealth/gcp/terraform.tfvars` and apply again:

```hcl
extra_env = { COOKIE_SECURE = "false" }
```

Remove that line before using the app through its normal HTTPS address.

**5. Switch to your environment.** In `terraform.tfvars` set `demo_mode = false` and
`mds_primary`, then:

```bash
terraform -chdir=chkhealth/gcp apply
scripts/set-secrets.sh chkhealth chkhealth-secrets SECRET_KEY CP_API_KEY
kubectl rollout status -n chkhealth deploy/chkhealth
kubectl exec -it -n chkhealth deploy/chkhealth -- .venv/bin/python manage_users.py add admin --role admin
```

- `SECRET_KEY`: generate one with `openssl rand -hex 32`.
- `CP_API_KEY`: a read-only API key from your Check Point management server.
- Without `--role admin` a user is read-only.
- `set-secrets.sh` replaces the whole secret, so give every key each time.
- Use an IP address for `mds_primary` unless the cluster can resolve your internal names (see Q&A).

Other settings from chkHealth's `.env.example` go in `extra_env`, and secret ones in
`extra_secret_keys`.

**Scheduled email.** chkHealth reads its mail settings from a file, which holds a password, so it
goes in a secret. Copy `smtp_config.example.json` from the chkHealth repository as
`smtp_config.json`, fill it in, set `use_smtp_file = true`, apply, then:

```bash
scripts/set-secret-file.sh chkhealth chkhealth-files smtp_config.json
```

Your mail server must be reachable from the cluster; if it is on your network, allow `pods_cidr`.
The other apps that send mail are set up in their own Admin pages and keep the settings.

**Update chkHealth:** run `build-push.sh` again, set the new `image`, and apply.

### 4tHealth+

Steps 1 and 3 must be done first.

**1. Build and push the image**, and confirm it arrived.

```bash
REGISTRY="$(terraform -chdir=platform/gcp output -raw registry_url)"
scripts/build-push.sh 4thealth-plus main "$REGISTRY"
gcloud artifacts docker images list "$REGISTRY" --include-tags
```

**2. Deploy in demo mode.**

```bash
cp 4thealth-plus/gcp/terraform.tfvars.example 4thealth-plus/gcp/terraform.tfvars
# Edit it: project_id and hostname, and replace the whole image line.
terraform -chdir=4thealth-plus/gcp init
terraform -chdir=4thealth-plus/gcp apply
kubectl get pods -n 4thealth-plus --watch
```

**3. Open it.** Either point DNS at `ingress_ip`, or without a VPN:

```bash
kubectl port-forward -n 4thealth-plus svc/app-4thealth-plus 8100:8100
```

Then open `http://localhost:8100` and sign in as `demo-admin` with `gatecrest-demo`. If the
sign-in page just reloads, set `extra_env = { COOKIE_SECURE = "false" }` for the test.

**4. Switch to your environment.** Demo mode refuses changes, so do this even to test that changes
are kept. Without a FortiManager, use a made-up `fmg_host`; sign-in and the Admin pages still work.
Set `demo_mode = false` and `fmg_host`, then:

```bash
terraform -chdir=4thealth-plus/gcp apply
scripts/set-secrets.sh 4thealth-plus 4thealth-plus-secrets SECRET_KEY FMG_API_TOKEN
kubectl rollout status -n 4thealth-plus deploy/4thealth-plus
kubectl exec -it -n 4thealth-plus deploy/4thealth-plus -c 4thealth-plus -- python manage_users.py add admin --role admin
```

The pod now shows `2/2`: the web app and the collector.

**Your infrastructure targets.** `infra_targets.json` holds tokens, so it goes in a secret. Set
`use_infra_targets_file = true`, apply, then:

```bash
scripts/set-secret-file.sh 4thealth-plus 4thealth-plus-files infra_targets.json
```

**Your standards files.** The pod starts with the app's example `naming.yaml` and
`review_requirements.yaml`. To use your own, point `naming_file` or `review_requirements_file`
at your copy. `naming_file` is used on the first start only: after that, edit naming standards in
the Admin page, which keeps your changes. `protocol_severity.json` is optional.

**Known limit.** If the pod is stopped without warning, the newest login and host history can be
lost. Set backup folders under `/app/data`, such as the default `/app/data/backups`.

### 4tHealth

Steps 1 and 3 must be done first. It has no demo mode, so without a FortiManager you can only
try signing in and the Admin pages.

```bash
REGISTRY="$(terraform -chdir=platform/gcp output -raw registry_url)"
scripts/build-push.sh 4thealth main "$REGISTRY"
cp 4thealth/gcp/terraform.tfvars.example 4thealth/gcp/terraform.tfvars
# Edit it: project_id, hostname, fmg_host, and replace the whole image line.
terraform -chdir=4thealth/gcp init
terraform -chdir=4thealth/gcp apply
scripts/set-secrets.sh 4thealth 4thealth-secrets SECRET_KEY FMG_API_TOKEN
kubectl rollout status -n 4thealth deploy/4thealth
kubectl exec -it -n 4thealth deploy/4thealth -- python manage_users.py add admin --role admin
```

Point DNS at `ingress_ip`, or without a VPN run
`kubectl port-forward -n 4thealth svc/app-4thealth 8100:8100` and open `http://localhost:8100`.

Infrastructure targets work as for 4tHealth+, using the `4thealth` namespace and the
`4thealth-files` secret. The image has its own standards files; `naming_file` and
`review_requirements_file` replace them, read-only. The pod runs one web process, so scheduled reports are
sent once.

### 4tLog

Steps 1 and 3 must be done first.

```bash
REGISTRY="$(terraform -chdir=platform/gcp output -raw registry_url)"
scripts/build-push.sh 4tlog main "$REGISTRY"
cp 4tlog/gcp/terraform.tfvars.example 4tlog/gcp/terraform.tfvars
# Edit it: project_id, hostname, and replace the whole image line.
terraform -chdir=4tlog/gcp init
terraform -chdir=4tlog/gcp apply
```

It starts in demo mode (`demo-admin`, `gatecrest-demo`). Without a VPN run
`kubectl port-forward -n 4tlog svc/app-4tlog 8100:8100` and open `http://localhost:8100`.

For your own environment set `demo_mode = false`, then:

```bash
terraform -chdir=4tlog/gcp apply
scripts/set-secrets.sh 4tlog 4tlog-secrets SECRET_KEY
kubectl rollout status -n 4tlog deploy/4tlog
kubectl exec -it -n 4tlog deploy/4tlog -c 4tlog -- python manage_users.py add admin --role admin
```

Add your FortiAnalyzers on the Admin page. Their tokens are kept on the app's disk, not in
Terraform. For single sign-on, point `sso_public_key_file` at the public key.

### f5Health

Steps 1 and 3 must be done first. The f5Health repository is private for now, so you need access
to it to build the image.

```bash
REGISTRY="$(terraform -chdir=platform/gcp output -raw registry_url)"
scripts/build-push.sh f5health main "$REGISTRY"
cp f5health/gcp/terraform.tfvars.example f5health/gcp/terraform.tfvars
# Edit it: project_id, hostname, and replace the whole image line.
terraform -chdir=f5health/gcp init
terraform -chdir=f5health/gcp apply
scripts/set-secrets.sh f5health f5health-secrets SECRET_KEY
kubectl rollout status -n f5health deploy/f5health
kubectl exec -it -n f5health deploy/f5health -- python manage_users.py add admin --role admin
```

It starts in demo mode with sample devices. Passwords need 12 characters with upper and lower
case, a number and a symbol. Without a VPN run
`kubectl port-forward -n f5health svc/f5health 8100:8100` and open `http://localhost:8100`.

For your own BIG-IPs, put your `devices.json` in `f5health/gcp`, set `demo_mode = false` and
`devices_file`, then apply and set all the secrets again:

```bash
terraform -chdir=f5health/gcp apply
scripts/set-secrets.sh f5health f5health-secrets SECRET_KEY BIGIP_USERNAME BIGIP_PASSWORD
```

### 4tExecutive

Steps 1 and 3 must be done first. There is no demo mode: it shows data from the other apps.

```bash
REGISTRY="$(terraform -chdir=platform/gcp output -raw registry_url)"
scripts/build-push.sh 4texecutive main "$REGISTRY"
cp 4texecutive/gcp/terraform.tfvars.example 4texecutive/gcp/terraform.tfvars
# Edit it: project_id, hostname, and replace the whole image line.
terraform -chdir=4texecutive/gcp init
terraform -chdir=4texecutive/gcp apply
scripts/set-secrets.sh 4texecutive 4texecutive-secrets SECRET_KEY
kubectl rollout status -n 4texecutive deploy/4texecutive
kubectl exec -it -n 4texecutive deploy/4texecutive -- python manage_users.py create admin 'CHOOSE-A-PASSWORD'
```

Save the `SECRET_KEY` somewhere safe and enter the same value every time you set secrets: source
tokens are encrypted with it, and a new one makes them unreadable.

Name the first user `admin`: that name is in the administrators group. The password stays in your
shell history, so change it afterwards. Without a VPN run
`kubectl port-forward -n 4texecutive svc/app-4texecutive 8200:8200` and open `http://localhost:8200`.

**Adding the other apps as sources.** See also [Connecting the apps](#connecting-the-apps). Sources must be `https://` addresses. For apps on this
cluster, list their host names in `app_hostnames`, and if their certificate is from the test
script or a private CA, set `ca_certificate_file`. Then apply, and add each source in the Admin
page as `https://its-host-name`, with a token created in that app. Keep certificate
verification on. One certificate must cover every host name, as a wildcard one does.

With `ca_certificate_file` set, only certificates it signed are trusted. If some sources are
public, put their authority in the same file.

### 4tAnalyst

Steps 1 and 3 must be done first. It is an MCP server that your AI client connects to. Its
repository has only a development image, so this one is built with `4tanalyst/Dockerfile`.

```bash
REGISTRY="$(terraform -chdir=platform/gcp output -raw registry_url)"
scripts/build-push.sh 4tanalyst main "$REGISTRY"
cp 4tanalyst/gcp/terraform.tfvars.example 4tanalyst/gcp/terraform.tfvars
# Edit it: project_id, hostname, and replace the whole image line.
terraform -chdir=4tanalyst/gcp init
terraform -chdir=4tanalyst/gcp apply
```

Copy `credentials.yaml.example` from the app as `credentials.yaml`, fill it in, and set a long
random `auth_token` and `web_admin.secret_key` (`openssl rand -hex 32`). Then:

```bash
scripts/set-secret-file.sh 4tanalyst 4tanalyst-files credentials.yaml
kubectl rollout status -n 4tanalyst deploy/4tanalyst
kubectl exec -it -n 4tanalyst deploy/4tanalyst -- python -m fwanalyst_server.admin_cli create-user admin --role admin
```

Until the secret exists the pod stays at `ContainerCreating`. Delete your local
`credentials.yaml` afterwards, or keep it somewhere safe. Clients connect to
`https://your-host-name/mcp` with the token; the admin page is at `/admin`.

Token changes made in the admin page are kept across restarts, until you set the secret again.
For your own policy and zone data, set `policy_db_file` and `zone_map_file`. The connection from
4tAnalyst to 4tHealth's zone policy API on the same cluster is not set up.

## Connecting the apps

Apps on the same cluster reach each other by their `https://` host names, through the entry
point, using a token you create in the app being read.

| From | To | What for |
|---|---|---|
| 4tExecutive | 4tHealth or 4tHealth+, 4tLog, chkHealth, f5Health | Executive summaries |
| 4tHealth+ | 4tLog | Log hygiene and usage |

Not yet tried on a cluster. 4tSuite, which adds one sign-in across the apps, is not supported
here yet.

**1. Let the calling app find the others.** In the `terraform.tfvars` of 4tExecutive or 4tHealth+:

```hcl
app_hostnames = ["4tlog.example.internal", "4thealth.example.internal"]
# Only if the certificate is the test one or from a private CA:
ca_certificate_file = "../../certs/tls.crt"
```

Apply that app again. One certificate must cover every host name, as a wildcard one does. With
`ca_certificate_file` set, only certificates signed by what is in that file are trusted. If the
app also calls public services or a management server with its own authority, put those in the
same file.

**2. Create a token in the app being read.**

- 4tHealth, 4tHealth+ and 4tLog: in the Admin page, turn on **External API** and create a token.
- chkHealth and f5Health: choose a random value of 32 characters or more
  (`openssl rand -hex 32`), add `EXECUTIVE_API_TOKEN` to `extra_secret_keys`, apply, and run
  `set-secrets.sh` with every key again, including this one.

**3. Enter the address and token.** Use `https://the-host-name`, and leave certificate
verification on.

- 4tExecutive: **Admin**, then **Sources**.
- 4tHealth+: **Admin**, then **Log Hygiene**.

## Removing things

Remove in this order: apps, then the entry point, then the platform. The platform cannot be
removed cleanly while apps are still on it.

**1. Each app you deployed.** Run only the lines for those apps.

```bash
terraform -chdir=chkhealth/gcp destroy
terraform -chdir=4thealth-plus/gcp destroy
terraform -chdir=4thealth/gcp destroy
terraform -chdir=4tlog/gcp destroy
terraform -chdir=f5health/gcp destroy
terraform -chdir=4texecutive/gcp destroy
terraform -chdir=4tanalyst/gcp destroy
```

Not sure what is deployed? `kubectl get namespaces` lists a namespace for each app.

**2. The entry point, then the platform.**

```bash
terraform -chdir=platform/gcp/ingress destroy
# Set deletion_protection = false in platform/gcp/terraform.tfvars, then:
terraform -chdir=platform/gcp apply
terraform -chdir=platform/gcp destroy
```

`deletion_protection` stays `false` in your `terraform.tfvars`. Set it back to `true` now, so that
your next build is protected.

App disks are kept. See what is left, and delete what you no longer want:

```bash
gcloud compute disks list
gcloud compute disks delete DISK_NAME --zone ZONE
```

### Getting your data back

This works while the cluster still exists. After destroying an app:

```bash
kubectl get pv                          # find the Released volume; CLAIM shows which app it was
kubectl patch pv VOLUME_NAME -p '{"spec":{"claimRef":null}}'
```

Set `data_volume_name = "VOLUME_NAME"` in the app's `terraform.tfvars` and apply.

## Troubleshooting

**`terraform apply` fails saying an API is not enabled.**
Run the `gcloud services enable` command above, wait a minute, and apply again.

**`kubectl` hangs or shows nothing, but Terraform works.**
`kubectl` is probably still pointing at a cluster you have since rebuilt. Run
`$(terraform -chdir=platform/gcp output -raw kubeconfig_command)` again.

**Terraform or `kubectl` times out reaching the cluster.**
Your public IP has probably changed. Update `authorized_cidrs` and apply `platform/gcp`.

**The plan says network ranges collide.**
One of your networks overlaps a cloud range. Change `subnet_cidr`, `pods_cidr`, `services_cidr`
or `control_plane_cidr`.

**`build-push.sh` or `docker push` says `Unauthenticated request`.**
Docker is not signed in to your registry. Run
`gcloud auth configure-docker us-central1-docker.pkg.dev` (use your region), then try again.

**`Error handling -chdir option: ... no such file or directory`.**
You are inside one of the folders. These commands run from the top of the repository.

**The pod shows `ImagePullBackOff`.**
The `image` value does not match what was pushed, or the push failed. Check with
`gcloud artifacts docker images list REGISTRY_URL`.

**The pod shows `CreateContainerConfigError`.**
The secret does not exist yet. Run `set-secrets.sh`; the pod starts by itself.

**The pod shows `CrashLoopBackOff`.**
Read why with `kubectl logs -n APP deploy/APP --previous`, where `APP` is the namespace, such
as `chkhealth`. A `SECRET_KEY` error means
the secret is missing that key.

**The pod restarts and `kubectl describe pod` shows `OOMKilled`.**
It ran out of memory. Set `resources` in the app's `terraform.tfvars` with a larger
`memory_request` and `memory_limit`, and apply.

**The pod stays `Pending`.**
Run `kubectl describe pod -n APP`. Autopilot can take a few minutes to add capacity; a quota
message means your project needs a higher limit.

**The browser cannot connect.**
Check DNS returns `ingress_ip`, that you are on the VPN, and that both tunnels and BGP are up:
`gcloud compute routers get-status gatecrest-vpn-router --region us-central1`.

**The browser warns about the certificate.**
Expected with the test certificate. If you loaded your own, check it covers the host name.

**404 from Traefik.**
The browser's host name does not match `hostname` in the app's settings.

**The app loads but cannot reach the management server.**
Allow `pods_cidr` on your firewall and in the server's trusted clients, and check the address is
routed over the VPN. For a private or self-signed certificate on the server, see chkHealth's
`CP_VERIFY_SSL` setting.

**The app cannot resolve internal host names.**
The cluster does not use your DNS servers. Use IP addresses, or add a
[Cloud DNS forwarding zone](https://cloud.google.com/dns/docs/zones/forwarding-zones) for your
domain. Your DNS servers must accept queries from `35.199.192.0/19`, and that range must also
be announced over the VPN. This repository does not set either up.

**Can I use a private-only cluster API?**
Set `private_cluster_endpoint = true` once the VPN works, and put your internal ranges in
`authorized_cidrs`. This path is untested.

**Is there anything to know about security?**
Traefik can read Secrets across the cluster so that it can serve certificates. Do not share this
cluster with workloads you do not trust.
