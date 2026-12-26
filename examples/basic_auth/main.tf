terraform {
  required_version = ">= 1.11, < 2.0"

  required_providers {
    azapi = {
      source  = "Azure/azapi"
      version = "~> 2.12"
    }
    random = {
      source  = "hashicorp/random"
      version = ">= 3.5.0, < 4.0.0"
    }
  }
}

provider "azapi" {}

# This ensures we have unique CAF compliant names for our resources.
module "naming" {
  source  = "Azure/avm-utl-naming/azure"
  version = "0.2.0"
}

# Helps pick a random region from the list of regions.
resource "random_integer" "region_index" {
  max = length(local.azure_regions) - 1
  min = 0
}

data "azapi_client_config" "current" {}

# This is required for resource modules
resource "azapi_resource" "resource_group" {
  location               = local.azure_regions[random_integer.region_index.result]
  name                   = module.naming.resource_group.name_unique
  parent_id              = data.azapi_client_config.current.subscription_resource_id
  type                   = "Microsoft.Resources/resourceGroups@2025-04-01"
  response_export_values = []
}

resource "random_password" "basic_auth_password" {
  length           = 22
  min_lower        = 2
  min_numeric      = 2
  min_special      = 2
  min_upper        = 2
  override_special = "!#$%&()*+,-./:;<=>?@[]^_{|}~"
  special          = true
}

module "avm_res_keyvault_vault" {
  source  = "Azure/avm-res-keyvault-vault/azurerm"
  version = "0.13.1"

  location                    = azapi_resource.resource_group.location
  name                        = module.naming.key_vault.name_unique
  parent_id                   = azapi_resource.resource_group.id
  tenant_id                   = data.azapi_client_config.current.tenant_id
  enable_telemetry            = var.enable_telemetry
  enabled_for_disk_encryption = true
  network_acls = {
    default_action = "Allow"
    bypass         = "AzureServices"
  }
  role_assignments = {
    deployment_user_secrets = { #give the deployment user access to secrets
      role_definition_id_or_name = "Key Vault Secrets Officer"
      principal_id               = data.azapi_client_config.current.object_id
    }
  }
  secrets = {
    basic_auth_password = {
      name = "basic-auth-password"
    }
  }
  secrets_value = {
    basic_auth_password = random_password.basic_auth_password.result
  }
  tags = {

  }
  wait_for_rbac_before_key_operations = {
    create = "60s"
  }
  wait_for_rbac_before_secret_operations = {
    create = "60s"
  }
}

# This is the module call
module "staticsite" {
  source = "../../"

  location  = azapi_resource.resource_group.location
  name      = "${module.naming.static_web_app.name_unique}-basic-auth"
  parent_id = azapi_resource.resource_group.id
  app_settings = {

  }
  basic_auth = {
    password     = random_password.basic_auth_password.result
    environments = "StagingEnvironments"
  }
  # Set toggle to true to evaluate credentials
  basic_auth_enabled = true
  enable_telemetry   = var.enable_telemetry
  sku_size           = "Standard"
  sku_tier           = "Standard"
}
