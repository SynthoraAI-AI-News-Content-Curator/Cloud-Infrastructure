# Deployment Guide

Complete guide for deploying the SynthoraAI cloud infrastructure.

## Table of Contents

1. [Prerequisites](#prerequisites)
2. [Initial Setup](#initial-setup)
3. [Terraform Deployment](#terraform-deployment)
4. [Kubernetes Deployment](#kubernetes-deployment)
5. [Service Deployment](#service-deployment)
6. [Monitoring Setup](#monitoring-setup)
7. [Troubleshooting](#troubleshooting)

## Prerequisites

### Required Tools

Install the following tools before deployment:

```bash
# Terraform
wget https://releases.hashicorp.com/terraform/1.6.0/terraform_1.6.0_linux_amd64.zip
unzip terraform_1.6.0_linux_amd64.zip
sudo mv terraform /usr/local/bin/

# kubectl
curl -LO "https://dl.k8s.io/release/v1.28.0/bin/linux/amd64/kubectl"
sudo install -o root -g root -m 0755 kubectl /usr/local/bin/kubectl

# Helm
curl https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | bash

# Vault CLI
wget https://releases.hashicorp.com/vault/1.15.0/vault_1.15.0_linux_amd64.zip
unzip vault_1.15.0_linux_amd64.zip
sudo mv vault /usr/local/bin/

# Consul CLI
wget https://releases.hashicorp.com/consul/1.16.0/consul_1.16.0_linux_amd64.zip
unzip consul_1.16.0_linux_amd64.zip
sudo mv consul /usr/local/bin/

# AWS CLI
curl "https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip" -o "awscliv2.zip"
unzip awscliv2.zip
sudo ./aws/install

# gcloud CLI
curl https://sdk.cloud.google.com | bash
exec -l $SHELL
gcloud init

# Azure CLI
curl -sL https://aka.ms/InstallAzureCLIDeb | sudo bash
```

### Cloud Provider Setup

#### AWS

1. Create an IAM user with AdministratorAccess
2. Generate access keys
3. Configure AWS CLI:

```bash
aws configure
```

4. Create S3 bucket for Terraform state:

```bash
aws s3 mb s3://synthoraai-terraform-state --region us-east-1
aws s3api put-bucket-versioning \
  --bucket synthoraai-terraform-state \
  --versioning-configuration Status=Enabled
```

5. Create DynamoDB table for state locking:

```bash
aws dynamodb create-table \
  --table-name terraform-state-lock \
  --attribute-definitions AttributeName=LockID,AttributeType=S \
  --key-schema AttributeName=LockID,KeyType=HASH \
  --provisioned-throughput ReadCapacityUnits=5,WriteCapacityUnits=5 \
  --region us-east-1
```

#### GCP

1. Create a new GCP project
2. Enable required APIs:

```bash
gcloud services enable compute.googleapis.com
gcloud services enable container.googleapis.com
gcloud services enable sqladmin.googleapis.com
gcloud services enable cloudresourcemanager.googleapis.com
```

3. Create a service account:

```bash
gcloud iam service-accounts create terraform \
  --display-name "Terraform Service Account"

gcloud projects add-iam-policy-binding PROJECT_ID \
  --member="serviceAccount:terraform@PROJECT_ID.iam.gserviceaccount.com" \
  --role="roles/owner"

gcloud iam service-accounts keys create ~/gcp-credentials.json \
  --iam-account=terraform@PROJECT_ID.iam.gserviceaccount.com
```

4. Set environment variable:

```bash
export GOOGLE_APPLICATION_CREDENTIALS=~/gcp-credentials.json
```

#### Azure

1. Login to Azure:

```bash
az login
```

2. Create a service principal:

```bash
az ad sp create-for-rbac --name "terraform" --role="Contributor" --scopes="/subscriptions/SUBSCRIPTION_ID"
```

3. Set environment variables:

```bash
export ARM_CLIENT_ID="xxx"
export ARM_CLIENT_SECRET="xxx"
export ARM_SUBSCRIPTION_ID="xxx"
export ARM_TENANT_ID="xxx"
```

## Initial Setup

### 1. Clone Repository

```bash
git clone https://github.com/SynthoraAI/Cloud-Infrastructure.git
cd Cloud-Infrastructure
```

### 2. Configure Variables

Create a `terraform.tfvars` file in `terraform/environments/production/`:

```hcl
# terraform/environments/production/terraform.tfvars

aws_primary_region = "us-east-1"
gcp_project_id     = "your-gcp-project-id"
gcp_primary_region = "us-central1"
azure_subscription_id = "your-azure-subscription-id"

domain_name = "synthoraai.com"

tags = {
  Environment  = "production"
  ManagedBy    = "Terraform"
  Organization = "SynthoraAI"
}
```

## Terraform Deployment

### Step 1: Initialize Terraform

```bash
cd terraform/environments/production
terraform init
```

### Step 2: Validate Configuration

```bash
terraform validate
terraform fmt -recursive
```

### Step 3: Plan Infrastructure

```bash
terraform plan -out=tfplan
```

Review the plan carefully to ensure all resources are correct.

### Step 4: Apply Infrastructure

Deploy in stages to avoid timeout issues:

```bash
# Stage 1: Networking
terraform apply -target=module.aws_networking_primary
terraform apply -target=module.aws_networking_west
terraform apply -target=module.aws_networking_eu
terraform apply -target=module.gcp_networking_primary
terraform apply -target=module.azure_networking

# Stage 2: Kubernetes Clusters
terraform apply -target=module.eks_primary
terraform apply -target=module.eks_west
terraform apply -target=module.eks_eu
terraform apply -target=module.gke_primary
terraform apply -target=module.aks_primary

# Stage 3: Databases and Storage
terraform apply -target=module.rds_primary
terraform apply -target=module.redis_primary
terraform apply -target=module.s3_storage
terraform apply -target=module.cloud_sql_primary

# Stage 4: HashiCorp Services
terraform apply -target=module.vault_primary
terraform apply -target=module.consul_primary

# Stage 5: Monitoring
terraform apply -target=module.prometheus_primary
terraform apply -target=module.elk_stack

# Stage 6: Everything else
terraform apply
```

### Step 5: Save Outputs

```bash
terraform output -json > outputs.json
```

## Kubernetes Deployment

### Step 1: Update Kubeconfig

```bash
# AWS EKS
aws eks update-kubeconfig --name synthoraai-primary --region us-east-1
aws eks update-kubeconfig --name synthoraai-west --region us-west-2
aws eks update-kubeconfig --name synthoraai-eu --region eu-west-1

# GCP GKE
gcloud container clusters get-credentials synthoraai-gcp-primary --region us-central1

# Azure AKS
az aks get-credentials --resource-group synthoraai-production --name synthoraai-aks
```

### Step 2: Deploy Core Services

```bash
# Create namespaces
kubectl apply -f kubernetes/base/namespaces.yaml

# Deploy Vault
kubectl apply -f kubernetes/vault/

# Wait for Vault pods
kubectl wait --for=condition=ready pod -l app=vault -n vault --timeout=300s

# Initialize Vault
export VAULT_ADDR="http://vault.vault:8200"
./vault/init-vault.sh

# Deploy Consul
kubectl apply -f kubernetes/consul/

# Wait for Consul pods
kubectl wait --for=condition=ready pod -l app=consul -n consul --timeout=300s
```

### Step 3: Deploy Monitoring Stack

```bash
# Add Helm repositories
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm repo add grafana https://grafana.github.io/helm-charts
helm repo update

# Deploy Prometheus and Grafana
helm upgrade --install prometheus prometheus-community/kube-prometheus-stack \
  -f monitoring/prometheus/values.yaml \
  --namespace monitoring \
  --create-namespace \
  --wait

# Deploy Loki
helm upgrade --install loki grafana/loki-stack \
  -f monitoring/loki/values.yaml \
  --namespace monitoring \
  --wait
```

### Step 4: Deploy Istio Service Mesh

```bash
# Download Istio
curl -L https://istio.io/downloadIstio | sh -
cd istio-*
export PATH=$PWD/bin:$PATH

# Install Istio
istioctl install --set profile=production -y

# Deploy Istio configurations
kubectl apply -f kubernetes/istio/
```

## Service Deployment

### Deploy All Services

```bash
./scripts/deploy.sh production services
```

### Deploy Individual Services

```bash
# API Gateway
kubectl apply -f kubernetes/services/api-gateway-service/

# LLM Finetuning Lab
kubectl apply -f kubernetes/services/llm-finetuning-lab/

# ML Models
kubectl apply -f kubernetes/services/ml-models/

# And so on for each service...
```

### Verify Deployments

```bash
# Check all deployments
kubectl get deployments --all-namespaces

# Check all pods
kubectl get pods --all-namespaces

# Check services
kubectl get services --all-namespaces

# Check ingresses
kubectl get ingress --all-namespaces
```

## Monitoring Setup

### Access Grafana

```bash
# Get Grafana admin password
kubectl get secret -n monitoring prometheus-grafana -o jsonpath="{.data.admin-password}" | base64 --decode

# Port forward to access locally
kubectl port-forward -n monitoring svc/prometheus-grafana 3000:80
```

Access Grafana at `http://localhost:3000`

### Access Prometheus

```bash
kubectl port-forward -n monitoring svc/prometheus-kube-prometheus-prometheus 9090:9090
```

Access Prometheus at `http://localhost:9090`

### Access Vault UI

```bash
kubectl port-forward -n vault svc/vault 8200:8200
```

Access Vault at `https://localhost:8200`

### Access Consul UI

```bash
kubectl port-forward -n consul svc/consul-ui 8500:8500
```

Access Consul at `http://localhost:8500`

## Troubleshooting

### Common Issues

#### Terraform State Lock

If Terraform gets stuck with a state lock:

```bash
# Force unlock (use the lock ID from the error message)
terraform force-unlock LOCK_ID
```

#### Pod Not Starting

```bash
# Describe pod to see events
kubectl describe pod POD_NAME -n NAMESPACE

# Check logs
kubectl logs POD_NAME -n NAMESPACE

# Check previous logs if pod restarted
kubectl logs POD_NAME -n NAMESPACE --previous
```

#### Vault Sealed

```bash
# Check Vault status
kubectl exec -n vault vault-0 -- vault status

# Unseal Vault (auto-unseal should handle this)
kubectl exec -n vault vault-0 -- vault operator unseal
```

#### Node Not Ready

```bash
# Check node status
kubectl get nodes

# Describe node
kubectl describe node NODE_NAME

# Check node logs (SSH into node or use CloudWatch/Stackdriver)
```

### Getting Help

- Check application logs in Grafana/Loki
- Review Prometheus alerts
- Check Consul service health
- Review Terraform state for infrastructure issues

## Rollback Procedures

### Kubernetes Rollback

```bash
# Rollback deployment
kubectl rollout undo deployment/DEPLOYMENT_NAME -n NAMESPACE

# Check rollout history
kubectl rollout history deployment/DEPLOYMENT_NAME -n NAMESPACE

# Rollback to specific revision
kubectl rollout undo deployment/DEPLOYMENT_NAME -n NAMESPACE --to-revision=2
```

### Terraform Rollback

```bash
# Revert to previous state
terraform apply -target=RESOURCE_ADDRESS -var-file=previous-vars.tfvars

# Or restore from state backup
mv terraform.tfstate.backup terraform.tfstate
terraform apply
```

## Security Checklist

- [ ] All secrets stored in Vault
- [ ] Network policies applied
- [ ] Pod security policies enabled
- [ ] RBAC configured correctly
- [ ] TLS enabled for all services
- [ ] Encryption at rest enabled
- [ ] Regular backups configured
- [ ] Monitoring and alerting active
- [ ] Security scanning enabled
- [ ] Access logs enabled

## Performance Optimization

- Monitor resource usage in Grafana
- Adjust HPA settings based on load patterns
- Review and optimize database queries
- Enable caching where appropriate
- Use CDN for static assets
- Optimize container images
- Review network policies for bottlenecks

## Cost Optimization

- Use spot instances for non-critical workloads
- Enable cluster autoscaling
- Set up budget alerts
- Review unused resources monthly
- Use reserved instances for baseline capacity
- Optimize storage classes and lifecycle policies
