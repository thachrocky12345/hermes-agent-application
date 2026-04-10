Last Updated: 2026-04-10

# Deployment Diagram

Hermes-agent ships with a `Dockerfile` at the project root. The container runs the agent process and exposes ports for the gateway API server and MCP server. External services (LLM APIs, messaging platforms, web tools) are reached over the internet.

```mermaid
graph TD
    subgraph Host["Host Machine"]
        EnvFile[".env / config.yaml\n(credentials & config)"]
        MemVol["~/.hermes/\n(memory, skills, sessions)"]
    end

    subgraph Container["Docker Container\n(hermes-agent)"]
        EntryPoint["ENTRYPOINT: hermes-agent\nor: python cli.py"]

        subgraph Processes["Running Processes"]
            AgentProc["Agent Loop\n(run_agent.py)"]
            GatewayProc["Gateway Server\n(gateway/run.py)\nport: configurable"]
            MCPProc["MCP Server\n(mcp_serve.py)\nport: configurable"]
        end

        EntryPoint --> AgentProc
        EntryPoint --> GatewayProc
        EntryPoint --> MCPProc
    end

    subgraph External["External Services"]
        AnthropicAPI["Anthropic API\napi.anthropic.com"]
        OpenAIAPI["OpenAI API\napi.openai.com"]
        TelegramAPI["Telegram Bot API\napi.telegram.org"]
        DiscordAPI["Discord API\ndiscord.com/api"]
        SlackAPI["Slack API\nslack.com/api"]
        ExaAPI["Exa Search\napi.exa.ai"]
        FirecrawlAPI["Firecrawl\napi.firecrawl.dev"]
        FALapi["FAL.ai\nfal.run"]
        SkillsHub["Skills Hub\ngithub.com"]
    end

    subgraph Clients["Clients"]
        CLI_User["CLI User\n(terminal)"]
        OAI_Client["OpenAI-Compatible\nFrontend\n(Open WebUI, etc.)"]
        BotUser["Messaging Platform\nUser"]
        MCPClient["MCP Client\n(Claude Desktop, etc.)"]
    end

    EnvFile -->|"mounted at runtime"| Container
    MemVol -->|"volume mount"| Container

    CLI_User --> AgentProc
    OAI_Client -->|"POST /v1/chat/completions"| GatewayProc
    BotUser --> TelegramAPI --> GatewayProc
    BotUser --> DiscordAPI --> GatewayProc
    BotUser --> SlackAPI --> GatewayProc
    MCPClient -->|"MCP protocol"| MCPProc

    AgentProc --> AnthropicAPI
    AgentProc --> OpenAIAPI
    AgentProc --> ExaAPI
    AgentProc --> FirecrawlAPI
    AgentProc --> FALapi
    AgentProc --> SkillsHub
```

## Dockerfile Summary

| Aspect | Value |
|--------|-------|
| Base image | Python 3.11+ |
| Install | `pip install -e ".[all]"` |
| Config | via environment variables / mounted `.env` |
| Persistent data | mount `~/.hermes/` as a volume |
