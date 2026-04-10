Context
                                                                                                                                                                                                                                                                                                                    
     The user has been studying a 9-component agent architecture (Context Builder, Tool Layer, Memory System, Validation Layer, Control Layer, Observability, Audit System, etc.) and wants a concrete reference document that maps each step onto the actual hermes-agent codebase — with real file paths, real  
     function names, real model references, and honest gap analysis where patterns are not yet implemented.                                                                                                                                                                                                       

     This document becomes the authoritative "how we actually built this" guide for the repo.

     ---
     Target File

     docs/9_step_agent_architecture.md — new file, ~600–800 lines

     ---
     Document Structure

     The document has these top-level sections:

     Header

     - One-paragraph summary of hermes-agent's architecture
     - Mermaid flowchart showing the full 9-step pipeline (top-level overview)

     Step 1: Planner / Router

     What it does: Decides which model, which tool, and in what order.

     Hermes implementation:
     - agent/smart_model_routing.py → resolve_turn_route() — keyword/complexity heuristics route to cheap vs. strong model
     - run_agent.py → _invoke_tool() (lines ~6277–6349) — branches between agent-owned tools (todo, memory, session_search, clarify, delegate_task) vs. registry-dispatched external tools
     - run_agent.py → _execute_tool_calls() — decides concurrent vs. sequential execution using _PARALLEL_SAFE_TOOLS, _NEVER_PARALLEL_TOOLS, _PATH_SCOPED_TOOLS sets
     - Models referenced: claude-sonnet-4-6 (strong), claude-haiku-4-5-20251001 (cheap/fast routing)

     Code example: show resolve_turn_route() signature + tool dispatch branch logic

     Gap: No explicit plan graph or DAG planner — routing is heuristic + keyword-based, not structured planning with dependency resolution

     ---
     Step 2: Context Builder

     What it does: Assembles everything the LLM needs to know before the API call.

     Hermes implementation:
     - run_agent.py → _build_system_prompt() — layers: SOUL.md identity → tool-aware guidance → external memory blocks → USER.md profile
     - agent/memory_manager.py → MemoryManager.prefetch_all(query) — gathers recall from all providers before each turn
     - agent/memory_manager.py → build_memory_context_block() — wraps prefetched memory in <memory-context> tags (fencing)
     - run_agent.py lines 7500–7516 — ephemeral injection: memory prefetch + plugin hook results appended at API-call time only, never persisted (preserves Anthropic prefix cache)
     - agent/context_compressor.py → ContextCompressor — compresses long sessions: prune tool results → protect head/tail → summarize middle turns via auxiliary model
     - agent/memory_provider.py → MemoryProvider (abstract) — pluggable memory backend (Honcho, Hindsight, Mem0, etc.)

     Code example: ephemeral injection pattern (add-then-remove around API call)

     Key insight: Ephemeral vs. persistent injection — context injected at API-call time preserves prompt cache hits

     Gap: No RAG/vector search over documents — session search exists (session_search_tool.py) but only over past conversation history, not a knowledge base

     ---
     Step 3: LLM Call

     What it does: The actual model invocation, with streaming and provider adapters.

     Hermes implementation:
     - run_agent.py → _interruptible_streaming_api_call() — preferred path, handles chat_completions/anthropic_messages/codex_responses formats
     - run_agent.py → _build_api_kwargs() — builds final request dict: model, messages, tools, reasoning, max_tokens, system, temperature
     - agent/anthropic_adapter.py — translates OpenAI-style messages to Anthropic Messages API, handles beta headers, OAuth vs API key, reasoning blocks
     - agent/auxiliary_client.py — cheap secondary model for summarization/classification tasks
     - agent/prompt_caching.py — manages cache_control blocks for Anthropic prefix caching

     Models used in codebase:
     - claude-sonnet-4-6 — primary strong model
     - claude-haiku-4-5-20251001 — fast/cheap model for routing, compression, classification
     - claude-opus-4-6 — used for complex reasoning tasks
     - OpenAI: gpt-4o, o1-* family via OpenAI-compatible adapter
     - Plus: OpenRouter, GitHub Models, Mistral, DeepSeek via adapters

     Code example: _build_api_kwargs() key fields + provider selection branch

     Key insight: Agent always prefers streaming even without display consumers — 90s stale-stream detection provides health checking

     ---
     Step 4: Tool Layer

     What it does: Structured tools with schema validation, controlled execution, MCP integration.

     Hermes implementation:
     - tools/registry.py → ToolRegistry — singleton dispatcher; dispatch(name, args) routes by name, bridges async, wraps errors as JSON
     - model_tools.py → handle_function_call() — entry from agent loop; coerces args, fires pre/post hooks, calls registry
     - model_tools.py → coerce_tool_args() — type coercion before execution ("42" → 42)
     - tools/mcp_tool.py → MCPClient — stdio/HTTP MCP transport; auto-registers server tools into registry at startup
     - run_agent.py → _execute_tool_calls_concurrent() / _execute_tool_calls_sequential() — parallel safe tools in thread pool, interactive/mutable tools sequentially
     - tools/tool_result_storage.py — three-tier result management: per-tool cap → persist overflow to /tmp/hermes-results/{tool_use_id}.txt → turn budget enforcement (200K char limit)

     Schema validation pattern: Each tool registers OpenAI function schema at import time:
     registry.register(name, toolset, schema={...}, handler=fn, check_fn=availability_check)

     Code example: registry.register() pattern from file_tools.py + coerce_tool_args() pattern

     Gap: No Pydantic model validation at tool boundary — coercion is best-effort type casting; no structural validation or error feedback loop to LLM on schema mismatch

     ---
     Step 5: Memory System

     What it does: Three-tier memory: session state (short-term), cross-session facts (long-term), past conversation search.

     Hermes implementation:

     Short-term (session state):
     - tools/todo_tool.py → TodoStore — per-session task list; re-injected after context compression
     - tools/memory_tool.py → MemoryStore — in-session read of frozen snapshot from MEMORY.md/USER.md
     - run_agent.py message history — the conversation itself (sent with every API call)

     Long-term (cross-session persistence):
     - tools/memory_tool.py → disk persistence to ~/.hermes/MEMORY.md (facts) + ~/.hermes/USER.md (preferences)
     - Frozen snapshot pattern: system prompt holds immutable copy at session start; mid-session writes go to disk but don't mutate active context (preserves prefix cache)
     - hermes_state.py → SQLite with FTS5 — full message history, token counts, cost data, per-session metadata

     Long-term summaries:
     - agent/context_compressor.py — summarizes middle turns using auxiliary cheap model when context grows large
     - agent/memory_manager.py → MemoryProvider plugin interface — supports external providers (Honcho AI honcho-ai>=2.0.1, Hindsight, Mem0)

     Code example: frozen snapshot pattern (load-at-start vs. disk-write-on-tool-call separation)

     Gap: No vector DB / semantic search over memory — retrieval is full file inclusion or FTS keyword search, not embedding-based similarity

     ---
     Step 6: Validation Layer

     What it does: Schema checks, business rules, grounding verification — never trust raw LLM output.

     Hermes implementation:
     - agent/error_classifier.py → classify_api_error() — priority-ordered classification: status code + error code + message pattern → ClassifiedError with recovery hints (retryable, should_compress, should_rotate_credential, should_fallback)
     - agent/error_classifier.py → FailoverReason enum — 12 categories: auth, billing, rate_limit, overloaded, timeout, context_overflow, payload_too_large, model_not_found, format_error, thinking_signature, long_context_tier, unknown
     - run_agent.py → _sanitize_api_messages() — removes orphaned tool results and adds stubs for missing results before each API call
     - run_agent.py → _should_sanitize_tool_calls() — strips unknown fields for strict providers (Mistral, Fireworks)
     - tools/skills_guard.py → ScanResult — trust-aware static analysis before skill installation: 100+ regex patterns for exfiltration, injection, destructive ops; verdict: safe/caution/dangerous

     Code example: classify_api_error() classification pipeline, FailoverReason enum

     Gap: No grounding verification — no check that LLM output is faithful to retrieved context; no business rule enforcement on tool outputs; no retry-with-error-feedback loop for schema mismatches

     ---
     Step 7: Control Layer

     What it does: Policy engine, idempotency, retry logic, approval system.

     Hermes implementation:

     Retry logic:
     - agent/retry_utils.py → jittered_backoff() — custom exponential backoff with decorrelated jitter (NOT tenacity); base=5s, max=120s, jitter_ratio=0.5; thread-safe with time_ns XOR seed; formula: min(base * 2^(attempt-1), max) + uniform[0, jitter_ratio*delay]
     - agent/rate_limit_tracker.py — tracks API quota usage; feeds into retry decision

     Approval system:
     - tools/approval.py → detect_dangerous_command() — 40+ regex patterns (rm -rf, chmod 777, SQL DROP, git reset --hard, curl|bash, fork bombs, self-termination)
     - tools/approval.py — 3 approval modes: Manual (CLI timeout 60s), Smart (auxiliary LLM auto-approves low-risk), Off
     - tools/approval.py — gateway approval flow: register_gateway_notify(cb) → resolve_gateway_approval(choice) — FIFO queue with threading.Event for blocking/unblocking
     - Per-session state via contextvars.ContextVar (thread-safe), permanent allowlist config-persisted

     Policy enforcement:
     - tools/skills_guard.py — trust tiers: builtin > trusted > community > agent-created; higher trust = less strict scanning
     - run_agent.py → DELEGATE_BLOCKED_TOOLS — no recursive delegation, restricted tool access in child agents
     - Pre/post tool hooks: invoke_hook("pre_tool_call", ...) / invoke_hook("post_tool_call", ...) for plugin-injected policies

     Code example: jittered_backoff() full implementation + detect_dangerous_command() pattern

     Gap: No idempotency keys — retries can double-execute side-effecting tools; no per-workflow step tracking (no state machine with completed/pending step status); no formal workflow engine

     ---
     Step 8: Observability

     What it does: Logs, cost metrics, usage analytics, replay capability.

     Hermes implementation:

     Structured logging:
     - hermes_logging.py → setup_logging() — rotating file handlers (5MB, 3 backups); agent.log (INFO+), errors.log (WARNING+); RedactingFormatter strips secrets; suppresses noisy third-party loggers (openai, httpx, httpcore, asyncio, etc.)

     Cost metrics:
     - agent/usage_pricing.py → CanonicalUsage dataclass — input/output/cache_read/cache_write/reasoning tokens + request_count
     - agent/usage_pricing.py → 287 hard-coded pricing entries (Anthropic, OpenAI, DeepSeek, Google) + live provider API fallback; Decimal arithmetic for precision
     - agent/usage_pricing.py → CostResult — amount_usd with status: actual/estimated/included/unknown + source provenance

     Usage analytics:
     - agent/insights.py → InsightsEngine — session-level cost/token analysis; platform breakdown (CLI, Telegram, Discord); configurable time windows

     State / replay:
     - hermes_state.py → SQLite with FTS5 — full message history, tool calls, token counts, cost, cache tokens, reasoning tokens, billing route; WAL mode for concurrent reads; schema v6
     - agent/trajectory.py → save_trajectory() — JSONL append to trajectory_samples.jsonl / failed_trajectories.jsonl (ShareGPT format); has_incomplete_scratchpad() for reasoning block detection

     Code example: CanonicalUsage usage shape + SQLite schema key fields

     Gap: No distributed tracing (no trace IDs, no X-Request-ID propagation); no Prometheus/StatsD metrics export; no live dashboarding; trajectory logging is opt-in per-session, not universal

     ---
     Step 9: Audit System

     What it does: Who did what, when, why — full traceability for accountability and compliance.

     Hermes implementation (partial):
     - hermes_state.py — SQLite stores session metadata with user_id, platform source, model, timestamps, token counts, cost — a partial audit trail for session-level activity
     - hermes_constants.py → get_hermes_home() — profile-aware path resolution ensuring all audit-relevant files go to the right location across multi-user / Docker deployments
     - tools/approval.py — per-session approval decisions recorded in _session_approved dict; gateway approvals tracked via FIFO queue

     Gap — what's missing:
     - No dedicated audit_events table (no action/resource/outcome/reason logging)
     - No append-only, tamper-evident audit log (no hash chain / checksum)
     - No audit_approvals record (approval decisions not persisted beyond session memory)
     - No audit_ai_decisions record (which model, confidence, what context drove each decision)
     - No correlation of who (user_id) did what (action) to which resource (resource_id) and why (policy_rule)

     Proposed schema (not yet implemented): Show the three-table SQL schema from the conversation: audit_events, audit_approvals, audit_ai_decisions with the checksum/hash-chain pattern

     ---
     Gap Summary Table

     Table comparing: each step → what's implemented → what's missing

     Recommended Next Steps

     Prioritized list of the most impactful gaps to close (idempotency keys, grounding verification, audit events table, distributed trace IDs)

     ---
     Critical Files to Reference

     ┌──────┬──────────────────────────────┬────────────────────────────────────────────────────────────┐
     │ Step │             File             │                         Key Symbol                         │
     ├──────┼──────────────────────────────┼────────────────────────────────────────────────────────────┤
     │ 1    │ agent/smart_model_routing.py │ resolve_turn_route()                                       │
     ├──────┼──────────────────────────────┼────────────────────────────────────────────────────────────┤
     │ 1    │ run_agent.py                 │ _invoke_tool(), _execute_tool_calls()                      │
     ├──────┼──────────────────────────────┼────────────────────────────────────────────────────────────┤
     │ 2    │ agent/memory_manager.py      │ MemoryManager.prefetch_all(), build_memory_context_block() │
     ├──────┼──────────────────────────────┼────────────────────────────────────────────────────────────┤
     │ 2    │ agent/context_compressor.py  │ ContextCompressor                                          │
     ├──────┼──────────────────────────────┼────────────────────────────────────────────────────────────┤
     │ 2    │ agent/memory_provider.py     │ MemoryProvider (abstract interface)                        │
     ├──────┼──────────────────────────────┼────────────────────────────────────────────────────────────┤
     │ 3    │ run_agent.py                 │ _interruptible_streaming_api_call(), _build_api_kwargs()   │
     ├──────┼──────────────────────────────┼────────────────────────────────────────────────────────────┤
     │ 3    │ agent/anthropic_adapter.py   │ message translation, beta headers                          │
     ├──────┼──────────────────────────────┼────────────────────────────────────────────────────────────┤
     │ 4    │ tools/registry.py            │ ToolRegistry.dispatch()                                    │
     ├──────┼──────────────────────────────┼────────────────────────────────────────────────────────────┤
     │ 4    │ model_tools.py               │ handle_function_call(), coerce_tool_args()                 │
     ├──────┼──────────────────────────────┼────────────────────────────────────────────────────────────┤
     │ 4    │ tools/mcp_tool.py            │ MCPClient                                                  │
     ├──────┼──────────────────────────────┼────────────────────────────────────────────────────────────┤
     │ 4    │ tools/tool_result_storage.py │ three-tier result management                               │
     ├──────┼──────────────────────────────┼────────────────────────────────────────────────────────────┤
     │ 5    │ tools/memory_tool.py         │ MemoryStore, frozen snapshot pattern                       │
     ├──────┼──────────────────────────────┼────────────────────────────────────────────────────────────┤
     │ 5    │ tools/todo_tool.py           │ TodoStore                                                  │
     ├──────┼──────────────────────────────┼────────────────────────────────────────────────────────────┤
     │ 5    │ hermes_state.py              │ SQLite FTS5 session store                                  │
     ├──────┼──────────────────────────────┼────────────────────────────────────────────────────────────┤
     │ 6    │ agent/error_classifier.py    │ classify_api_error(), FailoverReason                       │
     ├──────┼──────────────────────────────┼────────────────────────────────────────────────────────────┤
     │ 6    │ tools/skills_guard.py        │ ScanResult, trust-tier scanning                            │
     ├──────┼──────────────────────────────┼────────────────────────────────────────────────────────────┤
     │ 7    │ agent/retry_utils.py         │ jittered_backoff()                                         │
     ├──────┼──────────────────────────────┼────────────────────────────────────────────────────────────┤
     │ 7    │ tools/approval.py            │ detect_dangerous_command(), gateway approval flow          │
     ├──────┼──────────────────────────────┼────────────────────────────────────────────────────────────┤
     │ 7    │ agent/rate_limit_tracker.py  │ quota tracking                                             │
     ├──────┼──────────────────────────────┼────────────────────────────────────────────────────────────┤
     │ 8    │ hermes_logging.py            │ setup_logging(), RedactingFormatter                        │
     ├──────┼──────────────────────────────┼────────────────────────────────────────────────────────────┤
     │ 8    │ agent/usage_pricing.py       │ CanonicalUsage, 287-entry pricing table                    │
     ├──────┼──────────────────────────────┼────────────────────────────────────────────────────────────┤
     │ 8    │ agent/trajectory.py          │ save_trajectory() JSONL                                    │
     ├──────┼──────────────────────────────┼────────────────────────────────────────────────────────────┤
     │ 9    │ hermes_state.py              │ partial audit trail (session metadata)                     │
     └──────┴──────────────────────────────┴────────────────────────────────────────────────────────────┘

     ---
     Implementation Steps

     1. Read key files to get real function signatures and short code snippets to inline (read 40–80 lines each from the 8–10 most important files)
     2. Write docs/9_step_agent_architecture.md in one shot:
       - Opening Mermaid flowchart of the 9-step pipeline
       - One H2 section per step: What it does → Hermes files → Code snippet → Gap
       - Gap summary table
       - Next steps

     ---
     Verification

     - Open the file in the IDE and confirm all 9 sections render correctly
     - Verify all referenced file paths exist with a glob check
     - Confirm Mermaid diagrams are syntactically valid (no unclosed brackets)
     - Confirm the gap table is accurate against what was found (no hallucinated claims)

Key mappings documented:

  ┌────────────────────┬──────────────────────────────────────────────────────────────────────────────────────────┐
  │        Step        │                                      Primary files                                       │
  ├────────────────────┼──────────────────────────────────────────────────────────────────────────────────────────┤
  │ 1 Planner/Router   │ agent/smart_model_routing.py → choose_cheap_model_route(), run_agent.py → _invoke_tool() │
  ├────────────────────┼──────────────────────────────────────────────────────────────────────────────────────────┤
  │ 2 Context Builder  │ agent/memory_manager.py → build_memory_context_block(), ephemeral injection pattern      │
  ├────────────────────┼──────────────────────────────────────────────────────────────────────────────────────────┤
  │ 3 LLM Call         │ run_agent.py → _interruptible_streaming_api_call(), agent/anthropic_adapter.py           │
  ├────────────────────┼──────────────────────────────────────────────────────────────────────────────────────────┤
  │ 4 Tool Layer       │ tools/registry.py → ToolRegistry, model_tools.py → handle_function_call()                │
  ├────────────────────┼──────────────────────────────────────────────────────────────────────────────────────────┤
  │ 5 Memory System    │ Frozen snapshot pattern, agent/context_compressor.py, hermes_state.py SQLite FTS5        │
  ├────────────────────┼──────────────────────────────────────────────────────────────────────────────────────────┤
  │ 6 Validation Layer │ agent/error_classifier.py → FailoverReason enum (14 categories), tools/skills_guard.py   │
  ├────────────────────┼──────────────────────────────────────────────────────────────────────────────────────────┤
  │ 7 Control Layer    │ Full jittered_backoff() implementation, detect_dangerous_command() (40+ patterns)        │
  ├────────────────────┼──────────────────────────────────────────────────────────────────────────────────────────┤
  │ 8 Observability    │ CanonicalUsage dataclass, 287-entry pricing table, SQLite session replay schema          │
  ├────────────────────┼──────────────────────────────────────────────────────────────────────────────────────────┤
  │ 9 Audit System     │ Proposed 3-table SQL schema (audit_events, audit_approvals, audit_ai_decisions)          │
  └────────────────────┴──────────────────────────────────────────────────────────────────────────────────────────┘