# cloud-provisioning

Terraform for the cloud resources under the cluster: OCI's network, instances, security groups and load balancer. It creates the machines; [k8s-infra](https://github.com/nathansiegfrid/k8s-infra) then turns them into RKE2 nodes.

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

The login expires. Run `oci session refresh` to extend it, or `oci session authenticate` again once it's gone. Other `oci` commands need `--auth security_token`, or `export OCI_CLI_AUTH=security_token` in your shell profile.

The state bucket only has to be created once. `scripts/create-tfstate-bucket.sh` created it, and running it again only reapplies its settings: private, versioned, and kept in the Standard tier inside the Always Free 10 GB.
