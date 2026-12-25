output "api_key" {
  description = "The API key (deployment token) of this static web app. Null when `api_key_output_enabled` is false."
  sensitive   = true
  value       = one(data.azapi_resource_action.secrets[*].sensitive_output.api_key)
}

output "domains" {
  description = "The domains of this static web app."
  value       = local.domain_hostnames_urls
}

output "name" {
  description = "The name of the static web app."
  value       = azapi_resource.this.name
}

output "resource" {
  description = <<DESCRIPTION
The static web app, with the attribute names the AzureRM provider used:

- `api_key` - The API key (deployment token). Null when `api_key_output_enabled` is false.
- `default_host_name` - The default hostname.
- `id` - The resource ID.
- `identity` - A list with the managed identity, as an object with `type`, `identity_ids`, `principal_id` and `tenant_id`. Empty when no identity is configured.
- `location` - The Azure region.
- `name` - The name.
- `tags` - The tags.
DESCRIPTION
  sensitive   = true
  value = {
    api_key           = one(data.azapi_resource_action.secrets[*].sensitive_output.api_key)
    default_host_name = azapi_resource.this.output.properties.defaultHostname
    id                = azapi_resource.this.id
    identity          = azapi_resource.this.identity
    location          = azapi_resource.this.location
    name              = azapi_resource.this.name
    tags              = azapi_resource.this.tags
  }
}

output "resource_id" {
  description = "The ID of the static web app."
  sensitive   = true
  value       = azapi_resource.this.id
}

output "resource_private_endpoints" {
  description = <<DESCRIPTION
A map of private endpoints. The map key is the key of the `var.private_endpoints` map entry. The
attributes below keep the names and shapes the AzureRM provider used, so references such as
`private_service_connection[0].private_ip_address` continue to work:

- `id` - The resource ID of the private endpoint.
- `name` - The name of the private endpoint.
- `location` - The Azure location of the private endpoint.
- `subnet_id` - The resource ID of the subnet the private endpoint is in.
- `tags` - The tags of the private endpoint.
- `custom_dns_configs` - A list of objects with `fqdn` and `ip_addresses`. Azure reports these only
  for a private endpoint that is not linked to a private DNS zone.
- `network_interface` - A list with the private endpoint's network interface, as an object with `id`
  and `name`.
- `private_dns_zone_group` - A list with the private DNS zone group this module manages, as an object
  with `id`, `name` and `private_dns_zone_ids`. Empty when the module does not manage it.
- `private_service_connection` - A list with the private service connection, as an object with
  `name`, `is_manual_connection`, `private_connection_resource_id`, `subresource_names` and
  `private_ip_address`.
DESCRIPTION
  value = {
    for key, endpoint in local.private_endpoint_resources : key => {
      custom_dns_configs = [
        for config in try(endpoint.output.properties.customDnsConfigs, []) : {
          fqdn         = config.fqdn
          ip_addresses = config.ipAddresses
        }
      ]
      id       = endpoint.id
      location = endpoint.location
      name     = endpoint.name
      network_interface = [
        for nic in try(endpoint.output.properties.networkInterfaces, []) : {
          id   = nic.id
          name = provider::azapi::parse_resource_id("Microsoft.Network/networkInterfaces", nic.id).name
        }
      ]
      private_dns_zone_group = [
        for group in try([azapi_resource.private_dns_zone_groups[key]], []) : {
          id                   = group.id
          name                 = group.name
          private_dns_zone_ids = tolist(var.private_endpoints[key].private_dns_zone_resource_ids)
        }
      ]
      private_service_connection = [
        {
          is_manual_connection           = false
          name                           = local.private_endpoints[key].body.properties.privateLinkServiceConnections[0].name
          private_connection_resource_id = azapi_resource.this.id
          private_ip_address             = data.azapi_resource.private_endpoint_network_interfaces[key].output.private_ip_address
          subresource_names              = local.private_endpoints[key].body.properties.privateLinkServiceConnections[0].properties.groupIds
        }
      ]
      subnet_id = var.private_endpoints[key].subnet_resource_id
      tags      = endpoint.tags
    }
  }
}

output "resource_uri" {
  description = "The default hostname of the static web app."
  value       = azapi_resource.this.output.properties.defaultHostname
}
