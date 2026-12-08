# Instructions for coding agents

## Repository purpose

Maintain a reusable, synthetic Databricks-to-Fabric zero-copy demonstration. Azure Databricks remains the source of truth; the Fabric mirrored catalog exposes the source tables through OneLake shortcuts. Keep the published demo pattern and its limits clear.

## Data and privacy

- Keep all committed examples entirely synthetic. Do not introduce customer names, email addresses, other personal data, tenant or workspace identifiers, production endpoints, access tokens, SAS URLs, secrets, or copied portal screenshots.
- Use obvious placeholders such as `replace_with_demo_catalog`, `__WORKSPACE_ID__`, and `__MIRROR_ID__`; obtain environment-specific values at runtime, never from committed settings.
- Do not access or modify any live Databricks, Fabric, Azure, or Foundry resource while making routine repository changes. A documentation task or a successful dry run is not permission to deploy.
- Never work around source storage restrictions, expand role assignments, or change user permissions.

## Modeling and semantic invariants

- Preserve the seed's reproducible synthetic results: 8 customers, 16 sales, 9 monthly-segment snapshots, $19,600 revenue, 33 units, and 20 churned / 202 active customers summed across snapshots.
- Preserve the grain: sales are transaction-level; churn metrics are monthly and segment-level snapshots. Do not relate snapshot churn to individual customers or imply that summed snapshots are distinct people.
- Keep `fabric/model/definition/model.tmdl` parameterized with workspace and mirror placeholders. Preserve its shared OneLake expression and schema-aware Direct Lake partitions.
- Keep SQL, TMDL, instructions, illustrative results, and documentation consistent. Update the documented expected values and run the local checks when changing the seed.
- Do not create an ontology, report, dashboard, or production topology by inferring that the demo requires one.

## Working practices

- Make the smallest change that satisfies the task and preserve unrelated user changes.
- Keep setup reversible and non-destructive. The seed uses `CREATE TABLE IF NOT EXISTS`; do not silently replace it with destructive table recreation.
- Treat `fabric/create-model.ps1` as a deliberate, create-once operation. Preserve its preview-by-default behavior, explicit `-Apply` write gate, validation of IDs and operation status, and guidance to inspect the workspace before retrying an uncertain create. Do not add automatic deletion, overwrite, or blind retry behavior.
- Changes to the Fabric model definition are templates only: never commit live item IDs or generated deployment payloads.
- Keep images original and source-controlled as safe static assets (for example, accessible SVG diagrams), not images captured from a private workspace.
- Update the relevant README or scaling guide when setup, assumptions, limitations, or expected output changes. Prefer authoritative Microsoft Learn references for cloud behavior and call out preview features.

## Local validation

Before finishing:

1. Check Markdown relative links and verify the README links to this guidance.
2. Run `git diff --check`.
3. If editing seed or verification SQL, parse both dialects when `sqlglot` is available; optionally execute the synthetic seed and expected-output queries locally with DuckDB.
4. If editing the model-creation script or TMDL templates, run the script without `-Apply` using placeholder test GUIDs and verify that paths, parts, and replacements are valid. Do not pass `-Apply` unless the user specifically requests a live deployment.
5. Scan changed files for environment IDs, endpoints, secrets, customer-name fields, and copied screenshots before publishing.

Do not install tooling or add dependencies solely to perform these checks. Report validation that could not be run instead of claiming it passed.
