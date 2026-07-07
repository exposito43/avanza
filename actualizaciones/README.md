# Actualizaciones

Aquí vivirán los scripts que sí cambian estado del sistema: parcheo, hardening (CIS Benchmarks), cambios de configuración, aprovisionamiento. A diferencia de `auditoria/`, estos scripts:

- Deben soportar modo `-WhatIf` / `--dry-run` desde el primer commit.
- Deben ejecutarse primero contra el entorno de staging, nunca directo a producción.
- Deben tomar un snapshot previo (VM) antes de cualquier cambio, cuando aplique.
- Deben declarar explícitamente cómo se revierte el cambio.

Pendiente — corresponde a la Fase 1/2 del proyecto, todavía no iniciada.
