Last Updated: 2026-04-10

# Architecture

## Overview

Hermes-agent is a self-improving AI agent framework built by Nous Research. It enables users to run a powerful AI agent locally or in the cloud that can execute tools, manage memory, improve its own skills from experience, and communicate across multiple messaging platforms. The agent supports both Anthropic and OpenAI-compatible LLMs and exposes an OpenAI-compatible REST API for integration with any chat frontend.

---

## Tech Stack

| Category | Technologies |
|----------|-------------|
| **Language** | Python 3.11+ |
| **LLM APIs** | Anthropic (`anthropic >=0.39`), OpenAI (`openai >=2.21`) |
| **HTTP** | `httpx >=0.28`, `requests >=2.33`, `aiohttp >=3.13` |
| **Validation** | `pydantic >=2.12` |
| **CLI / Display** | `prompt_toolkit >=3.0`, `rich >=14.3`, `fire >=0.7` |
| **Config** | `pyyaml >=6.0`, `python-dotenv >=1.2`, `jinja2 >=3.1` |
| **Retry / Resilience** | `tenacity >=9.1` |
| **Web / Search** | `exa-py >=2.9`, `firecrawl-py >=4.16`, `parallel-web >=0.4` |
| **Image Generation** | `fal-client >=0.13` |
| **TTS** | `edge-tts >=7.2` |
| **Auth** | `PyJWT[crypto] >=2.12` |
| **Messaging** | `python-telegram-bot >=22.6`, `discord.py >=2.7`, `slack-bolt >=1.18`, `aiohttp >=3.13` |
| **Scheduling** | `croniter >=6.0` |
| **MCP** | `mcp >=1.2` |
| **Cloud Execution** | `modal >=1.0` (optional), `daytona >=0.148` (optional) |
| **Dev / Test** | `pytest >=9.0`, `pytest-asyncio`, `pytest-xdist`, `debugpy` |

---

## System Layers

```
┌─────────────────────────────────────────────────────────────┐
│                        Entry Points                         │
│   cli.py  |  run_agent.py  |  batch_runner.py  |  cron/    │
│   gateway/ (Telegram/Discord/Slack/...)  |  mcp_serve.py   │
├─────────────────────────────────────────────────────────────┤
│                       Core Agent                            │
│   agent/anthropic_adapter.py  (main loop)                  │
│   agent/prompt_builder.py     (context assembly)           │
│   agent/context_compressor.py (long-context handling)      │
│   agent/smart_model_routing.py (model selection)           │
│   agent/memory_manager.py     (persistent memory)          │
│   agent/skill_commands.py     (skill system)               │
│   agent/error_classifier.py   (error handling)             │
│   agent/retry_utils.py        (tenacity-based retries)     │
│   agent/rate_limit_tracker.py (quota management)           │
├─────────────────────────────────────────────────────────────┤
│                       Tool Layer                            │
│   tools/file_tools.py         tools/web_tools.py           │
│   tools/terminal_tool.py      tools/browser_tool.py        │
│   tools/image_generation_tool.py  tools/tts_tool.py        │
│   tools/mcp_tool.py           tools/delegate_tool.py       │
│   tools/memory_tool.py        tools/todo_tool.py           │
├─────────────────────────────────────────────────────────────┤
│                      External Services                      │
│   Anthropic API | OpenAI API | Exa | Firecrawl | FAL.ai    │
│   Telegram | Discord | Slack | GitHub (Skills Hub)         │
└─────────────────────────────────────────────────────────────┘
```

---

## Key Modules

| Module | Responsibility |
|--------|---------------|
| `run_agent.py` | Main programmatic entry point; orchestrates agent sessions |
| `cli.py` | Interactive CLI with prompt_toolkit REPL |
| `agent/anthropic_adapter.py` | Core agent loop, LLM streaming, tool dispatch |
| `agent/prompt_builder.py` | System prompt and message context assembly |
| `agent/context_compressor.py` | Compresses long conversations to fit context windows |
| `agent/smart_model_routing.py` | Selects appropriate model based on task |
| `agent/memory_manager.py` | Persistent memory read/write |
| `agent/skill_commands.py` | Skill loading, saving, and improvement |
| `agent/error_classifier.py` | Classifies errors for retry vs. fatal handling |
| `agent/rate_limit_tracker.py` | Tracks API usage and manages rate limits |
| `gateway/run.py` | Multi-platform messaging gateway server |
| `gateway/platforms/` | Platform adapters (Telegram, Discord, Slack, WhatsApp, Weixin...) |
| `tools/file_tools.py` | File read/write/search operations |
| `tools/web_tools.py` | Web search (Exa) and crawling (Firecrawl) |
| `tools/terminal_tool.py` | Shell command execution |
| `tools/browser_tool.py` | Headless browser automation |
| `tools/mcp_tool.py` | MCP protocol tool integration |
| `tools/delegate_tool.py` | Sub-agent delegation |
| `mcp_serve.py` | Exposes hermes-agent as an MCP server |
| `batch_runner.py` | Runs multiple agent tasks from a batch file |
| `cron/` | Scheduled / recurring agent tasks |
| `acp_adapter/` | Agent Client Protocol adapter |
| `hermes_logging.py` | Structured logging with rich output |
| `hermes_constants.py` | Shared constants and configuration defaults |
| `hermes_state.py` | Global agent state management |

---

## Recent Decisions

See [docs/decisions/index.md](decisions/index.md) for all Architecture Decision Records.

---

## Diagrams

| Diagram | Description |
|---------|-------------|
| [architecture.md](diagrams/architecture.md) | System component overview |
| [dependencies.md](diagrams/dependencies.md) | Package dependency graph |
| [data-model.md](diagrams/data-model.md) | Entity/schema diagram |
| [deployment.md](diagrams/deployment.md) | Docker deployment view |

---

## Flows

| Flow | Description |
|------|-------------|
| [request-flow.md](flows/request-flow.md) | Agent interaction lifecycle |
| [auth-flow.md](flows/auth-flow.md) | JWT and API key auth |
| [data-flow.md](flows/data-flow.md) | Data ingestion to output |
| [error-flow.md](flows/error-flow.md) | Error propagation and recovery |

---

## Open Questions

- [ ] Should the gateway API server be separated into its own package/service?
- [ ] Evaluate adding a vector DB (e.g., Chroma, pgvector) for semantic memory search
- [ ] Define a formal versioning strategy for skill definitions
