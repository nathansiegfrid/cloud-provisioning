# cloud-provisioning

Terraform for the cloud resources under the cluster: OCI's network, instances, security groups and load balancer. It creates the machines; [k8s-infra](https://github.com/nathansiegfrid/k8s-infra) then turns them into RKE2 nodes.

Everything here was first built by hand in the OCI console, then imported without changing it. The code now describes what runs, and a plan with no changes is the normal state.

## What it builds

### The network

`network.tf` holds the VCN that the console's "VCN with Internet Connectivity" wizard created: `10.1.0.0/16`, a public and a private subnet, an internet, NAT and service gateway, and their route tables and security lists. The workers and the load balancer use the public subnet, `10.1.0.0/24`. The private subnet is unused, kept for later.

The public subnet's security list opens only SSH and WireGuard's UDP port to the internet. Ports 80 and 443 aren't in it: two network security groups open them, and only along the path below.

### The path into the cluster

Public traffic for the cluster's public Gateway arrives at a network load balancer (`nlb.tf`):

1. The internet reaches the NLB on 80 and 443, which its NSG, `nsg-public-lb`, allows from anywhere.
2. The NLB forwards each port to the same port on the workers, and doesn't preserve the client's IP. Packets reach a worker from the NLB's own address.
3. The workers' NSG, `nsg-gateway-node`, allows 80 and 443 only from `nsg-public-lb`. This works only because the client's IP isn't preserved; with it, packets would arrive from the client and match nothing.
4. On each worker, Cilium hands the traffic to the Gateway's own pod. k8s-fleet lists each worker's private IP in the Gateway's IP pool.

The NLB's public IP is reserved, so it outlives the NLB, and `public-gateway.siegfrid.org` points at it.

The NLB doesn't preserve the client's IP so the workers' NSG can allow only the NLB (step 3); with it preserved, the workers would have to accept 80 and 443 from anywhere. A preserved IP wouldn't be useful anyway: the public hostnames go through Cloudflare's proxy, so every connection to the NLB comes from Cloudflare's address, not the visitor's.

### The workers

`compute.tf` builds both workers from one map:

- **Addresses that don't move.** Each worker's private IP ends in the number in its name, `10.1.0.13` and `10.1.0.14`, so the NLB backends and k8s-fleet's IP pool never change. Each has a reserved public IP, which survives a rebuild. k8s-infra's inventory, every node's WireGuard peers, and the admin's SSH config all use it.
- **Separate fault domains,** so one hardware fault can't take both down.
- **A1, 2 OCPUs and 12 GB each,** with a 100 GB boot volume each. That uses all 200 GB of Always Free block storage.
- **An image pinned by OCID.** Moving to a newer image is a deliberate change, and the plan shows it as a rebuild.
- **Only the monitoring plugin** of Oracle Cloud Agent. OCI returns every plugin, so the code lists all of them, in the API's order, with the ones that run named in `agent_plugins_enabled`. A plugin OCI adds later shows up as a change in the plan.
- **Encryption between the instance and its boot volume,** set at launch, which is the only time OCI reads it.

### Almost nothing ignores changes

The code doesn't hide differences with `ignore_changes`, so the plan always shows what Terraform would change. A field OCI only reads at creation, such as the image or the private IP, plans a rebuild when it changes, and the plan says so. There are two exceptions:

- **The NLB's public IP:** the NLB assigns it to its own private IP, so the IP resource ignores that assignment.
- **The workers' SSH keys:** they only let k8s-infra make its first connection, and k8s-infra manages access from then on. Changing the admin key shouldn't rebuild the workers, so it only reaches new ones.

## Why Terraform, not OpenTofu

The state lives in OCI Object Storage, and Terraform has a native `oci` backend since 1.12. OpenTofu has none, so it would reach the bucket through its `s3` backend and OCI's S3-compatible API. That has three costs:

- **A second credential.** Each machine needs a Customer Secret Key, besides the OCI login. The `oci` backend uses the same login as the provider.
- **No tested locking.** Terraform's `oci` backend locks the state with a `.lock` object. OpenTofu's `s3` locking was untested against OCI.
- **Workarounds.** The `s3` backend needs six settings to stop it from acting like AWS. The `oci` backend needs a bucket and a namespace.

OpenTofu's MPL license and state encryption didn't outweigh those for a personal repo, where Terraform's BSL license changes nothing.

## Setup

On each machine:

```sh
brew install hashicorp/tap/terraform oci-cli
oci session authenticate --region ap-singapore-1 --profile-name DEFAULT
terraform init
```

The login expires about an hour after the last refresh. Run `oci session refresh` to extend it, and run it right before a long apply: a login that expires during an apply leaves the state unsaved. Once it's gone, run `oci session authenticate` again. Other `oci` commands need `--auth security_token`, or `export OCI_CLI_AUTH=security_token` in your shell profile.

The state bucket only has to be created once. `scripts/create-tfstate-bucket.sh` created it, and running it again only reapplies its settings: private, versioned, and kept in the Standard tier inside the Always Free 10 GB.

## Day 2

### Rebuild a worker

One worker at a time, so the other keeps serving:

1. Drain it, and delete its Node with `kubectl delete node`.
2. Plan only that worker's resources:
   ```sh
   terraform plan -out=worker.tfplan \
     -target='oci_core_instance.worker["<name>"]' \
     -target='oci_core_public_ip.worker["<name>"]' \
     -target='oci_network_load_balancer_backend.worker["<name>"]'
   ```
   Without the targets, the plan also replaces the other worker's NLB backend: Terraform defers the lookup of every worker's private IP while any worker has changes. The targeted plan should replace the instance and its backend, and nothing else.
3. Apply the saved plan.
4. Remove the old host keys for the worker's public and WireGuard IPs from `known_hosts`, then run k8s-infra's `01-mesh.yaml` and `02-cluster.yaml`.

The public IP and the private IP stay the same, so nothing else needs updating.

### When an apply fails

- **"Out of host capacity":** OCI has no free A1 capacity in that fault domain right now. Try another fault domain, or the same one later. A worker that was just destroyed has freed its own slot.
- **The login expired during an apply:** Terraform saves the state to `errored.tfstate` and leaves the lock in the bucket. Log in again, release the lock with `terraform force-unlock <lock ID>`, push the saved state with `terraform state push errored.tfstate`, and run a plan. The refresh records whatever OCI finished in the meantime.

## Not managed here yet

- The custom Debian 13 image imported for the workers, which they don't use.
- The account's budget and its alerts.
- Compartment quotas to cap A1 and block shapes outside the free tier.
