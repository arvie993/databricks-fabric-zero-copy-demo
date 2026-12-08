# Connect and verify Fabric IQ in Foundry

This demo uses one ordinary Foundry Prompt Agent with one Fabric IQ tool, backed by a **published Fabric Data Agent**. Both [Fabric IQ in Foundry](https://learn.microsoft.com/en-us/azure/foundry/agents/how-to/tools/fabric-iq) and [OneLake endpoint discovery](https://learn.microsoft.com/en-us/fabric/onelake/table-apis/endpoint-discovery-api) are preview features. Use a sandbox with synthetic data.

## Verify the connection

1. Complete the [model refresh and Data Agent setup](../README.md#set-up-the-demo). Select the semantic model as the Data Agent's only data source. If you edit the Data Agent's sources or instructions, publish again; Foundry calls the published version, not the draft.
2. In Foundry **Build > Tools**, choose **Fabric IQ (OneLake Catalog)** and select the published Data Agent. When configuring by API, discover `GET https://onelake.table.fabric.microsoft.com/api/v2/{workspaceId}/{dataAgentId}/endpoints` with an Azure Storage audience token. In the Data Agent item, select **Data Agent MCP** under the **Agent** engine with `published: true`, not the separately advertised **OneLake** storage MCP server.
3. Use the returned MCP URL for the tool and connection target and the returned `auth.audience` for the connection, not the Azure Storage discovery audience. Reuse the incoming Microsoft Entra user identity and keep the connection project-scoped. The calling user still needs access to the published Data Agent and its semantic model.
4. Add only this Fabric IQ tool to the demo Prompt Agent and paste the [Foundry prompt](../agents/foundry-prompt-agent.txt). For churn, ask for the model's `Churn Rate` measure and preserve it. Across the synthetic snapshots, its value is `20 / (202 + 20) = 0.090090...`, or **9.01%**. Dividing by active customers alone gives **9.90%**, which is not this measure.

## Run the smoke test

First run [the DAX baseline](../fabric/verify.dax) against the refreshed model. The smoke test uses all of the seed data, without date or segment filters. It expects **19,600 USD**, **16 transactions**, **33 units**, **202 active**, **20 churned**, and **9.01% weighted churn**. The customer counts are summed across snapshots, not distinct people.

From the repository root, using Python 3.10 or later and an Azure CLI user sign-in:

```powershell
az login
python -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r .\agents\requirements.txt

$projectEndpoint = Read-Host 'Foundry project endpoint (https://<resource>.services.ai.azure.com/api/projects/<project>)'
$agentName = Read-Host 'Foundry Prompt Agent name'
$workspaceId = Read-Host 'Fabric workspace GUID'
$dataAgentId = Read-Host 'Published Fabric Data Agent item GUID'

.\.venv\Scripts\python.exe .\agents\smoke_test.py `
  --project-endpoint $projectEndpoint --agent-name $agentName `
  --workspace-id $workspaceId --data-agent-id $dataAgentId
```

The script discovers the published Data Agent endpoint, checks that the latest Foundry version and its delegated connection target that endpoint, then sends two independent questions. Each must return a completed call from the configured Fabric IQ tool with a Data Agent answer and a final JSON response matching the seed metrics. It exits nonzero on disagreement, a failed call, or a version change during the check. It does not provision resources, request response storage, or print raw traces. The questions may incur model usage charges.

If the check fails, inspect the tool trace in the Foundry Playground with the same identity. A tool listing alone is not a data query. If the tool answer differs from DAX, check the published Data Agent's source, filters, and instructions. If the tool answer agrees with DAX but the final answer differs, check the Foundry prompt and percent conversion. If your policy requires tool approval, use the Playground to approve the call; the script doesn't grant approvals. Preview calls can also fail or time out, and a passing smoke test does not guarantee all future answers.
