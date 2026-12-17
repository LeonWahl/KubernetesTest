# --------------------------------------------------
# VARIABLES
# --------------------------------------------------

variable "group_number" {
  type    = string
  default = "7"
}

variable "os_password" {
  type      = string
  sensitive = true
}

variable "ssh_allowed_cidr" {
  description = "Deine öffentliche IP-Adresse mit /32"
  type        = string
}

variable "public_key_path" {
  description = "Pfad zu deinem SSH Public Key"
  type        = string
  default     = "~/.ssh/id_ed25519.pub"
}


# --------------------------------------------------
# OPENSTACK CONFIGURATION
# --------------------------------------------------

locals {
  auth_url    = "https://private-cloud.informatik.hs-fulda.de:5000/v3"
  user_name   = "CloudServ${var.group_number}"
  tenant_name = "CloudServ${var.group_number}"
  region_name = "RegionOne"

  router_name = "CloudServ${var.group_number}-router"

  dns_servers = ["10.33.16.100", "8.8.8.8"]

  image_name  = "ubuntu-22.04-jammy-server-cloud-image-amd64"
  flavor_name = "m1.small"

  network_cidr = "192.168.255.0/24"

  nodes = {
    control-plane = "k8s-control-plane"
    worker-1      = "k8s-worker-1"
    worker-2      = "k8s-worker-2"
  }
}


# --------------------------------------------------
# TERRAFORM PROVIDER
# --------------------------------------------------

terraform {
  required_version = ">= 1.5.0"

  required_providers {
    openstack = {
      source  = "terraform-provider-openstack/openstack"
      version = ">= 1.46.0"
    }
  }
}

provider "openstack" {
  user_name   = local.user_name
  tenant_name = local.tenant_name
  password    = var.os_password
  auth_url    = local.auth_url
  region      = local.region_name
}


# --------------------------------------------------
# SSH KEYPAIR
# --------------------------------------------------

resource "openstack_compute_keypair_v2" "k8s_keypair" {
  name       = "kubernetes-keypair"
  public_key = file(pathexpand(var.public_key_path))
}


# --------------------------------------------------
# NETWORK
# --------------------------------------------------

resource "openstack_networking_network_v2" "k8s_network" {
  name           = "kubernetes-network"
  admin_state_up = true
}

resource "openstack_networking_subnet_v2" "k8s_subnet" {
  name            = "kubernetes-subnet"
  network_id      = openstack_networking_network_v2.k8s_network.id
  cidr            = local.network_cidr
  ip_version      = 4
  enable_dhcp     = true
  dns_nameservers = local.dns_servers
}

# Existing router provided by the university
data "openstack_networking_router_v2" "k8s_router" {
  name = local.router_name
}

resource "openstack_networking_router_interface_v2" "k8s_router_interface" {
  router_id = data.openstack_networking_router_v2.k8s_router.id
  subnet_id = openstack_networking_subnet_v2.k8s_subnet.id
}


# --------------------------------------------------
# SECURITY GROUP
# --------------------------------------------------

resource "openstack_networking_secgroup_v2" "k8s_security_group" {
  name        = "kubernetes-security-group"
  description = "Security Group for Kubernetes Nodes"
}

# SSH access from your IP only
resource "openstack_networking_secgroup_rule_v2" "ssh" {
  direction         = "ingress"
  ethertype         = "IPv4"
  protocol          = "tcp"
  port_range_min    = 22
  port_range_max    = 22
  remote_ip_prefix  = var.ssh_allowed_cidr
  security_group_id = openstack_networking_secgroup_v2.k8s_security_group.id
}

# Kubernetes API Server - internal cluster access
resource "openstack_networking_secgroup_rule_v2" "kubernetes_api" {
  direction         = "ingress"
  ethertype         = "IPv4"
  protocol          = "tcp"
  port_range_min    = 6443
  port_range_max    = 6443
  remote_ip_prefix  = local.network_cidr
  security_group_id = openstack_networking_secgroup_v2.k8s_security_group.id
}

# Internal communication between Kubernetes nodes
resource "openstack_networking_secgroup_rule_v2" "cluster_tcp" {
  direction         = "ingress"
  ethertype         = "IPv4"
  protocol          = "tcp"
  port_range_min    = 1
  port_range_max    = 65535
  remote_ip_prefix  = local.network_cidr
  security_group_id = openstack_networking_secgroup_v2.k8s_security_group.id
}

resource "openstack_networking_secgroup_rule_v2" "cluster_udp" {
  direction         = "ingress"
  ethertype         = "IPv4"
  protocol          = "udp"
  port_range_min    = 1
  port_range_max    = 65535
  remote_ip_prefix  = local.network_cidr
  security_group_id = openstack_networking_secgroup_v2.k8s_security_group.id
}


# --------------------------------------------------
# KUBERNETES VIRTUAL MACHINES
# --------------------------------------------------

resource "openstack_compute_instance_v2" "k8s_nodes" {
  for_each = local.nodes

  name        = each.value
  image_name  = local.image_name
  flavor_name = local.flavor_name
  key_pair    = openstack_compute_keypair_v2.k8s_keypair.name

  security_groups = [
    openstack_networking_secgroup_v2.k8s_security_group.name
  ]

  network {
    uuid = openstack_networking_network_v2.k8s_network.id
  }

  depends_on = [
    openstack_networking_router_interface_v2.k8s_router_interface
  ]
}


# --------------------------------------------------
# OUTPUTS
# --------------------------------------------------

output "kubernetes_node_names" {
  value = {
    for key, instance in openstack_compute_instance_v2.k8s_nodes :
    key => instance.name
  }
}

output "kubernetes_private_ips" {
  value = {
    for key, instance in openstack_compute_instance_v2.k8s_nodes :
    key => instance.access_ip_v4
  }
}

output "kubernetes_network_id" {
  value = openstack_networking_network_v2.k8s_network.id
}