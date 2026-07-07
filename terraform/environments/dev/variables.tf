variable "vsphere_user" {
  description = "Cuenta de servicio de vCenter (minimo privilegio, ver docs/architecture)"
  type        = string
  sensitive   = true
}

variable "vsphere_password" {
  description = "Contrasena de la cuenta de servicio - usar TF_VAR_vsphere_password o Vault, nunca en tfvars versionado"
  type        = string
  sensitive   = true
}

variable "vsphere_server" {
  description = "FQDN o IP del vCenter"
  type        = string
}

variable "datacenter" {
  type = string
}

variable "cluster" {
  type = string
}

variable "datastore" {
  type = string
}

variable "network" {
  type = string
}

variable "linux_template_name" {
  type = string
}

variable "domain" {
  type    = string
  default = "midominio.local"
}
