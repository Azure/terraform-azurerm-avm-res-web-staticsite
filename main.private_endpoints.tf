# The private endpoints are split across two resources because each one is the destination of a `moved`
# block from its AzureRM counterpart, and Terraform allows only one source per destination. Each keeps the
# tag precedence it had with the AzureRM provider.
resource "azapi_resource" "private_endpoints" {
  for_each = { for key, endpoint in local.private_endpoints : key => endpoint if var.private_endpoints_manage_dns_zone_group }

  location               = each.value.location
  name                   = each.value.name
  parent_id              = each.value.parent_id
  type                   = var.resource_types.network_private_endpoints
  body                   = each.value.body
  ignore_body_changes    = length(var.ignore_body_changes.network_private_endpoints) > 0 ? var.ignore_body_changes.network_private_endpoints : null
  response_export_values = ["properties.customDnsConfigs", "properties.networkInterfaces"]
  retry                  = var.retry
  # tflint-ignore: avm_azapi_resource_tags_required
  tags = var.all_child_resources_inherit_tags ? merge(var.private_endpoints[each.key].tags, var.tags) : var.private_endpoints[each.key].tags

  dynamic "timeouts" {
    for_each = var.timeouts == null ? [] : [var.timeouts]

    content {
      create = timeouts.value.create
      delete = timeouts.value.delete
      read   = timeouts.value.read
      update = timeouts.value.update
    }
  }
}

moved {
  from = azurerm_private_endpoint.this
  to   = azapi_resource.private_endpoints
}

# The private endpoints when their private DNS zone groups are managed elsewhere, for example by Azure
# Policy.
resource "azapi_resource" "private_endpoints_unmanaged_dns_zone_groups" {
  for_each = { for key, endpoint in local.private_endpoints : key => endpoint if !var.private_endpoints_manage_dns_zone_group }

  location               = each.value.location
  name                   = each.value.name
  parent_id              = each.value.parent_id
  type                   = var.resource_types.network_private_endpoints
  body                   = each.value.body
  ignore_body_changes    = length(var.ignore_body_changes.network_private_endpoints) > 0 ? var.ignore_body_changes.network_private_endpoints : null
  response_export_values = ["properties.customDnsConfigs", "properties.networkInterfaces"]
  retry                  = var.retry
  # tflint-ignore: avm_azapi_resource_tags_required
  tags = var.all_child_resources_inherit_tags ? merge(var.tags, var.private_endpoints[each.key].tags) : var.private_endpoints[each.key].tags

  dynamic "timeouts" {
    for_each = var.timeouts == null ? [] : [var.timeouts]

    content {
      create = timeouts.value.create
      delete = timeouts.value.delete
      read   = timeouts.value.read
      update = timeouts.value.update
    }
  }
}

moved {
  from = azurerm_private_endpoint.this_unmanaged_dns_zone_groups
  to   = azapi_resource.private_endpoints_unmanaged_dns_zone_groups
}

# Application security groups are part of the private endpoint's body from this version. The association
# resources are dropped from the state without being deleted, so the private endpoints keep their groups.
removed {
  from = azurerm_private_endpoint_application_security_group_association.this

  lifecycle {
    destroy = false
  }
}

resource "azapi_resource" "private_dns_zone_groups" {
  for_each = { for key, endpoint in var.private_endpoints : key => endpoint if var.private_endpoints_manage_dns_zone_group && length(endpoint.private_dns_zone_resource_ids) > 0 }

  name      = each.value.private_dns_zone_group_name
  parent_id = azapi_resource.private_endpoints[each.key].id
  type      = var.resource_types.network_private_endpoints_private_dns_zone_groups
  body = {
    properties = {
      # Each configuration is named after its zone, as the AzureRM provider named them.
      privateDnsZoneConfigs = [
        for private_dns_zone_resource_id in each.value.private_dns_zone_resource_ids : {
          name = provider::azapi::parse_resource_id("Microsoft.Network/privateDnsZones", private_dns_zone_resource_id).name
          properties = {
            privateDnsZoneId = private_dns_zone_resource_id
          }
        }
      ]
    }
  }
  ignore_body_changes    = length(var.ignore_body_changes.network_private_endpoints_private_dns_zone_groups) > 0 ? var.ignore_body_changes.network_private_endpoints_private_dns_zone_groups : null
  response_export_values = []
  retry                  = var.retry

  dynamic "timeouts" {
    for_each = var.timeouts == null ? [] : [var.timeouts]

    content {
      create = timeouts.value.create
      delete = timeouts.value.delete
      read   = timeouts.value.read
      update = timeouts.value.update
    }
  }
}

# The private endpoint reports its private IP address only when it is not linked to a private DNS zone, so
# the address is read from its network interface, as the AzureRM provider did.
data "azapi_resource" "private_endpoint_network_interfaces" {
  for_each = local.private_endpoint_resources

  resource_id = each.value.output.properties.networkInterfaces[0].id
  type        = "Microsoft.Network/networkInterfaces@2025-05-01"
  response_export_values = {
    private_ip_address = "properties.ipConfigurations[0].properties.privateIPAddress"
  }
}
