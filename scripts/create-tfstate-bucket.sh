#!/usr/bin/env bash
# Creates the Object Storage bucket that holds Terraform's state, before the
# first `terraform init`. Terraform can't create the bucket its own state lives in.
# Safe to run again: an existing bucket only gets its settings enforced.
#
#   oci session authenticate --region ap-singapore-1 --profile-name DEFAULT
#   scripts/create-tfstate-bucket.sh
set -euo pipefail

# The same login and bucket as backend.tf.
export OCI_CLI_AUTH=security_token
export OCI_CLI_PROFILE=DEFAULT
bucket=cloud-provisioning-tfstate

# The tenancy's root compartment, from the profile above.
compartment="$(awk -F= -v p="[$OCI_CLI_PROFILE]" '
  /^\[/ { in_profile = ($0 == p) }
  in_profile && $1 ~ /^tenancy *$/ { gsub(/ /, "", $2); print $2; exit }
' ~/.oci/config)"
if [[ -z "$compartment" ]]; then
  echo "No tenancy in the $OCI_CLI_PROFILE profile of ~/.oci/config." >&2
  exit 1
fi

namespace="$(oci os ns get --query data --raw-output)"
echo "Namespace: $namespace"

# Private, with every state version kept so a bad apply can be rolled back.
# Standard tier without auto-tiering, which would move the state to
# Infrequent Access and charge for every read: inside the Always Free 10 GB.
if oci os bucket get --bucket-name "$bucket" >/dev/null 2>&1; then
  oci os bucket update \
    --bucket-name "$bucket" \
    --public-access-type NoPublicAccess \
    --versioning Enabled \
    --auto-tiering Disabled >/dev/null
  echo "Updated bucket $bucket."
else
  oci os bucket create \
    --compartment-id "$compartment" \
    --name "$bucket" \
    --public-access-type NoPublicAccess \
    --storage-tier Standard \
    --versioning Enabled \
    --auto-tiering Disabled >/dev/null
  echo "Created bucket $bucket."
fi
