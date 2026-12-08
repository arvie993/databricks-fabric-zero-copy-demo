import argparse
import json
import re
import sys
from uuid import UUID

import httpx
from azure.ai.projects import AIProjectClient
from azure.ai.projects.models import FabricIQPreviewTool, PromptAgentDefinition
from azure.core.exceptions import AzureError
from azure.identity import AzureCliCredential
from openai import APIError
from openai.types.responses import Response


CHECKS = (
    (
        "Sales",
        "What are total sales revenue in USD, transaction count, and units sold across all demo data? "
        "Ask the Fabric Data Agent for the model measures. Reply with only a JSON object with numeric "
        "keys revenue_usd, transactions, and units (no citations or Markdown).",
        {"revenue_usd": 19600, "transactions": 16, "units": 33},
    ),
    (
        "Churn",
        "What were the summed active and churned customer counts and the overall weighted churn rate "
        "across all demo snapshots? Ask the Fabric Data Agent for the named Churn Rate measure. "
        "Reply with only a JSON object with numeric fields active, churned, and churn_percent. "
        "Return churn_percent in percentage points rounded to two decimals, without a percent sign or Markdown.",
        {"active": 202, "churned": 20, "churn_percent": 9.01},
    ),
)


class CheckFailed(Exception):
    pass


def published_server(discovery: dict, item_id: UUID) -> str:
    urls = [
        server["url"]
        for item in discovery.get("items", [])
        if item.get("platformType") == "DataAgent" and item.get("id", "").lower() == str(item_id)
        for engine in item.get("engines", [])
        if engine.get("name") == "Agent" and engine.get("published") is True
        for server in engine.get("mcpServers", [])
        if server.get("name") == "Data Agent MCP" and server.get("url")
    ]
    if len(urls) != 1:
        raise CheckFailed("Discovery did not return exactly one published Data Agent MCP endpoint.")
    return urls[0]


def discover_server(credential: AzureCliCredential, workspace_id: UUID, item_id: UUID) -> str:
    token = credential.get_token("https://storage.azure.com/.default").token
    response = httpx.get(
        f"https://onelake.table.fabric.microsoft.com/api/v2/{workspace_id}/{item_id}/endpoints",
        headers={"Authorization": f"Bearer {token}", "Accept": "application/json"},
        follow_redirects=False,
        timeout=30,
    )
    if response.status_code != 200:
        raise CheckFailed(f"OneLake endpoint discovery returned HTTP {response.status_code}.")
    try:
        discovery = response.json()
    except ValueError as error:
        raise CheckFailed("OneLake endpoint discovery did not return JSON.") from error
    if not isinstance(discovery, dict):
        raise CheckFailed("OneLake endpoint discovery did not return a JSON object.")
    return published_server(discovery, item_id)


def verify_connection(project: AIProjectClient, definition: PromptAgentDefinition, server_url: str) -> str:
    if definition.get("harness") or len(definition.tools or []) != 1:
        raise CheckFailed("Expected an ordinary Prompt Agent with only the Fabric IQ tool.")
    tool = definition.tools[0]
    if not isinstance(tool, FabricIQPreviewTool) or not tool.server_label or not tool.project_connection_id:
        raise CheckFailed("Expected a labeled Fabric IQ tool with a project connection.")
    reference = tool.project_connection_id
    connection = project.connections.get(reference.rsplit("/", 1)[-1], include_credentials=False)
    if (
        connection.type != "RemoteTool"
        or connection.credentials is None
        or connection.credentials.type != "UserEntraToken"
        or ("/" in reference and reference.casefold() != connection.id.casefold())
        or connection.target != server_url
        or (tool.server_url is not None and tool.server_url != server_url)
    ):
        raise CheckFailed("The Fabric IQ tool and delegated connection must target the published Data Agent.")
    return tool.server_label


def has_data_agent_answer(output: str) -> bool:
    try:
        payload = json.loads(output)
    except json.JSONDecodeError:
        return False
    if not isinstance(payload, dict) or payload.get("error"):
        return False
    answer = payload.get("response")
    return isinstance(answer, str) and bool(answer.strip())


def verify_answer(response: Response, server_label: str, expected: dict[str, int | float]) -> None:
    if response.status != "completed":
        raise CheckFailed("Foundry did not complete the response.")
    if not any(
        item.type == "mcp_call"
        and item.server_label == server_label
        and item.status == "completed"
        and item.error is None
        and item.output
        and has_data_agent_answer(item.output)
        for item in response.output
    ):
        raise CheckFailed("No completed call with an answer from the configured Fabric Data Agent.")
    try:
        answer = json.loads(response.output_text)
    except json.JSONDecodeError as error:
        raise CheckFailed("Foundry did not return the requested JSON object.") from error
    if not isinstance(answer, dict) or answer.keys() != expected.keys():
        raise CheckFailed("Foundry's JSON fields do not match the requested metrics.")
    for field, value in expected.items():
        if type(answer[field]) not in (int, float) or answer[field] != value:
            raise CheckFailed(f"{field} did not match the expected numeric value {value}.")


def service_error(error: Exception) -> str:
    status = getattr(error, "status_code", None)
    return f"HTTP {status}" if status else type(error).__name__


def run_checks(args: argparse.Namespace) -> int:
    with AzureCliCredential(process_timeout=30) as credential, AIProjectClient(
        endpoint=args.project_endpoint.rstrip("/"), credential=credential, allow_preview=True, retry_total=0
    ) as project:
        server = discover_server(credential, args.workspace_id, args.data_agent_id)
        latest = project.agents.get(args.agent_name).versions.latest
        if latest is None or not isinstance(latest.definition, PromptAgentDefinition):
            raise CheckFailed("No latest Prompt Agent version was found.")
        label = verify_connection(project, latest.definition, server)
        failed = False
        with project.get_openai_client(agent_name=args.agent_name, timeout=115, max_retries=0) as client:
            for name, question, expected in CHECKS:
                try:
                    response = client.responses.create(input=question, store=False)
                    verify_answer(response, label, expected)
                except (CheckFailed, APIError) as error:
                    detail = str(error) if isinstance(error, CheckFailed) else service_error(error)
                    print(f"{name}: FAIL ({detail})", file=sys.stderr, flush=True)
                    failed = True
                else:
                    print(f"{name}: PASS (Fabric Data Agent call and expected metrics)", flush=True)
        current = project.agents.get(args.agent_name).versions.latest
        if current is None or current.version != latest.version:
            raise CheckFailed("The latest Foundry version changed during the check; run it again.")
        return int(failed)


def guid(value: str) -> UUID:
    try:
        return UUID(value)
    except ValueError as error:
        raise argparse.ArgumentTypeError("expected a Fabric GUID") from error


def main() -> int:
    parser = argparse.ArgumentParser(description="Check the synthetic Foundry/Fabric IQ demo.")
    parser.add_argument("--project-endpoint", required=True)
    parser.add_argument("--agent-name", required=True)
    parser.add_argument("--workspace-id", type=guid, required=True)
    parser.add_argument("--data-agent-id", type=guid, required=True)
    args = parser.parse_args()
    if not re.fullmatch(
        r"https://[a-z0-9-]+\.services\.ai\.azure\.com/api/projects/[a-z0-9_-]+/?",
        args.project_endpoint,
        re.IGNORECASE,
    ):
        parser.error("use a public Foundry project endpoint, not a model or agent endpoint")
    try:
        return run_checks(args)
    except (CheckFailed, AzureError, httpx.HTTPError, APIError) as error:
        detail = str(error) if isinstance(error, CheckFailed) else service_error(error)
        print(f"Smoke test: FAIL ({detail})", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
