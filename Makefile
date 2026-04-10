.PHONY: init diagrams help

init:
	@bash .claude/hooks/post_init.sh
	@echo "Now run /init inside Claude Code to sync all docs, ADRs, diagrams and flows"

diagrams:
	@echo "Run /init inside Claude Code to regenerate all diagrams and flows"

help:
	@echo "Available targets:"
	@echo "  make init      — run post_init hook, then use /init in Claude Code to sync docs"
	@echo "  make diagrams  — reminder to run /init in Claude Code"
