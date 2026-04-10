Last Updated: 2026-04-10

# Error Flow — Propagation and Recovery

This diagram shows how errors propagate through hermes-agent, where they are caught, how they are classified and logged, and what is ultimately returned to the user. Key error-handling modules are `agent/error_classifier.py`, `agent/retry_utils.py`, `agent/rate_limit_tracker.py`, and `hermes_logging.py`.

```mermaid
flowchart TD
    subgraph Sources["Error Sources"]
        E1["LLM API Error\n(4xx, 5xx, timeout)"]
        E2["Rate Limit\n(429 / RateLimitError)"]
        E3["Tool Execution Error\n(exception in tools/)"]
        E4["Auth / Credential Error\n(401, 403, missing key)"]
        E5["Context Length Error\n(max_tokens exceeded)"]
        E6["Tool Permission Denied\ntools/approval.py"]
        E7["Network / Timeout\nhttpx / requests"]
    end

    subgraph Classification["agent/error_classifier.py"]
        EC{"Classify\nError Type"}
        EC_Retry["Retryable\n(transient API error,\nnetwork timeout)"]
        EC_RateLimit["Rate Limited\n(429, quota exceeded)"]
        EC_Context["Context Error\n(too long)"]
        EC_Fatal["Fatal\n(auth fail, invalid key,\nbilling, permission)"]
        EC_Tool["Tool Error\n(recoverable,\ninjected as result)"]
    end

    subgraph Handling["Error Handling"]
        H1["agent/retry_utils.py\nExponential backoff\n(tenacity)"]
        H2["agent/rate_limit_tracker.py\nTrack usage, wait,\nswitch model if needed"]
        H3["agent/context_compressor.py\nCompress / truncate\nmessages"]
        H4["Inject tool_result\nwith is_error=true\n→ LLM sees the error"]
        H5["Log + surface to user\nhermes_logging.py\n+ rich display"]
    end

    subgraph Logging["hermes_logging.py"]
        L1["Structured log\n(level, timestamp,\nmodule, message)"]
        L2["Console output\n(rich stderr)"]
        L3["Optional: file log\n~/.hermes/logs/"]
    end

    subgraph UserOutput["User-Facing Output"]
        U1["Retry silently\n(user sees delay)"]
        U2["'Rate limited, waiting N s'\nmessage to user"]
        U3["Context compressed\n(transparent)"]
        U4["Tool error shown\nin agent response"]
        U5["Fatal error message\n+ suggested fix"]
    end

    E1 --> EC
    E2 --> EC
    E3 --> EC
    E4 --> EC
    E5 --> EC
    E6 --> EC
    E7 --> EC

    EC --> EC_Retry
    EC --> EC_RateLimit
    EC --> EC_Context
    EC --> EC_Fatal
    EC --> EC_Tool

    EC_Retry --> H1 --> L1 --> U1
    EC_RateLimit --> H2 --> L1 --> U2
    EC_Context --> H3 --> U3
    EC_Tool --> H4 --> U4
    EC_Fatal --> H5 --> L1 --> U5

    L1 --> L2
    L1 -.-> L3
```
