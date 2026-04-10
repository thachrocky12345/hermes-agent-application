Last Updated: 2026-04-10

# Request Flow — Agent Interaction Lifecycle

This diagram shows the complete lifecycle of a user interaction with hermes-agent, from input through the agent loop, tool execution, and final response. The same core loop is used regardless of entry point (CLI, gateway, batch, or API).

```mermaid
sequenceDiagram
    participant User
    participant Entry as Entry Point<br/>(cli.py / gateway / run_agent.py)
    participant Agent as agent/<br/>anthropic_adapter.py
    participant PromptBld as agent/<br/>prompt_builder.py
    participant Router as agent/<br/>smart_model_routing.py
    participant LLM as Anthropic API /<br/>OpenAI API
    participant Tools as tools/<br/>(file, web, terminal, etc.)
    participant Memory as agent/<br/>memory_manager.py
    participant CtxCompress as agent/<br/>context_compressor.py

    User->>Entry: Input message
    Entry->>Agent: start_session(messages, config)

    loop Agent Loop
        Agent->>Memory: load_context()
        Memory-->>Agent: memory entries

        Agent->>CtxCompress: maybe_compress(messages)
        CtxCompress-->>Agent: compressed messages (if needed)

        Agent->>PromptBld: build_prompt(messages, system, tools)
        PromptBld-->>Agent: formatted prompt

        Agent->>Router: select_model(task_hints)
        Router-->>Agent: model_id

        Agent->>LLM: POST /messages (stream=true)
        LLM-->>Agent: streaming response chunks

        alt LLM requests tool call
            Agent->>Tools: execute_tool(name, args)
            Tools-->>Agent: tool_result

            Agent->>Memory: maybe_save(result)
            Agent->>LLM: POST /messages (with tool_result)
            LLM-->>Agent: next response
        else LLM returns final text
            Agent-->>Entry: final_response
        end
    end

    Entry-->>User: Display response
```
