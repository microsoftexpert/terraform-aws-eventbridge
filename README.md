# 🟧 AWS **EventBridge** Terraform Module

> **Provisions a complete, secure-by-default event-routing fabric — a custom event bus plus its rules and targets, API connections and outbound API destinations, EventBridge Scheduler schedules, and EventBridge Pipes — from a single module call.** Built for the AWS provider **v6.x**.

[![Terraform](https://img.shields.io/badge/Terraform-%3E%3D1.12-7B42BC)](https://www.terraform.io)
[![aws](https://img.shields.io/badge/aws-6.x-FF9900)](https://registry.terraform.io/providers/hashicorp/aws/latest)
[![module](https://img.shields.io/badge/module-v1.0.0-1F6FEB)](#)
[![type](https://img.shields.io/badge/type-composite-8957E5)](#)
[![resources](https://img.shields.io/badge/resources-7-2E7D32)](#)

---

## 🧩 Overview

- 🚌 **One bus, one fabric.** A single call owns a custom event bus (the keystone) plus everything that routes off it — rules, targets, connections, API destinations, Scheduler schedules, and Pipes — so an application boundary gets its complete event-routing layer from one module.
- 🔐 **Encryption you control.** Supply a customer-managed CMK via `kms_key_identifier` (bus / connections / pipes) or `kms_key_arn` (schedules) for auditable, revocable encryption of PII-bearing events; omit it to fall back to the AWS-owned EventBridge key.
- 🔑 **Least-privilege invocation, always.** Every rule target, schedule, and pipe runs under an explicit caller-supplied IAM `role_arn` — no broad service role. The Terraform identity needs scoped `iam:PassRole` for each.
- 🪝 **Targets done safely.** Dead-letter queues and retry policies are first-class on every target and schedule so failed invocations are never silently dropped; targets-per-rule is validated against the hard cap of 5.
- 🔁 **Pipes, schedules, and API destinations — optional and typed.** Each is a `for_each` map of deeply-typed objects defaulting empty; absent unless configured, never an `any`-typed blob.
- 🤫 **Secrets stay secret.** Connection auth (API key / basic / OAuth) is stored and rotated by EventBridge in a service-managed Secrets Manager secret; the backing secret ARNs are emitted **`sensitive`**, and secret values are never logged or output.
- 🏷️ **Tags where they apply.** `var.tags` flows to every *taggable* resource (bus, rules, pipes) and merges with provider `default_tags`; the merged set is surfaced as `tags_all`. Connections, API destinations, targets, and schedules are **not** taggable in the provider.
- 🌐 **Region-inherited.** No `region` variable — the caller's provider sets the Region. EventBridge is **not** a us-east-1 global-service module.

> 💡 **Why it matters:** in a regulated FI, event payloads frequently carry PII. This module makes encryption, explicit least-privilege roles, and failure capture the *default* posture for the entire routing fabric, and forces an explicit opt-out to weaken any of it.

---

## ❤️ Support this project

If these Terraform modules have been helpful to you or your organization, I'd appreciate your support in any of the following ways:

- ⭐ **Star this repository** to help others discover this Terraform module.
- 🤝 **Connect with me on LinkedIn:** [linkedin.com/in/microsoftexpert](https://www.linkedin.com/in/microsoftexpert)
- ☕ **Buy me a coffee:** [buymeacoffee.com/microsoftexpert](https://buymeacoffee.com/microsoftexpert)

Whether it's a star, a professional connection, or a coffee, every gesture helps keep these modules actively maintained and continually improving. Thank you for being part of the community!

---

## 🗺️ Where this fits in the family

`terraform-aws-eventbridge` is an **app-integration hub** — it consumes IAM roles, an encryption key, and target/source ARNs from foundation and service modules, and emits a bus ARN plus rule/pipe/schedule ARNs that governance and downstream services reference.

```mermaid
flowchart LR
 role["terraform-aws-iam-role<br/>invocation roles (PassRole)"]
 kms["terraform-aws-kms<br/>CMK (SSE-KMS)"]
 src["source / target services<br/>SQS · SNS · Lambda · ECS · SFN · Kinesis"]
 dlq["app-integration<br/>dead-letter SQS"]
 eb["terraform-aws-eventbridge"]
 ct["terraform-aws-cloudtrail<br/>(event source)"]
 cw["terraform-aws-cloudwatch-log-group<br/>(pipe log sink)"]

 role -->|"role_arn / target.role_arn / pipe.role_arn"| eb
 kms -->|"kms_key_identifier / kms_key_arn"| eb
 src -->|"target.arn / pipe.source / pipe.target"| eb
 dlq -->|"dead_letter_arn"| eb
 ct -.->|"emits events"| eb
 eb -->|"pipe log_configuration"| cw

 style eb fill:#FF9900,color:#fff,stroke:#cc7a00,stroke-width:2px
```

---

## 🧬 What this module builds

```mermaid
flowchart TD
 subgraph mod["terraform-aws-eventbridge"]
 bus["aws_cloudwatch_event_bus.this<br/>(keystone)<br/>SSE-KMS · DLQ · log_config"]
 rule["aws_cloudwatch_event_rule.this<br/>for_each rules"]
 tgt["aws_cloudwatch_event_target.this<br/>for_each &lt;rule&gt;::&lt;target&gt;<br/>DLQ · retry · input transformer"]
 conn["aws_cloudwatch_event_connection.this<br/>for_each connections<br/>(auth → Secrets Manager)"]
 apidest["aws_cloudwatch_event_api_destination.this<br/>for_each api_destinations"]
 sched["aws_scheduler_schedule.this<br/>for_each schedules<br/>flexible_window OFF"]
 pipe["aws_pipes_pipe.this<br/>for_each pipes<br/>source → enrichment → target"]
 end

 ext_role[("IAM invocation roles")]
 ext_kms[("KMS CMK")]
 ext_tgt[("SQS / SNS / Lambda / ECS / SFN / Kinesis")]
 ext_sm[("Secrets Manager<br/>(service-managed)")]

 bus --> rule --> tgt
 conn --> apidest
 apidest -.->|connection_arn| tgt
 tgt -.->|invokes via role| ext_tgt
 sched -.->|invokes via role| ext_tgt
 pipe -.->|reads/invokes via role| ext_tgt
 bus -.->|SSE-KMS| ext_kms
 conn -.->|auth secret| ext_sm
 tgt -.->|PassRole| ext_role
 sched -.->|PassRole| ext_role
 pipe -.->|PassRole| ext_role

 style bus fill:#FF9900,color:#fff,stroke:#cc7a00,stroke-width:2px
```

| Resource | Count | Created when |
|---|---|---|
| `aws_cloudwatch_event_bus.this` | 1 | always (keystone) |
| `aws_cloudwatch_event_rule.this` | 0..N | one per `rules` entry |
| `aws_cloudwatch_event_target.this` | 0..N | flattened `"<rule>::<target>"` across all rules |
| `aws_cloudwatch_event_connection.this` | 0..N | one per `connections` entry |
| `aws_cloudwatch_event_api_destination.this` | 0..N | one per `api_destinations` entry |
| `aws_scheduler_schedule.this` | 0..N | one per `schedules` entry |
| `aws_pipes_pipe.this` | 0..N | one per `pipes` entry |

> Targets are flattened from each rule's `targets` map into a single `for_each` keyed by `"<rule>::<target>"`. API destinations resolve their connection ARN from an intra-module `connection_key` **or** an external `connection_arn`.

---

## ✅ Provider / Versions

| Requirement | Version |
|---|---|
| Terraform | `>= 1.12.0` |
| `hashicorp/aws` | `>= 6.0, < 7.0` |

The module declares only a `required_providers` block (`providers.tf`) and inherits the configured provider. There is **no `provider {}` block** and **no credential variable** — credentials resolve through the standard AWS chain at the root/pipeline level (env vars → SSO/shared credentials → `assume_role` → instance profile / IRSA → OIDC web identity).

---

## 🔑 Required IAM Permissions

Least-privilege actions the **Terraform execution identity** needs to manage this module.

| Action | Required for | Notes |
|---|---|---|
| `events:CreateEventBus`, `events:DeleteEventBus`, `events:DescribeEventBus` | Event bus lifecycle | Core keystone CRUD |
| `events:PutRule`, `events:DeleteRule`, `events:DescribeRule`, `events:EnableRule`, `events:DisableRule`, `events:ListRules` | Rules | Driven by the `rules` map |
| `events:PutTargets`, `events:RemoveTargets`, `events:ListTargetsByRule` | Targets | Per-rule target set |
| `events:CreateConnection`, `events:UpdateConnection`, `events:DeleteConnection`, `events:DescribeConnection` | Connections | Only when `connections` non-empty |
| `events:CreateApiDestination`, `events:UpdateApiDestination`, `events:DeleteApiDestination`, `events:DescribeApiDestination` | API destinations | Only when `api_destinations` non-empty |
| `events:TagResource`, `events:UntagResource`, `events:ListTagsForResource` | Tagging | Bus + rules |
| `scheduler:CreateSchedule`, `scheduler:UpdateSchedule`, `scheduler:DeleteSchedule`, `scheduler:GetSchedule`, `scheduler:TagResource` | Scheduler schedules | Only when `schedules` non-empty |
| `pipes:CreatePipe`, `pipes:UpdatePipe`, `pipes:DeletePipe`, `pipes:DescribePipe`, `pipes:TagResource` | Pipes | Only when `pipes` non-empty |
| `iam:PassRole` (on every target / schedule / pipe `role_arn`) | Pass the invocation role to the service | **Required** — see callout below |
| `secretsmanager:CreateSecret`, `secretsmanager:PutSecretValue`, `secretsmanager:DeleteSecret` | Connection auth secret | Exercised when a connection is created (EventBridge stores auth in Secrets Manager) |
| `kms:DescribeKey` (on `kms_key_identifier` / `kms_key_arn`) | Validate the CMK at create | Only when a CMK is supplied |

> ⚠️ **`iam:PassRole` is mandatory whenever rules-with-targets, schedules, or pipes are configured.** EventBridge, Scheduler, and Pipes invoke targets *under a caller-supplied role*, so the Terraform identity must be permitted to pass each `role_arn`. Scope it to the specific role ARNs and constrain with an `iam:PassedToService` condition of `events.amazonaws.com`, `scheduler.amazonaws.com`, and/or `pipes.amazonaws.com`.

> 🔒 The Terraform identity does **not** need `lambda:InvokeFunction` / `sqs:SendMessage` / `states:StartExecution` itself — those are exercised at *runtime* by the EventBridge / Scheduler / Pipes service principals through the **invocation role** you pass and the **target resource policies**.

---

## 📋 AWS Prerequisites

- **Invocation roles (the core dependency).** Rules-with-targets, Scheduler schedules, and Pipes invoke their destinations under a caller-supplied execution role — **not** a service-linked role. Each role must trust the relevant service principal (`events.amazonaws.com`, `scheduler.amazonaws.com`, `pipes.amazonaws.com`) and grant invoke permission on the target (`lambda:InvokeFunction`, `sqs:SendMessage`, `states:StartExecution`, `ecs:RunTask` + `iam:PassRole` of the task roles, etc.). Owned by `terraform-aws-iam-role`.
- **Target / source resource policies.** Cross-account or service targets (Lambda resource permission, SQS/SNS access policy) must allow the EventBridge / Scheduler / Pipes principal to invoke them. Pipe **sources** (SQS/Kinesis/DynamoDB stream/MSK/MQ) must allow the pipe role to read.
- **Connection auth secret.** Creating an `aws_cloudwatch_event_connection` causes EventBridge to provision and rotate a secret in Secrets Manager — the identity needs the Secrets Manager actions above. Supply secret values (`api_key.value`, `basic.password`, OAuth `client_secret`) from sensitive sources, never literals committed to VCS.
- **KMS key policy (when a CMK is set).** The CMK policy must allow `events.amazonaws.com` (and `scheduler.amazonaws.com` for schedule encryption, `pipes.amazonaws.com` for pipe encryption) the relevant `kms:Decrypt` / `kms:GenerateDataKey*` actions, ideally scoped with `aws:SourceArn`.
- **No service-linked role** is required for EventBridge core, Scheduler, or Pipes.
- **Region.** Provider-inherited; **no `region` variable**. EventBridge is **not** a us-east-1 global-service module (unlike CloudFront / WAFv2-CLOUDFRONT / ACM-for-CloudFront).
- **Quotas** (most are adjustable per Service Quotas, except the per-rule target cap):
 - **5 targets per rule** — **hard, non-adjustable**; the module validates it. Fan out across rules or use input transformers.
 - **300 rules per event bus** (default, adjustable).
 - **PutEvents** throughput and **API destination invocation rate** (`invocation_rate_limit_per_second`, default 300) are account/Region soft limits.
 - **1,000,000 schedules per account** (Scheduler, adjustable); Pipes per account is a soft limit.

---

## 📁 Module Structure

```
terraform-aws-eventbridge/
├── providers.tf # required_providers (aws >= 6.0, < 7.0); no provider block
├── variables.tf # name → bus config → rules(+targets) → connections → api_destinations → schedules → pipes → tags
├── main.tf # bus.this + rule/target/connection/api_destination/scheduler/pipe (for_each)
├── outputs.tf # id + arn + name + rule/connection/api-dest/schedule/pipe maps + tags_all
├── README.md # this file
└── SCOPE.md # in/out-of-scope, IAM permissions, prerequisites, gotchas
```

---

## ⚙️ Quick Start

Smallest working call — a CMK-encrypted custom bus with one rule routing to a Lambda under an invocation role from sibling modules:

```hcl
module "events" {
  source = "git::https://github.com/microsoftexpert/terraform-aws-eventbridge?ref=v1.0.0"

  name               = "casey-loan-events"
  kms_key_identifier = module.events_kms.arn # SSE-KMS; -preferred for PII-bearing events

  rules = {
    new-application = {
      description   = "Route new loan applications to the intake function"
      event_pattern = jsonencode({ source = ["casey.loans"], "detail-type" = ["ApplicationSubmitted"] })

      targets = {
        intake = {
          arn             = module.intake_lambda.arn
          role_arn        = module.events_invoke_role.arn # PassRole required at apply
          dead_letter_arn = module.events_dlq.arn         # capture failed invocations
          retry_policy    = { maximum_retry_attempts = 10 }
        }
      }
    }
  }

  tags = {
    Environment = "prod"
    DataClass   = "restricted"
    Compliance  = "glba"
  }
}
```

> The invocation role must trust `events.amazonaws.com` and allow `lambda:InvokeFunction` on the target; the Terraform identity needs `iam:PassRole` on that role.

---

## 🔌 Cross-Module Contract

### Consumes

| Input | Type | Source module |
|---|---|---|
| `kms_key_identifier` / `schedules[*].kms_key_arn` | `string` (KMS key ARN / id) | `terraform-aws-kms` |
| `rules[*].targets[*].role_arn` | `string` (IAM role ARN) | `terraform-aws-iam-role` |
| `schedules[*].target.role_arn` | `string` (IAM role ARN) | `terraform-aws-iam-role` |
| `pipes[*].role_arn` | `string` (IAM role ARN) | `terraform-aws-iam-role` |
| `rules[*].targets[*].arn` | `string` (target ARN) | SQS / SNS / Lambda / ECS / SFN / Kinesis / log-group modules |
| `pipes[*].source` / `pipes[*].target` | `string` (ARN) | source / target service modules |
| `rules[*].targets[*].dead_letter_arn` | `string` (SQS ARN) | app-integration (SQS) modules |
| `dead_letter_config.arn` | `string` (SQS ARN) | app-integration (SQS) modules |
| `api_destinations[*].connection_arn` | `string` (connection ARN) | externally-managed connection (else use `connection_key`) |

### Emits

| Output | Description | Consumed by |
|---|---|---|
| `id` | Event bus id (the bus name) | rules, downstream wiring |
| `arn` | Event bus ARN `arn:aws:events:<region>:<account>:event-bus/<name>` — the cross-resource reference type | cross-account event policies, Pipes, IAM policies |
| `name` | Event bus name | rule / target references |
| `rule_arns` | Map of rule name → rule ARN | alarms, cross-account grants |
| `rule_ids` | Map of rule name → rule id (event-bus-qualified) | references |
| `target_ids` | Map of `"<rule>::<target>"` → resolved `target_id` | references |
| `connection_arns` | Map of connection name → ARN | API destinations |
| `connection_secret_arns` | Map of connection name → backing Secrets Manager secret ARN — **`sensitive`** | credential-aware tooling |
| `api_destination_arns` | Map of API destination name → ARN | rule targets |
| `schedule_arns` | Map of schedule name → Scheduler schedule ARN | governance / audit |
| `pipe_arns` | Map of pipe name → pipe ARN | governance / audit |
| `tags_all` | All bus tags incl. provider `default_tags` (resource tags win) | governance / audit |

---

## 📚 Example Library

<details>
<summary><strong>1 · Minimal custom bus (AWS-owned key)</strong></summary>

```hcl
module "events" {
  source = "git::https://github.com/microsoftexpert/terraform-aws-eventbridge?ref=v1.0.0"

  name = "casey-app-events"
  # kms_key_identifier omitted → AWS-owned EventBridge key
  # no rules/connections/schedules/pipes → just the bus
}
```
</details>

<details>
<summary><strong>2 · Customer-managed KMS (SSE-KMS) wired from <code>terraform-aws-kms</code></strong></summary>

```hcl
module "events" {
  source = "git::https://github.com/microsoftexpert/terraform-aws-eventbridge?ref=v1.0.0"

  name               = "casey-app-events"
  kms_key_identifier = module.events_kms.arn # key policy must allow events.amazonaws.com kms:Decrypt / GenerateDataKey*
}
# -preferred for PII-bearing events — key access is independently auditable and revocable.
```
</details>

<details>
<summary><strong>3 · Tags (merge with provider <code>default_tags</code>)</strong></summary>

```hcl
# Caller's provider block owns default_tags; the module never sets it.
provider "aws" {
  default_tags { tags = { Owner = "integration", ManagedBy = "terraform" } }
}

module "events" {
  source = "git::https://github.com/microsoftexpert/terraform-aws-eventbridge?ref=v1.0.0"

  name = "casey-app-events"

  tags = {
    Environment = "prod" # resource tag — wins over default_tags on key conflict
    DataClass   = "restricted"
  }
}
# module.events.tags_all == { Owner, ManagedBy, Environment, DataClass } (on the bus)
```
</details>

<details>
<summary><strong>4 · Event-pattern rule → Lambda target with DLQ + retry</strong></summary>

```hcl
module "events" {
  source = "git::https://github.com/microsoftexpert/terraform-aws-eventbridge?ref=v1.0.0"

  name = "casey-app-events"

  rules = {
    payment-posted = {
      event_pattern = jsonencode({ source = ["casey.payments"], "detail-type" = ["PaymentPosted"] })

      targets = {
        ledger = {
          arn             = module.ledger_lambda.arn
          role_arn        = module.events_invoke_role.arn
          dead_letter_arn = module.events_dlq.arn
          retry_policy    = { maximum_event_age_in_seconds = 3600, maximum_retry_attempts = 20 }
        }
      }
    }
  }
}
```
</details>

<details>
<summary><strong>5 · Input transformer (reshape the event before delivery)</strong></summary>

```hcl
module "events" {
  source = "git::https://github.com/microsoftexpert/terraform-aws-eventbridge?ref=v1.0.0"

  name = "casey-app-events"

  rules = {
    notify = {
      event_pattern = jsonencode({ source = ["casey.loans"] })

      targets = {
        sns = {
          arn      = module.notify_topic.arn
          role_arn = module.events_invoke_role.arn
          input_transformer = {
            input_paths    = { app = "$.detail.applicationId", state = "$.detail.status" }
            input_template = "\"Application <app> moved to <state>\""
          }
        }
      }
    }
  }
}
# Set at most one of input / input_path / input_transformer per target (validated).
```
</details>

<details>
<summary><strong>6 · ECS RunTask target (Fargate) under an invocation role</strong></summary>

```hcl
module "events" {
  source = "git::https://github.com/microsoftexpert/terraform-aws-eventbridge?ref=v1.0.0"

  name = "casey-batch-events"

  rules = {
    nightly-recon = {
      schedule_expression = "cron(0 3 * * ? *)" # legacy rule scheduling — prefer `schedules` for new work

      targets = {
        recon = {
          arn      = module.ecs_cluster.arn
          role_arn = module.events_ecs_invoke_role.arn # also needs PassRole on the task/exec roles
          ecs_target = {
            task_definition_arn = module.recon_task.arn
            launch_type         = "FARGATE"
            task_count          = 1
            network_configuration = {
              subnets         = module.vpc.private_subnet_ids
              security_groups = [module.recon_sg.id]
            }
          }
        }
      }
    }
  }
}
```
</details>

<details>
<summary><strong>7 · API connection (API key) + outbound API destination</strong></summary>

```hcl
module "events" {
  source = "git::https://github.com/microsoftexpert/terraform-aws-eventbridge?ref=v1.0.0"

  name = "casey-app-events"

  connections = {
    core-banking = {
      authorization_type = "API_KEY"
      auth_parameters = {
        api_key = { key = "x-api-key", value = var.core_banking_api_key } # from a sensitive source
      }
    }
  }

  api_destinations = {
    post-event = {
      connection_key      = "core-banking" # intra-module reference
      invocation_endpoint = "https://api.example.com/events"
      http_method         = "POST"
    }
  }
}
# EventBridge stores the API key in a service-managed Secrets Manager secret;
# its ARN is in the sensitive connection_secret_arns output.
```
</details>

<details>
<summary><strong>8 · OAuth client-credentials connection</strong></summary>

```hcl
module "events" {
  source = "git::https://github.com/microsoftexpert/terraform-aws-eventbridge?ref=v1.0.0"

  name = "casey-app-events"

  connections = {
    partner-api = {
      authorization_type = "OAUTH_CLIENT_CREDENTIALS"
      kms_key_identifier = module.events_kms.arn # encrypt the connection secret with a CMK
      auth_parameters = {
        oauth = {
          authorization_endpoint = "https://idp.example.com/oauth2/token"
          http_method            = "POST"
          client_parameters = {
            client_id     = var.partner_client_id
            client_secret = var.partner_client_secret # from a sensitive source
          }
          oauth_http_parameters = {
            body = [{ key = "scope", value = "events.write", is_value_secret = false }]
          }
        }
      }
    }
  }
}
```
</details>

<details>
<summary><strong>9 · EventBridge Scheduler schedule (rate, exact-time window)</strong></summary>

```hcl
module "events" {
  source = "git::https://github.com/microsoftexpert/terraform-aws-eventbridge?ref=v1.0.0"

  name = "casey-app-events"

  schedules = {
    hourly-sweep = {
      schedule_expression = "rate(1 hour)"
      kms_key_arn         = module.events_kms.arn
      # flexible_time_window defaults to OFF → fires at the exact time

      target = {
        arn             = module.sweep_lambda.arn
        role_arn        = module.scheduler_invoke_role.arn # trusts scheduler.amazonaws.com; PassRole required
        dead_letter_arn = module.events_dlq.arn
        retry_policy    = { maximum_retry_attempts = 5 }
      }
    }
  }
}
# Prefer `schedules` (EventBridge Scheduler) over rule schedule_expression for new scheduling work.
```
</details>

<details>
<summary><strong>10 · Cron schedule with timezone + auto-delete one-shot</strong></summary>

```hcl
module "events" {
  source = "git::https://github.com/microsoftexpert/terraform-aws-eventbridge?ref=v1.0.0"

  name = "casey-app-events"

  schedules = {
    quarter-close = {
      schedule_expression          = "cron(0 6 1 1,4,7,10 ? *)"
      schedule_expression_timezone = "America/New_York"
      action_after_completion      = "NONE"

      target = {
        arn      = module.close_sfn.arn
        role_arn = module.scheduler_invoke_role.arn
        input    = jsonencode({ run = "quarter-close" })
      }
    }
  }
}
```
</details>

<details>
<summary><strong>11 · EventBridge Pipe (SQS source → Lambda enrichment → Step Functions target)</strong></summary>

```hcl
module "events" {
  source = "git::https://github.com/microsoftexpert/terraform-aws-eventbridge?ref=v1.0.0"

  name = "casey-app-events"

  pipes = {
    intake-pipe = {
      role_arn   = module.pipe_role.arn # reads source, invokes enrichment + target
      source     = module.intake_queue.arn
      enrichment = module.enrich_lambda.arn
      target     = module.intake_sfn.arn

      source_parameters = {
        sqs_queue_parameters = { batch_size = 10, maximum_batching_window_in_seconds = 30 }
        filter_criteria      = { filters = [jsonencode({ body = { type = ["loan"] } })] }
      }

      target_parameters = {
        step_function_state_machine_parameters = { invocation_type = "FIRE_AND_FORGET" }
      }
    }
  }
}
```
</details>

<details>
<summary><strong>12 · Pipe with CloudWatch log configuration + CMK</strong></summary>

```hcl
module "events" {
  source = "git::https://github.com/microsoftexpert/terraform-aws-eventbridge?ref=v1.0.0"

  name = "casey-app-events"

  pipes = {
    stream-pipe = {
      role_arn           = module.pipe_role.arn
      source             = module.events_stream.arn # Kinesis stream
      target             = module.archive_bucket_writer.arn
      kms_key_identifier = module.events_kms.arn

      source_parameters = {
        kinesis_stream_parameters = { starting_position = "LATEST", batch_size = 100 }
      }

      log_configuration = {
        level                           = "ERROR"
        include_execution_data          = ["ALL"]
        cloudwatch_logs_log_destination = { log_group_arn = module.pipe_log_group.arn }
      }

      tags = { Pipe = "stream" } # merges over (and wins against) module tags
    }
  }
}
```
</details>

<details>
<summary><strong>13 · Bus-level dead-letter queue + log_config (NONE detail)</strong></summary>

```hcl
module "events" {
  source = "git::https://github.com/microsoftexpert/terraform-aws-eventbridge?ref=v1.0.0"

  name               = "casey-app-events"
  kms_key_identifier = module.events_kms.arn

  dead_letter_config = { arn = module.bus_dlq.arn } # bus-level DLQ for undeliverable events

  log_config = {
    level          = "ERROR"
    include_detail = "NONE" # keep PII out of EventBridge's own logs (default)
  }
}
```
</details>

<details>
<summary><strong>14 · Partner event bus (name == event_source_name)</strong></summary>

```hcl
module "partner_events" {
  source = "git::https://github.com/microsoftexpert/terraform-aws-eventbridge?ref=v1.0.0"

  # For a partner bus, name MUST equal event_source_name (validated).
  name              = "aws.partner/example.com/casey/abc123"
  event_source_name = "aws.partner/example.com/casey/abc123"
}
# The partner event source must already be associated/pending in the account.
```
</details>

<details>
<summary><strong>15 · End-to-end composition — KMS + roles + DLQ + bus with rules, pipe, and schedule</strong></summary>

```hcl
# Customer-managed CMK for event encryption
module "events_kms" {
  source = "git::https://github.com/microsoftexpert/terraform-aws-kms?ref=v1.0.0"
  alias  = "casey/eventbridge"
  # key policy allows events.amazonaws.com / scheduler.amazonaws.com / pipes.amazonaws.com kms:Decrypt + GenerateDataKey*
}

# Dead-letter queue for failed invocations (app-integration SQS module)
module "events_dlq" {
  source = "git::https://github.com/microsoftexpert/terraform-aws-sqs?ref=v1.0.0"
  name   = "casey-events-dlq"
  # queue policy allows events.amazonaws.com sqs:SendMessage
}

# Invocation role EventBridge assumes to call rule targets
module "events_invoke_role" {
  source = "git::https://github.com/microsoftexpert/terraform-aws-iam-role?ref=v1.0.0"
  name   = "casey-events-invoke"

  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Principal = { Service = "events.amazonaws.com" }, Action = "sts:AssumeRole" }]
  })

  inline_policies = {
    invoke = {
      policy = jsonencode({
        Version   = "2012-10-17"
        Statement = [{ Effect = "Allow", Action = ["lambda:InvokeFunction"], Resource = module.intake_lambda.arn }]
      })
    }
  }
}

# Role the pipe assumes (read source, invoke target)
module "pipe_role" {
  source = "git::https://github.com/microsoftexpert/terraform-aws-iam-role?ref=v1.0.0"
  name   = "casey-events-pipe"

  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Principal = { Service = "pipes.amazonaws.com" }, Action = "sts:AssumeRole" }]
  })
}

# This module — the complete routing fabric wired to everything above
module "events" {
  source = "git::https://github.com/microsoftexpert/terraform-aws-eventbridge?ref=v1.0.0"

  name               = "casey-loan-events"
  kms_key_identifier = module.events_kms.arn
  dead_letter_config = { arn = module.events_dlq.arn }

  rules = {
    application-submitted = {
      event_pattern = jsonencode({ source = ["casey.loans"], "detail-type" = ["ApplicationSubmitted"] })
      targets = {
        intake = {
          arn             = module.intake_lambda.arn
          role_arn        = module.events_invoke_role.arn
          dead_letter_arn = module.events_dlq.arn
          retry_policy    = { maximum_retry_attempts = 10 }
        }
      }
    }
  }

  pipes = {
    intake-pipe = {
      role_arn          = module.pipe_role.arn
      source            = module.intake_queue.arn
      target            = module.intake_sfn.arn
      source_parameters = { sqs_queue_parameters = { batch_size = 10 } }
    }
  }

  schedules = {
    nightly-recon = {
      schedule_expression = "cron(0 3 * * ? *)"
      kms_key_arn         = module.events_kms.arn
      target = {
        arn      = module.recon_sfn.arn
        role_arn = module.events_invoke_role.arn
      }
    }
  }

  tags = { Environment = "prod", DataClass = "restricted", Compliance = "glba" }

  # Ordering is implicit via the references above. The CMK / DLQ / target resource
  # policies must permit the EventBridge/Scheduler/Pipes principals before apply.
}
```
</details>

---

## 📥 Inputs

| Name | Type | Default | Description |
|---|---|---|---|
| `name` | `string` | — **required** | Custom event bus name. **FORCE-NEW.** 1–256 chars; must not be `default`. Partner bus: equal to `event_source_name`. |
| `description` | `string` | `null` | Human-readable bus description. |
| `event_source_name` | `string` | `null` | Partner event source the bus is created from. **FORCE-NEW.** Must equal `name` when set. |
| `kms_key_identifier` | `string` | `null` | CMK (ARN/id) for bus SSE-KMS; `null` → AWS-owned key. |
| `dead_letter_config` | `object({ arn })` | `null` | Bus-level DLQ (SQS) for undeliverable events. |
| `log_config` | `object({ level, include_detail })` | `null` | Bus log verbosity / payload inclusion. `include_detail` defaults `NONE` (PII safety). |
| `rules` | `map(object(...))` | `{}` | Rules keyed by name; each sets **exactly one** of `event_pattern` / `schedule_expression` and owns a `targets` map (≤ 5). |
| `connections` | `map(object(...))` | `{}` | API connections (API key / basic / OAuth) for API destinations. **Not taggable.** |
| `api_destinations` | `map(object(...))` | `{}` | Outbound HTTP destinations; **exactly one** of `connection_key` / `connection_arn`. **Not taggable.** |
| `schedules` | `map(object(...))` | `{}` | EventBridge Scheduler schedules; `flexible_time_window` defaults OFF; `target.role_arn` required. **Not taggable.** |
| `pipes` | `map(object(...))` | `{}` | EventBridge Pipes (source → enrichment → target) under `role_arn`. |
| `tags` | `map(string)` | `{}` | Tags for taggable resources (bus, rules, pipes); merge with `default_tags`. |

See `variables.tf` for full heredoc schemas and validation rules.

---

## 🧾 Outputs

| Name | Description |
|---|---|
| `id` | Event bus id (the bus name). |
| `arn` | Event bus ARN (cross-resource reference type). |
| `name` | Event bus name. |
| `rule_arns` | Map of rule name → rule ARN. |
| `rule_ids` | Map of rule name → rule id (event-bus-qualified). |
| `target_ids` | Map of `"<rule>::<target>"` → resolved `target_id`. |
| `connection_arns` | Map of connection name → ARN. |
| `connection_secret_arns` | Map of connection name → backing Secrets Manager secret ARN. **`sensitive`.** |
| `api_destination_arns` | Map of API destination name → ARN. |
| `schedule_arns` | Map of schedule name → Scheduler schedule ARN. |
| `pipe_arns` | Map of pipe name → pipe ARN. |
| `tags_all` | All bus tags incl. provider `default_tags`. |

---

## 🧠 Architecture Notes

- **ARN / ID formats:**
 - Bus: `arn:aws:events:<region>:<account>:event-bus/<name>` — `output.id` is the bus **name**, `output.arn` is the full ARN.
 - Rule: `arn:aws:events:<region>:<account>:rule/<bus>/<name>`; `rule_ids` are event-bus-qualified (`<bus>/<name>`).
 - Connection / API destination: `arn:aws:events:<region>:<account>:connection/<name>/<uuid>` and `.../api-destination/<name>/<uuid>`.
 - Schedule: `arn:aws:scheduler:<region>:<account>:schedule/<group>/<name>`. Pipe: `arn:aws:pipes:<region>:<account>:pipe/<name>`.
- **`arn` is the cross-resource reference type** throughout (cross-account event policies, IAM, KMS `aws:SourceArn` conditions).
- **Force-new fields:** `name` (bus, rules, schedules, pipes) and `event_source_name` force replacement. Renaming destroys and recreates the resource and anything referencing it by name.
- **`tags` ↔ `tags_all` ↔ `default_tags`:** `var.tags` is applied to the **taggable** resources only — the **bus, rules, and pipes**. Connections, API destinations, targets, and Scheduler schedules are **not taggable** in the AWS provider, so module tags do not reach them. `tags_all` (surfaced from the bus) is the provider-computed merge of resource tags over provider `default_tags`, with **resource tags winning** on key conflict. Per-item `tags` on rules/pipes merge over (and win against) module tags. `default_tags` is the caller's provider-block concern — never set inside this module.
- **Target flattening.** All rules' `targets` are merged into one `for_each` map keyed `"<rule>::<target>"`; each target carries hidden back-references (`_rule`, `_tid`) so it binds to its parent rule and derives a default `target_id` from the map key.
- **API-destination connection resolution.** Each destination resolves its `connection_arn` from an external ARN if supplied, otherwise from the intra-module connection by `connection_key` (`aws_cloudwatch_event_connection.this[key].arn`) — so destinations implicitly depend on their connection.
- **Connection secret lifecycle.** Creating a connection makes EventBridge provision a **service-managed Secrets Manager secret**; destroying the connection deletes it. The secret ARNs are emitted via the **`sensitive` `connection_secret_arns`** output; secret values supplied as inputs land in that secret (and in Terraform state — keep state encrypted).
- **`iam:PassRole` failures surface at apply** as `AccessDenied` on `PutTargets` / `CreateSchedule` / `CreatePipe`. Diagnose by checking the *passing identity's* `iam:PassRole` scope and the role's *trust policy* — not the target.
- **Eventual consistency.** Newly-created invocation roles and target/source resource policies may lag; a first apply can fail with `AccessDenied` that succeeds on retry once IAM/policy propagation completes.
- **Targets-per-rule cap (5)** is hard and non-adjustable; the module validates it at plan. Split across rules or use input transformers / fan-out.
- **Destroy ordering.** No ENI/NAT-style coupling here. A rule with `force_destroy = false` (default) fails to delete while it still has targets — Terraform removes targets first, so this is normally automatic; set `force_destroy = true` only to override. Connections delete their backing secret on destroy.
- **us-east-1.** EventBridge is **regional and provider-inherited** — **not** a us-east-1 global-service module.

---

## 🧱 Design Principles

Secure-by-default posture and every opt-out, explicitly:

| Posture | Default | Opt-out |
|---|---|---|
| Encryption at rest | SSE-KMS (CMK) when `kms_key_identifier` / `kms_key_arn` set; AWS-owned key otherwise | supply / omit the CMK |
| Bus log payload exposure | `log_config.include_detail = NONE` (keep PII out of EventBridge logs) | set `FULL` (document the exception) |
| Target failure handling | DLQ + retry policy first-class on every target and schedule | omit `dead_letter_arn` / `retry_policy` (discouraged) |
| Least-privilege invocation | every target / schedule / pipe runs under an explicit caller `role_arn`; no broad service role | n/a (roles are mandatory where the service requires one) |
| Scheduler flexible windows | `flexible_time_window.mode = OFF` (fire at exact time) | per-schedule `FLEXIBLE` + `maximum_window_in_minutes` |
| Connection secrets | auth stored/rotated in a service-managed Secrets Manager secret; `connection_secret_arns` is `sensitive`; values never logged | n/a |
| Rule deletion safety | `force_destroy = false` (destroy fails loudly if targets remain) | per-rule `force_destroy = true` |

Other principles:
- **One composite, one keystone.** The bus owns only what is meaningless without it — rules, targets, connections, API destinations, schedules, and pipes for an application boundary. Invocation roles, the CMK, target/source endpoints, and DLQs are referenced by `arn` so blast radius stays on the routing fabric.
- **`for_each`, never `count`,** for every child collection — keyed by stable caller strings so reorders don't churn the plan.
- **Deeply-typed `object` schemas** for rules/targets/connections/destinations/schedules/pipes — no `any`, no loose `map` for structured data; `optional` with baked-in defaults and `validation {}` on every closed value set.
- **Optional everything stays absent.** Connections, API destinations, schedules, pipes, and even rules default empty and render via `dynamic` blocks — nothing is created unless configured.
- **Primary outputs `id` + `arn`,** plus `name`, the per-collection ARN maps, and `tags_all`.

---

## 🚀 Runbook

```powershell
# Validate without backend or credentials
terraform init -backend=false
terraform validate
terraform fmt -check
```

> `plan` / `apply` require valid AWS credentials (profile / SSO / OIDC) resolved through the standard provider chain, plus a configured Region and the IAM actions listed above. Invocation roles, target/source resource policies, and the CMK key policy must already grant the EventBridge / Scheduler / Pipes principals, or apply fails with `AccessDenied`.

---

## 🧪 Testing

- `terraform init -backend=false && terraform validate` — schema + reference integrity.
- `terraform fmt -check` — canonical formatting.
- `terraform plan` against a sandbox account with pre-created invocation roles and a target Lambda/queue to confirm the bus, rules, targets, schedules, and pipes materialize.
- Assert `module.<name>.arn`, `rule_arns`, `pipe_arns`, `schedule_arns`, and `tags_all` in your root-module test harness.
- Validate the guard rails at plan: a rule with both/neither `event_pattern` and `schedule_expression`, more than 5 targets on a rule, a target with two of `input` / `input_path` / `input_transformer`, and an API destination with both/neither `connection_key` and `connection_arn` must all fail.

---

## 💬 Example Output

```text
module.events.aws_cloudwatch_event_bus.this: Creation complete after 2s [id=casey-loan-events]
module.events.aws_cloudwatch_event_rule.this["application-submitted"]: Creation complete after 1s
module.events.aws_cloudwatch_event_target.this["application-submitted::intake"]: Creation complete after 1s
module.events.aws_pipes_pipe.this["intake-pipe"]: Creation complete after 12s
module.events.aws_scheduler_schedule.this["nightly-recon"]: Creation complete after 1s

Outputs:
arn = "arn:aws:events:us-east-1:123456789012:event-bus/casey-loan-events"
id = "casey-loan-events"
name = "casey-loan-events"
rule_arns = { "application-submitted" = "arn:aws:events:us-east-1:123456789012:rule/casey-loan-events/application-submitted" }
pipe_arns = { "intake-pipe" = "arn:aws:pipes:us-east-1:123456789012:pipe/intake-pipe" }
tags_all = { "Compliance" = "glba", "DataClass" = "restricted", "Environment" = "prod" }
```

---

## 🔍 Troubleshooting

| Symptom | Likely cause | Fix |
|---|---|---|
| `AccessDeniedException` on `PutTargets` / `CreateSchedule` / `CreatePipe` | TF identity lacks `iam:PassRole` on the invocation role | Grant `iam:PassRole` on the role ARN with `iam:PassedToService` = the right service principal |
| Target never fires / events disappear | Invocation role doesn't trust the service principal or lacks invoke permission | Role must trust `events`/`scheduler`/`pipes`.amazonaws.com and allow `lambda:InvokeFunction` / `sqs:SendMessage` / `states:StartExecution` on the target |
| Plan error: *exactly one of event_pattern or schedule_expression* | A rule set both or neither | Set exactly one per rule |
| Plan error: *at most 5 targets per rule* | More than 5 targets on one rule | Split across rules or use input transformers / fan-out (cap is non-adjustable) |
| Plan error: *at most one of input, input_path, input_transformer* | Two input modes on one target | Pick one |
| Plan error: *exactly one of connection_key or connection_arn* | API destination set both or neither | Set exactly one |
| `ValidationException` on bus create | `name` is `default` or partner bus `name` ≠ `event_source_name` | Use a non-`default` custom name; for partner buses set `name == event_source_name` |
| First apply `AccessDenied`, succeeds on retry | IAM / target-policy eventual consistency | Re-apply once propagation completes; add `depends_on` on the role/policy if persistent |
| `KMSAccessDeniedException` / encryption error | CMK policy doesn't allow the service principal | Grant `events`/`scheduler`/`pipes`.amazonaws.com `kms:Decrypt` + `kms:GenerateDataKey*` (scope with `aws:SourceArn`) |
| Connection stuck / API destination 401/403 | Wrong `authorization_type` vs `auth_parameters`, or stale secret | Match the auth shape to the type; the backing Secrets Manager secret is rotated by EventBridge |
| Rule won't destroy | Rule still has targets and `force_destroy = false` | Normally Terraform removes targets first; set `force_destroy = true` only to override |
| Tag drift on every plan | A tag also set by provider `default_tags` with a different value | Let resource tags win, or remove the overlap from `default_tags` |
| Tags missing on a connection / API destination / schedule / target | Those resources are **not taggable** in the AWS provider | Expected — only the bus, rules, and pipes carry `tags` |

---

## 🔗 Related Docs

- [What Is Amazon EventBridge?](https://docs.aws.amazon.com/eventbridge/latest/userguide/eb-what-is.html)
- [EventBridge event buses](https://docs.aws.amazon.com/eventbridge/latest/userguide/eb-event-bus.html) · [Rules](https://docs.aws.amazon.com/eventbridge/latest/userguide/eb-rules.html) · [Targets](https://docs.aws.amazon.com/eventbridge/latest/userguide/eb-targets.html)
- [API destinations & connections](https://docs.aws.amazon.com/eventbridge/latest/userguide/eb-api-destinations.html)
- [EventBridge Scheduler](https://docs.aws.amazon.com/scheduler/latest/UserGuide/what-is-scheduler.html) · [EventBridge Pipes](https://docs.aws.amazon.com/eventbridge/latest/userguide/eb-pipes.html)
- [EventBridge quotas](https://docs.aws.amazon.com/eventbridge/latest/userguide/eb-quota.html)
- [Using resource-based policies / service roles for EventBridge](https://docs.aws.amazon.com/eventbridge/latest/userguide/eb-use-resource-based.html)
- Terraform: [`aws_cloudwatch_event_bus`](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_event_bus) · [`aws_cloudwatch_event_rule`](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_event_rule) · [`aws_cloudwatch_event_target`](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_event_target) · [`aws_cloudwatch_event_connection`](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_event_connection) · [`aws_cloudwatch_event_api_destination`](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_event_api_destination) · [`aws_scheduler_schedule`](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/scheduler_schedule) · [`aws_pipes_pipe`](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/pipes_pipe)
- Sibling modules: `terraform-aws-iam-role`, `terraform-aws-kms`, `terraform-aws-cloudwatch-log-group`, `terraform-aws-cloudtrail`
- Module internals: `SCOPE.md`

---

> 🧡 *"Infrastructure as Code should be standardized, consistent, and secure."*
