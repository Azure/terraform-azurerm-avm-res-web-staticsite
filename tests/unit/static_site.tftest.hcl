mock_provider "azapi" {
  mock_data "azapi_client_config" {
    defaults = {
      subscription_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000"
    }
  }
  mock_data "azapi_resource" {
    defaults = {
      output = { private_ip_address = "10.0.0.4" }
    }
  }
  mock_data "azapi_resource_list" {
    defaults = {
      output = { results = [] }
    }
  }
  mock_data "azapi_resource_action" {
    defaults = {
      sensitive_output = { api_key = "mock-api-key" }
    }
  }
  mock_resource "azapi_resource" {
    defaults = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/endpoints/providers/Microsoft.Network/privateEndpoints/endpoint"
      output = {
        properties = {
          customDnsConfigs  = []
          networkInterfaces = [{ id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/endpoints/providers/Microsoft.Network/networkInterfaces/nic" }]
        }
      }
    }
  }
}

mock_provider "random" {}

mock_provider "time" {}

override_resource {
  target = azapi_resource.this
  values = {
    id     = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/site/providers/Microsoft.Web/staticSites/site"
    output = { properties = { defaultHostname = "site.azurestaticapps.net" } }
  }
}

variables {
  name             = "site"
  location         = "eastus2"
  parent_id        = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/site"
  enable_telemetry = false
}

run "defaults_match_the_azurerm_provider" {
  command = apply

  assert {
    condition     = azapi_resource.this.body.sku.name == "Free" && azapi_resource.this.body.sku.tier == "Free" && azapi_resource.this.body.properties.allowConfigFileUpdates && azapi_resource.this.body.properties.stagingEnvironmentPolicy == "Enabled" && azapi_resource.this.body.properties.publicNetworkAccess == "Enabled"
    error_message = "The defaults must send what the AzureRM provider sent."
  }

  assert {
    condition     = length(azapi_resource_action.app_settings) == 0 && length(azapi_update_resource.basic_auth) == 0 && length(azapi_resource.lock) == 0 && length(time_sleep.lock_removal) == 0
    error_message = "Features that are not configured must create nothing."
  }

  assert {
    condition     = output.api_key == "mock-api-key" && output.resource_uri == "site.azurestaticapps.net" && output.resource.default_host_name == "site.azurestaticapps.net" && output.domains == ["https://site.azurestaticapps.net"]
    error_message = "The outputs must keep their values."
  }
}

run "an_unconfigured_repository_is_left_as_it_is" {
  command = plan

  assert {
    condition     = join(",", local.static_sites_ignore_body_changes) == "properties.branch,properties.repositoryUrl,properties.enterpriseGradeCdnStatus,properties.provider"
    error_message = "The live repository, branch, CDN status and provider must be sent back unchanged."
  }

  assert {
    condition     = azapi_resource.this.body.properties.branch != null && azapi_resource.this.body.properties.repositoryUrl != null
    error_message = "The placeholders must not be null, or AzAPI omits the properties from the PUT."
  }
}

run "a_configured_repository_is_managed" {
  command = plan

  variables {
    repository_url = "https://github.com/example/site"
  }

  assert {
    condition     = azapi_resource.this.body.properties.repositoryUrl == "https://github.com/example/site" && azapi_resource.this.body.properties.branch == "main" && !contains(local.static_sites_ignore_body_changes, "properties.repositoryUrl") && !contains(local.static_sites_ignore_body_changes, "properties.branch")
    error_message = "A configured repository must be sent, with `main` as the default branch."
  }
}

run "the_api_key_can_stay_out_of_the_state" {
  command = apply

  variables {
    api_key_output_enabled = false
  }

  assert {
    condition     = length(data.azapi_resource_action.secrets) == 0 && output.api_key == null && output.resource.api_key == null
    error_message = "The API key must not be read when the output is switched off."
  }
}

run "app_settings_and_basic_auth" {
  command = plan

  variables {
    app_settings = { KEY = "value" }
    basic_auth = {
      password     = "Example-password-1"
      environments = "StagingEnvironments"
    }
    basic_auth_enabled = true
    sku_size           = "Standard"
    sku_tier           = "Standard"
  }

  assert {
    condition     = azapi_resource_action.app_settings[0].body.properties.KEY == "value" && azapi_resource_action.app_settings[0].method == "PUT" && azapi_resource_action.app_settings_removal[0].when == "destroy" && length(azapi_resource_action.app_settings_removal[0].body.properties) == 0
    error_message = "App settings must be replaced as a whole, and emptied when they are removed."
  }

  assert {
    condition     = nonsensitive(azapi_update_resource.basic_auth[0].body.properties.applicableEnvironmentsMode) == "StagingEnvironments" && azapi_resource_action.basic_auth_removal[0].when == "destroy" && azapi_resource_action.basic_auth_removal[0].body.properties.applicableEnvironmentsMode == "SpecifiedEnvironments"
    error_message = "Basic authentication must be configured, and switched off when it is removed."
  }

  assert {
    condition     = !strcontains(nonsensitive(jsonencode(azapi_update_resource.basic_auth[0].body)), "Example-password-1") && azapi_update_resource.basic_auth[0].sensitive_body_version == null
    error_message = "The password must not be stored. It must be sent with every update, because Azure rejects an update without it, so `sensitive_body_version` must stay unset."
  }
}

run "custom_domain_and_dns_records" {
  command = apply

  variables {
    tags = { environment = "test" }
    custom_domains = {
      www = {
        resource_group_name  = "dns"
        create_cname_records = true
        cname_name           = "www"
        cname_zone_name      = "example.com"
      }
      apex = {
        domain_name        = "example.com"
        validation_type    = "dns-txt-token"
        create_txt_records = true
        txt_name           = "@"
        txt_zone_name      = "example.com"
        txt_records        = { long = { value = join("", [for _ in range(300) : "a"]) } }
      }
    }
  }

  assert {
    condition     = azapi_resource.custom_domains["www"].name == "www.example.com" && azapi_resource.custom_domains["www"].body.properties.validationMethod == "cname-delegation" && azapi_resource.custom_domains["apex"].name == "example.com" && azapi_resource.custom_domains["apex"].body.properties.validationMethod == "dns-txt-token"
    error_message = "Custom domain names and validation methods must be honored."
  }

  assert {
    condition     = azapi_resource.dns_cname_records["www"].parent_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/dns/providers/Microsoft.Network/dnsZones/example.com" && azapi_resource.dns_cname_records["www"].body.properties.CNAMERecord.cname == "site.azurestaticapps.net" && azapi_resource.dns_cname_records["www"].body.properties.TTL == 300 && azapi_resource.dns_cname_records["www"].body.properties.metadata.environment == "test"
    error_message = "The CNAME record must point to the site by default and keep the tags as metadata."
  }

  assert {
    condition     = [for segment in one(azapi_resource.dns_txt_records["apex"].body.properties.TXTRecords).value : length(segment)] == [254, 46]
    error_message = "Long TXT values must be split as the AzureRM provider split them."
  }
}

run "an_alias_record_sends_only_its_target" {
  command = apply

  variables {
    custom_domains = {
      www = {
        create_cname_records     = true
        cname_name               = "www"
        cname_zone_name          = "example.com"
        cname_target_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/cdn/providers/Microsoft.Network/frontDoors/door"
      }
    }
  }

  assert {
    condition     = azapi_resource.dns_cname_records["www"].body.properties.targetResource.id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/cdn/providers/Microsoft.Network/frontDoors/door" && !can(azapi_resource.dns_cname_records["www"].body.properties.CNAMERecord)
    error_message = "An alias record must not send a CNAME value as well."
  }
}

run "identity_lock_and_role_assignment" {
  command = apply

  variables {
    sku_size           = "Standard"
    sku_tier           = "Standard"
    managed_identities = { system_assigned = true }
    lock               = { kind = "CanNotDelete" }
    role_assignments = {
      reader = {
        role_definition_id_or_name       = "/providers/Microsoft.Authorization/roleDefinitions/acdd72a7-3385-48ef-bd42-f606fba81ae7"
        principal_id                     = "22222222-2222-2222-2222-222222222222"
        skip_service_principal_aad_check = true
      }
    }
  }

  assert {
    condition     = one(azapi_resource.this.identity).type == "SystemAssigned"
    error_message = "The managed identity must be configured."
  }

  assert {
    condition     = azapi_resource.lock[0].name == "lock-site" && azapi_resource.lock[0].body.properties.level == "CanNotDelete" && azapi_resource.lock[0].body.properties.notes == "Cannot delete the resource or its child resources." && length(time_sleep.lock_removal) == 1
    error_message = "The lock must keep its name and notes, and be removed before the resources it protects."
  }

  assert {
    condition     = azapi_resource.role_assignments["reader"].parent_id == azapi_resource.this.id && azapi_resource.role_assignments["reader"].body.properties.principalType == "ServicePrincipal" && azapi_resource.role_assignments["reader"].body.properties.roleDefinitionId == "/subscriptions/00000000-0000-0000-0000-000000000000/providers/Microsoft.Authorization/roleDefinitions/acdd72a7-3385-48ef-bd42-f606fba81ae7"
    error_message = "The role assignment must use the site as its scope, the subscription's role definition ID, and the service principal type."
  }
}

run "invalid_parent_id_is_rejected" {
  command = plan

  variables {
    parent_id = "site"
  }

  expect_failures = [var.parent_id]
}
