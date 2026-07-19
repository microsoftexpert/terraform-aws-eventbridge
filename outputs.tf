###############################################################################
# Primary outputs (id + arn) — the event bus keystone
###############################################################################

output "id" {
 description = "The event bus id (the bus name). Consumed by rules and downstream wiring."
 value = aws_cloudwatch_event_bus.this.id
}

output "arn" {
 description = <<EOT
The ARN of the event bus (cross-resource reference type:
arn:aws:events:<region>:<account>:event-bus/<name>). Consumed by cross-account
event policies, EventBridge Pipes, and IAM policies.
EOT
 value = aws_cloudwatch_event_bus.this.arn
}

output "name" {
 description = "The name of the event bus. Consumed by rule/target references."
 value = aws_cloudwatch_event_bus.this.name
}

###############################################################################
# Rules and targets
###############################################################################

output "rule_arns" {
 description = "Map of rule name => rule ARN. Consumed by alarms and cross-account grants."
 value = { for k, r in aws_cloudwatch_event_rule.this: k => r.arn }
}

output "rule_ids" {
 description = "Map of rule name => rule id (event-bus-qualified name)."
 value = { for k, r in aws_cloudwatch_event_rule.this: k => r.id }
}

output "target_ids" {
 description = "Map of \"<rule>::<target>\" => the resolved target_id on the rule."
 value = { for k, t in aws_cloudwatch_event_target.this: k => t.target_id }
}

###############################################################################
# Connections and API destinations
###############################################################################

output "connection_arns" {
 description = "Map of connection name => connection ARN. Consumed by API destinations."
 value = { for k, c in aws_cloudwatch_event_connection.this: k => c.arn }
}

output "connection_secret_arns" {
 description = <<EOT
Map of connection name => the Secrets Manager secret ARN EventBridge provisions to
store the connection's auth. Sensitive — handle as a credential reference.
EOT
 value = { for k, c in aws_cloudwatch_event_connection.this: k => c.secret_arn }
 sensitive = true
}

output "api_destination_arns" {
 description = "Map of API destination name => ARN. Consumed by rule targets."
 value = { for k, a in aws_cloudwatch_event_api_destination.this: k => a.arn }
}

###############################################################################
# Scheduler schedules and Pipes
###############################################################################

output "schedule_arns" {
 description = "Map of schedule name => Scheduler schedule ARN. Consumed by governance/audit."
 value = { for k, s in aws_scheduler_schedule.this: k => s.arn }
}

output "pipe_arns" {
 description = "Map of pipe name => pipe ARN. Consumed by governance/audit."
 value = { for k, p in aws_pipes_pipe.this: k => p.arn }
}

###############################################################################
# Tags
###############################################################################

output "tags_all" {
 description = "All tags on the event bus, including those inherited from provider default_tags (resource tags win on key conflict)."
 value = aws_cloudwatch_event_bus.this.tags_all
}
