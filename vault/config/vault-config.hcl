ui = true

listener "tcp" {
  address       = "0.0.0.0:8200"
  tls_cert_file = "/vault/certs/tls.crt"
  tls_key_file  = "/vault/certs/tls.key"

  telemetry {
    unauthenticated_metrics_access = true
  }
}

storage "consul" {
  address = "consul.consul:8500"
  path    = "vault/"

  tls_ca_file   = "/vault/certs/ca.crt"
  tls_cert_file = "/vault/certs/tls.crt"
  tls_key_file  = "/vault/certs/tls.key"
}

seal "awskms" {
  region     = "us-east-1"
  kms_key_id = "alias/vault-unseal-key"
}

api_addr = "https://vault.synthoraai.com:8200"
cluster_addr = "https://vault.synthoraai.com:8201"

telemetry {
  prometheus_retention_time = "30s"
  disable_hostname = true
}

log_level = "info"
log_format = "json"

# Enable response headers
default_lease_ttl = "768h"
max_lease_ttl = "8760h"

# Plugin directory
plugin_directory = "/vault/plugins"
