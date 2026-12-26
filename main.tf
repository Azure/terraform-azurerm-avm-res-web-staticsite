resource "azapi_resource" "this" {
  location  = var.location
  name      = var.name
  parent_id = var.parent_id
  type      = var.resource_types.web_static_sites
  body = {
    properties = {
      allowConfigFileUpdates = var.configuration_file_changes_enabled
      # A PUT may reset properties it omits, so these are always sent. The values that are not configured
      # here are ignored (see `static_sites_ignore_body_changes`): on an update the provider re-reads the
      # site and sends the live values, so a repository that was connected in the portal or by a deployment
      # workflow stays connected. The placeholders must not be null, because AzAPI would leave them out.
      branch                   = var.repository_url == null ? "" : coalesce(var.branch, "main")
      enterpriseGradeCdnStatus = "Disabled"
      provider                 = "None"
      publicNetworkAccess      = var.public_network_access_enabled ? "Enabled" : "Disabled"
      repositoryUrl            = var.repository_url == null ? "" : var.repository_url
      stagingEnvironmentPolicy = var.preview_environments_enabled ? "Enabled" : "Disabled"
    }
    sku = {
      name = var.sku_size
      tier = var.sku_tier
    }
  }
  ignore_body_changes    = local.static_sites_ignore_body_changes
  ignore_null_property   = true
  response_export_values = ["properties.defaultHostname"]
  retry                  = var.retry
  tags                   = var.tags

  dynamic "identity" {
    for_each = local.managed_identities.system_assigned_user_assigned

    content {
      type         = identity.value.type
      identity_ids = identity.value.user_assigned_resource_ids
    }
  }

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
  from = azurerm_static_web_app.this
  to   = azapi_resource.this
}

# The repository is part of the static web app's own body from this version.
removed {
  from = azapi_update_resource.this

  lifecycle {
    destroy = false
  }
}

# Azure returns app settings only through a separate `listAppSettings` action, so they cannot be managed
# with `azapi_resource`. The PUT replaces the whole set, as the AzureRM provider did.
resource "azapi_resource_action" "app_settings" {
  count = length(var.app_settings) > 0 ? 1 : 0

  method      = "PUT"
  resource_id = "${azapi_resource.this.id}/config/appsettings"
  type        = var.resource_types.web_static_sites_config
  body = {
    properties = var.app_settings
  }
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

# Removing the last app setting from the configuration removes the settings from Azure too.
resource "azapi_resource_action" "app_settings_removal" {
  count = length(var.app_settings) > 0 ? 1 : 0

  method      = "PUT"
  resource_id = "${azapi_resource.this.id}/config/appsettings"
  type        = var.resource_types.web_static_sites_config
  body = {
    properties = {}
  }
  response_export_values = []
  retry                  = var.retry
  when                   = "destroy"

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

# Every static web app already has a `basicAuth/default` resource, which is switched off until it is
# configured, so it is updated rather than created.
resource "azapi_update_resource" "basic_auth" {
  count = var.basic_auth_enabled ? 1 : 0

  name      = "default"
  parent_id = azapi_resource.this.id
  type      = var.resource_types.web_static_sites_basic_auth
  body = {
    properties = {
      applicableEnvironmentsMode = var.basic_auth.environments
    }
  }
  response_export_values = []
  retry                  = var.retry
  # The password is not stored in the state. `sensitive_body_version` is left out on purpose: with it, the
  # password is sent only when its version changes, and Azure rejects every other update without a password.
  sensitive_body = {
    properties = {
      password = var.basic_auth.password
    }
  }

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

# Destroying the resource above changes nothing in Azure, so this switches basic authentication off when
# it is no longer configured.
resource "azapi_resource_action" "basic_auth_removal" {
  count = var.basic_auth_enabled ? 1 : 0

  method      = "PUT"
  resource_id = "${azapi_resource.this.id}/basicAuth/default"
  type        = var.resource_types.web_static_sites_basic_auth
  body = {
    properties = {
      applicableEnvironmentsMode = "SpecifiedEnvironments"
    }
  }
  response_export_values = []
  retry                  = var.retry
  when                   = "destroy"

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

# The deployment token for the `api_key` output.
data "azapi_resource_action" "secrets" {
  count = var.api_key_output_enabled ? 1 : 0

  action                 = "listSecrets"
  method                 = "POST"
  resource_id            = azapi_resource.this.id
  type                   = var.resource_types.web_static_sites
  response_export_values = []
  sensitive_response_export_values = {
    api_key = "properties.apiKey"
  }
}
