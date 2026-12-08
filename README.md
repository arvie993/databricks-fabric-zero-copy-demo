# Databricks to Fabric: a zero-copy analytics demo

Ask Microsoft Foundry about synthetic sales and churn. Azure Databricks owns the Delta tables; Fabric reads them through OneLake shortcuts, a Direct Lake semantic model defines the metrics, and a published Fabric Data Agent answers questions for Foundry. No pipeline copies the source tables into Fabric.

![Architecture: Databricks Delta tables feed a Fabric mirrored catalog through OneLake shortcuts, then a Direct Lake model, a Fabric Data Agent, and a Foundry Prompt Agent through Fabric IQ.](docs/images/architecture.svg)

## What you need

- **Azure Databricks** with Unity Catalog, a SQL warehouse, and an existing sandbox catalog where you can create a schema and tables. The metastore must allow external data access. The identity used by Fabric needs `USE CATALOG`, `USE SCHEMA`, `EXTERNAL USE SCHEMA`, and `SELECT` on the demo tables. Have your Unity Catalog admin scope those permissions to the demo.
- **Microsoft Fabric** with a workspace on supported capacity (paid F2+ or Fabric-enabled P1+ for this Foundry integration). You need permission to create items and connections. Keep the Data Agent and its source model on capacities in the same region, and check [Data Agent tenant settings](https://learn.microsoft.com/en-us/fabric/data-science/data-agent-tenant-settings).
- **Microsoft Foundry** with a project and deployed model in the same Microsoft Entra tenant. Check the [Fabric IQ prerequisites](https://learn.microsoft.com/en-us/azure/foundry/agents/how-to/tools/fabric-iq#prerequisites) for project roles, licensing, and regional availability. The caller needs read access to the published Data Agent and underlying semantic model.
- **Azure CLI and PowerShell 7** if you use the model creation script. The script uses your CLI sign-in; it does not take a client secret or token as a parameter.

The repository contains only synthetic records, instructions, and original illustrations. Use your own workspace and item IDs locally. Azure and Fabric capacity, compute, and model use may incur charges.

For safe repository changes and validation steps, see [AGENTS.md](AGENTS.md).

## Set up the demo

Choose **Use this template** in GitHub to create your own copy, or clone this repository. To keep the Fabric items together, create a workspace folder and move the mirror, model, and Data Agent into it after setup.

### 1. Seed Azure Databricks

Open [`databricks/seed.sql`](databricks/seed.sql) in the Databricks SQL editor. Replace `replace_with_demo_catalog` with your existing **sandbox** catalog and run all statements in order in the same SQL editor session. The script creates `zero_copy_demo` and three managed Delta tables. It leaves existing tables alone; choose a fresh sandbox catalog if those names are already taken.

| Delta table | Grain | Expected rows |
| --- | --- | ---: |
| `customers` | One row per synthetic numeric ID, with segment and region only | 8 |
| `sales` | One row per transaction, with product, units, and USD revenue | 16 |
| `churn_metrics` | One row per month and segment, with active and churned counts | 9 |

### Optional: expand the synthetic source data

[`databricks/append-medium-data.sql`](databricks/append-medium-data.sql) is an optional, insert-only expansion for the existing demo tables. Before running it, replace its catalog and schema placeholders, review the preflight counts, reserved ID ranges, and churn-month range, and confirm the tables have the documented columns. Starting from the seed's 8 customers, 16 sales, and 9 snapshots, it adds enough deterministic synthetic rows to reach **1,000 customers, 10,000 sales, and 36 monthly segment snapshots**. It uses `MERGE` to insert only missing keys, does not update or delete existing rows, and leaves any optional customer-name column unset. Re-running it is safe.

Afterward, wait for the mirrored catalog to sync, refresh the semantic model, and verify the live totals. The fixed answer values below describe the small starter seed and will differ after expansion.

### 2. Mirror the catalog into Fabric

In your Fabric workspace, select **New item > Mirrored Azure Databricks catalog**. Connect to your Databricks workspace, then select only `zero_copy_demo` and its three tables. For source storage that supports the standard shortcut path, leave the optional **Network Security** ADLS connection unset so the shortcuts can use Databricks-vended credentials. If your ADLS Gen2 storage is firewall protected, follow Microsoft's [network security setup](https://learn.microsoft.com/en-us/fabric/mirroring/azure-databricks-tutorial#enable-network-security-access-for-your-azure-data-lake-storage-gen2-account) instead. It has separate workspace identity and trusted access requirements.

Open the mirror's **SQL analytics endpoint** and run [`fabric/verify.sql`](fabric/verify.sql). Check the row counts and revenue before proceeding. Seeing table names in Fabric only proves that metadata synced; it does not prove that Fabric can read the Delta files.

### 3. Create and refresh the Direct Lake model

Get your Fabric **workspace ID** and **mirrored catalog item ID** from the Fabric portal or [List Items API](https://learn.microsoft.com/en-us/rest/api/fabric/core/items/list-items). Do not use the separate SQL analytics endpoint ID. In a PowerShell 7 terminal at the repository root:

```powershell
az login
$workspaceId = Read-Host 'Fabric workspace GUID'
$mirrorId = Read-Host 'Mirrored Azure Databricks catalog item GUID'

# Without -Apply, preview the TMDL definition payload locally. No sign-in required.
.\fabric\create-model.ps1 -WorkspaceId $workspaceId -MirrorId $mirrorId

# Create a new semantic model once. This does not update an existing model.
.\fabric\create-model.ps1 -WorkspaceId $workspaceId -MirrorId $mirrorId -Apply
```

The script points the [TMDL model](fabric/model/definition/model.tmdl) at your OneLake mirror. It creates an item named **Zero-Copy Sales and Churn** at the workspace root; use `-ModelName` to change its display name. If creation times out or returns an uncertain status, check the workspace or reported operation before running again.

In Fabric, run **Refresh now** on the new semantic model and wait for the initial refresh to succeed. Direct Lake refresh makes the current source snapshot available to the model; it does not create a second copy of the Databricks tables. For a model-level check, run [`fabric/verify.dax`](fabric/verify.dax) in a DAX query view connected to this model, or compare the measures with the expected results below.

### 4. Publish the Fabric Data Agent

[Create a Fabric Data Agent](https://learn.microsoft.com/en-us/fabric/data-science/how-to-create-data-agent) in the same workspace and select **Zero-Copy Sales and Churn** as its only data source. Paste the [Data Agent instructions](agents/fabric-data-agent.txt) in the instructions field. Ask for total revenue and transaction count, verify the result, and select **Publish**. Use the published item when connecting Foundry.

### 5. Connect a Foundry Prompt Agent

In Foundry, open your project. In **Build > Tools**, connect **Fabric IQ (OneLake Catalog)** and select the published **Fabric Data Agent**, not the semantic model or the catalog mirror. Use the connection option that reuses the incoming Microsoft Entra user identity and keep the connection project-scoped. Add the configured tool to a **Prompt Agent** using your model deployment and the [Foundry instructions](agents/foundry-prompt-agent.txt). If the portal flow differs, use the [Fabric IQ guide](https://learn.microsoft.com/en-us/azure/foundry/agents/how-to/tools/fabric-iq) to discover the Data Agent's MCP endpoint and attach the tool.

In the Playground, ask a question below and inspect the tool trace for a successful call to the Fabric Data Agent. Compare the answer with the model measures in [`fabric/verify.dax`](fabric/verify.dax). The [Fabric IQ setup and smoke test](docs/fabric-iq-foundry.md) shows how to verify the published endpoint, delegated connection, and sales and churn answers. This demo does not require a Fabric IQ Ontology, report, or dashboard.

## Run the demo

| Ask | Expected answer |
| --- | --- |
| What were total sales revenue, transaction count, and units sold in this demo? | **$19,600 USD**, **16 transactions**, **33 units** for January–March 2025 |
| Break down total sales revenue by customer segment. | **Mid-Market $8,200**, **SMB $6,200**, **Enterprise $5,200** |
| What was monthly churn by segment from January through March 2025? | Nine rows. For March: **Enterprise 2.50%**, **Mid-Market 13.79%**, **SMB 17.65%** |
| What was the overall churn rate across those months? | **9.01%**: 20 churned ÷ (202 active + 20 churned), summed across snapshots |

![Illustrative demo results: 19,600 dollars in sales, 16 transactions, 9.01 percent overall churn. Monthly churn rates are shown for Enterprise, Mid-Market, and SMB.](docs/images/example-results.svg)

The sales model joins transactions to Customer on the numeric key. Churn is deliberately separate: its month and segment describe aggregate snapshots, not individual customers. Churn rates are weighted by snapshot counts; active counts summed across months are not distinct customers.

## Take it to production scale

This repository is a small, single-catalog proof of concept—not an enterprise migration framework. For domain boundaries, capacity planning, identity, rollout, and operations, use the separate [Scaling this pattern](docs/scaling.md) guide. It explains when to keep the zero-copy approach, when it isn't a fit, and how to roll out safely without assuming an unmeasured Fabric SKU.

## Troubleshooting and cleanup

| Symptom | What to check |
| --- | --- |
| Mirror lists tables, but SQL fails to read them | Check Unity Catalog external data access, privileges on the connection identity, and the source storage networking mode. For Databricks-managed storage with a managed deny assignment, do not try to override it with broader Azure RBAC; use the documented shortcut authentication path. |
| Model exists, but measures are missing or blank | Check that the initial refresh succeeded. Verify that the source ID is the catalog mirror, not its SQL endpoint, and that all three tables are in `zero_copy_demo`. |
| Foundry answers without calling Fabric, or gets a permissions error | Check the selected tool, its trace, and the published item. Verify that the invoking identity can read the Data Agent and model. The project's connection alone does not grant Fabric access. |
| SQL source and agent numbers differ | Compare the time period and filters. Check that sales uses `Customer[Segment]` and churn uses `Churn Metrics[Segment]`, then refresh the semantic model and retest. |

To clean up, remove only the demo items in reverse order: Foundry agent and its dedicated connection, Fabric Data Agent, semantic model, and catalog mirror. Remove the three seeded Databricks tables and the demo schema only if you created them solely for this demo. Do not remove shared connections, catalogs, or access policies.

Inspired by [Unity Catalog Meets OneLake: A Blueprint for Zero-Copy Data, Fabric IQ, and Microsoft Foundry Agents](https://techcommunity.microsoft.com/blog/analyticsonazure/unity-catalog-meets-onelakea-blueprint-for-zero-copy-data-fabric-iq-and-microsof/4579742).
