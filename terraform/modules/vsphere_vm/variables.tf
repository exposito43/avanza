variable "vm_name" {
  description = "Nombre de la VM a crear"
  type        = string
}

variable "template_name" {
  description = "Nombre de la plantilla (template) de la que clonar la VM"
  type        = string
}

variable "datacenter" {
  description = "Nombre del Datacenter de vSphere"
  type        = string
}

variable "cluster" {
  description = "Nombre del cluster de computo donde desplegar la VM"
  type        = string
}

variable "datastore" {
  description = "Nombre del datastore donde alojar los discos de la VM"
  type        = string
}

variable "network" {
  description = "Nombre de la red (portgroup) a la que conectar la VM"
  type        = string
}

variable "folder" {
  description = "Carpeta de vCenter donde ubicar la VM (vacio = raiz del datacenter)"
  type        = string
  default     = ""
}

variable "num_cpus" {
  description = "Numero de vCPUs"
  type        = number
  default     = 2
}

variable "memory_mb" {
  description = "Memoria RAM en MB"
  type        = number
  default     = 4096
}

variable "disk_size_gb" {
  description = "Tamano del disco principal en GB (debe ser mayor o igual al de la plantilla)"
  type        = number
  default     = 40
}

variable "domain" {
  description = "Dominio DNS para la personalizacion del SO invitado (solo Linux en esta version del modulo)"
  type        = string
  default     = ""
}

variable "ipv4_address" {
  description = "IP estatica a asignar (vacio = DHCP)"
  type        = string
  default     = ""
}

variable "ipv4_netmask" {
  description = "Prefijo de mascara de red (ej. 24) para la IP estatica"
  type        = number
  default     = 24
}

variable "ipv4_gateway" {
  description = "Puerta de enlace para la IP estatica (vacio = ninguna)"
  type        = string
  default     = ""
}

variable "tags" {
  description = "Mapa de etiquetas/notas a aplicar a la VM (se guarda como annotation)"
  type        = map(string)
  default     = {}
}
