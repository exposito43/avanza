# Permite firmar (no gestionar) claves publicas SSH de corta duracion para
# el nodo de control, usando el SSH Secrets Engine, en vez de depender de
# claves SSH estaticas de larga duracion.
path "ssh-client-signer/sign/avanza-automation" {
  capabilities = ["update"]
}
