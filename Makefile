.PHONY: build run shell help

help:
	@echo "Targets:"
	@echo "  build  – build the claude-sandbox image"
	@echo "  run    – drop into Claude with permissions bypassed"
	@echo "  shell  – bash inside the sandbox"
	@echo ""
	@echo "Mount the current directory by default; override with"
	@echo "CLAUDE_SANDBOX_MOUNT=/path/to/project make run"

build:
	./claude-sandbox build

run:
	./claude-sandbox

shell:
	./claude-sandbox shell
