#!/bin/bash
set -e

echo "Initializing Vault..."

# Wait for Vault to be ready
until vault status; do
  echo "Waiting for Vault to be ready..."
  sleep 5
done

# Enable Kubernetes auth
vault auth enable kubernetes

# Configure Kubernetes auth
vault write auth/kubernetes/config \
  kubernetes_host="https://kubernetes.default.svc:443" \
  kubernetes_ca_cert=@/var/run/secrets/kubernetes.io/serviceaccount/ca.crt \
  token_reviewer_jwt=@/var/run/secrets/kubernetes.io/serviceaccount/token

# Enable secrets engines
vault secrets enable -path=secret kv-v2
vault secrets enable -path=database database
vault secrets enable -path=pki pki
vault secrets enable -path=transit transit
vault secrets enable -path=aws aws
vault secrets enable -path=gcp gcp

# Configure PKI
vault secrets tune -max-lease-ttl=87600h pki
vault write pki/root/generate/internal \
  common_name="synthoraai.com" \
  ttl=87600h

vault write pki/config/urls \
  issuing_certificates="https://vault.synthoraai.com:8200/v1/pki/ca" \
  crl_distribution_points="https://vault.synthoraai.com:8200/v1/pki/crl"

vault write pki/roles/synthoraai \
  allowed_domains="synthoraai.com,svc.cluster.local" \
  allow_subdomains=true \
  max_ttl=72h

# Configure database connections
vault write database/config/postgresql \
  plugin_name=postgresql-database-plugin \
  allowed_roles="*" \
  connection_url="postgresql://{{username}}:{{password}}@postgres.database:5432/synthoraai" \
  username="vault" \
  password="${POSTGRES_VAULT_PASSWORD}"

# Configure AWS
vault write aws/config/root \
  access_key="${AWS_ACCESS_KEY_ID}" \
  secret_key="${AWS_SECRET_ACCESS_KEY}" \
  region="us-east-1"

# Configure GCP
vault write gcp/config \
  credentials=@/vault/gcp-credentials.json

# Create policies
for policy in /vault/policies/*.hcl; do
  policy_name=$(basename "$policy" .hcl)
  echo "Creating policy: $policy_name"
  vault policy write "$policy_name" "$policy"
done

# Create roles for each service
declare -a services=(
  "llm-finetuning-lab"
  "ml-models"
  "agentic-ai"
  "api-gateway"
  "realtime-stream-processor"
  "data-governance-toolkit"
  "optical-character-recognition"
  "ai-evaluation-framework"
  "probabilistic-models"
  "knowledge-graph-builder"
  "content-pipeline-orchestrator"
  "ai-metrics-dashboard"
  "ai-content-publisher"
  "ai-prompt-optimization"
  "crawler"
)

for service in "${services[@]}"; do
  echo "Creating Kubernetes auth role for: $service"

  vault write auth/kubernetes/role/$service \
    bound_service_account_names=$service \
    bound_service_account_namespaces=$service \
    policies=app-default,$service \
    ttl=24h

  # Create database role
  vault write database/roles/$service-db \
    db_name=postgresql \
    creation_statements="CREATE ROLE \"{{name}}\" WITH LOGIN PASSWORD '{{password}}' VALID UNTIL '{{expiration}}'; \
      GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO \"{{name}}\";" \
    default_ttl="1h" \
    max_ttl="24h"

  # Create AWS role
  vault write aws/roles/$service-role \
    credential_type=iam_user \
    policy_document=-<<EOF
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": [
        "s3:GetObject",
        "s3:PutObject",
        "s3:DeleteObject"
      ],
      "Resource": "arn:aws:s3:::synthoraai-*/*"
    }
  ]
}
EOF
done

echo "Vault initialization complete!"
