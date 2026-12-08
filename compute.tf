# The OCI workers. k8s-infra turns them into RKE2 nodes, reaching them by
# their public IPs until WireGuard is up. Private IPs end in the number in
# the worker's name.
locals {
  workers = {
    "worker-sg13-oci" = { private_ip = "10.1.0.13", fault_domain = "FAULT-DOMAIN-2" }
    "worker-sg14-oci" = { private_ip = "10.1.0.14", fault_domain = "FAULT-DOMAIN-3" }
  }

  # The Oracle Cloud Agent plugins to run. Every other plugin is disabled.
  agent_plugins_enabled = ["Compute Instance Monitoring"]
  # In the order the API returns them, so a plan shows no difference.
  agent_plugins = [
    "WebLogic Management Service",
    "Vulnerability Scanning",
    "Oracle Java Management Service",
    "OS Management Hub Agent",
    "Management Agent",
    "Fleet Application Management Service",
    "Custom Logs Monitoring",
    "Compute RDMA GPU Monitoring",
    "Compute Instance Run Command",
    "Compute Instance Monitoring",
    "Compute HPC RDMA Auto-Configuration",
    "Compute HPC RDMA Authentication",
    "Cloud Guard Workload Protection",
    "Block Volume Management",
    "Bastion",
  ]
}

data "oci_identity_availability_domains" "all" {
  compartment_id = local.compartment_id
}

resource "oci_core_instance" "worker" {
  for_each = local.workers

  compartment_id      = local.compartment_id
  availability_domain = data.oci_identity_availability_domains.all.availability_domains[0].name
  fault_domain        = each.value.fault_domain
  display_name        = each.key

  # 2 OCPUs and 12 GB each: 4 OCPUs and 24 GB of A1 in total.
  shape = "VM.Standard.A1.Flex"
  shape_config {
    ocpus         = 2
    memory_in_gbs = 12
  }

  # 100 GB each: the two use the whole 200 GB of free block storage.
  source_details {
    source_type = "image"
    # Oracle-Linux-9.8-aarch64-2026.11.20-0. A new image rebuilds the worker.
    source_id               = "ocid1.image.oc1.ap-singapore-1.aaaaaaaane6tnpzfjkodupog5ljwg2pe6u2mlqugqnmfffskjmmnn3k36rha"
    boot_volume_size_in_gbs = 100
    boot_volume_vpus_per_gb = 10
  }

  create_vnic_details {
    subnet_id      = oci_core_subnet.public.id
    private_ip     = each.value.private_ip
    hostname_label = each.key
    display_name   = each.key
    nsg_ids        = [oci_core_network_security_group.gateway_node.id]
    # The reserved IP below replaces the ephemeral one.
    assign_public_ip = false
  }

  # The provider's default user for k8s-infra's first connection.
  metadata = {
    ssh_authorized_keys = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAICctQp9a2ewjXfXsPE9w3TrJOJB2snAIOLj1xAaX58Sv nathan@siegfrid.com"
  }

  # OCI can't change these keys after launch, and they're only for the first
  # connection, on new instances. k8s-infra manages access from then on.
  lifecycle {
    ignore_changes = [metadata]
  }

  # Encrypts traffic between the instance and its boot volume.
  is_pv_encryption_in_transit_enabled = true

  instance_options {
    are_legacy_imds_endpoints_disabled = true
  }

  agent_config {
    dynamic "plugins_config" {
      for_each = local.agent_plugins
      content {
        name          = plugins_config.value
        desired_state = contains(local.agent_plugins_enabled, plugins_config.value) ? "ENABLED" : "DISABLED"
      }
    }
  }
}

data "oci_core_private_ips" "worker" {
  for_each = local.workers

  subnet_id  = oci_core_subnet.public.id
  ip_address = oci_core_instance.worker[each.key].private_ip
}

# Reserved, so a rebuilt worker keeps its public IP: k8s-infra's inventory
# and every node's WireGuard peers use it.
resource "oci_core_public_ip" "worker" {
  for_each = local.workers

  compartment_id = local.compartment_id
  display_name   = "ip-${each.key}"
  lifetime       = "RESERVED"
  private_ip_id  = data.oci_core_private_ips.worker[each.key].private_ips[0].id
}
