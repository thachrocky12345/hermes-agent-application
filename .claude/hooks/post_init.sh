#!/usr/bin/env bash
# post_init.sh — runs after /init to keep docs in sync
# Called via: make init  OR  .claude/settings.json post_init hook

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
DOCS_DIR="$REPO_ROOT/docs"
DECISIONS_DIR="$DOCS_DIR/decisions"
ARCH_FILE="$DOCS_DIR/architecture.md"
STRUCTURE_FILE="$DOCS_DIR/structure.md"
SNAPSHOT_FILE="$DECISIONS_DIR/.last_deps_snapshot"
PENDING_FILE="$DECISIONS_DIR/.pending_adr_review"

# ─── 1. Update Last Updated timestamp in docs/architecture.md ────────────────
if [ -f "$ARCH_FILE" ]; then
  TODAY="$(date +%Y-%m-%d)"
  if grep -q "^Last Updated:" "$ARCH_FILE"; then
    sed -i "s/^Last Updated:.*/Last Updated: $TODAY/" "$ARCH_FILE"
  fi
  echo "  [ok] Updated timestamp in docs/architecture.md"
fi

# ─── 2. Regenerate docs/structure.md ─────────────────────────────────────────
echo "  [ok] Regenerating docs/structure.md..."
{
  echo "# Project Structure"
  echo ""
  echo "Generated: $(date +%Y-%m-%d)"
  echo ""
  echo '```'
  # Use find for portable tree output, exclude noise
  cd "$REPO_ROOT"
  find . \
    -not -path './.git/*' \
    -not -path './__pycache__/*' \
    -not -name '__pycache__' \
    -not -path './venv/*' \
    -not -path './.venv/*' \
    -not -name '*.pyc' \
    -not -name '*.pyo' \
    -not -path './node_modules/*' \
    -not -name 'uv.lock' \
    -not -name 'package-lock.json' \
    -not -name '*.egg-info' \
    -maxdepth 4 \
    | sort \
    | sed 's|^\./||' \
    | sed 's|[^/]*/|  |g'
  echo '```'
} > "$STRUCTURE_FILE"
echo "  [ok] docs/structure.md regenerated"

# ─── 3. Diff dependencies against last snapshot ───────────────────────────────
PYPROJECT="$REPO_ROOT/pyproject.toml"
REQUIREMENTS="$REPO_ROOT/requirements.txt"

# Build current snapshot from pyproject.toml (preferred) or requirements.txt
if [ -f "$PYPROJECT" ]; then
  CURRENT_DEPS=$(python3 -c "
import re, sys
with open('$PYPROJECT') as f:
    content = f.read()
# Extract all dependency lines from [project.dependencies] and optional deps
deps = re.findall(r'\"([a-zA-Z0-9_\-\.\[\]]+[>=<!][^\"]+)\"', content)
for d in sorted(set(deps)):
    print(d)
" 2>/dev/null || grep -E '^[[:space:]]*\"[a-zA-Z]' "$PYPROJECT" | tr -d '",' | tr -d ' ' | sort -u)
elif [ -f "$REQUIREMENTS" ]; then
  CURRENT_DEPS=$(grep -v '^#' "$REQUIREMENTS" | grep -v '^$' | sort -u)
else
  CURRENT_DEPS="(no dependency file found)"
fi

mkdir -p "$DECISIONS_DIR"

if [ -f "$SNAPSHOT_FILE" ]; then
  DIFF=$(diff "$SNAPSHOT_FILE" <(echo "$CURRENT_DEPS") || true)
  if [ -n "$DIFF" ]; then
    echo ""
    echo "⚠️  Dependency changes detected since last snapshot:"
    echo "$DIFF" | head -40
    echo ""
    {
      echo "# Pending ADR Review"
      echo "Generated: $(date +%Y-%m-%d %H:%M:%S)"
      echo ""
      echo "## Dependency Diff"
      echo '```diff'
      echo "$DIFF"
      echo '```'
      echo ""
      echo "## Instructions for Claude"
      echo "Process this file during the next /init:"
      echo "- CREATE a new ADR for any new major framework, DB driver, auth lib, or infra file"
      echo "- DEPRECATE existing ADRs if a library was removed"
      echo "- SKIP minor version bumps and dev/test-only deps (pytest, black, ruff, mypy, debugpy)"
      echo "- DELETE this file after processing"
    } > "$PENDING_FILE"
    echo "  [ok] Diff written to docs/decisions/.pending_adr_review"
  else
    echo "  [ok] No dependency changes detected"
  fi
else
  echo "  [ok] No previous snapshot found — creating initial baseline"
fi

# Update snapshot
echo "$CURRENT_DEPS" > "$SNAPSHOT_FILE"
echo "  [ok] docs/decisions/.last_deps_snapshot updated"

# ─── 4. Reminder ─────────────────────────────────────────────────────────────
echo ""
echo "👉 Claude will update diagrams and flows on next /init"
echo ""