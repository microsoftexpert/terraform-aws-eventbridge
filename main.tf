###############################################################################
# Locals — flatten targets and resolve API-destination connection ARNs
###############################################################################

locals {
 # Flatten every rule's targets into a single map keyed by "<rule>::<target>".
 # Each value carries back-references (_rule, _tid) so the target resource can
 # bind to its parent rule and derive a default target_id.
 targets = merge([
 for rk, r in var.rules: {
 for tk, t in r.targets:
 "${rk}::${tk}" => merge(t, { _rule = rk, _tid = tk })
 }
 ]...)

 # Resolve each API destination's connection ARN: an external connection_arn
 # wins; otherwise look up the intra-module connection by key.
 api_destination_connection_arns = {
 for k, a in var.api_destinations:
 k => a.connection_arn != null ? a.connection_arn: aws_cloudwatch_event_connection.this[a.connection_key].arn
 }
}

###############################################################################
# Event bus (keystone)
#
# Custom bus encrypted with an AWS-owned key by default; supply kms_key_identifier
# (a CMK) for auditable, revocable encryption of PII-bearing events. name is
# FORCE-NEW.
###############################################################################

resource "aws_cloudwatch_event_bus" "this" {
 name = var.name
 description = var.description
 event_source_name = var.event_source_name
 kms_key_identifier = var.kms_key_identifier

 dynamic "dead_letter_config" {
 for_each = var.dead_letter_config != null ? { this = var.dead_letter_config }: {}

 content {
 arn = dead_letter_config.value.arn
 }
 }

 dynamic "log_config" {
 for_each = var.log_config != null ? { this = var.log_config }: {}

 content {
 level = log_config.value.level
 include_detail = log_config.value.include_detail
 }
 }

 tags = var.tags
}

###############################################################################
# Rules
###############################################################################

resource "aws_cloudwatch_event_rule" "this" {
 for_each = var.rules

 name = each.key
 event_bus_name = aws_cloudwatch_event_bus.this.name
 description = each.value.description
 event_pattern = each.value.event_pattern
 schedule_expression = each.value.schedule_expression
 state = each.value.state
 role_arn = each.value.role_arn
 force_destroy = each.value.force_destroy

 tags = merge(var.tags, each.value.tags)
}

###############################################################################
# Targets
#
# Flattened across all rules; each target binds to its parent rule and the bus.
# target_id defaults to the target map key. Encourage a dead-letter queue and a
# retry policy on every target so failed invocations are not silently lost.
###############################################################################

resource "aws_cloudwatch_event_target" "this" {
 for_each = local.targets

 rule = aws_cloudwatch_event_rule.this[each.value._rule].name
 event_bus_name = aws_cloudwatch_event_bus.this.name
 target_id = coalesce(each.value.target_id, each.value._tid)
 arn = each.value.arn
 role_arn = each.value.role_arn
 input = each.value.input
 input_path = each.value.input_path

 dynamic "input_transformer" {
 for_each = each.value.input_transformer != null ? { this = each.value.input_transformer }: {}

 content {
 input_paths = try(input_transformer.value.input_paths, null)
 input_template = input_transformer.value.input_template
 }
 }

 dynamic "dead_letter_config" {
 for_each = each.value.dead_letter_arn != null ? { this = each.value.dead_letter_arn }: {}

 content {
 arn = dead_letter_config.value
 }
 }

 dynamic "retry_policy" {
 for_each = each.value.retry_policy != null ? { this = each.value.retry_policy }: {}

 content {
 maximum_event_age_in_seconds = try(retry_policy.value.maximum_event_age_in_seconds, null)
 maximum_retry_attempts = try(retry_policy.value.maximum_retry_attempts, null)
 }
 }

 dynamic "run_command_targets" {
 for_each = each.value.run_command_targets

 content {
 key = run_command_targets.key
 values = run_command_targets.value.values
 }
 }

 dynamic "http_target" {
 for_each = each.value.http_target != null ? { this = each.value.http_target }: {}

 content {
 header_parameters = try(http_target.value.header_parameters, null)
 query_string_parameters = try(http_target.value.query_string_parameters, null)
 path_parameter_values = try(http_target.value.path_parameter_values, null)
 }
 }

 dynamic "sqs_target" {
 for_each = each.value.sqs_target != null ? { this = each.value.sqs_target }: {}

 content {
 message_group_id = try(sqs_target.value.message_group_id, null)
 }
 }

 dynamic "kinesis_target" {
 for_each = each.value.kinesis_target != null ? { this = each.value.kinesis_target }: {}

 content {
 partition_key_path = try(kinesis_target.value.partition_key_path, null)
 }
 }

 dynamic "redshift_target" {
 for_each = each.value.redshift_target != null ? { this = each.value.redshift_target }: {}

 content {
 database = redshift_target.value.database
 db_user = try(redshift_target.value.db_user, null)
 secrets_manager_arn = try(redshift_target.value.secrets_manager_arn, null)
 sql = try(redshift_target.value.sql, null)
 statement_name = try(redshift_target.value.statement_name, null)
 with_event = try(redshift_target.value.with_event, null)
 }
 }

 dynamic "batch_target" {
 for_each = each.value.batch_target != null ? { this = each.value.batch_target }: {}

 content {
 job_definition = batch_target.value.job_definition
 job_name = batch_target.value.job_name
 array_size = try(batch_target.value.array_size, null)
 job_attempts = try(batch_target.value.job_attempts, null)
 }
 }

 dynamic "ecs_target" {
 for_each = each.value.ecs_target != null ? { this = each.value.ecs_target }: {}

 content {
 task_definition_arn = ecs_target.value.task_definition_arn
 task_count = try(ecs_target.value.task_count, null)
 launch_type = try(ecs_target.value.launch_type, null)
 platform_version = try(ecs_target.value.platform_version, null)
 group = try(ecs_target.value.group, null)
 enable_ecs_managed_tags = try(ecs_target.value.enable_ecs_managed_tags, null)
 enable_execute_command = try(ecs_target.value.enable_execute_command, null)
 propagate_tags = try(ecs_target.value.propagate_tags, null)
 tags = try(ecs_target.value.tags, null)

 dynamic "network_configuration" {
 for_each = try(ecs_target.value.network_configuration, null) != null ? { this = ecs_target.value.network_configuration }: {}

 content {
 subnets = network_configuration.value.subnets
 security_groups = try(network_configuration.value.security_groups, null)
 assign_public_ip = try(network_configuration.value.assign_public_ip, null)
 }
 }

 dynamic "capacity_provider_strategy" {
 for_each = { for idx, c in ecs_target.value.capacity_provider_strategy: idx => c }

 content {
 capacity_provider = capacity_provider_strategy.value.capacity_provider
 base = try(capacity_provider_strategy.value.base, null)
 weight = try(capacity_provider_strategy.value.weight, null)
 }
 }

 dynamic "ordered_placement_strategy" {
 for_each = { for idx, p in ecs_target.value.ordered_placement_strategy: idx => p }

 content {
 type = ordered_placement_strategy.value.type
 field = try(ordered_placement_strategy.value.field, null)
 }
 }

 dynamic "placement_constraint" {
 for_each = { for idx, p in ecs_target.value.placement_constraint: idx => p }

 content {
 type = placement_constraint.value.type
 expression = try(placement_constraint.value.expression, null)
 }
 }
 }
 }
}

###############################################################################
# Connections (auth for API destinations)
#
# Not taggable. Auth secrets are stored and rotated by EventBridge in Secrets
# Manager. Exactly one of api_key / basic / oauth is rendered, matching
# authorization_type.
###############################################################################

resource "aws_cloudwatch_event_connection" "this" {
 for_each = var.connections

 name = each.key
 description = each.value.description
 authorization_type = each.value.authorization_type
 kms_key_identifier = each.value.kms_key_identifier

 auth_parameters {
 dynamic "api_key" {
 for_each = try(each.value.auth_parameters.api_key, null) != null ? { this = each.value.auth_parameters.api_key }: {}

 content {
 key = api_key.value.key
 value = api_key.value.value
 }
 }

 dynamic "basic" {
 for_each = try(each.value.auth_parameters.basic, null) != null ? { this = each.value.auth_parameters.basic }: {}

 content {
 username = basic.value.username
 password = basic.value.password
 }
 }

 dynamic "oauth" {
 for_each = try(each.value.auth_parameters.oauth, null) != null ? { this = each.value.auth_parameters.oauth }: {}

 content {
 authorization_endpoint = oauth.value.authorization_endpoint
 http_method = oauth.value.http_method

 client_parameters {
 client_id = oauth.value.client_parameters.client_id
 client_secret = oauth.value.client_parameters.client_secret
 }

 oauth_http_parameters {
 dynamic "body" {
 for_each = { for idx, b in oauth.value.oauth_http_parameters.body: idx => b }
 content {
 key = body.value.key
 value = body.value.value
 is_value_secret = try(body.value.is_value_secret, true)
 }
 }
 dynamic "header" {
 for_each = { for idx, h in oauth.value.oauth_http_parameters.header: idx => h }
 content {
 key = header.value.key
 value = header.value.value
 is_value_secret = try(header.value.is_value_secret, true)
 }
 }
 dynamic "query_string" {
 for_each = { for idx, q in oauth.value.oauth_http_parameters.query_string: idx => q }
 content {
 key = query_string.value.key
 value = query_string.value.value
 is_value_secret = try(query_string.value.is_value_secret, true)
 }
 }
 }
 }
 }

 dynamic "invocation_http_parameters" {
 for_each = try(each.value.auth_parameters.invocation_http_parameters, null) != null ? { this = each.value.auth_parameters.invocation_http_parameters }: {}

 content {
 dynamic "body" {
 for_each = { for idx, b in invocation_http_parameters.value.body: idx => b }
 content {
 key = body.value.key
 value = body.value.value
 is_value_secret = try(body.value.is_value_secret, true)
 }
 }
 dynamic "header" {
 for_each = { for idx, h in invocation_http_parameters.value.header: idx => h }
 content {
 key = header.value.key
 value = header.value.value
 is_value_secret = try(header.value.is_value_secret, true)
 }
 }
 dynamic "query_string" {
 for_each = { for idx, q in invocation_http_parameters.value.query_string: idx => q }
 content {
 key = query_string.value.key
 value = query_string.value.value
 is_value_secret = try(query_string.value.is_value_secret, true)
 }
 }
 }
 }
 }
}

###############################################################################
# API destinations (outbound HTTP)
#
# Not taggable. connection_arn resolves to an intra-module connection (by key) or
# an external connection (by ARN).
###############################################################################

resource "aws_cloudwatch_event_api_destination" "this" {
 for_each = var.api_destinations

 name = each.key
 description = each.value.description
 connection_arn = local.api_destination_connection_arns[each.key]
 invocation_endpoint = each.value.invocation_endpoint
 http_method = each.value.http_method
 invocation_rate_limit_per_second = each.value.invocation_rate_limit_per_second
}

###############################################################################
# EventBridge Scheduler schedules
#
# Not taggable. flexible_time_window and target are required by the service;
# flexible_time_window defaults to OFF (fire at the exact time). Every target runs
# under an explicit caller role_arn (iam:PassRole required at apply).
###############################################################################

resource "aws_scheduler_schedule" "this" {
 for_each = var.schedules

 name = each.key
 description = each.value.description
 group_name = each.value.group_name
 schedule_expression = each.value.schedule_expression
 schedule_expression_timezone = each.value.schedule_expression_timezone
 start_date = each.value.start_date
 end_date = each.value.end_date
 state = each.value.state
 kms_key_arn = each.value.kms_key_arn
 action_after_completion = each.value.action_after_completion

 flexible_time_window {
 mode = each.value.flexible_time_window.mode
 maximum_window_in_minutes = try(each.value.flexible_time_window.maximum_window_in_minutes, null)
 }

 target {
 arn = each.value.target.arn
 role_arn = each.value.target.role_arn
 input = each.value.target.input

 dynamic "dead_letter_config" {
 for_each = each.value.target.dead_letter_arn != null ? { this = each.value.target.dead_letter_arn }: {}
 content {
 arn = dead_letter_config.value
 }
 }

 dynamic "retry_policy" {
 for_each = each.value.target.retry_policy != null ? { this = each.value.target.retry_policy }: {}
 content {
 maximum_event_age_in_seconds = try(retry_policy.value.maximum_event_age_in_seconds, null)
 maximum_retry_attempts = try(retry_policy.value.maximum_retry_attempts, null)
 }
 }

 dynamic "eventbridge_parameters" {
 for_each = each.value.target.eventbridge_parameters != null ? { this = each.value.target.eventbridge_parameters }: {}
 content {
 detail_type = eventbridge_parameters.value.detail_type
 source = eventbridge_parameters.value.source
 }
 }

 dynamic "sqs_parameters" {
 for_each = each.value.target.sqs_parameters != null ? { this = each.value.target.sqs_parameters }: {}
 content {
 message_group_id = try(sqs_parameters.value.message_group_id, null)
 }
 }

 dynamic "kinesis_parameters" {
 for_each = each.value.target.kinesis_parameters != null ? { this = each.value.target.kinesis_parameters }: {}
 content {
 partition_key = kinesis_parameters.value.partition_key
 }
 }

 dynamic "sagemaker_pipeline_parameters" {
 for_each = try(each.value.target.sagemaker_pipeline_parameters, null) != null ? { this = each.value.target.sagemaker_pipeline_parameters }: {}
 content {
 dynamic "pipeline_parameter" {
 for_each = sagemaker_pipeline_parameters.value
 content {
 name = pipeline_parameter.key
 value = pipeline_parameter.value
 }
 }
 }
 }

 dynamic "ecs_parameters" {
 for_each = each.value.target.ecs_parameters != null ? { this = each.value.target.ecs_parameters }: {}
 content {
 task_definition_arn = ecs_parameters.value.task_definition_arn
 task_count = try(ecs_parameters.value.task_count, null)
 launch_type = try(ecs_parameters.value.launch_type, null)
 platform_version = try(ecs_parameters.value.platform_version, null)
 group = try(ecs_parameters.value.group, null)
 enable_ecs_managed_tags = try(ecs_parameters.value.enable_ecs_managed_tags, null)
 enable_execute_command = try(ecs_parameters.value.enable_execute_command, null)
 propagate_tags = try(ecs_parameters.value.propagate_tags, null)
 reference_id = try(ecs_parameters.value.reference_id, null)
 tags = try(ecs_parameters.value.tags, null)

 dynamic "network_configuration" {
 for_each = try(ecs_parameters.value.network_configuration, null) != null ? { this = ecs_parameters.value.network_configuration }: {}
 content {
 subnets = network_configuration.value.subnets
 security_groups = try(network_configuration.value.security_groups, null)
 assign_public_ip = try(network_configuration.value.assign_public_ip, null)
 }
 }

 dynamic "capacity_provider_strategy" {
 for_each = { for idx, c in ecs_parameters.value.capacity_provider_strategy: idx => c }
 content {
 capacity_provider = capacity_provider_strategy.value.capacity_provider
 base = try(capacity_provider_strategy.value.base, null)
 weight = try(capacity_provider_strategy.value.weight, null)
 }
 }

 dynamic "placement_constraints" {
 for_each = { for idx, p in ecs_parameters.value.placement_constraints: idx => p }
 content {
 type = placement_constraints.value.type
 expression = try(placement_constraints.value.expression, null)
 }
 }

 dynamic "placement_strategy" {
 for_each = { for idx, p in ecs_parameters.value.placement_strategy: idx => p }
 content {
 type = placement_strategy.value.type
 field = try(placement_strategy.value.field, null)
 }
 }
 }
 }
 }
}

###############################################################################
# EventBridge Pipes (source -> enrichment -> target)
###############################################################################

resource "aws_pipes_pipe" "this" {
 for_each = var.pipes

 name = each.key
 description = each.value.description
 desired_state = each.value.desired_state
 role_arn = each.value.role_arn
 source = each.value.source
 target = each.value.target
 enrichment = each.value.enrichment
 kms_key_identifier = each.value.kms_key_identifier

 dynamic "source_parameters" {
 for_each = each.value.source_parameters != null ? { this = each.value.source_parameters }: {}

 content {
 dynamic "filter_criteria" {
 for_each = try(source_parameters.value.filter_criteria, null) != null ? { this = source_parameters.value.filter_criteria }: {}
 content {
 dynamic "filter" {
 for_each = { for idx, f in try(filter_criteria.value.filters, []): idx => f }
 content {
 pattern = filter.value
 }
 }
 }
 }

 dynamic "sqs_queue_parameters" {
 for_each = try(source_parameters.value.sqs_queue_parameters, null) != null ? { this = source_parameters.value.sqs_queue_parameters }: {}
 content {
 batch_size = try(sqs_queue_parameters.value.batch_size, null)
 maximum_batching_window_in_seconds = try(sqs_queue_parameters.value.maximum_batching_window_in_seconds, null)
 }
 }

 dynamic "dynamodb_stream_parameters" {
 for_each = try(source_parameters.value.dynamodb_stream_parameters, null) != null ? { this = source_parameters.value.dynamodb_stream_parameters }: {}
 content {
 starting_position = dynamodb_stream_parameters.value.starting_position
 batch_size = try(dynamodb_stream_parameters.value.batch_size, null)
 maximum_batching_window_in_seconds = try(dynamodb_stream_parameters.value.maximum_batching_window_in_seconds, null)
 maximum_record_age_in_seconds = try(dynamodb_stream_parameters.value.maximum_record_age_in_seconds, null)
 maximum_retry_attempts = try(dynamodb_stream_parameters.value.maximum_retry_attempts, null)
 on_partial_batch_item_failure = try(dynamodb_stream_parameters.value.on_partial_batch_item_failure, null)
 parallelization_factor = try(dynamodb_stream_parameters.value.parallelization_factor, null)

 dynamic "dead_letter_config" {
 for_each = try(dynamodb_stream_parameters.value.dead_letter_arn, null) != null ? { this = dynamodb_stream_parameters.value.dead_letter_arn }: {}
 content {
 arn = dead_letter_config.value
 }
 }
 }
 }

 dynamic "kinesis_stream_parameters" {
 for_each = try(source_parameters.value.kinesis_stream_parameters, null) != null ? { this = source_parameters.value.kinesis_stream_parameters }: {}
 content {
 starting_position = kinesis_stream_parameters.value.starting_position
 starting_position_timestamp = try(kinesis_stream_parameters.value.starting_position_timestamp, null)
 batch_size = try(kinesis_stream_parameters.value.batch_size, null)
 maximum_batching_window_in_seconds = try(kinesis_stream_parameters.value.maximum_batching_window_in_seconds, null)
 maximum_record_age_in_seconds = try(kinesis_stream_parameters.value.maximum_record_age_in_seconds, null)
 maximum_retry_attempts = try(kinesis_stream_parameters.value.maximum_retry_attempts, null)
 on_partial_batch_item_failure = try(kinesis_stream_parameters.value.on_partial_batch_item_failure, null)
 parallelization_factor = try(kinesis_stream_parameters.value.parallelization_factor, null)

 dynamic "dead_letter_config" {
 for_each = try(kinesis_stream_parameters.value.dead_letter_arn, null) != null ? { this = kinesis_stream_parameters.value.dead_letter_arn }: {}
 content {
 arn = dead_letter_config.value
 }
 }
 }
 }

 dynamic "managed_streaming_kafka_parameters" {
 for_each = try(source_parameters.value.managed_streaming_kafka_parameters, null) != null ? { this = source_parameters.value.managed_streaming_kafka_parameters }: {}
 content {
 topic_name = managed_streaming_kafka_parameters.value.topic_name
 consumer_group_id = try(managed_streaming_kafka_parameters.value.consumer_group_id, null)
 starting_position = try(managed_streaming_kafka_parameters.value.starting_position, null)
 batch_size = try(managed_streaming_kafka_parameters.value.batch_size, null)
 maximum_batching_window_in_seconds = try(managed_streaming_kafka_parameters.value.maximum_batching_window_in_seconds, null)
 }
 }

 dynamic "activemq_broker_parameters" {
 for_each = try(source_parameters.value.active_mq_broker_parameters, null) != null ? { this = source_parameters.value.active_mq_broker_parameters }: {}
 content {
 queue_name = activemq_broker_parameters.value.queue_name
 batch_size = try(activemq_broker_parameters.value.batch_size, null)
 maximum_batching_window_in_seconds = try(activemq_broker_parameters.value.maximum_batching_window_in_seconds, null)

 credentials {
 basic_auth = activemq_broker_parameters.value.basic_auth
 }
 }
 }

 dynamic "rabbitmq_broker_parameters" {
 for_each = try(source_parameters.value.rabbit_mq_broker_parameters, null) != null ? { this = source_parameters.value.rabbit_mq_broker_parameters }: {}
 content {
 queue_name = rabbitmq_broker_parameters.value.queue_name
 virtual_host = try(rabbitmq_broker_parameters.value.virtual_host, null)
 batch_size = try(rabbitmq_broker_parameters.value.batch_size, null)
 maximum_batching_window_in_seconds = try(rabbitmq_broker_parameters.value.maximum_batching_window_in_seconds, null)

 credentials {
 basic_auth = rabbitmq_broker_parameters.value.basic_auth
 }
 }
 }
 }
 }

 dynamic "enrichment_parameters" {
 for_each = each.value.enrichment_parameters != null ? { this = each.value.enrichment_parameters }: {}

 content {
 input_template = try(enrichment_parameters.value.input_template, null)

 dynamic "http_parameters" {
 for_each = try(enrichment_parameters.value.http_parameters, null) != null ? { this = enrichment_parameters.value.http_parameters }: {}
 content {
 header_parameters = try(http_parameters.value.header_parameters, null)
 query_string_parameters = try(http_parameters.value.query_string_parameters, null)
 path_parameter_values = try(http_parameters.value.path_parameter_values, null)
 }
 }
 }
 }

 dynamic "target_parameters" {
 for_each = each.value.target_parameters != null ? { this = each.value.target_parameters }: {}

 content {
 input_template = try(target_parameters.value.input_template, null)

 dynamic "lambda_function_parameters" {
 for_each = try(target_parameters.value.lambda_function_parameters, null) != null ? { this = target_parameters.value.lambda_function_parameters }: {}
 content {
 invocation_type = lambda_function_parameters.value.invocation_type
 }
 }

 dynamic "step_function_state_machine_parameters" {
 for_each = try(target_parameters.value.step_function_state_machine_parameters, null) != null ? { this = target_parameters.value.step_function_state_machine_parameters }: {}
 content {
 invocation_type = step_function_state_machine_parameters.value.invocation_type
 }
 }

 dynamic "sqs_queue_parameters" {
 for_each = try(target_parameters.value.sqs_queue_parameters, null) != null ? { this = target_parameters.value.sqs_queue_parameters }: {}
 content {
 message_group_id = try(sqs_queue_parameters.value.message_group_id, null)
 message_deduplication_id = try(sqs_queue_parameters.value.message_deduplication_id, null)
 }
 }

 dynamic "kinesis_stream_parameters" {
 for_each = try(target_parameters.value.kinesis_stream_parameters, null) != null ? { this = target_parameters.value.kinesis_stream_parameters }: {}
 content {
 partition_key = kinesis_stream_parameters.value.partition_key
 }
 }

 dynamic "eventbridge_event_bus_parameters" {
 for_each = try(target_parameters.value.eventbridge_event_bus_parameters, null) != null ? { this = target_parameters.value.eventbridge_event_bus_parameters }: {}
 content {
 detail_type = try(eventbridge_event_bus_parameters.value.detail_type, null)
 source = try(eventbridge_event_bus_parameters.value.source, null)
 endpoint_id = try(eventbridge_event_bus_parameters.value.endpoint_id, null)
 resources = try(eventbridge_event_bus_parameters.value.resources, null)
 time = try(eventbridge_event_bus_parameters.value.time, null)
 }
 }

 dynamic "http_parameters" {
 for_each = try(target_parameters.value.http_parameters, null) != null ? { this = target_parameters.value.http_parameters }: {}
 content {
 header_parameters = try(http_parameters.value.header_parameters, null)
 query_string_parameters = try(http_parameters.value.query_string_parameters, null)
 path_parameter_values = try(http_parameters.value.path_parameter_values, null)
 }
 }

 dynamic "cloudwatch_logs_parameters" {
 for_each = try(target_parameters.value.cloudwatch_logs_parameters, null) != null ? { this = target_parameters.value.cloudwatch_logs_parameters }: {}
 content {
 log_stream_name = try(cloudwatch_logs_parameters.value.log_stream_name, null)
 timestamp = try(cloudwatch_logs_parameters.value.timestamp, null)
 }
 }

 dynamic "sagemaker_pipeline_parameters" {
 for_each = try(target_parameters.value.sagemaker_pipeline_parameters, null) != null ? { this = target_parameters.value.sagemaker_pipeline_parameters }: {}
 content {
 dynamic "pipeline_parameter" {
 for_each = sagemaker_pipeline_parameters.value
 content {
 name = pipeline_parameter.key
 value = pipeline_parameter.value
 }
 }
 }
 }
 }
 }

 dynamic "log_configuration" {
 for_each = each.value.log_configuration != null ? { this = each.value.log_configuration }: {}

 content {
 level = log_configuration.value.level
 include_execution_data = try(log_configuration.value.include_execution_data, null)

 dynamic "cloudwatch_logs_log_destination" {
 for_each = try(log_configuration.value.cloudwatch_logs_log_destination, null) != null ? { this = log_configuration.value.cloudwatch_logs_log_destination }: {}
 content {
 log_group_arn = cloudwatch_logs_log_destination.value.log_group_arn
 }
 }

 dynamic "firehose_log_destination" {
 for_each = try(log_configuration.value.firehose_log_destination, null) != null ? { this = log_configuration.value.firehose_log_destination }: {}
 content {
 delivery_stream_arn = firehose_log_destination.value.delivery_stream_arn
 }
 }

 dynamic "s3_log_destination" {
 for_each = try(log_configuration.value.s3_log_destination, null) != null ? { this = log_configuration.value.s3_log_destination }: {}
 content {
 bucket_name = s3_log_destination.value.bucket_name
 bucket_owner = s3_log_destination.value.bucket_owner
 output_format = try(s3_log_destination.value.output_format, null)
 prefix = try(s3_log_destination.value.prefix, null)
 }
 }
 }
 }

 dynamic "timeouts" {
 for_each = each.value.timeouts != null ? { this = each.value.timeouts }: {}

 content {
 create = try(timeouts.value.create, null)
 update = try(timeouts.value.update, null)
 delete = try(timeouts.value.delete, null)
 }
 }

 tags = merge(var.tags, each.value.tags)
}
