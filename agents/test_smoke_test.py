import json
import unittest
from types import SimpleNamespace
from uuid import UUID

from smoke_test import CHECKS, CheckFailed, published_server, verify_answer


class SmokeTest(unittest.TestCase):
    def test_discovery_uses_published_agent_not_storage(self):
        item_id = UUID(int=1)
        agent = {
            "name": "Agent",
            "published": True,
            "mcpServers": [{"name": "Data Agent MCP", "url": "https://example.invalid/agent"}],
        }
        discovery = {"items": [{
            "id": str(item_id),
            "platformType": "DataAgent",
            "engines": [
                {"name": "OneLake", "mcpServers": [{"name": "OneLake MCP", "url": "https://example.invalid/storage"}]},
                agent,
            ],
        }]}
        self.assertEqual(published_server(discovery, item_id), "https://example.invalid/agent")
        agent["published"] = False
        with self.assertRaisesRegex(CheckFailed, "published"):
            published_server(discovery, item_id)

    def churn_response(self):
        expected = CHECKS[1][2]
        call = SimpleNamespace(
            type="mcp_call", server_label="fabric", status="completed", error=None,
            output='{"response":"The weighted Churn Rate is 0.09009009009009009."}',
        )
        return SimpleNamespace(status="completed", output=[call], output_text=json.dumps(expected)), expected

    def test_accepts_expected_weighted_churn_after_data_agent_call(self):
        response, expected = self.churn_response()
        verify_answer(response, "fabric", expected)

    def test_rejects_active_only_denominator(self):
        response, expected = self.churn_response()
        response.output_text = '{"active":202,"churned":20,"churn_percent":9.90}'
        with self.assertRaisesRegex(CheckFailed, "churn_percent"):
            verify_answer(response, "fabric", expected)

    def test_rejects_correct_numbers_without_expected_data_agent_answer(self):
        for change in (
            {"type": "mcp_list_tools"},
            {"server_label": "other"},
            {"error": "request failed"},
            {"output": '{"response":""}'},
        ):
            with self.subTest(change=change):
                response, expected = self.churn_response()
                vars(response.output[0]).update(change)
                with self.assertRaisesRegex(CheckFailed, "No completed call"):
                    verify_answer(response, "fabric", expected)


if __name__ == "__main__":
    unittest.main()
