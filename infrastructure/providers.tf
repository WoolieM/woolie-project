terraform {
  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 6.0"
    }
    databricks = {
      source  = "databricks/databricks"
      version = "~> 1.0"
    }
    github = {
      source  = "integrations/github"
      version = "~> 6.0"
    }
  }

  # This stores My 'memory' in the cloud
  backend "gcs" {
    bucket = "woolie-project-metadata"
    prefix = "terraform/state"
  }
}

provider "google" {
  project = var.gcp_project_id
  region  = var.gcp_region
}

# Uses Databricks Unified Auth (Databricks CLI OAuth locally, or GitHub OIDC in CI/CD)
provider "databricks" {
  host = var.databricks_host
}

provider "github" {
  # Dynamically extracts 'WoolieM' from 'WoolieM/woolie-project'
  owner = split("/", var.github_repository)[0]
}