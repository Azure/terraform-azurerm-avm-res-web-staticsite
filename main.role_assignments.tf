# Resolves role definition names to IDs and generates the role assignment names.
module "avm_interfaces" {
  source  = "Azure/avm-utl-interfaces/azure"
  version = "0.10.2"

  enable_telemetry                 = var.enable_telemetry
  location                         = var.location
  role_assignment_definition_scope = var.parent_id
  role_assignments                 = local.role_assignments
}

resource "azapi_resource" "role_assignments" {
  for_each = var.role_assignments

  name                 = module.avm_interfaces.role_assignments_azapi["site/${each.key}"].name
  parent_id            = azapi_resource.this.id
  type                 = var.resource_types.authorization_role_assignments
  body                 = module.avm_interfaces.role_assignments_azapi["site/${each.key}"].body
  ignore_body_changes  = length(var.ignore_body_changes.authorization_role_assignments) > 0 ? var.ignore_body_changes.authorization_role_assignments : null
  ignore_casing        = true
  ignore_null_property = true
  # The AzureRM provider replaced a role assignment whenever one of its inputs changed. The inputs are
  # compared rather than body paths, because Azure normalises role definition IDs. The prior value is null
  # straight after upgrading from AzureRM, and then nothing is replaced.
  replace_triggers_external_values = local.role_assignments["site/${each.key}"]
  response_export_values           = []
  retry                            = var.retry

  dynamic "timeouts" {
    for_each = var.timeouts == null ? [] : [var.timeouts]

    content {
      create = timeouts.value.create
      delete = timeouts.value.delete
      read   = timeouts.value.read
      update = timeouts.value.update
    }
  }

  lifecycle {
    # Upgraded assignments keep the GUID the AzureRM provider generated, while the interfaces module
    # generates a new one.
    ignore_changes = [name]
  }
}

moved {
  from = azurerm_role_assignment.this
  to   = azapi_resource.role_assignments
}

resource "azapi_resource" "private_endpoint_role_assignments" {
  for_each = local.pe_role_assignments

  name                 = module.avm_interfaces.role_assignments_azapi["pe/${each.key}"].name
  parent_id            = local.private_endpoint_resources[each.value.private_endpoint_key].id
  type                 = var.resource_types.authorization_role_assignments
  body                 = module.avm_interfaces.role_assignments_azapi["pe/${each.key}"].body
  ignore_body_changes  = length(var.ignore_body_changes.authorization_role_assignments) > 0 ? var.ignore_body_changes.authorization_role_assignments : null
  ignore_casing        = true
  ignore_null_property = true
  # The AzureRM provider replaced a role assignment whenever one of its inputs changed. The inputs are
  # compared rather than body paths, because Azure normalises role definition IDs. The prior value is null
  # straight after upgrading from AzureRM, and then nothing is replaced.
  replace_triggers_external_values = local.role_assignments["pe/${each.key}"]
  response_export_values           = []
  retry                            = var.retry

  dynamic "timeouts" {
    for_each = var.timeouts == null ? [] : [var.timeouts]

    content {
      create = timeouts.value.create
      delete = timeouts.value.delete
      read   = timeouts.value.read
      update = timeouts.value.update
    }
  }

  lifecycle {
    # Upgraded assignments keep the GUID the AzureRM provider generated, while the interfaces module
    # generates a new one.
    ignore_changes = [name]
  }
}

moved {
  from = azurerm_role_assignment.pe
  to   = azapi_resource.private_endpoint_role_assignments
}
