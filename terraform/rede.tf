# Infraestrutura como código (Terraform, gratuito) — rede da região São Paulo.
# Cria a VCN 10.20.0.0/16, os gateways e as sub-redes do layout lógico.
#   terraform init && terraform plan -var compartment_ocid=ocid1...
# (VCN, sub-redes, IGW, NAT, Service Gateway e DRG não têm custo na OCI.)

terraform {
  required_providers {
    oci = { source = "oracle/oci", version = ">= 6.0" }
  }
}

provider "oci" {
  region = var.regiao
}

variable "compartment_ocid" { type = string }
variable "regiao" {
  type    = string
  default = "sa-saopaulo-1"
}
variable "cidr_campus" {
  type    = string
  default = "172.16.0.0/16"
}

locals {
  subredes = {
    # nome          = [cidr,            pública?, descrição]
    "pub-lb"        = ["10.20.0.0/24",  true,  "Load balancers públicos"]
    "gerencia"      = ["10.20.1.0/24",  false, "Bastion e administração"]
    "oke-api"       = ["10.20.2.0/28",  false, "Endpoint da API do Kubernetes"]
    "oke-nos"       = ["10.20.10.0/23", false, "Nós de trabalho do OKE"]
    "oke-pods"      = ["10.20.16.0/20", false, "Pods (rede nativa da VCN)"]
    "erp-app"       = ["10.20.20.0/24", false, "Servidores do ERP cliente-servidor"]
    "dados"         = ["10.20.30.0/24", false, "MySQL HeatWave (ERP e EaD)"]
    "cache"         = ["10.20.31.0/24", false, "OCI Cache (Redis)"]
    "identidade"    = ["10.20.40.0/24", false, "Controladores de domínio"]
    "iot"           = ["10.20.50.0/24", false, "Broker MQTT e ingestão IoT"]
  }
}

data "oci_core_services" "todos" {
  filter {
    name   = "name"
    values = ["All .* Services In Oracle Services Network"]
    regex  = true
  }
}

resource "oci_core_vcn" "prd" {
  compartment_id = var.compartment_ocid
  cidr_blocks    = ["10.20.0.0/16"]
  display_name   = "vcn-ies-prd-sp"
  dns_label      = "iesprd"
}

resource "oci_core_internet_gateway" "igw" {
  compartment_id = var.compartment_ocid
  vcn_id         = oci_core_vcn.prd.id
  display_name   = "igw-ies"
}

resource "oci_core_nat_gateway" "nat" {
  compartment_id = var.compartment_ocid
  vcn_id         = oci_core_vcn.prd.id
  display_name   = "nat-ies"
}

resource "oci_core_service_gateway" "sgw" {
  compartment_id = var.compartment_ocid
  vcn_id         = oci_core_vcn.prd.id
  display_name   = "sgw-ies"
  services {
    service_id = data.oci_core_services.todos.services[0].id
  }
}

# DRG: ponto de entrada da VPN IPSec do campus e do peering com a região de DR (Vinhedo)
resource "oci_core_drg" "drg" {
  compartment_id = var.compartment_ocid
  display_name   = "drg-ies"
}

resource "oci_core_drg_attachment" "drg_vcn" {
  drg_id       = oci_core_drg.drg.id
  display_name = "drg-anexo-vcn-prd"
  network_details {
    id   = oci_core_vcn.prd.id
    type = "VCN"
  }
}

resource "oci_core_route_table" "publica" {
  compartment_id = var.compartment_ocid
  vcn_id         = oci_core_vcn.prd.id
  display_name   = "rt-publica"
  route_rules {
    destination       = "0.0.0.0/0"
    network_entity_id = oci_core_internet_gateway.igw.id
  }
}

resource "oci_core_route_table" "privada" {
  compartment_id = var.compartment_ocid
  vcn_id         = oci_core_vcn.prd.id
  display_name   = "rt-privada"
  route_rules {
    destination       = "0.0.0.0/0"
    network_entity_id = oci_core_nat_gateway.nat.id
  }
  route_rules {
    destination       = data.oci_core_services.todos.services[0].cidr_block
    destination_type  = "SERVICE_CIDR_BLOCK"
    network_entity_id = oci_core_service_gateway.sgw.id
  }
  route_rules {
    destination       = var.cidr_campus # tráfego para o campus via VPN
    network_entity_id = oci_core_drg.drg.id
  }
  depends_on = [oci_core_drg_attachment.drg_vcn]
}

resource "oci_core_subnet" "sn" {
  for_each                   = local.subredes
  compartment_id             = var.compartment_ocid
  vcn_id                     = oci_core_vcn.prd.id
  cidr_block                 = each.value[0]
  display_name               = "sn-${each.key}"
  dns_label                  = replace(each.key, "-", "")
  prohibit_public_ip_on_vnic = !each.value[1]
  route_table_id             = each.value[1] ? oci_core_route_table.publica.id : oci_core_route_table.privada.id
}

output "subredes" {
  value = { for k, s in oci_core_subnet.sn : k => s.cidr_block }
}
