resource "azapi_resource" "lock" {
  count = var.lock != null ? 1 : 0

  name      = coalesce(var.lock.name, "lock-${var.name}")
  parent_id = azapi_resource.this.id
  type      = var.resource_types.authorization_locks
  body = {
    properties = {
      level = var.lock.kind
      notes = coalesce(var.lock.notes, var.lock.kind == "CanNotDelete" ? "Cannot delete the resource or its child resources." : "Cannot delete or modify the resource or its child resources.")
    }
  }
  ignore_body_changes    = length(var.ignore_body_changes.authorization_locks) > 0 ? var.ignore_body_changes.authorization_locks : null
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

  # Create the lock last and remove it first. A ReadOnly lock blocks changes to the child resources.
  depends_on = [time_sleep.lock_removal]
}

moved {
  from = azurerm_management_lock.this
  to   = azapi_resource.lock
}

resource "azapi_resource" "private_endpoint_locks" {
  for_each = local.private_endpoint_locks

  name      = each.value.name
  parent_id = local.private_endpoint_resources[each.key].id
  type      = var.resource_types.authorization_locks
  body = {
    # Notes are sent only when they are set, which is how the AzureRM provider left the locks it created.
    properties = merge(
      { level = each.value.kind },
      each.value.notes == null ? {} : { notes = each.value.notes },
    )
  }
  ignore_body_changes    = length(var.ignore_body_changes.authorization_locks) > 0 ? var.ignore_body_changes.authorization_locks : null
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

  depends_on = [time_sleep.lock_removal]
}

moved {
  from = azurerm_management_lock.pe
  to   = azapi_resource.private_endpoint_locks
}

# Azure keeps enforcing a deleted lock for a few seconds, and the AzureRM provider waited for the lock to
# be gone before it continued. This pause does the same: it is destroyed after the locks and before the
# resources they protect.
resource "time_sleep" "lock_removal" {
  count = var.lock != null || length(local.private_endpoint_locks) > 0 ? 1 : 0

  destroy_duration = "30s"

  depends_on = [
    azapi_resource.custom_domains,
    azapi_resource.private_dns_zone_groups,
    azapi_resource.private_endpoint_role_assignments,
    azapi_resource.private_endpoints,
    azapi_resource.private_endpoints_unmanaged_dns_zone_groups,
    azapi_resource.role_assignments,
    azapi_resource.this,
    azapi_resource_action.app_settings,
    azapi_resource_action.app_settings_removal,
    azapi_resource_action.basic_auth_removal,
    azapi_update_resource.basic_auth,
  ]
}
