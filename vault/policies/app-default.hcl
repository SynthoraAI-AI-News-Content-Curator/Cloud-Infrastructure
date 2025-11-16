# Default policy for applications
path "secret/data/{{identity.entity.aliases.AUTH_METHOD_ACCESSOR.metadata.service_account_namespace}}/*" {
  capabilities = ["read"]
}

path "secret/metadata/{{identity.entity.aliases.AUTH_METHOD_ACCESSOR.metadata.service_account_namespace}}/*" {
  capabilities = ["list"]
}

# Database credentials
path "database/creds/{{identity.entity.aliases.AUTH_METHOD_ACCESSOR.metadata.service_account_namespace}}-*" {
  capabilities = ["read"]
}

# PKI certificates
path "pki/issue/{{identity.entity.aliases.AUTH_METHOD_ACCESSOR.metadata.service_account_namespace}}" {
  capabilities = ["create", "update"]
}

# Transit encryption
path "transit/encrypt/{{identity.entity.aliases.AUTH_METHOD_ACCESSOR.metadata.service_account_namespace}}" {
  capabilities = ["update"]
}

path "transit/decrypt/{{identity.entity.aliases.AUTH_METHOD_ACCESSOR.metadata.service_account_namespace}}" {
  capabilities = ["update"]
}

# AWS dynamic credentials
path "aws/creds/{{identity.entity.aliases.AUTH_METHOD_ACCESSOR.metadata.service_account_namespace}}-role" {
  capabilities = ["read"]
}

# GCP dynamic credentials
path "gcp/key/{{identity.entity.aliases.AUTH_METHOD_ACCESSOR.metadata.service_account_namespace}}-role" {
  capabilities = ["read"]
}
