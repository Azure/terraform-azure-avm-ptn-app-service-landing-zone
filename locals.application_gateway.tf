locals {
  # Auto-generate Application Gateway configuration from web apps if not explicitly provided
  application_gateway_backend_address_pools = var.application_gateway_backend_address_pools != null ? var.application_gateway_backend_address_pools : {
    for key, app in var.web_apps : key => {
      name         = module.naming.resource_names.application_gateway_backend_pool[key]
      fqdns        = [replace(replace(module.web_app[key].resource_uri, "https://", ""), "/", "")]
      ip_addresses = null
    }
  }
  application_gateway_backend_http_settings = var.application_gateway_backend_http_settings != null ? var.application_gateway_backend_http_settings : {
    for key, app in var.web_apps : key => {
      name                                = module.naming.resource_names.application_gateway_http_setting[key]
      port                                = 443
      protocol                            = "Https"
      pick_host_name_from_backend_address = true
      probe_name                          = module.naming.resource_names.application_gateway_probe[key]
      request_timeout                     = 120
    }
  }
  application_gateway_frontend_ports = var.application_gateway_frontend_ports != null ? var.application_gateway_frontend_ports : {
    http = {
      name = "port-80"
      port = 80
    }
    https = {
      name = "port-443"
      port = 443
    }
  }
  application_gateway_http_listeners = var.application_gateway_http_listeners != null ? var.application_gateway_http_listeners : {
    for key, app in var.web_apps : key => merge({
      name               = module.naming.resource_names.application_gateway_listener[key]
      frontend_port_name = var.application_gateway_ssl_certificates != null ? "port-443" : "port-80"
      host_name          = null
      }, var.application_gateway_ssl_certificates != null ? {
      ssl_certificate_name = values(var.application_gateway_ssl_certificates)[0].name
    } : {})
  }
  application_gateway_probe_configurations = var.application_gateway_probe_configurations != null ? var.application_gateway_probe_configurations : {
    for key, app in var.web_apps : key => {
      name                                      = module.naming.resource_names.application_gateway_probe[key]
      host                                      = null
      interval                                  = 30
      timeout                                   = 30
      unhealthy_threshold                       = 3
      protocol                                  = "Https"
      port                                      = null
      path                                      = "/"
      pick_host_name_from_backend_http_settings = true
      minimum_servers                           = null
      match = {
        body        = null
        status_code = ["200-399"]
      }
    }
  }
  application_gateway_request_routing_rules = var.application_gateway_request_routing_rules != null ? var.application_gateway_request_routing_rules : {
    for idx_key in keys(var.web_apps) : idx_key => {
      name                       = module.naming.resource_names.application_gateway_routing_rule[idx_key]
      rule_type                  = "Basic"
      http_listener_name         = module.naming.resource_names.application_gateway_listener[idx_key]
      backend_address_pool_name  = module.naming.resource_names.application_gateway_backend_pool[idx_key]
      backend_http_settings_name = module.naming.resource_names.application_gateway_http_setting[idx_key]
      priority                   = 100 + index(keys(var.web_apps), idx_key)
    }
  }
  # Application Gateway subnet
  application_gateway_subnet_id = var.application_gateway_subnet_resource_id != null ? var.application_gateway_subnet_resource_id : (
    var.virtual_network_enabled && var.virtual_network_resource_id == null && var.application_gateway_enabled ? (
      module.virtual_network[0].subnets["application_gateway"].resource_id
    ) : null
  )
}

# Application Gateway TLS configuration.
# SSL certificates and managed identities for Key Vault access must be created
# outside the module and passed in via variables. See the application_gateway
# example for a complete working pattern with a self-signed certificate.

locals {
  application_gateway_effective_managed_identities = var.application_gateway_managed_identities
  application_gateway_effective_ssl_certificates   = var.application_gateway_ssl_certificates

  application_gateway_default_frontend_ip_configuration_name = "frontend-public"
  application_gateway_public_ip_key                          = "default"

  application_gateway_backend_address_pools_v060 = local.application_gateway_backend_address_pools == null ? null : [
    for pool in values(local.application_gateway_backend_address_pools) : {
      name = pool.name
      backend_addresses = concat(
        [for fqdn in try(coalesce(tolist(pool.fqdns), []), []) : { fqdn = fqdn }],
        [for ip in try(coalesce(tolist(pool.ip_addresses), []), []) : { ip_address = ip }]
      )
    }
  ]

  application_gateway_backend_http_settings_collection_v060 = local.application_gateway_backend_http_settings == null ? null : [
    for setting in values(local.application_gateway_backend_http_settings) : {
      affinity_cookie_name = try(setting.affinity_cookie_name, null)
      authentication_certificates = try(setting.authentication_certificate, null) == null ? null : [
        for cert in setting.authentication_certificate : {
          authentication_certificate_key = cert.name
        }
      ]
      connection_draining = try(setting.connection_draining, null) == null ? null : {
        drain_timeout_in_sec = setting.connection_draining.drain_timeout_sec
        enabled              = setting.connection_draining.enable_connection_draining
      }
      cookie_based_affinity               = try(setting.cookie_based_affinity, "Disabled")
      dedicated_backend_connection        = try(setting.dedicated_backend_connection_enabled, false)
      host_name                           = try(setting.host_name, null)
      name                                = setting.name
      path                                = try(setting.path, null)
      pick_host_name_from_backend_address = try(setting.pick_host_name_from_backend_address, null)
      port                                = setting.port
      probe = try(setting.probe_name, null) == null ? null : {
        probe_key = setting.probe_name
      }
      protocol        = setting.protocol
      request_timeout = try(setting.request_timeout, null)
      trusted_root_certificates = try(setting.trusted_root_certificate_names, null) == null ? null : [
        for cert_name in setting.trusted_root_certificate_names : {
          trusted_root_certificate_key = cert_name
        }
      ]
    }
  ]

  application_gateway_frontend_ports_v060 = local.application_gateway_frontend_ports == null ? null : [
    for port in values(local.application_gateway_frontend_ports) : {
      name = port.name
      port = port.port
    }
  ]

  application_gateway_gateway_ip_configurations_v060 = [
    {
      name = "appGatewayIpConfig"
      subnet = {
        id = local.application_gateway_subnet_id
      }
    }
  ]

  application_gateway_http_listeners_v060 = local.application_gateway_http_listeners == null ? null : [
    for listener in values(local.application_gateway_http_listeners) : {
      custom_error_configurations = try(listener.custom_error_configuration, null)
      firewall_policy = try(listener.firewall_policy_id, null) == null ? null : {
        id = listener.firewall_policy_id
      }
      frontend_ip_configuration = {
        frontend_ip_configuration_key = coalesce(
          try(listener.frontend_ip_configuration_name, null),
          local.application_gateway_default_frontend_ip_configuration_name
        )
      }
      frontend_port = {
        frontend_port_key = listener.frontend_port_name
      }
      host_name                      = try(listener.host_name, null)
      host_names                     = try(listener.host_names, null)
      name                           = listener.name
      protocol                       = try(listener.ssl_certificate_name, null) == null ? "Http" : "Https"
      require_server_name_indication = try(listener.require_sni, null)
      ssl_certificate = try(listener.ssl_certificate_name, null) == null ? null : {
        ssl_certificate_key = listener.ssl_certificate_name
      }
      ssl_profile = try(listener.ssl_profile_name, null) == null ? null : {
        ssl_profile_key = listener.ssl_profile_name
      }
    }
  ]

  application_gateway_probes_v060 = local.application_gateway_probe_configurations == null ? null : [
    for probe in values(local.application_gateway_probe_configurations) : {
      host                                      = try(probe.host, null)
      interval                                  = probe.interval
      min_servers                               = try(probe.minimum_servers, null)
      name                                      = probe.name
      path                                      = probe.path
      pick_host_name_from_backend_http_settings = try(probe.pick_host_name_from_backend_http_settings, null)
      port                                      = try(probe.port, null)
      protocol                                  = probe.protocol
      timeout                                   = probe.timeout
      unhealthy_threshold                       = probe.unhealthy_threshold
      match = try(probe.match, null) == null ? null : {
        body         = try(probe.match.body, null)
        status_codes = try(probe.match.status_code, null)
      }
    }
  ]

  application_gateway_request_routing_rules_v060 = local.application_gateway_request_routing_rules == null ? null : [
    for rule in values(local.application_gateway_request_routing_rules) : {
      backend_address_pool = {
        backend_address_pool_key = rule.backend_address_pool_name
      }
      backend_http_settings = {
        backend_http_settings_key = rule.backend_http_settings_name
      }
      http_listener = {
        http_listener_key = rule.http_listener_name
      }
      name     = rule.name
      priority = rule.priority
      redirect_configuration = try(rule.redirect_configuration_name, null) == null ? null : {
        redirect_configuration_key = rule.redirect_configuration_name
      }
      rewrite_rule_set = try(rule.rewrite_rule_set_name, null) == null ? null : {
        rewrite_rule_set_key = rule.rewrite_rule_set_name
      }
      rule_type = rule.rule_type
      url_path_map = try(rule.url_path_map_name, null) == null ? null : {
        url_path_map_key = rule.url_path_map_name
      }
    }
  ]

  application_gateway_effective_ssl_certificates_v060 = local.application_gateway_effective_ssl_certificates == null ? null : [
    for cert in values(local.application_gateway_effective_ssl_certificates) : {
      data                = try(cert.data, null)
      key_vault_secret_id = try(cert.key_vault_secret_id, null)
      name                = cert.name
      password            = try(cert.password, null)
    }
  ]

  application_gateway_trusted_root_certificates_v060 = var.application_gateway_trusted_root_certificates == null ? null : [
    for cert in values(var.application_gateway_trusted_root_certificates) : {
      data                = try(cert.data, null)
      key_vault_secret_id = try(cert.key_vault_secret_id, null)
      name                = cert.name
    }
  ]

  application_gateway_public_ip_addresses_v060 = {
    (local.application_gateway_public_ip_key) = {
      name              = coalesce(var.application_gateway_public_ip_name, module.naming.resource_names.application_gateway_public_ip)
      domain_name_label = coalesce(var.application_gateway_public_ip_domain_name_label, module.naming.resource_names.application_gateway_public_ip_domain_name_label)
      zones             = tolist(var.application_gateway_zones)
    }
  }

  application_gateway_frontend_ip_configurations_v060 = [
    {
      name                  = local.application_gateway_default_frontend_ip_configuration_name
      public_ip_address_key = local.application_gateway_public_ip_key
    }
  ]

  application_gateway_redirect_configurations_v060 = var.application_gateway_redirect_configurations == null ? null : [
    for redirect in values(var.application_gateway_redirect_configurations) : {
      include_path         = try(redirect.include_path, null)
      include_query_string = try(redirect.include_query_string, null)
      name                 = redirect.name
      redirect_type        = redirect.redirect_type
      target_listener = try(redirect.target_listener_name, null) == null ? null : {
        http_listener_key = redirect.target_listener_name
      }
      target_url = try(redirect.target_url, null)
    }
  ]

  application_gateway_rewrite_rule_sets_v060 = var.application_gateway_rewrite_rule_sets == null ? null : [
    for set in values(var.application_gateway_rewrite_rule_sets) : {
      name = set.name
      rewrite_rules = try(set.rewrite_rules, null) == null ? null : [
        for rule in values(set.rewrite_rules) : {
          name          = rule.name
          rule_sequence = rule.rule_sequence
          conditions = try(rule.conditions, null) == null ? null : [
            for condition in values(rule.conditions) : {
              ignore_case = try(condition.ignore_case, null)
              negate      = try(condition.negate, null)
              pattern     = condition.pattern
              variable    = condition.variable
            }
          ]
          action_set = {
            request_header_configurations = try(rule.request_header_configurations, null) == null ? null : [
              for header in values(rule.request_header_configurations) : {
                header_name  = header.header_name
                header_value = header.header_value
              }
            ]
            response_header_configurations = try(rule.response_header_configurations, null) == null ? null : [
              for header in values(rule.response_header_configurations) : {
                header_name  = header.header_name
                header_value = header.header_value
              }
            ]
            url_configuration = try(rule.url, null) == null ? null : {
              modified_path         = try(rule.url.path, null)
              modified_query_string = try(rule.url.query_string, null)
              reroute               = try(rule.url.reroute, null)
            }
          }
        }
      ]
    }
  ]

  application_gateway_url_path_maps_v060 = var.application_gateway_url_path_maps == null ? null : [
    for path_map in values(var.application_gateway_url_path_maps) : {
      name = path_map.name
      default_backend_address_pool = try(path_map.default_backend_address_pool_name, null) == null ? null : {
        backend_address_pool_key = path_map.default_backend_address_pool_name
      }
      default_backend_http_settings = try(path_map.default_backend_http_settings_name, null) == null ? null : {
        backend_http_settings_key = path_map.default_backend_http_settings_name
      }
      default_redirect_configuration = try(path_map.default_redirect_configuration_name, null) == null ? null : {
        redirect_configuration_key = path_map.default_redirect_configuration_name
      }
      default_rewrite_rule_set = try(path_map.default_rewrite_rule_set_name, null) == null ? null : {
        rewrite_rule_set_key = path_map.default_rewrite_rule_set_name
      }
      path_rules = [
        for path_rule in values(path_map.path_rules) : {
          name  = path_rule.name
          paths = path_rule.paths
          backend_address_pool = try(path_rule.backend_address_pool_name, null) == null ? null : {
            backend_address_pool_key = path_rule.backend_address_pool_name
          }
          backend_http_settings = try(path_rule.backend_http_settings_name, null) == null ? null : {
            backend_http_settings_key = path_rule.backend_http_settings_name
          }
          firewall_policy = try(path_rule.firewall_policy_id, null) == null ? null : {
            id = path_rule.firewall_policy_id
          }
          redirect_configuration = try(path_rule.redirect_configuration_name, null) == null ? null : {
            redirect_configuration_key = path_rule.redirect_configuration_name
          }
          rewrite_rule_set = try(path_rule.rewrite_rule_set_name, null) == null ? null : {
            rewrite_rule_set_key = path_rule.rewrite_rule_set_name
          }
        }
      ]
    }
  ]

  application_gateway_waf_configuration_v060 = var.application_gateway_waf_configuration == null ? null : {
    disabled_rule_groups        = try(var.application_gateway_waf_configuration.disabled_rule_group, null)
    enabled                     = var.application_gateway_waf_configuration.enabled
    exclusions                  = try(var.application_gateway_waf_configuration.exclusion, null)
    file_upload_limit_in_mb     = try(var.application_gateway_waf_configuration.file_upload_limit_mb, null)
    firewall_mode               = var.application_gateway_waf_configuration.firewall_mode
    max_request_body_size_in_kb = try(var.application_gateway_waf_configuration.max_request_body_size_kb, null)
    request_body_check          = try(var.application_gateway_waf_configuration.request_body_check, null)
    rule_set_type               = try(var.application_gateway_waf_configuration.rule_set_type, null)
    rule_set_version            = var.application_gateway_waf_configuration.rule_set_version
  }

  application_gateway_sku_v060 = var.application_gateway_autoscale_configuration == null ? var.application_gateway_sku : {
    name = var.application_gateway_sku.name
    tier = var.application_gateway_sku.tier
  }
}
