variable "project_id" {
  description = "GCP Project ID"
  type        = string
}

variable "region" {
  description = "GCP region for all resources"
  type        = string
  default     = "us-central1"
}

variable "environment" {
  description = "Deployment environment: dev, staging, or prod"
  type        = string
  validation {
    condition     = contains(["dev", "staging", "prod"], var.environment)
    error_message = "Environment must be dev, staging, or prod."
  }
}

variable "network" {
  description = "VPC network name for GKE"
  type        = string
}

variable "subnetwork" {
  description = "VPC subnetwork name for GKE"
  type        = string
}

variable "bq_location" {
  description = "BigQuery dataset location"
  type        = string
  default     = "US"
}

variable "kms_key_id" {
  description = "Cloud KMS key for GCS encryption at rest (PCI-DSS)"
  type        = string
  default     = ""
}
