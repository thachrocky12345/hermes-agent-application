# Skill: /init — Project Sync

This skill is automatically loaded and MUST be followed completely every time `/init` is run.

## Trigger

Activated by: `/init`

---

## Step-by-Step Instructions

### 1. Scan Full Project Structure

Walk the entire project tree (excluding `.git`, `__pycache__`, `venv`, `.venv`, `*.pyc`, `node_modules`, `uv.lock`, `package-lock.json`).

Identify:
- Top-level packages and modules
- Entry points (`pyproject.toml [project.scripts]`, `cli.py`, `run_agent.py`, etc.)
- Framework and library usage (infer from imports and config files)
- External service integrations

---

### 2. Update CLAUDE.md

Refresh the following sections (do NOT remove or reorder other sections):

- **Tech Stack** — detected frameworks, libraries, runtimes from `pyproject.toml` / `requirements.txt`
- **Project Structure** — regenerate directory tree (top 2 levels)
- **Key Modules** — detected packages and their responsibilities
- **Known Dependencies** — full dependency list with version ranges; update `Last synced` timestamp

---

### 3. Update docs/architecture.md

- Update the `Last Updated` timestamp at the top
- Add any newly detected system layers or components under **System Layers**
- Add new external dependencies under **Tech Stack**
- Add links to new diagrams or flows if created

---

### 4. Process docs/decisions/.pending_adr_review

Check whether `docs/decisions/.pending_adr_review` exists.

If it does:

**CREATE a new ADR** when any of the following are newly detected (not in existing ADRs):
- A major framework (e.g., FastAPI, Django, Flask, SQLAlchemy)
- A new database driver (e.g., asyncpg, psycopg2, motor, pymongo)
- An auth library (e.g., authlib, python-jose, passlib, PyJWT)
- A new infrastructure file (e.g., Dockerfile, docker-compose.yml, k8s/)
- A significant external API client (e.g., openai, anthropic, stripe)

**DEPRECATE an existing ADR** if a previously recorded library is no longer present in the dependency files.

**UPDATE an ADR status** if a library was superseded by another (e.g., `requests` replaced by `httpx`).

**SKIP**:
- Minor version bumps (e.g., `pydantic 2.1.0 → 2.1.1`)
- Dev/test-only dependencies: `pytest`, `pytest-asyncio`, `pytest-xdist`, `black`, `ruff`, `mypy`, `debugpy`

Use `docs/decisions/_template.md` for all new ADRs.
Number ADRs sequentially: `ADR-001`, `ADR-002`, etc.
Save each ADR as `docs/decisions/ADR-NNN-short-title.md`.

---

### 5. Update docs/decisions/index.md

After any ADR create/update/deprecate, update the index table:

```
| # | Title | Status | Date |
```

---

### 6. Delete .pending_adr_review

After processing, delete `docs/decisions/.pending_adr_review`.

---

### 7. Update Known Dependencies Baseline in CLAUDE.md

Update the `Known Dependencies` section with the current full dependency snapshot and today's date as `Last synced`.

---

### 8. Generate / Update All Diagrams and Flows

Read and follow `.claude/skills/diagrams/SKILL.md` completely.

Generate or update:
- `docs/diagrams/architecture.md`
- `docs/diagrams/dependencies.md`
- `docs/diagrams/data-model.md`
- `docs/diagrams/deployment.md`
- `docs/flows/request-flow.md`
- `docs/flows/auth-flow.md`
- `docs/flows/data-flow.md`
- `docs/flows/error-flow.md`

Update `docs/diagrams/index.md` and `docs/flows/index.md` with current timestamps.

---

### 9. Final Summary

Output exactly this format:

```
✅ Init sync complete
  Updated:  [list of files modified]
  Created ADRs: [list, or "none"]
  Diagrams updated: [list of diagram files]
  Flows updated: [list of flow files]
  Skipped: [reasons, or "none"]
```

---

## Rules

- DO NOT skip any step even if nothing appears to have changed.
- ALWAYS regenerate diagrams — they must reflect the current state.
- NEVER delete existing content from CLAUDE.md; only update the designated sections.
- NEVER delete a diagram file; mark removed components as `[REMOVED]`.