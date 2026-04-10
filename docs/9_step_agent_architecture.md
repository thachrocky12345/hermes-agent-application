Last Updated: 2026-04-10

# 9-Step Agent Architecture — Hermes Agent

This document maps a production-grade 9-component agent architecture onto the actual hermes-agent codebase. For each step you'll find: what the component does conceptually, which files implement it, real code snippets, and an honest gap analysis of what's missing.

Use this as the "how we actually built it" reference when studying or extending the agent.

---

## The Full Pipeline

```mermaid
flowchart TD
    User(["User / Platform Input\n(CLI, Telegram, Discord,\nSlack, REST API, Batch, Cron)"])

    S1["① Planner / Router\nagent/smart_model_routing.py\nrun_agent.py → _invoke_tool()"]
    S2["② Context Builder\nagent/memory_manager.py\nrun_agent.py → _build_system_prompt()"]
    S3["③ LLM Call\nrun_agent.py → _interruptible_streaming_api_call()\nagent/anthropic_adapter.py"]
    S4["④ Tool Layer\ntools/registry.py → ToolRegistry\nmodel_tools.py → handle_function_call()"]
    S5["⑤ Memory System\ntools/memory_tool.py → MemoryStore\nagent/context_compressor.py\nhermes_state.py → SQLite FTS5"]
    S6["⑥ Validation Layer\nagent/error_classifier.py → classify_api_error()\ntools/skills_guard.py → ScanResult"]
    S7["⑦ Control Layer\nagent/retry_utils.py → jittered_backoff()\ntools/approval.py → detect_dangerous_command()"]
    S8["⑧ Observability\nhermes_logging.py\nagent/usage_pricing.py → CanonicalUsage\nhermes_state.py → SQLite replay"]
    S9["⑨ Audit System\nhermes_state.py (partial)\n⚠ Dedicated audit log not yet built"]

    User --> S1
    S1 --> S2
    S2 --> S3
    S3 --> S4
    S4 --> S5
    S3 -.->|"error path"| S6
    S4 -.->|"dangerous cmd"| S7
    S6 --> S7
    S7 -.->|"retry"| S3
    S3 --> S8
    S4 --> S8
    S8 --> S9
```

---

## Step 1 — Planner / Router

> **Answers:** "What should we do, with which model, in what order?"

The Planner is not a separate process — it's distributed across two decision points inside the agent loop:

### 1a. Model Routing (`agent/smart_model_routing.py`)

Before every user turn, `choose_cheap_model_route()` inspects the user message for complexity signals. If the message is simple (short, no code/tool/debugging keywords), it routes to the configured cheap model. Complex messages keep the primary strong model.

```python
# agent/smart_model_routing.py

_COMPLEX_KEYWORDS = {
    "debug", "implement", "refactor", "architecture", "analyze",
    "delegate", "plan", "pytest", "docker", "kubernetes", ...
}

def choose_cheap_model_route(user_message: str, routing_config) -> Optional[dict]:
    """Return cheap-model route when a message looks simple.
    Conservative: if message has code/tool/debugging signals, keep primary model."""
    ...

def resolve_turn_route(user_message, routing_config, primary) -> dict:
    """Return the resolved route (model, provider, base_url) for this turn."""
    cheap = choose_cheap_model_route(user_message, routing_config)
    return cheap if cheap else primary
```

**Models used:**
| Role | Default model |
|------|--------------|
| Strong (primary) | `claude-sonnet-4-6` |
| Fast/cheap | `claude-haiku-4-5-20251001` |
| Auxiliary (summarization) | Configured via `aux_model` in config |

### 1b. Tool Dispatch Router (`run_agent.py → _invoke_tool()`)

After the LLM decides to call a tool, `_invoke_tool()` branches to the correct handler:

```
Tool call from LLM
       ↓
_invoke_tool(name, args)
       ├── Agent-owned tools (no registry lookup needed):
       │     todo, memory, session_search, clarify, delegate_task
       ├── External memory provider tools:
       │     MemoryManager.has_tool(name) → handle_tool_call()
       └── Registry tools:
             handle_function_call() → ToolRegistry.dispatch()
```

Execution strategy — `_execute_tool_calls()` decides parallel vs. sequential:

```python
# Tool parallelization safety sets (run_agent.py)
_NEVER_PARALLEL_TOOLS  = {"clarify", ...}           # Always sequential
_PARALLEL_SAFE_TOOLS   = {"read_file", "web_search", ...}  # Always concurrent
_PATH_SCOPED_TOOLS     = {"read_file", "write_file", ...}  # Concurrent only if no path overlap
```

**Gap:** No DAG planner or dependency graph — routing is keyword-heuristic + hard-coded tool sets, not structured planning with task decomposition.

---

## Step 2 — Context Builder

> **Answers:** "What does the model need to know to do this well?"

The Context Builder runs every turn and assembles everything in the system prompt and the user message before the API call. It has three distinct phases:

### 2a. System Prompt Assembly (`run_agent.py → _build_system_prompt()`)

Layers composed in order (each is optional if not configured):

```
SOUL.md          ← Agent identity / persona
   +
Tool guidance    ← Memory tool hints, session search, skills guidance
   +
External memory  ← MemoryManager.build_system_prompt() (all providers)
   +
USER.md          ← User preferences (frozen snapshot)
```

Built once per session, reused across turns for Anthropic prefix cache hits. Rebuilt only after context compression.

### 2b. Per-Turn Prefetch (`agent/memory_manager.py`)

```python
def build_memory_context_block(raw_context: str) -> str:
    """Wrap prefetched memory in a fenced block.

    The fence prevents the model from treating recalled context as user
    discourse. Injected at API-call time only — never persisted.
    """
    return (
        "<memory-context>\n"
        "[System note: The following is recalled memory context, "
        "NOT new user input. Treat as informational background data.]\n\n"
        f"{clean}\n"
        "</memory-context>"
    )

# MemoryManager: called before each turn
context = await memory_manager.prefetch_all(user_message)
```

### 2c. Ephemeral Injection (anti-cache-corruption pattern)

This is the most important pattern in the Context Builder:

```python
# run_agent.py — at API-call time only (lines ~7500–7516)
# 1. Add ephemeral context to user message
api_messages[-1]["content"] = user_content + memory_context_block + plugin_hooks

# 2. Make the API call with enriched context
response = await llm_call(api_messages, ...)

# 3. Strip ephemeral injection — original messages are NEVER mutated
api_messages[-1]["content"] = user_content  # restore
```

**Why:** Context injected at API-call time never leaks into the session database or corrupts the prefix cache. The model sees the memory; the session log does not store it.

### 2d. Context Compression (`agent/context_compressor.py`)

When the context window fills up, `ContextCompressor` compresses middle turns:

```
Algorithm:
  1. Prune old tool results (free — no LLM call)
  2. Protect head: system prompt + first exchange (never compressed)
  3. Protect tail: ~20K token budget of recent turns
  4. Summarize middle turns via cheap auxiliary model
  5. On subsequent compressions: update previous summary (not re-summarize from scratch)
```

**Gap:** No vector-based RAG over documents or knowledge bases — `session_search_tool.py` provides FTS keyword search over past conversation history only.

---

## Step 3 — LLM Call

> **Does:** The actual model invocation with streaming, provider abstraction, and prompt caching.

### 3a. Streaming-First (`run_agent.py → _interruptible_streaming_api_call()`)

The agent always prefers streaming — even without a display consumer — because streaming enables:
- 90-second stale-stream health detection (dead connection recovery)
- 60-second per-chunk read timeout (progressive timeout vs. a single wall-clock limit)
- User interrupt injection mid-turn

```python
# run_agent.py → _build_api_kwargs() constructs the full request
{
    "model": resolved_model,        # from Step 1 routing
    "messages": api_messages,       # from Step 2 context builder
    "tools": tool_schemas,          # from Step 4 tool registry
    "system": system_prompt,        # cached prefix
    "max_tokens": ...,
    "stream": True,
    # Anthropic-specific:
    "betas": ["interleaved-thinking-2025-05-14"],  # if reasoning enabled
}
```

### 3b. Provider Adapters

| Provider | Adapter | Notes |
|----------|---------|-------|
| Anthropic | `agent/anthropic_adapter.py` | Translates OpenAI-style messages → Anthropic Messages API; handles OAuth vs. API key, beta headers, reasoning blocks |
| OpenAI / compatible | Direct `openai` SDK | `gpt-4o`, `o1-*`, Azure, GitHub Models, Mistral, DeepSeek, OpenRouter |
| ACP | `agent/copilot_acp_client.py` | Copilot Agent Communication Protocol |
| Auxiliary | `agent/auxiliary_client.py` | Cheap secondary model for summarization, classification, smart approval |

### 3c. Prompt Caching (`agent/prompt_caching.py`)

`cache_control` blocks are inserted at strategic break-points in the system prompt for Anthropic prefix caching. This is why the Context Builder is careful never to mutate the system prompt mid-session — doing so would invalidate the cache and turn prefix cache hits into full input charges.

---

## Step 4 — Tool Layer

> **Does:** Structured tool execution with schema validation, MCP integration, and intelligent parallelization.

### 4a. Tool Registry (`tools/registry.py`)

All tools self-register at module import time. The registry is a singleton:

```python
# tools/registry.py
class ToolEntry:
    __slots__ = (
        "name", "toolset", "schema", "handler", "check_fn",
        "requires_env", "is_async", "description", "emoji",
        "max_result_size_chars",
    )

class ToolRegistry:
    def register(
        self,
        name: str,
        toolset: str,
        schema: dict,          # OpenAI function schema (JSON Schema)
        handler: Callable,
        check_fn: Callable = None,   # () -> bool  availability check
        requires_env: list = None,
        is_async: bool = False,
        max_result_size_chars: int | None = None,
    ): ...

    def dispatch(self, name: str, args: dict, **kwargs) -> str:
        """Route call by name. Bridges async via _run_async(). Returns JSON string."""

# Each tool file registers at import:
# tools/web_tools.py:
registry.register(
    name="web_search",
    toolset="web",
    schema={"type": "object", "properties": {"query": {"type": "string"}}, ...},
    handler=web_search_tool,
    check_fn=lambda: bool(os.getenv("EXA_API_KEY") or os.getenv("TAVILY_API_KEY")),
    is_async=True,
    max_result_size_chars=50_000,
)
```

### 4b. Dispatch Pipeline (`model_tools.py → handle_function_call()`)

```
LLM generates tool call: {name, arguments}
            ↓
model_tools.py:handle_function_call()
   ├── coerce_tool_args(args, schema)  ← "42" → 42 type coercion
   ├── invoke_hook("pre_tool_call", ...)   ← plugin hooks
   ├── registry.dispatch(name, args)
   │       ├── check_fn() availability gate
   │       ├── _run_async() if is_async
   │       └── handler(args) → JSON string
   ├── maybe_persist_tool_result()    ← overflow to /tmp/hermes-results/
   ├── enforce_turn_budget()          ← 200K char turn cap
   └── invoke_hook("post_tool_call", ...)  ← plugin hooks
```

### 4c. Result Overflow Management (`tools/tool_result_storage.py`)

Three-tier defense against context flooding:

| Tier | Trigger | Action |
|------|---------|--------|
| Per-tool cap | Result > `max_result_size_chars` | Persist to `/tmp/hermes-results/{tool_use_id}.txt`, return file path reference |
| Per-turn budget | Turn total > 200K chars | Spill largest results to disk |
| Context compression | Context window near limit | Step 2 compression kicks in |

### 4d. MCP Integration (`tools/mcp_tool.py → MCPClient`)

MCP servers (stdio or HTTP transport) are discovered at startup and their tools are registered dynamically into the same `ToolRegistry`. From the agent's perspective, MCP tools are indistinguishable from built-in tools.

**Key tools:**

| File | Tools | Notes |
|------|-------|-------|
| `tools/file_tools.py` | `read_file`, `write_file`, `list_directory` | 100K char read cap, blocks sensitive paths |
| `tools/web_tools.py` | `web_search`, `web_extract` | Routes to Exa/Firecrawl/Tavily/Parallel |
| `tools/terminal_tool.py` | `run_terminal_cmd` | Local/Docker/Modal/SSH; feeds into approval system |
| `tools/delegate_tool.py` | `delegate_task` | Spawns child `AIAgent` with restricted toolset; max 3 concurrent |
| `tools/memory_tool.py` | `save_memory`, `read_memory` | Persistent MEMORY.md / USER.md |
| `tools/todo_tool.py` | `todo` | Per-session task list |
| `tools/mcp_tool.py` | Dynamic | MCP server tools registered at startup |

**Gap:** Type coercion (`"42"` → `42`) is best-effort. No Pydantic validation or schema-mismatch retry loop — if the LLM produces a structurally invalid tool call, the error surfaces as a JSON error string in the tool result, not a structured retry with schema feedback.

---

## Step 5 — Memory System

> **Does:** Three-tier memory: session state (short-term), cross-session facts (long-term), past conversation search.

```mermaid
graph LR
    subgraph Short["Short-Term (session)"]
        Todo["TodoStore\ntools/todo_tool.py\nper-session task list"]
        Msgs["Message History\nrun_agent.py\npassed every API call"]
    end

    subgraph Long["Long-Term (cross-session)"]
        MemMD["MEMORY.md\n~/.hermes/MEMORY.md\nfacts about environment"]
        UserMD["USER.md\n~/.hermes/USER.md\nuser preferences"]
        SQLite["SQLite FTS5\nhermes_state.py\nfull session history"]
    end

    subgraph Summarization["Summaries"]
        Compress["ContextCompressor\nagent/context_compressor.py\nauxiliary model summaries"]
    end

    subgraph External["External Providers (optional)"]
        Plugin["MemoryProvider plugin\nagent/memory_provider.py\nHoncho / Hindsight / Mem0"]
    end

    Short --> Long
    Long --> Summarization
    Plugin -.->|"one at a time"| Short
```

### 5a. Frozen Snapshot Pattern (`tools/memory_tool.py`)

This is the most important pattern in the Memory System:

```
Session start:
  1. Load MEMORY.md + USER.md from disk
  2. Inject as immutable blocks into system prompt
  3. System prompt is cached (Anthropic prefix cache)

During session:
  4. Agent calls save_memory() tool
  5. Write goes to disk immediately
  6. System prompt is NOT updated (would invalidate cache)

Next session:
  7. Fresh load from disk — picks up all changes
```

This means the model always sees the memory state from when the session started. Writes are immediately durable (survive crashes) but not immediately visible to the running session.

### 5b. Memory Manager (`agent/memory_manager.py`)

```python
class MemoryManager:
    """Orchestrates built-in + at most ONE external provider."""

    def build_system_prompt(self) -> str:
        """Collect static prompt blocks from all providers."""

    async def prefetch_all(self, query: str) -> str:
        """Gather recall from all providers before each turn."""

    async def sync_all(self, user_content: str, assistant_content: str):
        """Persist turn to all providers after each exchange."""

    def has_tool(self, name: str) -> bool:
        """Whether any provider exposes a tool with this name."""

    async def handle_tool_call(self, name: str, args: dict) -> str:
        """Route a memory tool call to the owning provider."""
```

**Why only one external provider?** Prevents tool schema bloat and conflicting memory backends. More providers = more tool schemas sent to the LLM on every call.

### 5c. Past Session Search (`tools/session_search_tool.py`)

SQLite FTS5 full-text search over conversation history. The model can explicitly invoke this tool to recall past conversations by keyword.

**Gap:** No vector DB / embedding-based semantic search. Retrieval is exact-keyword FTS, which misses paraphrases and semantic similarity. There is no document knowledge base — only conversation history.

---

## Step 6 — Validation Layer

> **Does:** Never trust raw LLM output — schema checks, error classification, content security scanning.

### 6a. API Error Classification (`agent/error_classifier.py`)

```python
class FailoverReason(enum.Enum):
    """Why an API call failed — determines recovery strategy."""

    # Authentication / authorization
    auth             = "auth"           # Transient 401/403 — refresh/rotate credential
    auth_permanent   = "auth_permanent" # Auth failed after refresh — abort

    # Billing / quota
    billing          = "billing"        # 402 confirmed — rotate immediately
    rate_limit       = "rate_limit"     # 429 — backoff then rotate

    # Server-side
    overloaded       = "overloaded"     # 503/529 — backoff
    server_error     = "server_error"   # 500/502 — retry

    # Transport
    timeout          = "timeout"        # Connection/read timeout — rebuild client + retry

    # Context / payload
    context_overflow = "context_overflow"    # Too large — compress, not failover
    payload_too_large= "payload_too_large"   # 413 — compress payload

    # Model
    model_not_found  = "model_not_found"     # 404 — fallback to different model

    # Request format
    format_error     = "format_error"        # 400 bad request — abort or strip + retry

    # Provider-specific
    thinking_signature = "thinking_signature" # Anthropic thinking block invalid
    long_context_tier  = "long_context_tier"  # Anthropic extra-usage tier gate

    # Catch-all
    unknown          = "unknown"             # Retry with backoff


@dataclass
class ClassifiedError:
    reason: FailoverReason
    status_code: Optional[int] = None
    message: str = ""
    # Recovery hints — the retry loop checks these directly
    retryable: bool = True
    should_compress: bool = False
    should_rotate_credential: bool = False
    should_fallback: bool = False
```

`classify_api_error()` runs a priority-ordered cascade: HTTP status code → error code → message pattern matching. Notable: 402 disambiguation — `"usage limit + try again"` is classified as `rate_limit`, not `billing`.

### 6b. Message Sanitization (`run_agent.py → _sanitize_api_messages()`)

Before every API call, the message list is sanitized:
- Orphaned `tool_result` blocks (no matching `tool_use`) are removed
- Missing tool results get a stub injected
- Provider-specific unknown fields stripped for Mistral, Fireworks (`_should_sanitize_tool_calls()`)

### 6c. Skill Content Security (`tools/skills_guard.py`)

Before a skill is installed, its content is scanned statically:

```python
@dataclass
class Finding:
    pattern_id: str
    severity: Literal["critical", "high", "medium", "low"]
    category: Literal["exfiltration", "injection", "destructive",
                      "persistence", "network", "obfuscation"]
    file: str
    line: int
    match: str

@dataclass
class ScanResult:
    verdict: Literal["safe", "caution", "dangerous"]
    findings: list[Finding]
```

Trust tiers determine verdict thresholds: `builtin > trusted > community > agent-created`. 100+ regex patterns covering exfiltration (env vars in curl/wget), injection, destructive ops.

**Gap:** No grounding verification — no check that the LLM's output is faithful to retrieved context (hallucination detection). No structured business-rule enforcement on tool outputs. No schema-mismatch retry loop with error feedback.

---

## Step 7 — Control Layer

> **Does:** Policy engine, retry logic, dangerous command approval, and tool execution governance.

### 7a. Retry Logic (`agent/retry_utils.py`)

Custom implementation — not tenacity. Jittered backoff prevents thundering-herd spikes when multiple gateway sessions hit the same rate-limited provider simultaneously:

```python
def jittered_backoff(
    attempt: int,
    *,
    base_delay: float = 5.0,
    max_delay: float = 120.0,
    jitter_ratio: float = 0.5,
) -> float:
    """Compute a jittered exponential backoff delay.

    Returns: min(base * 2^(attempt-1), max_delay) + uniform[0, jitter_ratio * delay]

    Seed from time_ns XOR monotonic counter — decorrelates concurrent sessions
    even on coarse system clocks.
    """
    exponent = max(0, attempt - 1)
    delay = min(base_delay * (2 ** exponent), max_delay)

    seed = (time.time_ns() ^ (tick * 0x9E3779B9)) & 0xFFFFFFFF
    rng = random.Random(seed)
    jitter = rng.uniform(0, jitter_ratio * delay)
    return delay + jitter
```

The retry loop in `run_agent.py` consults `ClassifiedError.retryable` (from Step 6) to decide whether to retry or abort.

### 7b. Dangerous Command Approval (`tools/approval.py`)

Every shell command passes through `detect_dangerous_command()` before execution:

```python
DANGEROUS_PATTERNS = [
    # Destructive filesystem
    (r'\brm\s+(-\w+\s+)*-[rf]', "recursive_delete"),
    (r'\bchmod\s+[0-7]*7[0-7]*\b', "world_writable"),
    # Database
    (r'\bDROP\s+(TABLE|DATABASE|SCHEMA)\b', "sql_drop"),
    (r'\bTRUNCATE\s+TABLE\b', "sql_truncate"),
    # Git danger
    (r'\bgit\s+reset\s+--hard\b', "git_reset_hard"),
    (r'\bgit\s+push\s+.*--force\b', "git_force_push"),
    # Shell injection
    (r'\bcurl\b.*\|\s*(ba)?sh\b', "curl_pipe_shell"),
    # Fork bomb
    (r':\(\)\s*\{.*\}', "fork_bomb"),
    # Self-termination protection
    (r'\bpkill\b.*hermes', "kill_hermes"),
    # SSH key modification
    (r'authorized_keys', "ssh_key_write"),
    ...  # 40+ patterns total
]

def detect_dangerous_command(cmd: str) -> tuple[bool, str, str]:
    """Returns (is_dangerous, pattern_key, description)"""
```

**Three approval modes:**
| Mode | Behavior |
|------|---------|
| `manual` | Prompts user via CLI, 60s timeout |
| `smart` | Auxiliary LLM auto-approves low-risk patterns |
| `off` | No approval checking |

**Gateway approval flow** (async platforms):
```
terminal_tool detects dangerous command
      ↓
register_gateway_notify(session_key, callback)  → sends approval request to user
      ↓ (blocks on threading.Event)
resolve_gateway_approval(session_key, choice)   → unblocks on user response
      ↓
"/approve once|session|always" or "/deny"
```

### 7c. Plugin Hooks (pre/post every tool call)

```python
# model_tools.py
invoke_hook("pre_tool_call",  tool_name, args, task_id, session_id, tool_call_id)
# ... execute tool ...
invoke_hook("post_tool_call", tool_name, args, result, task_id, session_id, tool_call_id)
```

Plugins can inject security checks, metrics, rate limiting, or logging without modifying core code.

**Gap:** No idempotency keys — retries can double-execute side-effecting tools (e.g., charging a payment twice if the network drops after execution but before the result is returned). No per-workflow step state machine — no "step X already completed" deduplication across retries.

---

## Step 8 — Observability

> **Does:** Structured logs, cost metrics, usage analytics, and session replay capability.

### 8a. Logging (`hermes_logging.py → setup_logging()`)

```
~/.hermes/logs/
├── agent.log    ← INFO+ (rotating, 5MB, 3 backups)
└── errors.log   ← WARNING+ (rotating, 5MB, 3 backups)
```

Key features:
- `RedactingFormatter` — secrets (API keys, tokens) are never written to disk
- Third-party logger suppression — `openai`, `httpx`, `httpcore`, `asyncio`, `hpack`, `grpc`, `modal`, `urllib3`, `websockets` silenced by default (prevents noise)
- Idempotent — calling `setup_logging()` multiple times is safe (`_logging_initialized` flag)

### 8b. Cost Metrics (`agent/usage_pricing.py`)

```python
@dataclass(frozen=True)
class CanonicalUsage:
    """Normalized token usage shape across all providers."""
    input_tokens: int = 0
    output_tokens: int = 0
    cache_read_tokens: int = 0    # Anthropic prefix cache read
    cache_write_tokens: int = 0   # Anthropic prefix cache write
    reasoning_tokens: int = 0     # Extended thinking tokens
    request_count: int = 1
    raw_usage: Optional[dict] = None  # Original provider response preserved

    @property
    def total_tokens(self) -> int:
        return self.input_tokens + self.output_tokens + \
               self.cache_read_tokens + self.cache_write_tokens

@dataclass(frozen=True)
class CostResult:
    amount_usd: Decimal
    status: CostStatus      # "actual" | "estimated" | "included" | "unknown"
    source: CostSource      # "official_docs_snapshot" | "provider_models_api" | ...
    label: str
```

- 287 hard-coded official pricing entries for Anthropic, OpenAI, DeepSeek, Google
- Decimal arithmetic (no float rounding errors)
- Live fallback: queries provider `/models` API if model not in snapshot
- Cost persisted to `hermes_state.py` SQLite per session

### 8c. Session Replay (`hermes_state.py`)

SQLite database at `~/.hermes/state.db` with WAL mode for concurrent reads:

```sql
CREATE TABLE sessions (
    session_id TEXT PRIMARY KEY,
    user_id TEXT,
    source TEXT,               -- 'cli', 'telegram', 'discord', 'slack', ...
    model TEXT,
    billing_provider TEXT,
    billing_base_url TEXT,
    billing_mode TEXT,
    input_tokens INTEGER,
    output_tokens INTEGER,
    cache_read_tokens INTEGER,
    cache_write_tokens INTEGER,
    reasoning_tokens INTEGER,
    estimated_cost_usd REAL,
    actual_cost_usd REAL,
    cost_status TEXT,
    cost_source TEXT,
    created_at TEXT,
    updated_at TEXT
);

CREATE TABLE messages (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    session_id TEXT,
    role TEXT,
    content TEXT,
    tool_calls TEXT,           -- JSON array
    tool_name TEXT,
    timestamp TEXT,
    token_count INTEGER
);

CREATE VIRTUAL TABLE messages_fts USING fts5(content, session_id UNINDEXED);
```

Full session replay: load a past session's messages → replay the exact prompt to any model → compare responses.

### 8d. Trajectory Logging (`agent/trajectory.py`)

```python
def save_trajectory(session_id, messages, model, completed, failed=False):
    """Append trajectory to JSONL. Two files:
      trajectory_samples.jsonl   ← successful completions
      failed_trajectories.jsonl  ← failed/incomplete runs
    Format: ShareGPT (role/content pairs with tool calls preserved)
    """
```

Trajectories are the training data flywheel: successful runs can be used for fine-tuning, failed runs for debugging.

**Gap:** No distributed tracing (no trace IDs, no X-Request-ID propagation across services). No Prometheus/StatsD/OpenTelemetry metrics export. No live dashboard. Trajectory logging is opt-in per-session, not universal.

---

## Step 9 — Audit System

> **Does:** Who did what, when, why — full traceability for accountability and compliance.

### What Exists (Partial)

Hermes has the foundations of an audit trail but not a dedicated audit system:

| Component | File | What it captures |
|-----------|------|-----------------|
| Session metadata | `hermes_state.py` | session_id, user_id, source platform, model, timestamps, cost |
| Approval decisions | `tools/approval.py` | Per-session pattern approvals in `_session_approved` dict (in-memory only) |
| Path resolution | `hermes_constants.py` | `get_hermes_home()` — single source of truth for all audit-relevant file paths |

### What's Missing (Proposed Schema)

A complete audit system needs three tables:

```sql
-- Every action the system takes
CREATE TABLE audit_events (
    id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    -- Who
    actor_type      VARCHAR(20) NOT NULL,   -- 'user', 'agent', 'system', 'scheduler'
    actor_id        VARCHAR(100) NOT NULL,  -- user_id, agent name, system component
    -- What
    action          VARCHAR(100) NOT NULL,  -- 'tool.executed', 'skill.installed', 'memory.written'
    resource_type   VARCHAR(50) NOT NULL,   -- 'file', 'shell_command', 'skill', 'memory'
    resource_id     VARCHAR(100) NOT NULL,  -- specific entity affected
    outcome         VARCHAR(20) NOT NULL,   -- 'success', 'failure', 'denied', 'pending'
    -- Why
    reason          TEXT,                   -- human-readable explanation
    policy_rule     VARCHAR(100),           -- which rule was applied
    -- Context
    trace_id        VARCHAR(100) NOT NULL,  -- links to observability trace
    session_id      VARCHAR(100),
    workflow_id     VARCHAR(100),
    -- Before/after
    state_before    JSONB,
    state_after     JSONB,
    -- Integrity (tamper detection)
    checksum        VARCHAR(64) NOT NULL,   -- SHA-256 of record
    previous_checksum VARCHAR(64)           -- hash chain for tamper evidence
);

-- Approval decisions (persistent, not in-memory)
CREATE TABLE audit_approvals (
    id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    audit_event_id  UUID REFERENCES audit_events(id),
    requested_by    VARCHAR(100) NOT NULL,
    decided_by      VARCHAR(100),
    decision        VARCHAR(20),            -- 'approved', 'rejected', 'expired', 'auto_approved'
    decision_channel VARCHAR(20),           -- 'cli', 'slack', 'telegram', 'auto'
    decision_reason TEXT,
    policy_rule     VARCHAR(100),
    checksum        VARCHAR(64) NOT NULL
);

-- AI decision traceability
CREATE TABLE audit_ai_decisions (
    id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    audit_event_id  UUID REFERENCES audit_events(id),
    model           VARCHAR(50) NOT NULL,
    decision_type   VARCHAR(50) NOT NULL,   -- 'tool_selection', 'routing', 'approval'
    decision_value  VARCHAR(200) NOT NULL,
    confidence      FLOAT,
    prompt_hash     VARCHAR(64),            -- which prompt version drove this
    context_sources JSONB,                  -- which memory/RAG docs were in context
    reasoning       TEXT,
    validation_passed BOOLEAN,
    checksum        VARCHAR(64) NOT NULL
);
```

---

## Gap Summary

| Step | What's Implemented | What's Missing |
|------|--------------------|----------------|
| **1 Planner/Router** | Keyword-heuristic model routing; rule-based tool dispatch; parallelization safety sets | DAG/task planner; dependency resolution; structured task decomposition |
| **2 Context Builder** | Ephemeral injection; memory fencing; pluggable providers; prefix cache preservation | Vector/semantic RAG over documents; multi-hop retrieval |
| **3 LLM Call** | Streaming with health detection; 5+ provider adapters; prompt caching | Structured output enforcement; constrained decoding |
| **4 Tool Layer** | Registry with schemas; MCP integration; result overflow management; parallel execution | Pydantic validation at tool boundary; schema-mismatch retry feedback loop |
| **5 Memory System** | Short/long-term tiers; frozen snapshot pattern; external provider plugin interface | Vector DB / embedding search; document knowledge base |
| **6 Validation Layer** | 14-category error classifier with recovery hints; message sanitization; skill content scanning | Grounding verification (hallucination detection); business rule enforcement on tool outputs |
| **7 Control Layer** | Jittered backoff; 40+ dangerous pattern detection; 3-mode approval; gateway async approval flow | Idempotency keys; per-workflow step state machine; formal retry-with-schema-feedback loop |
| **8 Observability** | Rotating logs with redaction; 287-entry cost tracking; SQLite session replay; JSONL trajectories | Distributed trace IDs; Prometheus/OpenTelemetry export; universal trajectory logging |
| **9 Audit System** | Session metadata in SQLite; in-memory approval state | Dedicated audit_events table; persistent approval log; AI decision traceability; tamper-evident hash chain |

---

## Recommended Next Steps (Prioritized)

### High Impact / Low Effort
1. **Idempotency keys** (Step 7) — Add a `task_id + tool_name + args_hash` key to `tool_result_storage.py`; cache results for 5 minutes; skip re-execution on retry
2. **Universal trace IDs** (Step 8) — Generate a `trace_id` at session start; thread through all log calls, tool calls, and API calls; enables end-to-end request tracing

### High Impact / Medium Effort
3. **Schema-mismatch retry loop** (Steps 4 + 6) — When a tool returns an error due to wrong argument types, extract the error, feed it back to the LLM with the schema, and retry up to 2 times before surfacing to user
4. **Persistent audit_approvals** (Step 9) — Persist the gateway approval decisions (`_session_approved` dict) to SQLite; currently lost on process restart

### High Impact / High Effort
5. **Document RAG** (Step 2) — Integrate a vector store (Chroma or pgvector) for semantic retrieval over project files and knowledge bases; `session_search_tool.py` already shows the tool interface pattern to follow
6. **Grounding verification** (Step 6) — After each LLM response, check that factual claims are supported by retrieved context (hallucination detection); this is especially important for the gateway where LLM errors surface to end users
7. **Full audit system** (Step 9) — Implement the three-table schema above; wire in at tool execution, approval, and AI decision points

---

*This document is maintained by running `/init` which triggers `.claude/skills/init/SKILL.md`.*
