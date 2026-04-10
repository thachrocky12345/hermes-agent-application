Last Updated: 2026-04-10

# Authentication Flow

Hermes-agent uses two authentication mechanisms: (1) **PyJWT** for GitHub App authentication to access the Skills Hub, and (2) **API key validation** for gateway platform integrations. This diagram covers both flows.

```mermaid
sequenceDiagram
    participant Agent as agent/<br/>skill_commands.py
    participant JWT as PyJWT[crypto]
    participant GH as GitHub API<br/>(Skills Hub)
    participant GW as gateway/<br/>session.py
    participant Platform as Messaging Platform<br/>(Telegram / Discord / Slack)
    participant EnvConfig as .env / config.yaml

    Note over Agent,GH: Skills Hub Authentication (GitHub App JWT)

    Agent->>EnvConfig: read SKILLS_HUB_APP_ID, SKILLS_HUB_PRIVATE_KEY
    EnvConfig-->>Agent: credentials

    Agent->>JWT: encode(payload, private_key, algorithm="RS256")
    JWT-->>Agent: signed JWT (10 min expiry)

    Agent->>GH: POST /app/installations/{id}/access_tokens<br/>Authorization: Bearer {jwt}
    GH-->>Agent: installation_token (1hr expiry)

    Agent->>GH: GET /repos/skills-hub/contents/<br/>Authorization: Bearer {installation_token}
    GH-->>Agent: skill file contents

    Note over GW,Platform: Gateway Platform API Key Auth

    GW->>EnvConfig: read TELEGRAM_BOT_TOKEN / DISCORD_TOKEN / SLACK_BOT_TOKEN
    EnvConfig-->>GW: platform credentials

    GW->>Platform: authenticate(token)
    Platform-->>GW: session established

    loop Incoming messages
        Platform->>GW: webhook / polling event
        GW->>GW: validate message signature
        GW-->>Platform: 200 OK (ack)
        GW->>Agent: forward to agent loop
    end
```
