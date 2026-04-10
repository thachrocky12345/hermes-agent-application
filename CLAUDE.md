# CLAUDE.md — Hermes Agent

## 🔁 Init Behavior (ALWAYS FOLLOW)

Whenever `/init` is run:
1. Read `.claude/skills/init/SKILL.md` and follow it completely
2. Read `.claude/skills/diagrams/SKILL.md` and follow it completely
3. Update CLAUDE.md — refresh structure, stack, modules, known dependencies
4. Update `docs/architecture.md` — timestamp, new layers, new dependencies
5. Check and process `docs/decisions/.pending_adr_review`
6. Update `docs/decisions/index.md`
7. Generate or update ALL diagrams in `docs/diagrams/`
8. Generate or update ALL flows in `docs/flows/`
9. Update `docs/diagrams/index.md` and `docs/flows/index.md`
10. Confirm with: `✅ Init sync complete — updated: [files], diagrams: [list], flows: [list]`

DO NOT skip any step even if nothing seems changed. Always regenerate diagrams.

---

## Known Dependencies
<!-- Claude auto-updates this section on every /init — do not edit manually -->
Last synced: 2026-04-10

**Core Runtime:**
- `openai >=2.21.0,<3`
- `anthropic >=0.39.0,<1`
- `python-dotenv >=1.2.1,<2`
- `fire >=0.7.1,<1`
- `httpx >=0.28.1,<1`
- `rich >=14.3.3,<15`
- `tenacity >=9.1.4,<10`
- `pyyaml >=6.0.2,<7`
- `requests >=2.33.0,<3`
- `jinja2 >=3.1.5,<4`
- `pydantic >=2.12.5,<3`

**CLI / Interactive:**
- `prompt_toolkit >=3.0.52,<4`

**Tools:**
- `exa-py >=2.9.0,<3`
- `firecrawl-py >=4.16.0,<5`
- `parallel-web >=0.4.2,<1`
- `fal-client >=0.13.1,<1`
- `edge-tts >=7.2.7,<8`

**Auth:**
- `PyJWT[crypto] >=2.12.0,<3`

**Messaging (optional extras):**
- `python-telegram-bot[webhooks] >=22.6,<23`
- `discord.py[voice] >=2.7.1,<3`
- `aiohttp >=3.13.3,<4`
- `slack-bolt >=1.18.0,<2`
- `slack-sdk >=3.27.0,<4`
- `lark-oapi >=1.5.3,<2`
- `dingtalk-stream >=0.1.0,<1`

**Scheduling / Infra:**
- `croniter >=6.0.0,<7`
- `mcp >=1.2.0,<2`
- `modal >=1.0.0,<2` (optional)
- `daytona >=0.148.0,<1` (optional)

**Dev / Test:**
- `pytest >=9.0.2,<10`
- `pytest-asyncio >=1.3.0,<2`
- `pytest-xdist >=3.0,<4`
- `debugpy >=1.8.0,<2`

---

## Project Overview

Hermes-agent is a self-improving AI agent framework developed by Nous Research. It runs a powerful AI agent locally or in Docker that creates skills from experience, improves them during use, and can operate across CLI, REST API, and multiple messaging platforms (Telegram, Discord, Slack, WhatsApp, Weixin, and more). It supports both Anthropic and OpenAI-compatible LLMs and exposes an OpenAI-compatible `/v1/chat/completions` endpoint for integration with any chat frontend.

---

## Tech Stack

| Category | Technologies |
|----------|-------------|
| Language | Python 3.11+ |
| LLM APIs | Anthropic API, OpenAI API |
| HTTP | httpx, requests, aiohttp |
| Validation | Pydantic v2 |
| CLI | prompt_toolkit, rich, fire |
| Config | PyYAML, python-dotenv, Jinja2 |
| Resilience | tenacity |
| Web / Search | exa-py, firecrawl-py, parallel-web |
| Media | fal-client (images), edge-tts (TTS) |
| Auth | PyJWT[crypto] |
| Messaging | Telegram, Discord, Slack, WhatsApp, Weixin, Matrix, DingTalk, Feishu |
| Scheduling | croniter |
| Protocol | MCP (Model Context Protocol) |
| Packaging | setuptools, pyproject.toml |
| Tests | pytest, pytest-asyncio, pytest-xdist |

---

## Project Structure

```
hermes-agent/
├── agent/              # Core agent loop, memory, skills, model routing
├── tools/              # Tool implementations (file, web, terminal, browser, etc.)
├── gateway/            # Multi-platform messaging gateway
│   └── platforms/      # Per-platform adapters
├── hermes_cli/         # CLI package (hermes entry point)
├── cron/               # Scheduled job runner
├── acp_adapter/        # Agent Client Protocol adapter
├── plugins/            # Plugin system
├── scripts/            # Utility scripts
├── skills/             # Built-in skills library
├── optional-skills/    # Optional/community skills
├── tests/              # Test suite (pytest)
├── docs/               # Documentation
│   ├── architecture.md
│   ├── decisions/      # Architecture Decision Records
│   ├── diagrams/       # Mermaid architecture diagrams
│   ├── flows/          # Mermaid flow diagrams
│   └── runbooks/       # Operational runbooks
├── .claude/            # Claude Code configuration
│   ├── settings.json
│   ├── hooks/          # post_init.sh
│   └── skills/         # Claude skills (init, diagrams, etc.)
├── cli.py              # Interactive CLI entry point
├── run_agent.py        # Programmatic agent entry point
├── batch_runner.py     # Batch job runner
├── mcp_serve.py        # MCP server
├── hermes_constants.py # Shared constants
├── hermes_state.py     # Global state management
├── hermes_logging.py   # Structured logging
├── pyproject.toml      # Package metadata and dependencies
└── Dockerfile          # Container image
```

---

## Key Modules

| Module | Responsibility |
|--------|---------------|
| `agent/anthropic_adapter.py` | Core agent loop, LLM streaming, tool dispatch |
| `agent/prompt_builder.py` | System prompt and context assembly |
| `agent/context_compressor.py` | Long-context compression |
| `agent/smart_model_routing.py` | Dynamic model selection |
| `agent/memory_manager.py` | Persistent memory read/write |
| `agent/skill_commands.py` | Skill loading, saving, and self-improvement |
| `agent/error_classifier.py` | Error classification for retry vs. fatal |
| `agent/rate_limit_tracker.py` | API quota management |
| `gateway/run.py` | Multi-platform messaging server |
| `tools/file_tools.py` | File operations |
| `tools/web_tools.py` | Web search and crawling |
| `tools/terminal_tool.py` | Shell execution |
| `tools/mcp_tool.py` | MCP integration |
| `tools/delegate_tool.py` | Sub-agent delegation |
| `hermes_logging.py` | Structured logging |
| `hermes_state.py` | Global state |

---

## Conventions

- **Type hints**: required on all new code
- **Docstrings**: Google style
- **Tests**: pytest in `/tests`; run with `pytest`; integration tests require `--integration` flag
- **Formatter**: black
- **Linter**: ruff
- **Diagrams**: Mermaid inside markdown fences, always with a plain-English explanation above
- **ADRs**: numbered `ADR-NNN`, stored in `docs/decisions/`, indexed in `docs/decisions/index.md`
- **Skills**: Markdown files in `skills/` or `~/.hermes/skills/`; named with lowercase-hyphen convention

---

## Architecture Documentation

- [docs/architecture.md](docs/architecture.md) — full architecture reference
- [docs/diagrams/](docs/diagrams/) — Mermaid system diagrams
- [docs/flows/](docs/flows/) — Mermaid flow diagrams
- [docs/decisions/](docs/decisions/) — Architecture Decision Records
