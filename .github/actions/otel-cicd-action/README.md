# OpenTelemetry CI/CD Trace Export

This action exports GitHub Actions workflow runs to any OTLP-compatible tracing endpoint.

It is derived from [step-security/otel-cicd-action](https://github.com/step-security/otel-cicd-action) and strips out vendor-specific subscription checks and sample assets so it can be used as an internal, vendor-neutral action. The upstream MIT license is retained in [LICENSE](./LICENSE).

Compliant with OpenTelemetry [CICD semconv](https://opentelemetry.io/docs/specs/semconv/attributes-registry/cicd/).

## Usage

### On workflow_run event

[workflow_run github documentation](<https://docs.github.com/en/actions/writing-workflows/choosing-when-your-workflow-runs/events-that-trigger-workflows#workflow_run>)

```yaml
on:
  workflow_run:
    workflows:
      # The name of the workflow(s) that triggers the export
      - "Build"
    types: [completed]

jobs:
  otel-cicd-actions:
    runs-on: ubuntu-latest
    steps:
      - uses: badbort/workflows/.github/actions/otel-cicd-action@main
        with:
          otlpEndpoint: https://example.com/otlp/v1/traces
          otlpHeaders: ${{ secrets.OTLP_HEADERS }}
          githubToken: ${{ secrets.GITHUB_TOKEN }}
          runId: ${{ github.event.workflow_run.id }}
```

### Inside an existing workflow

```yaml
jobs:
  build:
    # ... existing code
  otel-cicd-action:
    if: always()
    name: OpenTelemetry Export Trace
    runs-on: ubuntu-latest
    needs: [build] # must run when all jobs are completed
    steps:
      - name: Export workflow
        uses: badbort/workflows/.github/actions/otel-cicd-action@main
        with:
          otlpEndpoint: https://example.com/otlp/v1/traces
          otlpHeaders: ${{ secrets.OTLP_HEADERS }}
          githubToken: ${{ secrets.GITHUB_TOKEN }}
```

### `On workflow_run event` vs `Inside an existing workflow`

Both methods must be run when the workflow is completed, otherwise, the trace will be incomplete.

| Differences                                         | On workflow_run event | Inside an existing workflow |
| --------------------------------------------------- | --------------------- | --------------------------- |
| Shows in PR page                                    | No                    | Yes                         |
| Shows in Actions tab                                | Yes                   | Yes                         |
| Needs extra consideration to be run as the last job | No                    | Yes                         |
| Must be duplicated for multiple workflows           | No                    | Yes                         |

### Private Repository

If you are using a private repository, you need to set the following permissions in your workflow file.
It can be done at the global level or at the job level.

```yaml
permissions:
  contents: read # Required. To access the private repository
  actions: read # Required. To read workflow runs
  pull-requests: read # Optional. To read PR labels
  checks: read # Optional. To read run annotations
```

### Adding arbitrary resource attributes

You can use `extraAttributes` to set any additional string resource attributes.
Attributes are split on `,` and then each key/value is split on the first `=`.

```yaml
- name: Export workflow
  uses: badbort/workflows/.github/actions/otel-cicd-action@main
  with:
    otlpEndpoint: "CHANGE ME"
    otlpHeaders: "CHANGE ME"
    githubToken: ${{ secrets.GITHUB_TOKEN }}
    extraAttributes: "extra.attribute=1,key2=value2"
```

### Action Inputs

| name | description | required | default | example |
| --- | --- | --- | --- | --- |
| otlpEndpoint | The destination endpoint to export OpenTelemetry traces to. It supports `https://`, `http://` and `grpc://` endpoints. | true | | `https://example.com/otlp/v1/traces` |
| otlpHeaders | Comma-separated headers to add to the OpenTelemetry exporter. | true | | `Authorization=<access-token>` |
| otelServiceName | OpenTelemetry service name | false | `<The name of the exported workflow>` | `Build CI` |
| githubToken | The repository token with Workflow permissions. Required for private repos | false | | `${{ secrets.GITHUB_TOKEN }}` |
| runId | Workflow Run ID to Export | false | env.GITHUB_RUN_ID | `${{ github.event.workflow_run.id }}` |
| extraAttributes | Extra resource attributes to add to each span | false | | `extra.attribute=1,key2=value2` |

### Action Outputs

| name    | description                                 |
| ------- | ------------------------------------------- |
| traceId | The OpenTelemetry Trace ID of the root span |
