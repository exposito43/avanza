# Permite leer (no escribir) las credenciales de la cuenta de union a
# dominio Active Directory usada por el role ad_domain_join.
path "secret/data/avanza/ad-join" {
  capabilities = ["read"]
}
