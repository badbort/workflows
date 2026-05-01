# otel-resource-attributes

Generates an `OTEL_RESOURCE_ATTRIBUTES` value (and a JSON sidecar file) wiring
GitHub-derived metadata (commit SHA, repository, run id, ref) into OpenTelemetry
resource attributes. Designed to be consumed by `deploy-function-app` or any
step that sets app settings.

## Inputs

| name | required | default | description |
|---|---|---|---|
| `additional_attributes` | no | `""` | Newline-separated `key=value` attributes appended after the GitHub-derived ones. |
| `github_attributes` | no | `"true"` | Whether to include GitHub-derived attributes (`vcs.*`, `cicd.pipeline.*`). |

## Outputs

| name | description |
|---|---|
| `app_settings` | The full `OTEL_RESOURCE_ATTRIBUTES=...` argument string. |
| `app_settings_file` | Path to a JSON file containing the same setting (for `az functionapp config appsettings set --settings @file.json`). |
| `has_app_settings` | `"true"` if any attributes were emitted, `"false"` otherwise. |

## Usage

```yaml
- name: build OTEL attributes
  id: otel
  uses: ./.github/actions/otel-resource-attributes
  with:
    additional_attributes: |
      service.name=api
      service.version=${{ github.sha }}

- name: apply
  run: az functionapp config appsettings set --settings @${{ steps.otel.outputs.app_settings_file }} ...
```

## Attributes emitted

When `github_attributes: "true"` (default):

- `vcs.ref.head.revision` — `${{ github.sha }}`
- `vcs.repository.url.full` — `https://github.com/<repo>`
- `vcs.ref.head.name` — `${{ github.ref }}`
- `cicd.pipeline.run.id` — `${{ github.run_id }}`
- `cicd.pipeline.run.url.full` — link to the workflow run
