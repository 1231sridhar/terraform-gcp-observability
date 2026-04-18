terraform {
  required_version = ">= 1.6.0"
  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 5.0"
    }
  }
  backend "gcs" {
    bucket = "tfstate-observability-prod"
    prefix = "terraform/state"
  }
}

provider "google" {
  project = var.project_id
  region  = var.region
}

module "gke_cluster" {
  source = "./modules/gke-cluster"

  project_id   = var.project_id
  cluster_name = "otel-observability-${var.environment}"
  region       = var.region
  network      = var.network
  subnetwork   = var.subnetwork

  node_pools = [
    {
      name         = "otel-collector-pool"
      machine_type = "e2-standard-4"
      min_count    = 2
      max_count    = 10
      disk_size_gb = 100
      disk_type    = "pd-ssd"
    },
    {
      name         = "fluentbit-pool"
      machine_type = "e2-standard-2"
      min_count    = 1
      max_count    = 5
      disk_size_gb = 50
      disk_type    = "pd-standard"
    }
  ]

  enable_workload_identity = true
  enable_shielded_nodes    = true
}

module "pubsub" {
  source = "./modules/pubsub"

  project_id = var.project_id

  topics = [
    { name = "telemetry-raw",     retention_days = 7  },
    { name = "telemetry-traces",  retention_days = 7  },
    { name = "telemetry-metrics", retention_days = 3  },
    { name = "telemetry-logs",    retention_days = 14 },
  ]

  subscriptions = [
    { name = "bigquery-sink",    topic = "telemetry-raw",     ack_deadline = 60 },
    { name = "dataflow-traces",  topic = "telemetry-traces",  ack_deadline = 60 },
    { name = "dataflow-metrics", topic = "telemetry-metrics", ack_deadline = 30 },
  ]
}

module "bigquery" {
  source = "./modules/bigquery"

  project_id = var.project_id
  location   = var.bq_location

  datasets = [
    {
      dataset_id                 = "telemetry_${var.environment}"
      description                = "OTel metrics, traces, and logs"
      delete_contents_on_destroy = false
      tables = [
        { table_id = "traces",  schema_file = "schemas/traces.json",  partition_field = "timestamp" },
        { table_id = "metrics", schema_file = "schemas/metrics.json", partition_field = "timestamp" },
        { table_id = "logs",    schema_file = "schemas/logs.json",    partition_field = "timestamp" },
      ]
    }
  ]

  default_table_expiration_ms = 7776000000
}

module "iam" {
  source = "./modules/iam"

  project_id = var.project_id

  service_accounts = [
    {
      account_id   = "otel-collector-sa"
      display_name = "OpenTelemetry Collector Service Account"
      roles = [
        "roles/monitoring.metricWriter",
        "roles/cloudtrace.agent",
        "roles/logging.logWriter",
        "roles/pubsub.publisher",
      ]
    },
    {
      account_id   = "fluentbit-sa"
      display_name = "FluentBit Service Account"
      roles = [
        "roles/logging.logWriter",
        "roles/pubsub.publisher",
        "roles/storage.objectCreator",
      ]
    },
    {
      account_id   = "bigquery-sink-sa"
      display_name = "BigQuery Telemetry Sink Service Account"
      roles = [
        "roles/bigquery.dataEditor",
        "roles/bigquery.jobUser",
      ]
    }
  ]
}

module "gcs_buckets" {
  source = "./modules/gcs-buckets"

  project_id = var.project_id
  location   = var.region

  buckets = [
    {
      name                     = "telemetry-archive-${var.project_id}-${var.environment}"
      storage_class            = "NEARLINE"
      retention_period_seconds = 7776000
      versioning               = true
      encryption_key           = var.kms_key_id
      lifecycle_rules = [
        { action = "SetStorageClass", storage_class = "COLDLINE", age_days = 90  },
        { action = "Delete",          age_days = 365 }
      ]
    }
  ]
}
