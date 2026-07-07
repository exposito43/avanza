# Entorno: production

Sigue la misma estructura que `environments/dev/`. **No aplicar nunca un `terraform plan`/`apply` aquí sin haberlo validado antes en `staging/`.**

Pasos para crear este entorno cuando corresponda:

1. Copiar `main.tf` y `variables.tf` de `../dev/` a esta carpeta.
2. Copiar `terraform.tfvars.example`, rellenar con los valores reales de producción y renombrar a `terraform.tfvars` (nunca versionarlo).
3. Considerar mover `vsphere_password` (y en general todo secreto) a HashiCorp Vault en cuanto la Fase 3 lo incorpore, en vez de a un fichero `.tfvars` local.
