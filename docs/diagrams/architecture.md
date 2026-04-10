Last Updated: 2026-04-10

# Architecture Diagram

Hermes-agent is a self-improving AI agent framework. This diagram shows the top-level system components and how they connect. Users interact via the CLI, messaging platforms (Telegram, Discord, Slack, etc.), or a REST API gateway. All paths feed into the core agent loop, which orchestrates LLM calls and tool execution.

```mermaid
graph TD
    subgraph Entry["Entry Points"]
        CLI["cli.py\n(Interactive CLI)"]
        RunAgent["run_agent.py\n(Programmatic API)"]
        Batch["batch_runner.py\n(Batch Jobs)"]
        MCP["mcp_serve.py\n(MCP Server)"]
        Cron["cron/\n(Scheduled Jobs)"]
    end

    subgraph Gateway["gateway/ — Messaging Gateway"]
        GW_Run["run.py"]
        GW_Session["session.py"]
        Platforms["platforms/\n(Telegram, Discord,\nSlack, WhatsApp,\nWeixin, Matrix...)"]
        GW_Hooks["builtin_hooks/"]
    end

    subgraph Core["agent/ — Core Agent"]
        AgentLoop["Anthropic Adapter\nanthropic_adapter.py"]
        CtxCompress["Context Compressor\ncontext_compressor.py"]
        Memory["Memory Manager\nmemory_manager.py"]
        Skills["Skill System\nskill_commands.py\nskill_utils.py"]
        Routing["Smart Model Routing\nsmart_model_routing.py"]
        ErrorCls["Error Classifier\nerror_classifier.py"]
        RetryUtils["Retry Utils\nretry_utils.py"]
        RateLimit["Rate Limit Tracker\nrate_limit_tracker.py"]
        PromptBld["Prompt Builder\nprompt_builder.py"]
    end

    subgraph ToolLayer["tools/ — Tool Implementations"]
        FileTool["File Operations\nfile_tools.py"]
        WebTool["Web Search & Crawl\nweb_tools.py"]
        Browser["Browser\nbrowser_tool.py"]
        Terminal["Terminal\nterminal_tool.py"]
        ImageGen["Image Generation\nimage_generation_tool.py"]
        TTS["Text-to-Speech\ntts_tool.py"]
        MCPTool["MCP Tools\nmcp_tool.py"]
        Delegate["Delegate / Sub-agent\ndelegate_tool.py"]
        TodoTool["Todo / Task\ntodo_tool.py"]
        Memory2["Memory Tool\nmemory_tool.py"]
    end

    subgraph Adapters["Adapters"]
        ACP["acp_adapter/\n(Agent Client Protocol)"]
        HermesOAI["gateway/\n(OpenAI-compatible API)"]
    end

    subgraph External["External Services"]
        AnthropicAPI["Anthropic API\n(claude-*)"]
        OpenAIAPI["OpenAI API\n(gpt-*, o1-*, ...)"]
        ExaAPI["Exa Search API"]
        Firecrawl["Firecrawl\n(Web Scraping)"]
        FAL["FAL.ai\n(Image Generation)"]
        EdgeTTS["Edge TTS\n(Text-to-Speech)"]
        SkillsHub["Skills Hub\n(GitHub)"]
    end

    CLI --> Core
    RunAgent --> Core
    Batch --> Core
    MCP --> Core
    Cron --> Core
    Gateway --> Core
    ACP --> Core
    HermesOAI --> Core

    Core --> ToolLayer
    Core --> AnthropicAPI
    Core --> OpenAIAPI
    Core --> SkillsHub

    WebTool --> ExaAPI
    WebTool --> Firecrawl
    ImageGen --> FAL
    TTS --> EdgeTTS

    Platforms --> GW_Run
    GW_Run --> GW_Session
    GW_Session --> Core
```
