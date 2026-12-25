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
  sku_size         = "Standard"
  sku_tier         = "Standard"
}

run "defaults_preserve_endpoint_names_and_static_sites" {
  command = apply

  variables {
    private_endpoints = {
      primary = {
        subnet_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/network/providers/Microsoft.Network/virtualNetworks/vnet/subnets/endpoints"
        ip_configurations = {
          primary = {
            name               = "ipconfig"
            private_ip_address = "10.0.0.4"
          }
        }
      }
    }
  }

  assert {
    condition     = azapi_resource.private_endpoints["primary"].name == "pep-site" && one(azapi_resource.private_endpoints["primary"].body.properties.privateLinkServiceConnections).name == "pse-site"
    error_message = "Default endpoint and connection names must remain unchanged."
  }

  assert {
    condition     = one(one(azapi_resource.private_endpoints["primary"].body.properties.privateLinkServiceConnections).properties.groupIds) == "staticSites" && one(azapi_resource.private_endpoints["primary"].body.properties.ipConfigurations).properties.memberName == "staticSites" && one(azapi_resource.private_endpoints["primary"].body.properties.ipConfigurations).properties.groupId == "staticSites"
    error_message = "Omitted subresource and member names must preserve staticSites."
  }

  assert {
    condition     = length(azapi_resource.private_endpoints_unmanaged_dns_zone_groups) == 0 && length(azapi_resource.private_dns_zone_groups) == 0 && length(azapi_resource.private_endpoint_locks) == 0 && length(azapi_resource.private_endpoint_role_assignments) == 0
    error_message = "Defaults must not create duplicate endpoints, DNS groups, locks or roles."
  }
}

run "managed_dns_honors_supported_settings" {
  command = apply

  variables {
    lock = {
      kind = "CanNotDelete"
    }
    private_endpoints = {
      primary = {
        name                            = "endpoint"
        resource_group_name             = "endpoints"
        location                        = "westus2"
        subnet_resource_id              = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/network/providers/Microsoft.Network/virtualNetworks/vnet/subnets/endpoints"
        private_service_connection_name = "connection"
        network_interface_name          = "endpoint-nic"
        subresource_name                = "staticSites"
        private_dns_zone_group_name     = "zones"
        private_dns_zone_resource_ids   = ["/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/network/providers/Microsoft.Network/privateDnsZones/privatelink.azurestaticapps.net"]
        application_security_group_associations = {
          primary = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/network/providers/Microsoft.Network/applicationSecurityGroups/endpoints"
        }
        lock = {
          kind  = "ReadOnly"
          name  = "endpoint-lock"
          notes = "Endpoint notes"
        }
        role_assignments = {
          reader = {
            name                             = "11111111-1111-1111-1111-111111111111"
            role_definition_id_or_name       = "/subscriptions/00000000-0000-0000-0000-000000000000/providers/Microsoft.Authorization/roleDefinitions/acdd72a7-3385-48ef-bd42-f606fba81ae7"
            principal_id                     = "22222222-2222-2222-2222-222222222222"
            description                      = "Endpoint reader"
            skip_service_principal_aad_check = true
            principal_type                   = "ServicePrincipal"
          }
        }
        ip_configurations = {
          primary = {
            name               = "ipconfig"
            private_ip_address = "10.0.0.4"
            member_name        = "custom-member"
          }
        }
      }
    }
  }

  assert {
    condition     = azapi_resource.private_endpoints["primary"].name == "endpoint" && azapi_resource.private_endpoints["primary"].parent_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/endpoints" && azapi_resource.private_endpoints["primary"].location == "westus2" && azapi_resource.private_endpoints["primary"].body.properties.customNetworkInterfaceName == "endpoint-nic" && one(azapi_resource.private_endpoints["primary"].body.properties.privateLinkServiceConnections).name == "connection"
    error_message = "Consumer endpoint names, resource group and location must be honored."
  }

  assert {
    condition     = one(azapi_resource.private_endpoints["primary"].body.properties.ipConfigurations).properties.memberName == "custom-member" && one(azapi_resource.private_endpoints["primary"].body.properties.ipConfigurations).properties.privateIPAddress == "10.0.0.4" && azapi_resource.private_dns_zone_groups["primary"].name == "zones"
    error_message = "Managed DNS and custom IP configuration settings must be honored."
  }

  assert {
    condition     = azapi_resource.private_endpoint_role_assignments["primary-reader"].name == "11111111-1111-1111-1111-111111111111" && azapi_resource.private_endpoint_role_assignments["primary-reader"].body.properties.description == "Endpoint reader" && azapi_resource.private_endpoint_role_assignments["primary-reader"].parent_id == azapi_resource.private_endpoints["primary"].id
    error_message = "Endpoint role names, descriptions and scope must be honored."
  }

  assert {
    condition     = azapi_resource.private_endpoint_locks["primary"].body.properties.level == "ReadOnly" && azapi_resource.private_endpoint_locks["primary"].name == "endpoint-lock" && azapi_resource.private_endpoint_locks["primary"].body.properties.notes == "Endpoint notes" && azapi_resource.private_endpoint_locks["primary"].parent_id == azapi_resource.private_endpoints["primary"].id
    error_message = "Explicit endpoint locks must override inheritance and retain their notes."
  }

  assert {
    condition     = one(azapi_resource.private_endpoints["primary"].body.properties.applicationSecurityGroups).id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/network/providers/Microsoft.Network/applicationSecurityGroups/endpoints" && output.resource_private_endpoints["primary"].id == azapi_resource.private_endpoints["primary"].id
    error_message = "Associations and outputs must reference the managed endpoint."
  }
}

run "unmanaged_dns_honors_settings_without_a_parent_lock" {
  command = apply
  # The mock provider does not replace a role assignment whose name changed, so this run starts afresh.
  state_key = "unmanaged"

  variables {
    private_endpoints_manage_dns_zone_group = false
    private_endpoints = {
      primary = {
        subnet_resource_id            = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/network/providers/Microsoft.Network/virtualNetworks/vnet/subnets/endpoints"
        subresource_name              = "staticSites"
        private_dns_zone_resource_ids = ["/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/network/providers/Microsoft.Network/privateDnsZones/privatelink.azurestaticapps.net"]
        application_security_group_associations = {
          primary = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/network/providers/Microsoft.Network/applicationSecurityGroups/endpoints"
        }
        lock = {
          kind  = "CanNotDelete"
          notes = "Unmanaged endpoint notes"
        }
        role_assignments = {
          reader = {
            name                       = "33333333-3333-3333-3333-333333333333"
            role_definition_id_or_name = "/subscriptions/00000000-0000-0000-0000-000000000000/providers/Microsoft.Authorization/roleDefinitions/acdd72a7-3385-48ef-bd42-f606fba81ae7"
            principal_id               = "22222222-2222-2222-2222-222222222222"
            description                = "Unmanaged endpoint reader"
          }
        }
        ip_configurations = {
          primary = {
            name               = "ipconfig"
            private_ip_address = "10.0.0.5"
            member_name        = "custom-member"
          }
        }
      }
    }
  }

  assert {
    condition     = length(azapi_resource.private_endpoints) == 0 && length(azapi_resource.private_endpoints_unmanaged_dns_zone_groups) == 1 && length(azapi_resource.private_dns_zone_groups) == 0
    error_message = "Unmanaged DNS must use only the existing unmanaged endpoint address and not own a DNS group."
  }

  assert {
    condition     = azapi_resource.private_endpoint_locks["primary"].name == "lock-pe-site" && azapi_resource.private_endpoint_locks["primary"].body.properties.level == "CanNotDelete" && azapi_resource.private_endpoint_locks["primary"].body.properties.notes == "Unmanaged endpoint notes"
    error_message = "An explicit lock with no parent or name must work with a stable default name."
  }

  assert {
    condition     = azapi_resource.private_endpoint_role_assignments["primary-reader"].name == "33333333-3333-3333-3333-333333333333" && azapi_resource.private_endpoint_role_assignments["primary-reader"].body.properties.description == "Unmanaged endpoint reader" && one(azapi_resource.private_endpoints_unmanaged_dns_zone_groups["primary"].body.properties.ipConfigurations).properties.memberName == "custom-member"
    error_message = "Unmanaged endpoints must honor role and member settings."
  }

  assert {
    condition     = azapi_resource.private_endpoint_locks["primary"].parent_id == azapi_resource.private_endpoints_unmanaged_dns_zone_groups["primary"].id && azapi_resource.private_endpoint_role_assignments["primary-reader"].parent_id == azapi_resource.private_endpoints_unmanaged_dns_zone_groups["primary"].id && one(azapi_resource.private_endpoints_unmanaged_dns_zone_groups["primary"].body.properties.applicationSecurityGroups).id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/network/providers/Microsoft.Network/applicationSecurityGroups/endpoints" && output.resource_private_endpoints["primary"].id == azapi_resource.private_endpoints_unmanaged_dns_zone_groups["primary"].id
    error_message = "Unmanaged locks, roles, associations and output must all reference the same endpoint."
  }
}

run "parent_lock_inheritance_preserves_names" {
  command = apply

  variables {
    lock = {
      kind = "CanNotDelete"
    }
    private_endpoints = {
      primary = {
        name               = "endpoint"
        subnet_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/network/providers/Microsoft.Network/virtualNetworks/vnet/subnets/endpoints"
      }
    }
  }

  assert {
    condition     = azapi_resource.lock[0].name == "lock-site" && azapi_resource.private_endpoint_locks["primary"].name == "lock-endpoint" && azapi_resource.private_endpoint_locks["primary"].body.properties.level == "CanNotDelete"
    error_message = "Inherited parent lock kind and default lock names must remain unchanged."
  }
}

run "lock_inheritance_can_be_disabled" {
  command = apply

  variables {
    all_child_resources_inherit_lock = false
    private_endpoints_inherit_lock   = false
    lock = {
      kind = "CanNotDelete"
    }
    private_endpoints = {
      primary = {
        subnet_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/network/providers/Microsoft.Network/virtualNetworks/vnet/subnets/endpoints"
      }
    }
  }

  assert {
    condition     = length(azapi_resource.lock) == 1 && length(azapi_resource.private_endpoint_locks) == 0
    error_message = "Disabling both inheritance flags must leave the endpoint unlocked."
  }
}

run "invalid_subnet_is_rejected" {
  command = plan

  variables {
    private_endpoints = {
      primary = {
        subnet_resource_id = "invalid"
      }
    }
  }

  expect_failures = [var.private_endpoints]
}
