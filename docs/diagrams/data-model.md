Last Updated: 2026-04-10

# Data Model

Hermes-agent does not use a relational ORM (no SQLAlchemy, Django ORM, or similar). State is managed in-memory during an agent session and persisted to flat files (YAML/JSON) and a memory store. The key Pydantic schemas are documented below.

> **When a database ORM is added**, replace this placeholder with a Mermaid `erDiagram`.

## Key Pydantic / Dataclass Schemas

```mermaid
erDiagram
    AgentSession {
        string session_id
        string model
        list messages
        dict toolset
        dict config
        string platform
    }

    Message {
        string role
        string content
        list tool_calls
        string tool_call_id
        string name
    }

    ToolCall {
        string id
        string type
        string function_name
        dict arguments
    }

    ToolResult {
        string tool_call_id
        string content
        bool is_error
    }

    MemoryEntry {
        string key
        string value
        string timestamp
        string tags
    }

    SkillDefinition {
        string name
        string description
        string content
        string source
        string version
    }

    AgentConfig {
        string model
        int max_tokens
        float temperature
        list tools_enabled
        string system_prompt
        dict platform_config
    }

    AgentSession ||--o{ Message : "contains"
    Message ||--o{ ToolCall : "may have"
    AgentSession ||--o{ MemoryEntry : "persists to"
    AgentSession }|--|| AgentConfig : "configured by"
    ToolCall ||--o| ToolResult : "produces"
    AgentSession ||--o{ SkillDefinition : "loads"
```

## File-Based Persistence

| Store | Location | Format |
|-------|----------|--------|
| Memory | `~/.hermes/memory/` | JSON |
| Skills | `skills/` + `~/.hermes/skills/` | Markdown |
| Sessions | `~/.hermes/sessions/` | JSON |
| Credentials | `~/.hermes/.env` | dotenv |
| Config | `~/.hermes/config.yaml` | YAML |
