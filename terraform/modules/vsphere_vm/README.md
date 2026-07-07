# Módulo Terraform: vsphere_vm

## Función

Despliega una VM en vSphere clonando una plantilla existente, con personalización del SO invitado (hostname, dominio, IP estática u DHCP). **Esta primera versión cubre plantillas Linux** — una plantilla Windows necesitaría un bloque `windows_options` distinto en la personalización; queda como extensión natural pendiente, no incluida todavía.

## Uso

```hcl
module "mi_vm" {
  source = "../../modules/vsphere_vm"

  vm_name       = "srv-app01"
  template_name = "tpl-ubuntu-2204"
  datacenter    = "DC-Principal"
  cluster       = "Cluster-Produccion"
  datastore     = "datastore-01"
  network       = "VM Network"

  num_cpus     = 4
  memory_mb    = 8192
  disk_size_gb = 80
  domain       = "midominio.local"

  ipv4_address = "10.0.1.50"
  ipv4_netmask = 24
  ipv4_gateway = "10.0.1.1"

  tags = {
    proyecto = "avanza"
    entorno  = "produccion"
  }
}
```

Dejar `ipv4_address` vacío (por defecto) para que la VM tome IP por DHCP.

## Variables

Ver `variables.tf` para la lista completa con descripciones y valores por defecto.

## Salidas

| Output | Descripción |
|---|---|
| `vm_id` | ID de la VM creada |
| `vm_ip_address` | IP detectada por VMware Tools (tarda unos minutos tras el despliegue) |

## Requisitos

- Provider `hashicorp/vsphere` (~> 2.7), configurado en el módulo raíz (environment), no aquí.
- La plantilla (`template_name`) debe existir previamente en vCenter con VMware Tools instalado para que la personalización del SO invitado funcione.
