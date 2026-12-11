terraform {
  required_version = ">= 1.6.0, < 2.0.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 3.105"
    }
  }

  # Partial backend config; supplied per environment via:
  #   terraform init -backend-config="environments/<env>/backend.hcl"
  backend "azurerm" {}
}

provider "azurerm" {
  features {
    resource_group {
      prevent_deletion_if_contains_resources = true
    }

    recovery_service {
      vm_backup_stop_protection_and_retain_data_on_destroy = true
      purge_protected_vm_from_vault_on_destroy             = false
    }

    key_vault {
      purge_soft_delete_on_destroy    = false
      recover_soft_deleted_key_vaults = true
    }
  }
}
