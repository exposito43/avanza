terraform {
  required_version = ">= 1.5"
  required_providers {
    vsphere = {
      source  = "vmware/vsphere"
      version = "~> 2.7"
    }
  }
}

provider "vsphere" {
  user                 = var.vsphere_user
  password             = var.vsphere_password
  vsphere_server       = var.vsphere_server
  allow_unverified_ssl = false
}

module "srv_test_lnx01" {
  source = "../../modules/vsphere_vm"

  vm_name       = "srv-test-lnx01"
  template_name = var.linux_template_name
  datacenter    = var.datacenter
  cluster       = var.cluster
  datastore     = var.datastore
  network       = var.network

  num_cpus     = 2
  memory_mb    = 4096
  disk_size_gb = 40
  domain       = var.domain

  tags = {
    proyecto = "avanza"
    entorno  = "dev"
  }
}

output "srv_test_lnx01_ip" {
  value = module.srv_test_lnx01.vm_ip_address
}
