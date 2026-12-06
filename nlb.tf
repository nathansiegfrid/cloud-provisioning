# The public NLB in front of the public Gateway on the OCI workers. It
# forwards every port without preserving the client's IP, so the workers'
# NSG can allow only the NLB.

# The NLB's public IP, reserved so it outlives the NLB. DNS points at it.
resource "oci_core_public_ip" "nlb_public_gateway" {
  compartment_id = local.compartment_id
  display_name   = "ip-public-gateway"
  lifetime       = "RESERVED"

  # The NLB assigns the IP to its own private IP.
  lifecycle {
    ignore_changes = [private_ip_id]
  }
}

resource "oci_network_load_balancer_network_load_balancer" "public_gateway" {
  compartment_id                 = local.compartment_id
  display_name                   = "nlb-public-gateway"
  subnet_id                      = oci_core_subnet.public.id
  network_security_group_ids     = [oci_core_network_security_group.public_lb.id]
  is_private                     = false
  is_preserve_source_destination = false

  reserved_ips {
    id = oci_core_public_ip.nlb_public_gateway.id
  }

  # Only read when the NLB is created; the imported NLB has none in its state.
  lifecycle {
    ignore_changes = [reserved_ips]
  }
}

# Port 0 is any port: 80 goes to 80 and 443 to 443.
resource "oci_network_load_balancer_listener" "tcp" {
  network_load_balancer_id = oci_network_load_balancer_network_load_balancer.public_gateway.id
  name                     = "listener-tcp"
  default_backend_set_name = oci_network_load_balancer_backend_set.gateway.name
  protocol                 = "TCP"
  port                     = 0
  tcp_idle_timeout         = 1800
}

resource "oci_network_load_balancer_backend_set" "gateway" {
  network_load_balancer_id              = oci_network_load_balancer_network_load_balancer.public_gateway.id
  name                                  = "backendset-gateway"
  policy                                = "FIVE_TUPLE"
  is_preserve_source                    = false
  is_instant_failover_enabled           = true
  is_instant_failover_tcp_reset_enabled = true

  health_checker {
    protocol           = "TCP"
    port               = 443
    interval_in_millis = 10000
    timeout_in_millis  = 3000
    retries            = 3
  }
}

data "oci_core_private_ips" "worker_sg13" {
  subnet_id  = oci_core_subnet.public.id
  ip_address = "10.1.0.149"
}

data "oci_core_private_ips" "worker_sg14" {
  subnet_id  = oci_core_subnet.public.id
  ip_address = "10.1.0.146"
}

resource "oci_network_load_balancer_backend" "worker_sg13" {
  network_load_balancer_id = oci_network_load_balancer_network_load_balancer.public_gateway.id
  backend_set_name         = oci_network_load_balancer_backend_set.gateway.name
  target_id                = data.oci_core_private_ips.worker_sg13.private_ips[0].id
  port                     = 0
}

resource "oci_network_load_balancer_backend" "worker_sg14" {
  network_load_balancer_id = oci_network_load_balancer_network_load_balancer.public_gateway.id
  backend_set_name         = oci_network_load_balancer_backend_set.gateway.name
  target_id                = data.oci_core_private_ips.worker_sg14.private_ips[0].id
  port                     = 0
}
