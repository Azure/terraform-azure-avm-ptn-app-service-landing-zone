package Azure_Proactive_Resiliency_Library_v2

import rego.v1

# APRL policy bug: rule checks min_capacity (snake_case) while azapi body uses minCapacity (camelCase).
# Tracked upstream: https://github.com/Azure/policy-library-avm/pull/58
exception contains rules if {
  rules := ["application_gateway_ensure_autoscale_feature_has_been_enabled"]
}
