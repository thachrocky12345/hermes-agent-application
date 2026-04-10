# Skill: Diagram & Flow Generation

This skill governs ALL diagram and flow generation. It is invoked as part of every `/init` run.

---

## General Rules

- ALWAYS use Mermaid syntax inside markdown fences: ` ```mermaid ... ``` `
- ALWAYS add a `Last Updated: YYYY-MM-DD` timestamp at the top of each file
- ALWAYS add a brief plain-English explanation (2–4 sentences) above each diagram
- UPDATE a diagram when new modules, routes, models, or services are detected
- NEVER delete a diagram file — if a component is removed, mark it as `[REMOVED]` in the diagram
- After updating, refresh `docs/diagrams/index.md` and `docs/flows/index.md` with current timestamps

---

## Diagrams (docs/diagrams/)

### architecture.md

Generate a Mermaid `graph TD` or C4-style diagram showing:
- Top-level system components detected in the project (packages: `agent/`, `gateway/`, `tools/`, `hermes_cli/`, `cron/`, `acp_adapter/`, `plugins/`)
- External dependencies (LLM APIs, web search services, messaging platforms, image gen APIs)
- Connections between components based on imports and config files
- Entry points: `cli.py`, `run_agent.py`, `mcp_serve.py`, `batch_runner.py`

Update automatically if new top-level modules or services are detected.

---

### dependencies.md

Generate a Mermaid `graph LR` showing:
- All major packages from `pyproject.toml` as nodes
- Group by category:
  - **Core**: openai, anthropic, httpx, pydantic, pyyaml, jinja2, tenacity, fire, rich
  - **CLI**: prompt_toolkit, simple-term-menu
  - **Tools**: exa-py, firecrawl-py, parallel-web, fal-client, edge-tts
  - **Messaging**: python-telegram-bot, discord.py, slack-bolt, aiohttp
  - **Auth**: PyJWT[crypto]
  - **Infra/Scheduling**: croniter, mcp, modal, daytona
  - **Dev/Test**: pytest, pytest-asyncio, pytest-xdist, debugpy
- Show which top-level src modules depend on which package groups

---

### data-model.md

If ORM models are detected (SQLAlchemy, Django ORM, Pydantic models with relationships):
- Generate a Mermaid `erDiagram` showing entities and relationships
- Infer relationships from ForeignKey, `relationship()`, or field names

If no ORM/relational models found (current state: Pydantic models used for validation, no DB ORM detected):
- Write a placeholder scaffold with instructions for when models are added
- Document the key Pydantic schemas detected in `agent/` and `tools/`

---

### deployment.md

If `docker-compose.yml`, `Dockerfile`, or `k8s/` is detected:
- Generate a Mermaid `graph TD` showing services, ports, volumes, and networks

Current state: `Dockerfile` is present at project root. Generate a deployment diagram showing:
- The Docker container, its exposed ports, and mounted volumes
- The hermes-agent process inside the container
- External service connections

---

## Flows (docs/flows/)

### request-flow.md

Generate a Mermaid `sequenceDiagram` showing a typical interaction lifecycle:
- Infer from detected entry points and module structure
- For hermes-agent: show the flow from user input (CLI / gateway / API) → agent loop → tool execution → LLM call → response
- Label each step with actual detected module names (`cli.py`, `run_agent.py`, `agent/anthropic_adapter.py`, `tools/`, etc.)

---

### auth-flow.md

If auth libraries detected (PyJWT[crypto] is present):
- Generate a Mermaid `sequenceDiagram` for:
  - Skills Hub GitHub App JWT authentication (`agent/skill_commands.py`)
  - API key validation for gateway platforms
- Show token generation, verification, and protected route access

---

### data-flow.md

Generate a Mermaid `flowchart TD` showing:
- How data enters the system: CLI input, messaging platform webhook, API request, batch file, cron schedule
- How it is validated (Pydantic), processed (agent loop), and returned
- Tool execution path: tool selection → execution → result injection → LLM context
- Infer from `run_agent.py`, `batch_runner.py`, `cron/`, `gateway/`

---

### error-flow.md

Generate a Mermaid `flowchart TD` showing:
- How errors propagate: tool errors, LLM API errors, rate limits, auth failures
- Where they are caught: `agent/error_classifier.py`, `agent/retry_utils.py`, `agent/rate_limit_tracker.py`
- How they are logged: `hermes_logging.py`
- What is returned to the user: error messages, retries, fallbacks

---

## Index Files

### docs/diagrams/index.md

After generating/updating diagrams, update this table:

| File | Description | Last Updated |
|------|-------------|--------------|
| architecture.md | System component overview (C4/graph) | YYYY-MM-DD |
| dependencies.md | Package dependency graph by category | YYYY-MM-DD |
| data-model.md | Entity/schema relationship diagram | YYYY-MM-DD |
| deployment.md | Docker/infrastructure deployment view | YYYY-MM-DD |

### docs/flows/index.md

After generating/updating flows, update this table:

| File | Description | Last Updated |
|------|-------------|--------------|
| request-flow.md | Full agent interaction lifecycle | YYYY-MM-DD |
| auth-flow.md | JWT and API key authentication flow | YYYY-MM-DD |
| data-flow.md | Data ingestion, processing, and output | YYYY-MM-DD |
| error-flow.md | Error propagation and recovery | YYYY-MM-DD |