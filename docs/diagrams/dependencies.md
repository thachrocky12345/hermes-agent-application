Last Updated: 2026-04-10

# Package Dependency Graph

This diagram groups the major packages from `pyproject.toml` by category and shows which top-level project modules depend on each group.

```mermaid
graph LR
    subgraph Core["Core Runtime"]
        openai["openai >=2.21"]
        anthropic["anthropic >=0.39"]
        httpx["httpx >=0.28"]
        pydantic["pydantic >=2.12"]
        pyyaml["pyyaml >=6.0"]
        jinja2["jinja2 >=3.1"]
        tenacity["tenacity >=9.1"]
        fire["fire >=0.7"]
        rich["rich >=14.3"]
        requests["requests >=2.33"]
        dotenv["python-dotenv >=1.2"]
    end

    subgraph CLI["CLI / Interactive"]
        prompt_toolkit["prompt_toolkit >=3.0"]
        simple_term["simple-term-menu >=1.0"]
    end

    subgraph Tools["Tool Libraries"]
        exa["exa-py >=2.9"]
        firecrawl["firecrawl-py >=4.16"]
        parallel_web["parallel-web >=0.4"]
        fal["fal-client >=0.13"]
        edge_tts["edge-tts >=7.2"]
    end

    subgraph Messaging["Messaging Platforms"]
        tgbot["python-telegram-bot >=22.6"]
        discordpy["discord.py >=2.7"]
        aiohttp["aiohttp >=3.13"]
        slack_bolt["slack-bolt >=1.18"]
        slack_sdk["slack-sdk >=3.27"]
        lark["lark-oapi >=1.5"]
        dingtalk["dingtalk-stream >=0.1"]
    end

    subgraph Auth["Auth / Security"]
        pyjwt["PyJWT[crypto] >=2.12"]
    end

    subgraph Infra["Infra / Scheduling"]
        croniter["croniter >=6.0"]
        mcp_pkg["mcp >=1.2"]
        modal["modal >=1.0"]
        daytona["daytona >=0.148"]
    end

    subgraph Dev["Dev / Test"]
        pytest["pytest >=9.0"]
        pytest_async["pytest-asyncio >=1.3"]
        pytest_xdist["pytest-xdist >=3.0"]
        debugpy["debugpy >=1.8"]
    end

    agent["agent/"] --> Core
    agent --> Auth
    tools_pkg["tools/"] --> Core
    tools_pkg --> Tools
    gateway["gateway/"] --> Messaging
    gateway --> Core
    hermes_cli["hermes_cli/"] --> CLI
    hermes_cli --> Core
    cron["cron/"] --> Infra
    cron --> Core
    acp_adapter["acp_adapter/"] --> Core
    mcp_serve["mcp_serve.py"] --> mcp_pkg
    batch_runner["batch_runner.py"] --> Core
    run_agent["run_agent.py"] --> Core
```
