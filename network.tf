# The VCN the console's "VCN with Internet Connectivity" wizard created. The
# workers and the NLB use the public subnet; the private one is unused.

resource "oci_core_vcn" "siegfrid" {
  compartment_id = local.compartment_id
  display_name   = "siegfrid"
  cidr_blocks    = ["10.1.0.0/16"]
  dns_label      = "siegfrid"
}

resource "oci_core_default_dhcp_options" "siegfrid" {
  manage_default_resource_id = oci_core_vcn.siegfrid.default_dhcp_options_id
  display_name               = "Default DHCP Options for siegfrid"
  domain_name_type           = "CUSTOM_DOMAIN"

  options {
    type        = "DomainNameServer"
    server_type = "VcnLocalPlusInternet"
  }
  options {
    type                = "SearchDomain"
    search_domain_names = ["siegfrid.oraclevcn.com"]
  }
}

resource "oci_core_internet_gateway" "siegfrid" {
  compartment_id = local.compartment_id
  vcn_id         = oci_core_vcn.siegfrid.id
  display_name   = "Internet gateway-siegfrid"
}

resource "oci_core_nat_gateway" "siegfrid" {
  compartment_id = local.compartment_id
  vcn_id         = oci_core_vcn.siegfrid.id
  display_name   = "NAT gateway-siegfrid"
}

data "oci_core_services" "all" {
  filter {
    name   = "name"
    values = ["All .* Services In Oracle Services Network"]
    regex  = true
  }
}

resource "oci_core_service_gateway" "siegfrid" {
  compartment_id = local.compartment_id
  vcn_id         = oci_core_vcn.siegfrid.id
  display_name   = "Service gateway-siegfrid"

  services {
    service_id = data.oci_core_services.all.services[0].id
  }
}

# Public subnet

resource "oci_core_subnet" "public" {
  compartment_id    = local.compartment_id
  vcn_id            = oci_core_vcn.siegfrid.id
  display_name      = "public subnet-siegfrid"
  cidr_block        = "10.1.0.0/24"
  dns_label         = "sub12040815190"
  route_table_id    = oci_core_default_route_table.public.id
  security_list_ids = [oci_core_default_security_list.public.id]
  dhcp_options_id   = oci_core_default_dhcp_options.siegfrid.id
}

resource "oci_core_default_route_table" "public" {
  manage_default_resource_id = oci_core_vcn.siegfrid.default_route_table_id
  display_name               = "default route table for siegfrid"

  route_rules {
    destination       = "0.0.0.0/0"
    network_entity_id = oci_core_internet_gateway.siegfrid.id
  }
}

# The NSGs below open 80 and 443, only between the NLB and the workers.
resource "oci_core_default_security_list" "public" {
  manage_default_resource_id = oci_core_vcn.siegfrid.default_security_list_id
  display_name               = "Default Security List for siegfrid"

  egress_security_rules {
    destination = "0.0.0.0/0"
    protocol    = "all"
  }

  ingress_security_rules {
    protocol = "6"
    source   = "0.0.0.0/0"
    tcp_options {
      min = 22
      max = 22
    }
  }
  ingress_security_rules {
    description = "WireGuard"
    protocol    = "17"
    source      = "0.0.0.0/0"
    udp_options {
      min = 41820
      max = 41820
    }
  }
  # Path MTU discovery: "fragmentation needed".
  ingress_security_rules {
    protocol = "1"
    source   = "0.0.0.0/0"
    icmp_options {
      type = 3
      code = 4
    }
  }
  ingress_security_rules {
    protocol = "1"
    source   = "10.1.0.0/16"
    icmp_options {
      type = 3
    }
  }
}

# Private subnet

resource "oci_core_subnet" "private" {
  compartment_id             = local.compartment_id
  vcn_id                     = oci_core_vcn.siegfrid.id
  display_name               = "private subnet-siegfrid"
  cidr_block                 = "10.1.1.0/24"
  dns_label                  = "sub12040815191"
  prohibit_public_ip_on_vnic = true
  prohibit_internet_ingress  = true
  route_table_id             = oci_core_route_table.private.id
  security_list_ids          = [oci_core_security_list.private.id]
  dhcp_options_id            = oci_core_default_dhcp_options.siegfrid.id
}

resource "oci_core_route_table" "private" {
  compartment_id = local.compartment_id
  vcn_id         = oci_core_vcn.siegfrid.id
  display_name   = "route table for private private subnet-siegfrid"

  route_rules {
    destination       = "0.0.0.0/0"
    network_entity_id = oci_core_nat_gateway.siegfrid.id
  }
  route_rules {
    destination       = data.oci_core_services.all.services[0].cidr_block
    destination_type  = "SERVICE_CIDR_BLOCK"
    network_entity_id = oci_core_service_gateway.siegfrid.id
  }
}

resource "oci_core_security_list" "private" {
  compartment_id = local.compartment_id
  vcn_id         = oci_core_vcn.siegfrid.id
  display_name   = "security list for private subnet-siegfrid"

  egress_security_rules {
    destination = "0.0.0.0/0"
    protocol    = "all"
  }

  ingress_security_rules {
    protocol = "6"
    source   = "10.1.0.0/16"
    tcp_options {
      min = 22
      max = 22
    }
  }
  ingress_security_rules {
    protocol = "1"
    source   = "0.0.0.0/0"
    icmp_options {
      type = 3
      code = 4
    }
  }
  ingress_security_rules {
    protocol = "1"
    source   = "10.1.0.0/16"
    icmp_options {
      type = 3
    }
  }
}

# Network security groups: the internet reaches the NLB on 80 and 443, and
# only the NLB reaches the workers on them. That works because the NLB
# doesn't preserve the client's IP.

resource "oci_core_network_security_group" "public_lb" {
  compartment_id = local.compartment_id
  vcn_id         = oci_core_vcn.siegfrid.id
  display_name   = "nsg-public-lb"
}

resource "oci_core_network_security_group_security_rule" "public_lb_http" {
  network_security_group_id = oci_core_network_security_group.public_lb.id
  direction                 = "INGRESS"
  protocol                  = "6"
  source                    = "0.0.0.0/0"
  source_type               = "CIDR_BLOCK"
  tcp_options {
    destination_port_range {
      min = 80
      max = 80
    }
  }
}

resource "oci_core_network_security_group_security_rule" "public_lb_https" {
  network_security_group_id = oci_core_network_security_group.public_lb.id
  direction                 = "INGRESS"
  protocol                  = "6"
  source                    = "0.0.0.0/0"
  source_type               = "CIDR_BLOCK"
  tcp_options {
    destination_port_range {
      min = 443
      max = 443
    }
  }
}

resource "oci_core_network_security_group" "gateway_node" {
  compartment_id = local.compartment_id
  vcn_id         = oci_core_vcn.siegfrid.id
  display_name   = "nsg-gateway-node"
}

resource "oci_core_network_security_group_security_rule" "gateway_node_http" {
  network_security_group_id = oci_core_network_security_group.gateway_node.id
  direction                 = "INGRESS"
  protocol                  = "6"
  source                    = oci_core_network_security_group.public_lb.id
  source_type               = "NETWORK_SECURITY_GROUP"
  tcp_options {
    destination_port_range {
      min = 80
      max = 80
    }
  }
}

resource "oci_core_network_security_group_security_rule" "gateway_node_https" {
  network_security_group_id = oci_core_network_security_group.gateway_node.id
  direction                 = "INGRESS"
  protocol                  = "6"
  source                    = oci_core_network_security_group.public_lb.id
  source_type               = "NETWORK_SECURITY_GROUP"
  tcp_options {
    destination_port_range {
      min = 443
      max = 443
    }
  }
}
