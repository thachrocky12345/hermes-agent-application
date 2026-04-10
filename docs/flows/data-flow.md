Last Updated: 2026-04-10

# Data Flow — Ingestion, Processing, and Output

This diagram shows how data enters hermes-agent through all supported entry points, how it is validated and processed through the agent loop, and how results are persisted and returned. The same Pydantic-validated message format is used across all entry points.

```mermaid
flowchart TD
    subgraph Inputs["Data Entry Points"]
        A1["CLI Input\ncli.py / hermes_cli/"]
        A2["REST API Request\ngateway/ POST /v1/chat"]
        A3["Messaging Webhook\ngateway/platforms/"]
        A4["Batch File\nbatch_runner.py"]
        A5["Cron Schedule\ncron/"]
        A6["MCP Request\nmcp_serve.py"]
    end

    subgraph Validation["Input Validation"]
        B1["Pydantic Schema Validation\n(MessageInput, AgentConfig)"]
        B2["Credential Check\n(.env / config.yaml)"]
        B3["Tool Permission Check\ntools/approval.py"]
    end

    subgraph AgentLoop["Agent Processing Loop"]
        C1["Prompt Builder\nagent/prompt_builder.py"]
        C2["Context Compression\nagent/context_compressor.py"]
        C3["Model Routing\nagent/smart_model_routing.py"]
        C4["LLM API Call\nAnthropic / OpenAI"]
        C5{"Tool Call\nRequested?"}
        C6["Tool Execution\ntools/"]
        C7["Result Injection\n(tool_result → messages)"]
        C8["Final Response\n(text / structured)"]
    end

    subgraph Persistence["Persistence"]
        D1["Memory Store\nagent/memory_manager.py\n~/.hermes/memory/"]
        D2["Session Log\n~/.hermes/sessions/"]
        D3["Skill Updates\nskills/"]
        D4["Trajectory\nagent/trajectory.py"]
    end

    subgraph Outputs["Output Delivery"]
        E1["CLI Display\nrich / prompt_toolkit"]
        E2["SSE Stream\ngateway/ streaming response"]
        E3["Platform Message\nTelegram / Discord / Slack"]
        E4["Batch Output File\nbatch_runner.py"]
        E5["MCP Response"]
    end

    A1 & A2 & A3 & A4 & A5 & A6 --> B1
    B1 --> B2 --> B3

    B3 --> C1
    C1 --> C2 --> C3 --> C4
    C4 --> C5

    C5 -- Yes --> C6 --> C7 --> C4
    C5 -- No --> C8

    C6 --> D1
    C8 --> D2
    C8 --> D4

    C4 -.->|"Skill improvement"| D3

    C8 --> E1
    C8 --> E2
    C8 --> E3
    C8 --> E4
    C8 --> E5
```
