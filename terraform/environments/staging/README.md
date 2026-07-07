# Entorno: staging

Sigue exactamente la misma estructura que `environments/dev/` (`main.tf`, `variables.tf`, `terraform.tfvars.example`) — no se duplica aquí para evitar mantener el mismo código tres veces. Para crear este entorno:

1. Copiar `main.tf` y `variables.tf` de `../dev/` a esta carpeta.
2. Copiar `terraform.tfvars.example` y rellenarlo con los valores reales de staging (vCenter, cluster, datastore, plantilla, etc. — normalmente distintos a producción).
3. Ajustar `vm_name` en `main.tf` para reflejar el propósito de staging.

Todo playbook/plan de `actualizaciones/` y `ansible/` debe probarse aquí antes de promocionarse a `production/`.
