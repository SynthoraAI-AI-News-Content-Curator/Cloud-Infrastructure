terraform {
  required_version = ">= 1.6.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    google = {
      source  = "hashicorp/google"
      version = "~> 5.0"
    }
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 3.0"
    }
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 2.23"
    }
    helm = {
      source  = "hashicorp/helm"
      version = "~> 2.11"
    }
    vault = {
      source  = "hashicorp/vault"
      version = "~> 3.20"
    }
  }

  backend "s3" {
    bucket         = "synthoraai-terraform-state"
    key            = "production/terraform.tfstate"
    region         = "us-east-1"
    encrypt        = true
    dynamodb_table = "terraform-state-lock"
  }
}

# AWS Provider - Multi-region
provider "aws" {
  region = var.aws_primary_region
  alias  = "primary"

  default_tags {
    tags = {
      Environment = "production"
      ManagedBy   = "terraform"
      Organization = "SynthoraAI"
    }
  }
}

provider "aws" {
  region = "us-west-2"
  alias  = "west"

  default_tags {
    tags = {
      Environment = "production"
      ManagedBy   = "terraform"
      Organization = "SynthoraAI"
    }
  }
}

provider "aws" {
  region = "eu-west-1"
  alias  = "eu"

  default_tags {
    tags = {
      Environment = "production"
      ManagedBy   = "terraform"
      Organization = "SynthoraAI"
    }
  }
}

# GCP Provider - Multi-region
provider "google" {
  project = var.gcp_project_id
  region  = var.gcp_primary_region
  alias   = "primary"
}

provider "google" {
  project = var.gcp_project_id
  region  = "europe-west1"
  alias   = "eu"
}

# Azure Provider - Multi-region
provider "azurerm" {
  features {
    key_vault {
      purge_soft_delete_on_destroy = false
    }
  }
  alias = "primary"
}

# AWS Infrastructure
module "aws_networking_primary" {
  source = "../../modules/aws/networking"
  providers = {
    aws = aws.primary
  }

  environment         = "production"
  vpc_cidr           = "10.0.0.0/16"
  availability_zones = ["us-east-1a", "us-east-1b", "us-east-1c"]
  private_subnet_cidrs = ["10.0.1.0/24", "10.0.2.0/24", "10.0.3.0/24"]
  public_subnet_cidrs  = ["10.0.101.0/24", "10.0.102.0/24", "10.0.103.0/24"]
  enable_nat_gateway   = true
  enable_vpn_gateway   = true
  enable_flow_logs     = true
}

module "aws_networking_west" {
  source = "../../modules/aws/networking"
  providers = {
    aws = aws.west
  }

  environment         = "production"
  vpc_cidr           = "10.1.0.0/16"
  availability_zones = ["us-west-2a", "us-west-2b", "us-west-2c"]
  private_subnet_cidrs = ["10.1.1.0/24", "10.1.2.0/24", "10.1.3.0/24"]
  public_subnet_cidrs  = ["10.1.101.0/24", "10.1.102.0/24", "10.1.103.0/24"]
  enable_nat_gateway   = true
  enable_vpn_gateway   = true
  enable_flow_logs     = true
}

module "aws_networking_eu" {
  source = "../../modules/aws/networking"
  providers = {
    aws = aws.eu
  }

  environment         = "production"
  vpc_cidr           = "10.2.0.0/16"
  availability_zones = ["eu-west-1a", "eu-west-1b", "eu-west-1c"]
  private_subnet_cidrs = ["10.2.1.0/24", "10.2.2.0/24", "10.2.3.0/24"]
  public_subnet_cidrs  = ["10.2.101.0/24", "10.2.102.0/24", "10.2.103.0/24"]
  enable_nat_gateway   = true
  enable_vpn_gateway   = true
  enable_flow_logs     = true
}

# EKS Clusters
module "eks_primary" {
  source = "../../modules/aws/eks"
  providers = {
    aws = aws.primary
  }

  cluster_name    = "synthoraai-primary"
  cluster_version = "1.28"
  vpc_id          = module.aws_networking_primary.vpc_id
  subnet_ids      = module.aws_networking_primary.private_subnet_ids

  node_groups = {
    general = {
      desired_size = 3
      min_size     = 2
      max_size     = 10
      instance_types = ["t3.xlarge"]
      capacity_type  = "ON_DEMAND"
    }
    compute_optimized = {
      desired_size = 2
      min_size     = 1
      max_size     = 8
      instance_types = ["c5.2xlarge"]
      capacity_type  = "SPOT"
    }
    gpu_nodes = {
      desired_size = 1
      min_size     = 0
      max_size     = 5
      instance_types = ["g4dn.xlarge", "g4dn.2xlarge"]
      capacity_type  = "SPOT"
      taints = [{
        key    = "nvidia.com/gpu"
        value  = "true"
        effect = "NoSchedule"
      }]
    }
    memory_optimized = {
      desired_size = 2
      min_size     = 1
      max_size     = 6
      instance_types = ["r5.xlarge"]
      capacity_type  = "ON_DEMAND"
    }
  }

  enable_irsa = true
  enable_cluster_autoscaler = true
  enable_metrics_server = true
}

module "eks_west" {
  source = "../../modules/aws/eks"
  providers = {
    aws = aws.west
  }

  cluster_name    = "synthoraai-west"
  cluster_version = "1.28"
  vpc_id          = module.aws_networking_west.vpc_id
  subnet_ids      = module.aws_networking_west.private_subnet_ids

  node_groups = {
    general = {
      desired_size = 2
      min_size     = 2
      max_size     = 8
      instance_types = ["t3.xlarge"]
      capacity_type  = "ON_DEMAND"
    }
    gpu_nodes = {
      desired_size = 1
      min_size     = 0
      max_size     = 4
      instance_types = ["g4dn.xlarge"]
      capacity_type  = "SPOT"
    }
  }

  enable_irsa = true
  enable_cluster_autoscaler = true
  enable_metrics_server = true
}

module "eks_eu" {
  source = "../../modules/aws/eks"
  providers = {
    aws = aws.eu
  }

  cluster_name    = "synthoraai-eu"
  cluster_version = "1.28"
  vpc_id          = module.aws_networking_eu.vpc_id
  subnet_ids      = module.aws_networking_eu.private_subnet_ids

  node_groups = {
    general = {
      desired_size = 2
      min_size     = 2
      max_size     = 8
      instance_types = ["t3.xlarge"]
      capacity_type  = "ON_DEMAND"
    }
  }

  enable_irsa = true
  enable_cluster_autoscaler = true
  enable_metrics_server = true
}

# RDS Databases
module "rds_primary" {
  source = "../../modules/aws/rds"
  providers = {
    aws = aws.primary
  }

  identifier     = "synthoraai-primary"
  engine         = "postgres"
  engine_version = "15.4"
  instance_class = "db.r6g.xlarge"

  allocated_storage     = 100
  max_allocated_storage = 1000
  storage_encrypted     = true

  database_name = "synthoraai"
  multi_az      = true

  vpc_id     = module.aws_networking_primary.vpc_id
  subnet_ids = module.aws_networking_primary.private_subnet_ids

  backup_retention_period = 30
  backup_window          = "03:00-04:00"
  maintenance_window     = "Mon:04:00-Mon:05:00"

  enabled_cloudwatch_logs_exports = ["postgresql", "upgrade"]

  create_read_replica = true
  replica_count       = 2
}

# ElastiCache Redis
module "redis_primary" {
  source = "../../modules/aws/elasticache"
  providers = {
    aws = aws.primary
  }

  cluster_id      = "synthoraai-redis"
  engine_version  = "7.0"
  node_type       = "cache.r6g.large"
  num_cache_nodes = 3

  vpc_id     = module.aws_networking_primary.vpc_id
  subnet_ids = module.aws_networking_primary.private_subnet_ids

  automatic_failover_enabled = true
  multi_az_enabled          = true
  at_rest_encryption_enabled = true
  transit_encryption_enabled = true
}

# S3 Buckets
module "s3_storage" {
  source = "../../modules/aws/s3"
  providers = {
    aws = aws.primary
  }

  buckets = {
    ml_models = {
      name = "synthoraai-ml-models"
      versioning = true
      lifecycle_rules = true
    }
    data_lake = {
      name = "synthoraai-data-lake"
      versioning = true
      lifecycle_rules = true
    }
    content_assets = {
      name = "synthoraai-content-assets"
      versioning = true
      cloudfront_enabled = true
    }
    backups = {
      name = "synthoraai-backups"
      versioning = true
      lifecycle_rules = true
      glacier_transition_days = 90
    }
  }
}

# GCP Infrastructure
module "gcp_networking_primary" {
  source = "../../modules/gcp/networking"
  providers = {
    google = google.primary
  }

  project_id = var.gcp_project_id
  network_name = "synthoraai-primary"

  subnets = [
    {
      name          = "primary-subnet-1"
      ip_cidr_range = "10.10.0.0/24"
      region        = "us-central1"
    },
    {
      name          = "primary-subnet-2"
      ip_cidr_range = "10.10.1.0/24"
      region        = "us-central1"
    }
  ]
}

module "gke_primary" {
  source = "../../modules/gcp/gke"
  providers = {
    google = google.primary
  }

  project_id       = var.gcp_project_id
  cluster_name     = "synthoraai-gcp-primary"
  region           = "us-central1"
  network          = module.gcp_networking_primary.network_name
  subnetwork       = module.gcp_networking_primary.subnets[0].name

  node_pools = [
    {
      name         = "general-pool"
      machine_type = "n2-standard-4"
      min_count    = 2
      max_count    = 10
      disk_size_gb = 100
      auto_scaling = true
    },
    {
      name         = "gpu-pool"
      machine_type = "n1-standard-4"
      min_count    = 0
      max_count    = 5
      disk_size_gb = 100
      gpu_count    = 1
      gpu_type     = "nvidia-tesla-t4"
    }
  ]
}

# Cloud SQL
module "cloud_sql_primary" {
  source = "../../modules/gcp/cloudsql"
  providers = {
    google = google.primary
  }

  project_id       = var.gcp_project_id
  instance_name    = "synthoraai-primary"
  database_version = "POSTGRES_15"
  region           = "us-central1"
  tier             = "db-custom-4-16384"

  availability_type = "REGIONAL"
  backup_enabled    = true

  network = module.gcp_networking_primary.network_self_link
}

# Azure Infrastructure
module "azure_networking" {
  source = "../../modules/azure/networking"
  providers = {
    azurerm = azurerm.primary
  }

  resource_group_name = "synthoraai-production"
  location           = "eastus"
  vnet_name          = "synthoraai-vnet"
  address_space      = ["10.20.0.0/16"]

  subnets = {
    aks = {
      name             = "aks-subnet"
      address_prefixes = ["10.20.1.0/24"]
    }
    data = {
      name             = "data-subnet"
      address_prefixes = ["10.20.2.0/24"]
    }
  }
}

module "aks_primary" {
  source = "../../modules/azure/aks"
  providers = {
    azurerm = azurerm.primary
  }

  cluster_name        = "synthoraai-aks"
  resource_group_name = module.azure_networking.resource_group_name
  location           = "eastus"
  kubernetes_version = "1.28"

  default_node_pool = {
    name       = "default"
    node_count = 3
    vm_size    = "Standard_D4s_v3"
  }

  additional_node_pools = [
    {
      name       = "gpupool"
      node_count = 1
      vm_size    = "Standard_NC6s_v3"
    }
  ]

  vnet_subnet_id = module.azure_networking.subnet_ids["aks"]
}

# HashiCorp Vault
module "vault_primary" {
  source = "../../modules/aws/vault"
  providers = {
    aws = aws.primary
  }

  cluster_name = "synthoraai-vault"
  vpc_id       = module.aws_networking_primary.vpc_id
  subnet_ids   = module.aws_networking_primary.private_subnet_ids

  instance_type = "t3.medium"
  cluster_size  = 5

  enable_auto_unseal = true
  kms_key_id        = module.aws_kms.vault_key_id

  enable_audit_logs = true
  s3_audit_bucket   = "synthoraai-vault-audit-logs"
}

# HashiCorp Consul
module "consul_primary" {
  source = "../../modules/aws/consul"
  providers = {
    aws = aws.primary
  }

  cluster_name = "synthoraai-consul"
  vpc_id       = module.aws_networking_primary.vpc_id
  subnet_ids   = module.aws_networking_primary.private_subnet_ids

  instance_type = "t3.medium"
  cluster_size  = 5

  enable_connect = true
  enable_acls    = true
}

# KMS Keys
module "aws_kms" {
  source = "../../modules/aws/kms"
  providers = {
    aws = aws.primary
  }

  keys = {
    vault = {
      description = "KMS key for Vault auto-unseal"
      policy      = data.aws_iam_policy_document.vault_kms.json
    }
    rds = {
      description = "KMS key for RDS encryption"
      policy      = data.aws_iam_policy_document.rds_kms.json
    }
    s3 = {
      description = "KMS key for S3 encryption"
      policy      = data.aws_iam_policy_document.s3_kms.json
    }
  }
}

# Monitoring
module "prometheus_primary" {
  source = "../../modules/kubernetes/prometheus"

  cluster_endpoint = module.eks_primary.cluster_endpoint
  cluster_ca       = module.eks_primary.cluster_certificate_authority_data

  retention_days = 30
  storage_size   = "100Gi"

  enable_alertmanager = true
  enable_grafana      = true
}

module "elk_stack" {
  source = "../../modules/aws/elk"
  providers = {
    aws = aws.primary
  }

  domain_name = "synthoraai-logs"
  vpc_id      = module.aws_networking_primary.vpc_id
  subnet_ids  = module.aws_networking_primary.private_subnet_ids

  instance_type  = "r6g.xlarge.elasticsearch"
  instance_count = 3

  ebs_volume_size = 500

  enable_encryption_at_rest = true
  enable_node_to_node_encryption = true
}

# VPN Connections
module "aws_to_gcp_vpn" {
  source = "../../modules/networking/vpn"

  name = "aws-gcp-tunnel"

  aws_vpc_id    = module.aws_networking_primary.vpc_id
  aws_subnet_id = module.aws_networking_primary.private_subnet_ids[0]

  gcp_network = module.gcp_networking_primary.network_name
  gcp_region  = "us-central1"
}

module "aws_to_azure_vpn" {
  source = "../../modules/networking/vpn"

  name = "aws-azure-tunnel"

  aws_vpc_id    = module.aws_networking_primary.vpc_id
  aws_subnet_id = module.aws_networking_primary.private_subnet_ids[0]

  azure_vnet_id = module.azure_networking.vnet_id
  azure_region  = "eastus"
}

# Outputs
output "eks_clusters" {
  value = {
    primary = module.eks_primary.cluster_endpoint
    west    = module.eks_west.cluster_endpoint
    eu      = module.eks_eu.cluster_endpoint
  }
}

output "gke_clusters" {
  value = {
    primary = module.gke_primary.cluster_endpoint
  }
}

output "aks_clusters" {
  value = {
    primary = module.aks_primary.cluster_endpoint
  }
}

output "vault_address" {
  value = module.vault_primary.vault_address
}

output "consul_address" {
  value = module.consul_primary.consul_address
}

output "databases" {
  value = {
    rds_primary = module.rds_primary.endpoint
    cloud_sql   = module.cloud_sql_primary.connection_name
  }
  sensitive = true
}
