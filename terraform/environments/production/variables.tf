variable "aws_primary_region" {
  description = "Primary AWS region"
  type        = string
  default     = "us-east-1"
}

variable "gcp_project_id" {
  description = "GCP project ID"
  type        = string
}

variable "gcp_primary_region" {
  description = "Primary GCP region"
  type        = string
  default     = "us-central1"
}

variable "azure_subscription_id" {
  description = "Azure subscription ID"
  type        = string
}

variable "environment" {
  description = "Environment name"
  type        = string
  default     = "production"
}

variable "organization" {
  description = "Organization name"
  type        = string
  default     = "SynthoraAI"
}

variable "enable_monitoring" {
  description = "Enable monitoring stack"
  type        = bool
  default     = true
}

variable "enable_logging" {
  description = "Enable centralized logging"
  type        = bool
  default     = true
}

variable "enable_vault" {
  description = "Enable HashiCorp Vault"
  type        = bool
  default     = true
}

variable "enable_consul" {
  description = "Enable HashiCorp Consul"
  type        = bool
  default     = true
}

variable "domain_name" {
  description = "Base domain name for services"
  type        = string
  default     = "synthoraai.com"
}

variable "tags" {
  description = "Common tags for all resources"
  type        = map(string)
  default = {
    ManagedBy    = "Terraform"
    Organization = "SynthoraAI"
    Environment  = "production"
  }
}
