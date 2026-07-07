output "vm_id" {
  description = "ID de la VM creada en vSphere"
  value       = vsphere_virtual_machine.vm.id
}

output "vm_ip_address" {
  description = "IP detectada por VMware Tools (puede tardar unos minutos tras el despliegue en estar disponible)"
  value       = vsphere_virtual_machine.vm.default_ip_address
}
