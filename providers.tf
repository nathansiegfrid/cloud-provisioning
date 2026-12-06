# Uses the session from `oci session authenticate`, stored in the DEFAULT
# profile of ~/.oci/config with the tenancy and region.
provider "oci" {
  auth                = "SecurityToken"
  config_file_profile = "DEFAULT"
}
