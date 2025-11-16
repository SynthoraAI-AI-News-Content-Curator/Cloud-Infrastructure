#!/bin/bash
set -e

# Deployment script for Cloud Infrastructure
# Usage: ./deploy.sh [environment] [component]

ENVIRONMENT=${1:-production}
COMPONENT=${2:-all}

echo "====================================="
echo "Cloud Infrastructure Deployment"
echo "Environment: $ENVIRONMENT"
echo "Component: $COMPONENT"
echo "====================================="

# Color codes
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

log_info() {
    echo -e "${GREEN}[INFO]${NC} $1"
}

log_warn() {
    echo -e "${YELLOW}[WARN]${NC} $1"
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

check_prerequisites() {
    log_info "Checking prerequisites..."

    commands=("terraform" "kubectl" "helm" "vault" "consul" "aws" "gcloud" "az")

    for cmd in "${commands[@]}"; do
        if ! command -v $cmd &> /dev/null; then
            log_error "$cmd is not installed"
            exit 1
        fi
    done

    log_info "All prerequisites met"
}

deploy_terraform() {
    log_info "Deploying Terraform infrastructure..."

    cd terraform/environments/$ENVIRONMENT

    log_info "Initializing Terraform..."
    terraform init

    log_info "Validating Terraform configuration..."
    terraform validate

    log_info "Planning Terraform changes..."
    terraform plan -out=tfplan

    read -p "Apply Terraform plan? (yes/no): " confirm
    if [ "$confirm" == "yes" ]; then
        log_info "Applying Terraform..."
        terraform apply tfplan
        log_info "Terraform applied successfully"
    else
        log_warn "Terraform apply cancelled"
        exit 0
    fi

    cd ../../..
}

deploy_kubernetes() {
    log_info "Deploying Kubernetes resources..."

    # Update kubeconfig
    log_info "Updating kubeconfig..."
    aws eks update-kubeconfig --name synthoraai-primary --region us-east-1

    # Deploy namespaces
    log_info "Creating namespaces..."
    kubectl apply -f kubernetes/base/namespaces.yaml

    # Deploy Vault
    if [ "$COMPONENT" == "all" ] || [ "$COMPONENT" == "vault" ]; then
        log_info "Deploying Vault..."
        kubectl apply -f kubernetes/vault/

        log_info "Waiting for Vault to be ready..."
        kubectl wait --for=condition=ready pod -l app=vault -n vault --timeout=300s

        log_info "Initializing Vault..."
        ./vault/init-vault.sh
    fi

    # Deploy Consul
    if [ "$COMPONENT" == "all" ] || [ "$COMPONENT" == "consul" ]; then
        log_info "Deploying Consul..."
        kubectl apply -f kubernetes/consul/

        log_info "Waiting for Consul to be ready..."
        kubectl wait --for=condition=ready pod -l app=consul -n consul --timeout=300s
    fi

    # Deploy monitoring
    if [ "$COMPONENT" == "all" ] || [ "$COMPONENT" == "monitoring" ]; then
        log_info "Deploying monitoring stack..."

        helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
        helm repo add grafana https://grafana.github.io/helm-charts
        helm repo update

        helm upgrade --install prometheus prometheus-community/kube-prometheus-stack \
            -f monitoring/prometheus/values.yaml \
            --namespace monitoring \
            --create-namespace \
            --wait

        helm upgrade --install loki grafana/loki-stack \
            -f monitoring/loki/values.yaml \
            --namespace monitoring \
            --wait
    fi

    # Deploy services
    if [ "$COMPONENT" == "all" ] || [ "$COMPONENT" == "services" ]; then
        log_info "Deploying services..."

        for service_dir in kubernetes/services/*/; do
            service=$(basename "$service_dir")
            log_info "Deploying $service..."
            kubectl apply -f "$service_dir" --recursive
        done

        log_info "Waiting for deployments to be ready..."
        kubectl wait --for=condition=available --timeout=600s deployment --all --all-namespaces
    fi
}

deploy_istio() {
    log_info "Deploying Istio service mesh..."

    # Install Istio
    curl -L https://istio.io/downloadIstio | sh -
    cd istio-*
    export PATH=$PWD/bin:$PATH

    istioctl install --set profile=production -y

    # Deploy Istio configurations
    kubectl apply -f ../kubernetes/istio/

    cd ..
    log_info "Istio deployed successfully"
}

verify_deployment() {
    log_info "Verifying deployment..."

    log_info "Checking deployments..."
    kubectl get deployments --all-namespaces

    log_info "Checking pods..."
    kubectl get pods --all-namespaces

    log_info "Checking services..."
    kubectl get services --all-namespaces

    log_info "Checking ingresses..."
    kubectl get ingress --all-namespaces

    # Run health checks
    log_info "Running health checks..."

    # Check Vault
    vault_status=$(kubectl exec -n vault vault-0 -- vault status | grep "Sealed" | awk '{print $2}')
    if [ "$vault_status" == "false" ]; then
        log_info "Vault is unsealed and healthy"
    else
        log_error "Vault is sealed or unhealthy"
    fi

    # Check Consul
    consul_members=$(kubectl exec -n consul consul-server-0 -- consul members | wc -l)
    if [ "$consul_members" -ge "5" ]; then
        log_info "Consul cluster is healthy ($consul_members members)"
    else
        log_warn "Consul cluster may be unhealthy ($consul_members members)"
    fi
}

# Main execution
main() {
    check_prerequisites

    case $COMPONENT in
        all)
            deploy_terraform
            deploy_kubernetes
            deploy_istio
            ;;
        terraform)
            deploy_terraform
            ;;
        kubernetes|k8s)
            deploy_kubernetes
            ;;
        istio)
            deploy_istio
            ;;
        vault|consul|monitoring|services)
            deploy_kubernetes
            ;;
        *)
            log_error "Unknown component: $COMPONENT"
            echo "Valid components: all, terraform, kubernetes, istio, vault, consul, monitoring, services"
            exit 1
            ;;
    esac

    verify_deployment

    log_info "Deployment complete!"
}

main
