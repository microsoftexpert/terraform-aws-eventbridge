# terraform-aws-eventbridge — SCOPE

Composite module for an Amazon EventBridge event hub. It owns a custom event bus
plus its rules and targets, partner/API connections and API destinations,
EventBridge Scheduler schedules, and EventBridge Pipes, so that a single module
call produces an event-routing fabric aligned with the Casey's (NPI / GLBA / FCA)
baseline (encryption on, least-privilege `iam:PassRole`).

- **Module type:** Composite
- **Primary resource (keystone):** `aws_cloudwatch_event_bus.this`

## In-scope resources

The module manages **all** of the following (allow-list):

- `aws_cloudwatch_event_bus` — keystone (custom event bus; optional `kms_key_identifier`)
- `aws_cloudwatch_event_rule` — rules on the bus (`for_each` over `map(object(...))`)
- `aws_cloudwatch_event_target` — targets per rule (`for_each`; supports `role_arn`, input transformer, DLQ, retry policy)
- `aws_cloudwatch_event_connection` — connections for API destinations (auth: API key / basic / OAuth)
- `aws_cloudwatch_event_api_destination` — outbound HTTP API destinations
- `aws_scheduler_schedule` — EventBridge Scheduler schedules (`for_each`)
- `aws_pipes_pipe` — EventBridge Pipes (source → enrichment → target) (`for_each`)

## Out-of-scope resources (consumed by reference)

Referenced by `arn`/`id`, never created here:

- IAM roles EventBridge / Scheduler / Pipes assume to invoke targets —
  `role_arn` / `target.role_arn` / `pipe.role_arn` (from `terraform-aws-iam-role`)
- KMS CMK for bus / Scheduler encryption — `kms_key_identifier`
  (from `terraform-aws-kms`)
- Rule/target/pipe endpoints (SQS, SNS, Lambda, ECS, Step Functions, Kinesis,
  Firehose, Log group) — by `arn`
- Dead-letter queue (SQS) for target/pipe failures — by `arn`
- Secrets backing a connection's auth — managed by EventBridge in Secrets Manager
  (referenced, rotated by the service)

## Consumes

| Input | Type | Source module |
|---|---|---|
| `kms_key_identifier` / `schedules[*].kms_key_arn` | `string` (KMS key ARN/id) | `terraform-aws-kms` |
| `rules[*].targets[*].role_arn` | `string` (IAM role ARN) | `terraform-aws-iam-role` |
| `schedules[*].target.role_arn` | `string` (IAM role ARN) | `terraform-aws-iam-role` |
| `pipes[*].role_arn` | `string` (IAM role ARN) | `terraform-aws-iam-role` |
| `rules[*].targets[*].arn` | `string` (target ARN) | SQS/SNS/Lambda/ECS/SFN/log group modules |
| `pipes[*].source` / `target` | `string` (ARN) | source/target service modules |
| `rules[*].targets[*].dead_letter_arn` / `dead_letter_config.arn` | `string` (SQS ARN) | app integration modules |
| `api_destinations[*].connection_arn` | `string` (connection ARN) | externally-managed connection (else intra-module `connection_key`) |

## Required IAM permissions

Least-privilege actions the Terraform identity needs:

| Action | Required for |
|---|---|
| `events:CreateEventBus`, `events:DeleteEventBus`, `events:DescribeEventBus` | Event bus lifecycle |
| `events:PutRule`, `events:DeleteRule`, `events:DescribeRule`, `events:EnableRule`, `events:DisableRule`, `events:ListRules` | Rules |
| `events:PutTargets`, `events:RemoveTargets`, `events:ListTargetsByRule` | Targets |
| `events:CreateConnection`, `events:UpdateConnection`, `events:DeleteConnection`, `events:DescribeConnection` | Connections |
| `events:CreateApiDestination`, `events:UpdateApiDestination`, `events:DeleteApiDestination`, `events:DescribeApiDestination` | API destinations |
| `events:TagResource`, `events:UntagResource`, `events:ListTagsForResource` | Tagging |
| `scheduler:CreateSchedule`, `scheduler:UpdateSchedule`, `scheduler:DeleteSchedule`, `scheduler:GetSchedule`, `scheduler:TagResource` | Scheduler schedules |
| `pipes:CreatePipe`, `pipes:UpdatePipe`, `pipes:DeletePipe`, `pipes:DescribePipe`, `pipes:TagResource` | Pipes |
| `iam:PassRole` (on every target/scheduler/pipe `role_arn`) | **Required** — pass the invocation role to EventBridge, Scheduler, and Pipes so they can invoke targets on your behalf |
| `secretsmanager:CreateSecret`, `secretsmanager:PutSecretValue`, `secretsmanager:DeleteSecret` | Connection auth secrets the service stores in Secrets Manager |
| `kms:DescribeKey` (on `kms_key_identifier`) | Validate the CMK on the bus / schedule |

> **`iam:PassRole` is mandatory.** Rules-with-targets, Scheduler schedules, and
> Pipes all run under a caller-supplied IAM role; the Terraform identity must be
> permitted to pass each `role_arn`. Scope the `iam:PassRole` resource to the
> specific role ARNs and constrain with an `iam:PassedToService` condition
> (`events.amazonaws.com`, `scheduler.amazonaws.com`, `pipes.amazonaws.com`).

## AWS Prerequisites

- **No service-linked role** is required for EventBridge core; EventBridge Pipes
  and Scheduler invoke targets via the **caller-supplied execution role** (not an
  SLR). Each such role must trust the relevant service principal
  (`events.amazonaws.com`, `scheduler.amazonaws.com`, `pipes.amazonaws.com`) and
  grant invoke permission on the target (e.g. `lambda:InvokeFunction`,
  `sqs:SendMessage`, `states:StartExecution`).
- **Connection auth secret.** Creating an `aws_cloudwatch_event_connection`
  causes EventBridge to provision and rotate a secret in Secrets Manager; the
  identity needs the Secrets Manager permissions above.
- **Target resource policies.** Cross-account or service targets (Lambda
  permission, SQS/SNS access policy) must allow the EventBridge/Scheduler/Pipes
  principal to invoke them.
- **KMS key policy (when `kms_key_identifier` set).** The CMK must allow
  `events.amazonaws.com` (and `scheduler.amazonaws.com` for schedule encryption)
  the relevant `kms:Decrypt`/`kms:GenerateDataKey*` actions.
- **Quotas.** Soft limits include rules per event bus and targets per rule (5);
  use input transformers / fan-out patterns rather than exceeding them.
- **Region:** provider-inherited; no `region` variable. Not a us-east-1 global.

## Emits

| Output | Description | Consumed by |
|---|---|---|
| `id` | Event bus id (the bus name) | rules, downstream wiring |
| `arn` | Event bus ARN (`arn:aws:events:<region>:<account>:event-bus/<name>`) — cross-resource reference type | cross-account event policies, Pipes, IAM policies |
| `name` | Event bus name | rule/target references |
| `rule_arns` | Map of rule name → rule ARN | alarms, cross-account grants |
| `rule_ids` | Map of rule name → rule id (event-bus-qualified) | references |
| `target_ids` | Map of `"<rule>::<target>"` → resolved `target_id` | references |
| `connection_arns` | Map of connection ARNs | API destinations |
| `connection_secret_arns` | Map of connection name → backing Secrets Manager secret ARN — **`sensitive`** | credential-aware tooling |
| `api_destination_arns` | Map of API destination ARNs | rule targets |
| `schedule_arns` | Map of Scheduler schedule ARNs | governance/audit |
| `pipe_arns` | Map of pipe ARNs | governance/audit |
| `tags_all` | All tags incl. provider `default_tags` | governance/audit |

## Provider gotchas

- **`name` is FORCE-NEW** on the event bus, rules, schedules, and pipes — renaming
  recreates the resource.
- **`iam:PassRole` failures surface at apply** as `AccessDenied` on PutTargets /
  CreateSchedule / CreatePipe — diagnose by checking the passing identity's
  `iam:PassRole` scope and the role's trust policy, not the target.
- **Targets per rule cap (5).** Exceeding it fails at apply; split across rules.
- **Connection secret lifecycle.** Destroying a connection deletes its
  service-managed Secrets Manager secret; the auth payload is `sensitive`.
- **`tags` vs `tags_all`.** `var.tags` flows to each taggable resource's `tags`
  (event bus, rule, connection, API destination, schedule, pipe); `tags_all` is the
  computed merge over provider `default_tags` (resource tags win). `default_tags` is
  the **caller's** provider-block concern.
- **`arn` is the cross-resource reference type.**
- **Default bus.** This module creates a **custom** bus (`this`); the account
  `default` event bus is out of scope and referenced by name where needed.
- **Taggability.** Only the **bus, rules, and pipes** are taggable in the AWS
  provider. Connections, API destinations, targets, and Scheduler schedules do
  **not** accept tags — module/per-item tags simply do not reach them.
- **Target flattening.** All rules' `targets` are merged into one `for_each`
  keyed `"<rule>::<target>"`; `target_id` defaults to the target map key.
- **API-destination connection resolution.** Each destination resolves its
  `connection_arn` from an external ARN (`connection_arn`) if set, else from the
  intra-module connection by `connection_key` — destinations implicitly depend on
  their connection.
- **Rule destroy safety.** `force_destroy` defaults `false`: a rule that still has
  targets fails to delete. Terraform normally removes targets first, so this is
  automatic; set `force_destroy = true` only to override.
- **Eventual consistency.** Newly-created invocation roles and target/source
  resource policies may lag; a first apply can fail `AccessDenied` and succeed on
  retry once IAM/policy propagation completes.

## Secure-by-default decisions

| Posture | Default | Opt-out |
|---|---|---|
| Encryption at rest | SSE-KMS (CMK) when `kms_key_identifier` set; AWS-owned key otherwise | supply/omit `kms_key_identifier` |
| Target failure handling | dead-letter queue + retry policy encouraged (defaulted on where a `dead_letter_arn` is supplied) | omit DLQ (discouraged) |
| Least-privilege invocation | every target/schedule/pipe runs under an explicit caller role; no broad service role | n/a |
| Scheduler flexible windows | off unless configured | per-schedule override |

## Design decisions

- One composite owns the custom bus plus its rules, targets, connections, API
  destinations, Scheduler schedules, and Pipes so a single call produces a complete
  event-routing fabric for an application boundary.
- Rules, targets, connections, API destinations, schedules, and pipes are all
  **optional** keyed `map(object(...))` collections defaulting empty and rendered
  via `for_each` / `dynamic` blocks — absent unless configured. Per-item tags merge
  with module tags: `merge(var.tags, try(each.value.tags, {}))`.
- Invocation roles, the CMK, target endpoints, and DLQs are referenced by `arn`,
  keeping the module's blast radius to the bus and its routing config; IAM roles
  are owned by `terraform-aws-iam-role`.
