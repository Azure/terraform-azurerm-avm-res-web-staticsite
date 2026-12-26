locals {
  # The resource group of each custom domain's DNS zone, in the static web app's subscription.
  dns_zone_resource_group_ids = {
    for key, domain in var.custom_domains : key => domain.resource_group_name == null ? var.parent_id : "/subscriptions/${local.subscription_id}/resourceGroups/${domain.resource_group_name}"
  }
  domain_hostnames_urls = concat(
    ["https://${azapi_resource.this.output.properties.defaultHostname}"],
    [for domain in azapi_resource.custom_domains : "https://${domain.name}"],
  )
  managed_identities = {
    system_assigned_user_assigned = (var.managed_identities.system_assigned || length(var.managed_identities.user_assigned_resource_ids) > 0) ? {
      this = {
        type                       = var.managed_identities.system_assigned && length(var.managed_identities.user_assigned_resource_ids) > 0 ? "SystemAssigned, UserAssigned" : length(var.managed_identities.user_assigned_resource_ids) > 0 ? "UserAssigned" : "SystemAssigned"
        user_assigned_resource_ids = var.managed_identities.user_assigned_resource_ids
      }
    } : {}
  }
  pe_role_assignments = { for ra in flatten([
    for pe_k, pe_v in var.private_endpoints : [
      for rk, rv in pe_v.role_assignments : {
        private_endpoint_key = pe_k
        ra_key               = rk
        role_assignment      = rv
      }
    ]
  ]) : "${ra.private_endpoint_key}-${ra.ra_key}" => ra }
  # Every role assignment, on the static web app (`site/<key>`) and on its private endpoints (`pe/<key>`).
  role_assignments = {
    for key, assignment in merge(
      { for key, assignment in var.role_assignments : "site/${key}" => assignment },
      { for key, assignment in local.pe_role_assignments : "pe/${key}" => assignment.role_assignment },
      ) : key => merge(assignment, {
        # The AzureRM provider sent this principal type when the flag was set, which skips the Entra ID
        # existence check that fails for newly created service principals.
        principal_type = assignment.principal_type == null && assignment.skip_service_principal_aad_check ? "ServicePrincipal" : assignment.principal_type
    })
  }
  static_sites_ignore_body_changes = distinct(concat(
    var.repository_url == null ? ["properties.branch", "properties.repositoryUrl"] : [],
    ["properties.enterpriseGradeCdnStatus", "properties.provider"],
    var.ignore_body_changes.web_static_sites,
  ))
  subscription_id = provider::azapi::parse_resource_id("Microsoft.Resources/resourceGroups", var.parent_id).subscription_id
}

locals {
  private_endpoint_locks = {
    for key, endpoint in var.private_endpoints : key => {
      kind  = endpoint.lock != null ? endpoint.lock.kind : var.lock.kind
      name  = coalesce(try(endpoint.lock.name, null), endpoint.name != null ? "lock-${endpoint.name}" : "lock-pe-${var.name}")
      notes = try(endpoint.lock.notes, null)
    }
    if endpoint.lock != null || ((var.all_child_resources_inherit_lock || var.private_endpoints_inherit_lock) && var.lock != null)
  }
  # Every private endpoint, whichever of the two resources in main.private_endpoints.tf manages it.
  private_endpoint_resources = merge(azapi_resource.private_endpoints, azapi_resource.private_endpoints_unmanaged_dns_zone_groups)
  # The configuration of each private endpoint. It reproduces what the AzureRM provider sent, so that
  # upgrading moves the existing private endpoints without changing them.
  private_endpoints = {
    for key, endpoint in var.private_endpoints : key => {
      body = {
        properties = merge(
          {
            # Empty lists are sent rather than omitted, so that removing the last application security
            # group or IP configuration removes it from Azure.
            applicationSecurityGroups = [
              for asg_resource_id in values(endpoint.application_security_group_associations) : { id = asg_resource_id }
            ]
            ipConfigurations = [
              for ip_configuration in values(endpoint.ip_configurations) : {
                name = ip_configuration.name
                properties = {
                  groupId          = coalesce(endpoint.subresource_name, "staticSites")
                  memberName       = coalesce(ip_configuration.member_name, "staticSites")
                  privateIPAddress = ip_configuration.private_ip_address
                }
              }
            ]
            privateLinkServiceConnections = [
              {
                name = coalesce(endpoint.private_service_connection_name, "pse-${var.name}")
                properties = {
                  groupIds             = [coalesce(endpoint.subresource_name, "staticSites")]
                  privateLinkServiceId = azapi_resource.this.id
                }
              }
            ]
            subnet = {
              id = endpoint.subnet_resource_id
            }
          },
          # Azure stores an unset custom network interface name as an empty string, so the property is
          # sent only when it is set. Sending null would report a difference on every plan.
          endpoint.network_interface_name == null ? {} : { customNetworkInterfaceName = endpoint.network_interface_name },
        )
      }
      location = coalesce(endpoint.location, var.location)
      name     = coalesce(endpoint.name, "pep-${var.name}")
      # `resource_group_name` is a resource group in the static web app's subscription, as it was with the
      # AzureRM provider.
      parent_id = endpoint.resource_group_name == null ? var.parent_id : "/subscriptions/${local.subscription_id}/resourceGroups/${endpoint.resource_group_name}"
    }
  }
}
