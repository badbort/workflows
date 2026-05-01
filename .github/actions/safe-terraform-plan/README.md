# safe-terraform-plan

Converts a binary `tfplan` (output of `terraform plan -out`) into a JSON file
with all values Terraform marked as sensitive replaced by `[REDACTED]`. Safe to
hand to downstream tooling like OPA, `conftest`, plan summarizers, or to upload
as a workflow artifact.

The action runs `terraform show -json` itself, so the caller must have
`terraform` on `PATH` (typically via `hashicorp/setup-terraform`).

It also fails fast if the plan's `format_version` major changes — that's a
signal Terraform may have introduced new sensitive markers we don't yet handle.

## Inputs

| name | required | default | description |
|---|---|---|---|
| `tfplan_file` | no | `tfplan` | Path to the binary tfplan file. |
| `artifact_name` | no | `terraform-plan-redacted` | Name of the uploaded artifact. |

## Outputs

| name | description |
|---|---|
| `plan_json_path` | Absolute path to the redacted JSON file (`<input>.redacted.json`). |

## Usage

```yaml
- uses: hashicorp/setup-terraform@v3

- name: terraform plan
  run: |
    terraform init
    terraform plan -out tfplan

- name: redact plan
  id: redact
  uses: ./.github/actions/safe-terraform-plan
  with:
    tfplan_file: tfplan

- name: OPA policy check
  run: opa eval --data policy/ --input ${{ steps.redact.outputs.plan_json_path }} 'data.terraform.deny'
```

## What gets redacted

Sensitivity is read from Terraform's own markers in the plan JSON:

- `resource_changes[*].change.before` / `after` — masked by the matching
  `before_sensitive` / `after_sensitive` structure.
- `output_changes[*]` — entire `before` / `after` redacted when `sensitive: true`,
  otherwise masked element-wise via `before_sensitive` / `after_sensitive`.
- `planned_values.outputs[*].value` — redacted when `sensitive: true`.
- `planned_values.root_module.resources[*].values` (recursing into
  `child_modules`) — masked by `sensitive_values`.
- `prior_state.values.*` — same shape as `planned_values`.
