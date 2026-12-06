# Uses the session from `oci session authenticate`, stored in the DEFAULT
# profile of ~/.oci/config. A session login needs the region set here.
provider "oci" {
  auth                = "SecurityToken"
  config_file_profile = "DEFAULT"
  region              = "ap-singapore-1"
}
