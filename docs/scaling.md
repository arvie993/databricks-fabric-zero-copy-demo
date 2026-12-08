# Scaling the Databricks-to-Fabric pattern

This guide extends the [zero-copy demo](../README.md) to a portfolio of governed data products and consumers. It is an architecture and rollout guide, not a bulk-migration script or blanket compatibility guarantee. Confirm product capabilities, regional availability, quotas, security requirements, and licensing for your own tenant before automating onboarding.

## What scales—and what does not

Mirrored Azure Databricks catalogs mirror Unity Catalog metadata into Fabric and expose selected source tables through OneLake shortcuts. Fabric reads Delta data in place; this pattern avoids landing a second copy in Fabric. Metadata synchronization and source-data access are separate: validate actual queries after metadata appears.

This is **zero-copy query access, not an ETL conversion or source retirement**. The Unity Catalog metastore, Databricks workspaces, Delta files, write workloads, and source governance continue to matter. Databricks owns writes; mirrored tables are read-only in Fabric. Fabric query processing still consumes Fabric capacity; querying the source and operating Databricks still incur their own workload costs. Measure and budget both sides.

Choose the pattern per data product:

| Requirement | Start with | Validate before adopting |
| --- | --- | --- |
| Fabric needs read access to Unity Catalog managed Delta tables; Databricks remains the system of record. | Mirrored Azure Databricks catalog and OneLake shortcuts. | Supported table types, source external-data access, source storage reachability, and Fabric region support. |
| Consumers need a local, persistent Fabric data product, transformations, or integration across source systems. | Land, transform, and own the data in Fabric with the appropriate Lakehouse, Warehouse, or pipeline architecture. | Freshness, duplicate-data ownership, incremental processing, lineage, reconciliation, and storage costs. |
| The source cannot be reached through supported mirroring and shortcut paths, or access must cross an incompatible network or governance boundary. | Stop and design a supported ingestion or sharing path with platform and security owners. | Never bypass source-managed storage restrictions or assume a second data connector removes them. |

As documented for [Databricks mirrored-catalog limitations](https://learn.microsoft.com/en-us/fabric/mirroring/azure-databricks-limitations), tables with row-level security or column-level masking policies, Lakehouse-federated tables, Delta Sharing tables, and views aren't supported by that mirroring item. Re-check the current support matrix for the exact table type, region, networking setup, and authentication mode. Do not silently drop unsupported objects from a production inventory.

## Design domains before deploying mirrors

Use the **business data product and its owner** as the onboarding unit—not an individual table, notebook, Fabric report, or consumer. Create an inventory before choosing topology.

| Inventory field | Example questions |
| --- | --- |
| Owner and domain | Which team owns the catalog, and who approves access and schema changes? |
| Catalog and schema | Which Unity Catalog catalog and schemas are in scope? Is the namespace reserved for this product? |
| Tables and support | Which physical Delta tables are required? Are any views, policies, external or federated tables, or unsupported types in scope? |
| Contract and grain | What is each table's grain, key, update cadence, schema-change policy, and deletion policy? |
| Consumers | Which Fabric workspaces, semantic models, reports, and agents actually need access? |
| Security and residency | Which user groups may see which columns and rows? Do geography, tenant, network, retention, or audit requirements change the design? |
| Service objectives | How fresh does data need to be? What peak interactive concurrency, response time, availability, and support window are expected? |

Use Unity Catalog catalogs to reflect durable ownership, environment, and isolation boundaries. Start with one Fabric mirrored catalog item per deliberately scoped source catalog and a table inclusion policy for approved data products; split further when ownership, permissions, regions, or operational objectives require it. A convenient folder is not a security or capacity boundary. Keep dev, test, and production workspaces, connections, models, and agent identities distinct where promotion and access isolation require it.

For **workloads that are being replatformed into Lakehouses**—a different pattern from this demo's mirrored catalog—do not automatically consolidate multiple source catalogs into one Lakehouse. The migration default is **one schema-enabled Fabric Lakehouse per Unity Catalog catalog** to preserve `schema.table`. Deviate only after checking namespace collisions and deciding a documented naming policy.

## Build a least-privilege access model

1. Provision principals and groups through your organization’s identity provider. Prefer centrally managed groups and supported automation identities over individual grants. Assign owners and operational responsibility before publishing.
2. Verify metastore external-data access and grant the mirroring connection only the documented catalog, schema, external-use, and table-read privileges required for the selected tables. Scope grants to the product. The required Unity Catalog privileges vary by the documented connection flow; verify them against the current [Databricks mirroring tutorial](https://learn.microsoft.com/en-us/fabric/mirroring/azure-databricks-tutorial).
3. Configure storage firewall, trusted workspace access, and workspace identity requirements according to the actual storage topology. If storage is firewall protected, verify Fabric workspace identity and network reachability explicitly. Do not grant broad storage roles as a workaround for a Databricks-managed deny assignment.
4. Grant Fabric readers access only to the required workspace items and OneLake tables. Validate positive **and negative** access: an authorized test identity can query approved data, while an unauthorized identity cannot. Mirroring or configuring an agent does not confer source-data access.
5. Keep Foundry connections project-scoped. The effective identity is the identity configured for the Fabric IQ connection; test with the real calling and runtime identities. Check the latest [Fabric IQ security, setup, and data-flow notes](https://learn.microsoft.com/en-us/azure/foundry/agents/how-to/tools/fabric-iq) before moving organizational data across service or geographic boundaries.
6. Treat prompts, conversation histories, and generated results as data outputs. Apply tenant policy, responsible-AI reviews, audit, retention, privacy, and compliance controls before expanding to production consumers.

Keep field-level security explicit. Do not mirror a table that applies Unity Catalog row-level or column-masking policies and assume the policy transfers: those policy-protected tables are listed as unsupported. If the required boundary can't be represented and tested using a supported Fabric security model, route that data to an approved alternative instead.

## Onboard in repeatable, reversible waves

Maintain a small **data-product manifest** in source control or an approved catalog. Record source catalog and selected schemas/tables, data owner, consumer groups, expected grain and checks, region, workspace/item references, identity reference (never its secret), and freshness/access objectives. Store environment-specific IDs in your deployment environment or secret store, not in this repository.

Promote one product at a time through development, test, and production:

1. **Inventory and qualify.** Compare every candidate table to current service limitations, identity and network prerequisites, owner approvals, and a sample of representative data. Write down exceptions and choose an alternate architecture rather than silently skipping them.
2. **Provision the approved slice.** Use the supported Fabric workflow to create or configure the mirror and continuously synchronized metadata for the chosen schemas. Automate only supported API operations after validating their status, retry semantics, idempotency, and licensing in a non-production workspace. Avoid blind retries on non-idempotent creates; list items first to detect completed-but-unacknowledged writes.
3. **Prove the source-to-Fabric contract.** Compare row counts, aggregate totals, date ranges, nulls, keys, decimal precision, and permissions for representative source and mirror queries. Test source writes and observe the actual metadata and data visibility delay. Establish measured baselines; metadata sync alone is not a data-quality check or a freshness commitment.
4. **Publish a curated consumer surface.** Build a Direct Lake semantic model with confirmed source columns, numeric keys, documented grain, explicit measures, and one-directional relationships. Separate facts at different grains: do not join periodic snapshots to transaction-level facts without a business-defined model. Refresh and query the model before attaching a Data Agent.
5. **Promote by approval.** Have data owners, Fabric platform administrators, security, and business users review access, metric reconciliation, latency, cost, instructions, and rollback. Record the model and agent versions, workspace, connection identity, approvals, and test evidence for each environment.

Fabric supports Git integration and deployment pipelines for supported item definitions, but do not assume every mirrored catalog, connection, data-agent configuration, or Foundry integration item promotes identically. Check current per-item lifecycle support and how environment-specific source IDs are rebound before designing promotion. Keep the demo's explicit, create-once model script as an example; it is **not** an idempotent multi-environment deployment engine. Inventory current items and approved connections before every production write.

## Keep semantic and agent scopes intentional

Treat the semantic model—not a raw mirrored catalog with thousands of unrelated tables—as the stable business contract for analytical questions. Maintain approved vocabularies, measure definitions and formats, table/column descriptions, key relationships, and question-to-measure verification cases with the model's owners. Version and test breaking grain, schema, definition, or security changes as consumer-visible changes.

A Fabric Data Agent can currently use **up to five data sources**. The published product guide also describes selection of the relevant tables and explicit instructions to help route questions across sources. Use a domain-aligned agent or curated model instead of making one assistant enumerate an entire enterprise catalog. If broad multi-domain orchestration is required, define clear ownership, routing, access, and failure handling between domain surfaces.

Use agents for small, bounded analytical questions—not bulk extraction, exhaustive records, or a substitute for a governed API. Confirm the current response and query limits in the [Fabric Data Agent guide](https://learn.microsoft.com/en-us/fabric/data-science/concept-data-agent). Add a golden set of representative questions for every metric and critical filter; compare returned results to known model queries on each prompt, model, instruction, or schema change. Check the tool trace to prove it queried the intended Fabric connection.

Use [Fabric IQ with Foundry](https://learn.microsoft.com/en-us/azure/foundry/agents/how-to/tools/fabric-iq) where its current preview status, identity model, regional availability, compliance boundary, and feature support are acceptable. A Foundry agent should be able to say that data or a tool is unavailable instead of inventing an answer. Do not advertise a prototype's agent or preview connection as a production service-level guarantee.

## Size, isolate, and monitor from evidence

There is **no reliable Fabric SKU or concurrency threshold to copy from this small demo**. Fabric capacity is shared compute for its workloads. Follow Microsoft's [capacity-sizing workflow](https://learn.microsoft.com/en-us/fabric/enterprise/plan-capacity): benchmark the individual workload, observe the Capacity Metrics app under representative concurrent usage, review timepoints and throttling, then size and repeat the workload test after each change. Include peak concurrency and interactive as well as scheduled consumption.

Track Fabric and Databricks separately, then correlate them by product and interval:

| Layer | What to observe |
| --- | --- |
| Databricks source | Query health and latency, SQL warehouse consumption, Delta table and schema changes, access denials, metastore external-access status, and storage/network health. |
| Catalog mirror | Metadata-sync health, selected-table coverage, last observed changes, source-to-Fabric read errors, and end-to-end freshness sampled at peak and off-peak times. Mirroring publishes [workspace monitoring logs](https://learn.microsoft.com/en-us/fabric/mirroring/monitor); use current per-item monitoring views and logs for the particular item. |
| Fabric capacity | Capacity Metrics app utilization, item-level CU consumption, interactive versus background workload patterns, query latency, throttling, and cross-workspace contention. Isolate latency-sensitive workspaces onto a separate capacity only when evidence or governance requirements justify it. |
| Semantic model | Initial and subsequent refresh outcomes, schema compatibility, Direct Lake query response, relationship and measure validation, and consumer-visible changes. |
| Agent and connection | Authentication failures, authorized and denied identity tests, tool-selection rate, successful tool traces, answer correctness, refusal behavior, latency, and model/service costs. Redact sensitive query content in telemetry. |

Set business SLOs from these measurements, not from assumptions that mirroring always propagates immediately. Define alert thresholds, service ownership, escalation, acceptable staleness, and a consumer-facing fallback when a source, model, capacity, or agent tool is unavailable.

## Practical rollout checklist

- [ ] Named data-product owner and support owner; in-scope catalogs, schemas, tables, region, and consumer set recorded.
- [ ] Current supported table types and network/authentication prerequisites verified for this source.
- [ ] Unity Catalog, storage, Fabric, semantic-model, and agent permissions reviewed separately.
- [ ] Representative source and mirror aggregates match; freshness observed through source writes.
- [ ] Model grain, relationships, measures, and security checked against approved results.
- [ ] Foundry / Data Agent permissions verified for intended users and negative-access cases.
- [ ] Development-to-production promotion, environment rebinding, rollback, and duplicate-create prevention tested.
- [ ] Fabric and Databricks cost, latency, capacity contention, alerting, and failure ownership baselined.
- [ ] Preview, regional availability, data-residency, privacy, and service-term reviews approved where applicable.

## Microsoft references

- [Mirror an Azure Databricks catalog in Fabric](https://learn.microsoft.com/en-us/fabric/mirroring/azure-databricks)
- [Set up Fabric mirroring from Azure Databricks](https://learn.microsoft.com/en-us/fabric/mirroring/azure-databricks-tutorial)
- [Azure Databricks mirroring limitations and supported regions](https://learn.microsoft.com/en-us/fabric/mirroring/azure-databricks-limitations)
- [Monitor mirrored database replication](https://learn.microsoft.com/en-us/fabric/mirroring/monitor)
- [Unity Catalog best practices](https://learn.microsoft.com/en-us/azure/databricks/data-governance/unity-catalog/best-practices)
- [Fabric capacity sizing](https://learn.microsoft.com/en-us/fabric/enterprise/plan-capacity)
- [Fabric Data Agent concepts and configuration](https://learn.microsoft.com/en-us/fabric/data-science/concept-data-agent)
- [Connect Microsoft Foundry agents with Fabric IQ (preview)](https://learn.microsoft.com/en-us/azure/foundry/agents/how-to/tools/fabric-iq)
