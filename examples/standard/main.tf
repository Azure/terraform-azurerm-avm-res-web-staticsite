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

# This is the module call
module "staticsite" {
  source = "../../"

  location  = azapi_resource.resource_group.location
  name      = "${module.naming.static_web_app.name_unique}-standard"
  parent_id = azapi_resource.resource_group.id
  app_settings = {

  }
  enable_telemetry = var.enable_telemetry
  sku_size         = "Standard"
  sku_tier         = "Standard"
}
