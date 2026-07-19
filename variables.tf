###############################################################################
# Identity — the custom event bus (keystone)
###############################################################################

variable "name" {
 description = <<EOT
Name of the custom EventBridge event bus (the keystone resource). FORCE-NEW —
changing this destroys and recreates the bus and everything that references it by
name (rules, targets). Must be unique within the account/region and must NOT be
"default" (this module owns a *custom* bus; the account default bus is referenced
by name elsewhere). For a partner event bus, set name equal to event_source_name.
EOT
 type = string

 validation {
 condition = var.name != "default"
 error_message = "name must not be 'default'; this module manages a custom event bus, not the account default bus."
 }

 validation {
 condition = can(regex("^[A-Za-z0-9._/-]{1,256}$", var.name))
 error_message = "name must be 1-256 characters of letters, digits, and the characters. _ / -."
 }
}

###############################################################################
# Event bus — optional configuration
###############################################################################

variable "description" {
 description = "Human-readable description of the event bus."
 type = string
 default = null
}

variable "event_source_name" {
 description = <<EOT
The partner event source this bus is created from. FORCE-NEW. Leave null (default)
for an ordinary custom bus. When set, name must equal event_source_name (the AWS
requirement for partner buses).
EOT
 type = string
 default = null

 validation {
 condition = var.event_source_name == null || var.event_source_name == var.name
 error_message = "When event_source_name is set, it must equal name (partner event buses require name == event_source_name)."
 }
}

variable "kms_key_identifier" {
 description = <<EOT
Customer-managed KMS key (ARN or key id) used to encrypt events on the bus at
rest. Null (default) uses the AWS-owned EventBridge key. Wire a CMK from
tf_mod_aws_kms (arn output) for auditable, revocable encryption of PII-bearing
events (regulated-industry baseline). The key policy must allow the events.amazonaws.com
service principal kms:Decrypt / kms:GenerateDataKey*.
EOT
 type = string
 default = null
}

variable "dead_letter_config" {
 description = <<EOT
Optional bus-level dead-letter queue for events the bus itself cannot deliver to
any rule. Set to an object with the SQS queue arn; leave null (default) to disable.
Wire arn from an app-integration SQS module. The DLQ's access policy must allow
events.amazonaws.com sqs:SendMessage.

 dead_letter_config = { arn = "<sqs-queue-arn>" }
EOT
 type = object({
 arn = string
 })
 default = null
}

variable "log_config" {
 description = <<EOT
Optional bus-level log configuration controlling EventBridge's own event logs.
Leave null (default) to inherit the account/service defaults.

 - level: OFF | ERROR | INFO | TRACE (log verbosity).
 - include_detail: NONE | FULL (whether the event payload is logged — FULL may
 emit PII into logs, so default to NONE unless required).
EOT
 type = object({
 level = optional(string, "OFF")
 include_detail = optional(string, "NONE")
 })
 default = null

 validation {
 condition = var.log_config == null || contains(["OFF", "ERROR", "INFO", "TRACE"], coalesce(try(var.log_config.level, null), "OFF"))
 error_message = "log_config.level must be one of OFF, ERROR, INFO, TRACE."
 }

 validation {
 condition = var.log_config == null || contains(["NONE", "FULL"], coalesce(try(var.log_config.include_detail, null), "NONE"))
 error_message = "log_config.include_detail must be one of NONE, FULL."
 }
}

###############################################################################
# Rules and their targets
#
# rules is a map keyed by a stable rule name. Each rule carries its own map of
# targets (keyed by a stable target id). Targets are flattened in main.tf into a
# single for_each keyed by "<rule>::<target>".
###############################################################################

variable "rules" {
 description = <<EOT
Map of EventBridge rules on this bus, keyed by rule name (FORCE-NEW per rule).
Each rule must define exactly one of event_pattern (content-based routing) or
schedule_expression (rate/cron on the bus). Each rule owns a targets map.

 - description: rule description.
 - event_pattern: JSON event pattern string (jsonencode(...)). Mutually
 exclusive with schedule_expression.
 - schedule_expression: "rate(5 minutes)" or "cron(...)". Mutually exclusive
 with event_pattern. Prefer EventBridge Scheduler (schedules
 input) for new scheduling work.
 - state: ENABLED | DISABLED |
 ENABLED_WITH_ALL_CLOUDTRAIL_MANAGEMENT_EVENTS.
 Defaults to ENABLED.
 - role_arn: optional IAM role the rule uses for certain target types
 (e.g. cross-bus). PassRole required on the caller.
 - force_destroy: delete the rule even if it still has targets. Default
 false (safe — destroy fails loudly if targets remain).
 - tags: extra tags merged over module tags for the rule.
 - targets: map of targets (see below), keyed by target id.

Each target:
 - arn: ARN of the destination (SQS/SNS/Lambda/ECS/SFN/Kinesis/
 Firehose/log group/API destination, etc.). REQUIRED.
 - role_arn: IAM role EventBridge assumes to invoke the target.
 REQUIRED for targets that need a role (ECS, Step
 Functions, Kinesis, API destination, cross-account...).
 iam:PassRole on this role is required at apply.
 - target_id: the AWS target id. Defaults to the target map key.
 - input: static JSON passed verbatim to the target. Mutually
 exclusive with input_path and input_transformer.
 - input_path: JSONPath selecting part of the event as the input.
 - input_transformer: { input_paths = map(string), input_template = string }.
 - dead_letter_arn: SQS ARN for undeliverable invocations (encouraged).
 - retry_policy: { maximum_event_age_in_seconds, maximum_retry_attempts }.
 - run_command_targets: map keyed by SSM target key -> { values = list(string) }.
 - http_target: API Gateway / API destination path & query params.
 - sqs_target: { message_group_id } for FIFO queues.
 - kinesis_target: { partition_key_path }.
 - redshift_target: Redshift Data API invocation.
 - batch_target: AWS Batch job submission.
 - ecs_target: ECS RunTask parameters (see object schema).
EOT
 type = map(object({
 description = optional(string)
 event_pattern = optional(string)
 schedule_expression = optional(string)
 state = optional(string, "ENABLED")
 role_arn = optional(string)
 force_destroy = optional(bool, false)
 tags = optional(map(string), {})
 targets = optional(map(object({
 arn = string
 role_arn = optional(string)
 target_id = optional(string)
 input = optional(string)
 input_path = optional(string)
 input_transformer = optional(object({
 input_paths = optional(map(string))
 input_template = string
 }))
 dead_letter_arn = optional(string)
 retry_policy = optional(object({
 maximum_event_age_in_seconds = optional(number)
 maximum_retry_attempts = optional(number)
 }))
 run_command_targets = optional(map(object({
 values = list(string)
 })), {})
 http_target = optional(object({
 header_parameters = optional(map(string))
 query_string_parameters = optional(map(string))
 path_parameter_values = optional(list(string))
 }))
 sqs_target = optional(object({
 message_group_id = optional(string)
 }))
 kinesis_target = optional(object({
 partition_key_path = optional(string)
 }))
 redshift_target = optional(object({
 database = string
 db_user = optional(string)
 secrets_manager_arn = optional(string)
 sql = optional(string)
 statement_name = optional(string)
 with_event = optional(bool)
 }))
 batch_target = optional(object({
 job_definition = string
 job_name = string
 array_size = optional(number)
 job_attempts = optional(number)
 }))
 ecs_target = optional(object({
 task_definition_arn = string
 task_count = optional(number)
 launch_type = optional(string)
 platform_version = optional(string)
 group = optional(string)
 enable_ecs_managed_tags = optional(bool)
 enable_execute_command = optional(bool)
 propagate_tags = optional(string)
 tags = optional(map(string))
 network_configuration = optional(object({
 subnets = list(string)
 security_groups = optional(list(string))
 assign_public_ip = optional(bool)
 }))
 capacity_provider_strategy = optional(list(object({
 capacity_provider = string
 base = optional(number)
 weight = optional(number)
 })), [])
 ordered_placement_strategy = optional(list(object({
 type = string
 field = optional(string)
 })), [])
 placement_constraint = optional(list(object({
 type = string
 expression = optional(string)
 })), [])
 }))
 })), {})
 }))
 default = {}

 validation {
 condition = alltrue([
 for k, r in var.rules:
 (r.event_pattern != null) != (r.schedule_expression != null)
 ])
 error_message = "Each rule must set exactly one of event_pattern or schedule_expression."
 }

 validation {
 condition = alltrue([
 for k, r in var.rules:
 contains(["ENABLED", "DISABLED", "ENABLED_WITH_ALL_CLOUDTRAIL_MANAGEMENT_EVENTS"], r.state)
 ])
 error_message = "Each rule.state must be ENABLED, DISABLED, or ENABLED_WITH_ALL_CLOUDTRAIL_MANAGEMENT_EVENTS."
 }

 validation {
 condition = alltrue([
 for k, r in var.rules:
 r.event_pattern == null || can(jsondecode(r.event_pattern))
 ])
 error_message = "Each rule.event_pattern, when set, must be a valid JSON-encoded event pattern."
 }

 validation {
 condition = alltrue(flatten([
 for k, r in var.rules: [
 for tk, t in r.targets:
 length([for x in [t.input, t.input_path, try(t.input_transformer, null)]: x if x != null]) <= 1
 ]
 ]))
 error_message = "Each target may set at most one of input, input_path, or input_transformer."
 }

 validation {
 condition = alltrue([
 for k, r in var.rules: length(r.targets) <= 5
 ])
 error_message = "EventBridge allows at most 5 targets per rule; split additional targets across rules."
 }
}

###############################################################################
# Connections (for API destinations)
#
# Connections are NOT taggable in the AWS provider; module tags do not apply.
# Their auth payload is stored by EventBridge in a service-managed Secrets
# Manager secret. Supply secret values from sensitive sources, never literals.
###############################################################################

variable "connections" {
 description = <<EOT
Map of EventBridge connections keyed by connection name (FORCE-NEW per
connection). Each connection holds the auth used by API destinations. EventBridge
provisions and rotates a backing secret in Secrets Manager for each connection.

 - description: connection description.
 - authorization_type: API_KEY | BASIC | OAUTH_CLIENT_CREDENTIALS. Must match
 the auth_parameters block provided.
 - kms_key_identifier: optional CMK (ARN/id) encrypting the connection's secret.
 - auth_parameters: exactly one of api_key / basic / oauth, matching
 authorization_type, plus optional invocation_http_parameters
 merged into every request.

Auth shapes:
 api_key = { key = "x-api-key", value = "<secret>" }
 basic = { username = "<user>", password = "<secret>" }
 oauth = {
 authorization_endpoint = "https://.../token"
 http_method = "POST"
 client_parameters = { client_id = "...", client_secret = "<secret>" }
 oauth_http_parameters = { body/header/query_string lists of { key, value, is_value_secret } }
 }
EOT
 type = map(object({
 description = optional(string)
 authorization_type = string
 kms_key_identifier = optional(string)
 auth_parameters = object({
 api_key = optional(object({
 key = string
 value = string
 }))
 basic = optional(object({
 username = string
 password = string
 }))
 oauth = optional(object({
 authorization_endpoint = string
 http_method = string
 client_parameters = object({
 client_id = string
 client_secret = string
 })
 oauth_http_parameters = object({
 body = optional(list(object({
 key = string
 value = string
 is_value_secret = optional(bool, true)
 })), [])
 header = optional(list(object({
 key = string
 value = string
 is_value_secret = optional(bool, true)
 })), [])
 query_string = optional(list(object({
 key = string
 value = string
 is_value_secret = optional(bool, true)
 })), [])
 })
 }))
 invocation_http_parameters = optional(object({
 body = optional(list(object({
 key = string
 value = string
 is_value_secret = optional(bool, true)
 })), [])
 header = optional(list(object({
 key = string
 value = string
 is_value_secret = optional(bool, true)
 })), [])
 query_string = optional(list(object({
 key = string
 value = string
 is_value_secret = optional(bool, true)
 })), [])
 }))
 })
 }))
 default = {}

 # Not marked `sensitive` at the variable level: the map keys are used as
 # for_each instance keys (which sensitivity forbids). Supply secret values
 # (api_key.value, basic.password, oauth client_secret) from sensitive sources
 # — they are written to the connection's service-managed Secrets Manager secret,
 # whose ARN is surfaced via the sensitive connection_secret_arns output.

 validation {
 condition = alltrue([
 for k, c in var.connections:
 contains(["API_KEY", "BASIC", "OAUTH_CLIENT_CREDENTIALS"], c.authorization_type)
 ])
 error_message = "Each connection.authorization_type must be API_KEY, BASIC, or OAUTH_CLIENT_CREDENTIALS."
 }
}

###############################################################################
# API destinations (outbound HTTP)
#
# API destinations are NOT taggable. Each references a connection either by an
# intra-module connection key (connection_key) or by an external ARN
# (connection_arn).
###############################################################################

variable "api_destinations" {
 description = <<EOT
Map of outbound HTTP API destinations keyed by name (FORCE-NEW per destination).
Each destination invokes invocation_endpoint using a connection's auth.

 - connection_key: key into the connections map (this module).
 Mutually exclusive with connection_arn.
 - connection_arn: ARN of an externally-managed connection.
 Mutually exclusive with connection_key.
 - invocation_endpoint: the HTTPS endpoint to invoke.
 - http_method: POST | PUT | PATCH | GET | DELETE |...
 - invocation_rate_limit_per_second: per-second invocation cap (default AWS 300).
 - description: destination description.
EOT
 type = map(object({
 connection_key = optional(string)
 connection_arn = optional(string)
 invocation_endpoint = string
 http_method = string
 invocation_rate_limit_per_second = optional(number)
 description = optional(string)
 }))
 default = {}

 validation {
 condition = alltrue([
 for k, a in var.api_destinations:
 (a.connection_key != null) != (a.connection_arn != null)
 ])
 error_message = "Each api_destination must set exactly one of connection_key or connection_arn."
 }

 validation {
 condition = alltrue([
 for k, a in var.api_destinations:
 contains(["POST", "PUT", "PATCH", "GET", "DELETE", "HEAD", "OPTIONS"], a.http_method)
 ])
 error_message = "Each api_destination.http_method must be a valid HTTP verb."
 }
}

###############################################################################
# EventBridge Scheduler schedules
#
# Scheduler schedules are NOT taggable in the AWS provider. flexible_time_window
# and target are required by the service; both are modeled with secure defaults
# (window OFF; an explicit caller role on the target).
###############################################################################

variable "schedules" {
 description = <<EOT
Map of EventBridge Scheduler schedules keyed by schedule name (FORCE-NEW per
schedule). Each schedule fires schedule_expression at its target under an explicit
IAM role.

 - description: schedule description.
 - group_name: Scheduler group (default account "default").
 - schedule_expression: "rate(...)", "cron(...)", or "at(...)". REQUIRED.
 - schedule_expression_timezone: IANA TZ for cron/at expressions.
 - start_date / end_date: RFC3339 activation window bounds.
 - state: ENABLED | DISABLED. Defaults to ENABLED.
 - kms_key_arn: CMK encrypting the schedule's payload.
 - action_after_completion: NONE | DELETE (auto-delete one-shot schedules).
 - flexible_time_window: { mode = OFF|FLEXIBLE, maximum_window_in_minutes }.
 Defaults to OFF (fire at the exact time).
 - target: the invocation target (see schema). role_arn is
 REQUIRED; iam:PassRole is required at apply.
EOT
 type = map(object({
 description = optional(string)
 group_name = optional(string)
 schedule_expression = string
 schedule_expression_timezone = optional(string)
 start_date = optional(string)
 end_date = optional(string)
 state = optional(string, "ENABLED")
 kms_key_arn = optional(string)
 action_after_completion = optional(string)
 flexible_time_window = optional(object({
 mode = optional(string, "OFF")
 maximum_window_in_minutes = optional(number)
 }), { mode = "OFF" })
 target = object({
 arn = string
 role_arn = string
 input = optional(string)
 dead_letter_arn = optional(string)
 retry_policy = optional(object({
 maximum_event_age_in_seconds = optional(number)
 maximum_retry_attempts = optional(number)
 }))
 eventbridge_parameters = optional(object({
 detail_type = string
 source = string
 }))
 sqs_parameters = optional(object({
 message_group_id = optional(string)
 }))
 kinesis_parameters = optional(object({
 partition_key = string
 }))
 sagemaker_pipeline_parameters = optional(map(string))
 ecs_parameters = optional(object({
 task_definition_arn = string
 task_count = optional(number)
 launch_type = optional(string)
 platform_version = optional(string)
 group = optional(string)
 enable_ecs_managed_tags = optional(bool)
 enable_execute_command = optional(bool)
 propagate_tags = optional(string)
 reference_id = optional(string)
 tags = optional(map(string))
 network_configuration = optional(object({
 subnets = list(string)
 security_groups = optional(list(string))
 assign_public_ip = optional(bool)
 }))
 capacity_provider_strategy = optional(list(object({
 capacity_provider = string
 base = optional(number)
 weight = optional(number)
 })), [])
 placement_constraints = optional(list(object({
 type = string
 expression = optional(string)
 })), [])
 placement_strategy = optional(list(object({
 type = string
 field = optional(string)
 })), [])
 }))
 })
 }))
 default = {}

 validation {
 condition = alltrue([
 for k, s in var.schedules: contains(["ENABLED", "DISABLED"], s.state)
 ])
 error_message = "Each schedule.state must be ENABLED or DISABLED."
 }

 validation {
 condition = alltrue([
 for k, s in var.schedules:
 contains(["OFF", "FLEXIBLE"], coalesce(try(s.flexible_time_window.mode, null), "OFF"))
 ])
 error_message = "Each schedule.flexible_time_window.mode must be OFF or FLEXIBLE."
 }
}

###############################################################################
# EventBridge Pipes (source -> enrichment -> target)
###############################################################################

variable "pipes" {
 description = <<EOT
Map of EventBridge Pipes keyed by pipe name (FORCE-NEW per pipe). A pipe streams
from a single source ARN to a single target ARN, optionally through an enrichment
(Lambda/Step Functions/API destination/API Gateway), all under a caller role.

 - description: pipe description.
 - desired_state: RUNNING | STOPPED. Defaults to RUNNING.
 - role_arn: IAM role the pipe assumes (read source, invoke enrichment
 and target). REQUIRED; iam:PassRole is required at apply.
 - source: source ARN (SQS/Kinesis/DynamoDB stream/MSK/MQ/...). REQUIRED.
 - target: target ARN. REQUIRED.
 - enrichment: optional enrichment ARN.
 - kms_key_identifier: CMK encrypting pipe data at rest.
 - source_parameters: per-source-type batching/filter config (see schema).
 - enrichment_parameters: input_template + http_parameters for the enrichment.
 - target_parameters: per-target-type invocation config (see schema).
 - log_configuration: CloudWatch/Firehose/S3 log destination + level.
 - timeouts: create/update/delete operation timeouts.
 - tags: extra tags merged over module tags for the pipe.
EOT
 type = map(object({
 description = optional(string)
 desired_state = optional(string, "RUNNING")
 role_arn = string
 source = string
 target = string
 enrichment = optional(string)
 kms_key_identifier = optional(string)
 tags = optional(map(string), {})

 source_parameters = optional(object({
 filter_criteria = optional(object({
 filters = optional(list(string), [])
 }))
 sqs_queue_parameters = optional(object({
 batch_size = optional(number)
 maximum_batching_window_in_seconds = optional(number)
 }))
 dynamodb_stream_parameters = optional(object({
 starting_position = string
 batch_size = optional(number)
 maximum_batching_window_in_seconds = optional(number)
 maximum_record_age_in_seconds = optional(number)
 maximum_retry_attempts = optional(number)
 on_partial_batch_item_failure = optional(string)
 parallelization_factor = optional(number)
 dead_letter_arn = optional(string)
 }))
 kinesis_stream_parameters = optional(object({
 starting_position = string
 starting_position_timestamp = optional(string)
 batch_size = optional(number)
 maximum_batching_window_in_seconds = optional(number)
 maximum_record_age_in_seconds = optional(number)
 maximum_retry_attempts = optional(number)
 on_partial_batch_item_failure = optional(string)
 parallelization_factor = optional(number)
 dead_letter_arn = optional(string)
 }))
 managed_streaming_kafka_parameters = optional(object({
 topic_name = string
 consumer_group_id = optional(string)
 starting_position = optional(string)
 batch_size = optional(number)
 maximum_batching_window_in_seconds = optional(number)
 }))
 active_mq_broker_parameters = optional(object({
 queue_name = string
 basic_auth = string
 batch_size = optional(number)
 maximum_batching_window_in_seconds = optional(number)
 }))
 rabbit_mq_broker_parameters = optional(object({
 queue_name = string
 basic_auth = string
 virtual_host = optional(string)
 batch_size = optional(number)
 maximum_batching_window_in_seconds = optional(number)
 }))
 }))

 enrichment_parameters = optional(object({
 input_template = optional(string)
 http_parameters = optional(object({
 header_parameters = optional(map(string))
 query_string_parameters = optional(map(string))
 path_parameter_values = optional(list(string))
 }))
 }))

 target_parameters = optional(object({
 input_template = optional(string)
 lambda_function_parameters = optional(object({
 invocation_type = string
 }))
 step_function_state_machine_parameters = optional(object({
 invocation_type = string
 }))
 sqs_queue_parameters = optional(object({
 message_group_id = optional(string)
 message_deduplication_id = optional(string)
 }))
 kinesis_stream_parameters = optional(object({
 partition_key = string
 }))
 eventbridge_event_bus_parameters = optional(object({
 detail_type = optional(string)
 source = optional(string)
 endpoint_id = optional(string)
 resources = optional(list(string))
 time = optional(string)
 }))
 http_parameters = optional(object({
 header_parameters = optional(map(string))
 query_string_parameters = optional(map(string))
 path_parameter_values = optional(list(string))
 }))
 cloudwatch_logs_parameters = optional(object({
 log_stream_name = optional(string)
 timestamp = optional(string)
 }))
 sagemaker_pipeline_parameters = optional(map(string))
 }))

 log_configuration = optional(object({
 level = string
 include_execution_data = optional(list(string))
 cloudwatch_logs_log_destination = optional(object({
 log_group_arn = string
 }))
 firehose_log_destination = optional(object({
 delivery_stream_arn = string
 }))
 s3_log_destination = optional(object({
 bucket_name = string
 bucket_owner = string
 output_format = optional(string)
 prefix = optional(string)
 }))
 }))

 timeouts = optional(object({
 create = optional(string)
 update = optional(string)
 delete = optional(string)
 }))
 }))
 default = {}

 validation {
 condition = alltrue([
 for k, p in var.pipes: contains(["RUNNING", "STOPPED"], p.desired_state)
 ])
 error_message = "Each pipe.desired_state must be RUNNING or STOPPED."
 }
}

###############################################################################
# Universal tail
###############################################################################

variable "tags" {
 description = <<EOT
A map of tags to assign to all taggable resources created by this module. In the
AWS provider only the event bus, rules, and pipes are taggable; connections, API
destinations, targets, and Scheduler schedules are not, so module tags do not
apply to them. Per-item tags on rules/pipes merge over these module tags
(per-item wins). These merge with provider-level default_tags; resource tags win
on key conflict. The computed tags_all output reflects the merged set on the bus.
EOT
 type = map(string)
 default = {}
}
