# Permite leer (no escribir) las credenciales de la cuenta de servicio de
# vCenter usada por los playbooks de Ansible y los modulos de Terraform
# del proyecto Avanza.
path "secret/data/avanza/vcenter" {
  capabilities = ["read"]
}
