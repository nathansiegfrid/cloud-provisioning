# Terraform only (1.12+): OpenTofu has no oci backend. See "Why Terraform,
# not OpenTofu" in README.md.
# State is kept in the bucket from scripts/create-tfstate-bucket.sh and uses
# the provider's OCI login; Terraform locks it with a .lock object.
terraform {
  backend "oci" {
    bucket              = "cloud-provisioning-tfstate"
    namespace           = "ax0qpkmeu5qo"
    key                 = "terraform.tfstate"
    region              = "ap-singapore-1"
    auth                = "SecurityToken"
    config_file_profile = "DEFAULT"
  }
}
