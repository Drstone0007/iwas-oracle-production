# IWAS ORACLE — Makefile
# I WAS before I AM
#
# Usage:
#   make setup    — First-time setup (copy .env, pull models)
#   make up       — Start the full ORACLE stack
#   make down     — Stop everything
#   make logs     — Tail all logs
#   make status   — Health check all services
#   make germinate GOAL="..." — Run a single germination cycle
#   make deploy   — Deploy to production (requires SSH_HOST)

SHELL := /bin/bash
.DEFAULT_GOAL := help
COMPOSE := docker compose
ORACLE_URL := http://localhost:8000

.PHONY: help setup up down restart logs status shell germinate pull-models \
        neo4j-browser grafana deploy clean test

# ─── COLORS ───
GOLD  := \033[38;5;220m
RESET := \033[0m
BOLD  := \033[1m

help: ## Show this help
	@echo ""
	@echo "$(GOLD)$(BOLD)IWAS ORACLE$(RESET)"
	@echo "$(GOLD)I WAS before I AM$(RESET)"
	@echo ""
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | \
		awk 'BEGIN {FS = ":.*?## "}; {printf "  $(GOLD)%-18s$(RESET) %s\n", $$1, $$2}'
	@echo ""

# ─── SETUP ───

setup: ## First-time setup — copy .env, validate dependencies
	@echo "$(GOLD)Setting up IWAS ORACLE...$(RESET)"
	@if [ ! -f .env ]; then \
		cp .env.example .env; \
		echo "  Created .env from .env.example — please edit it."; \
	else \
		echo "  .env already exists."; \
	fi
	@command -v docker >/dev/null 2>&1 || { echo "ERROR: Docker not found. Install Docker first."; exit 1; }
	@command -v docker compose >/dev/null 2>&1 || { echo "ERROR: Docker Compose not found."; exit 1; }
	@mkdir -p config/{openclaw,neo4j,prometheus,grafana/dashboards,grafana/datasources}
	@echo "  Directories created."
	@echo ""
	@echo "$(GOLD)Next steps:$(RESET)"
	@echo "  1. Edit .env with your settings"
	@echo "  2. Run: make up"
	@echo "  3. Run: make pull-models  (downloads LLM — ~20GB)"

# ─── LIFECYCLE ───

up: ## Start the full ORACLE stack
	@echo "$(GOLD)Starting IWAS ORACLE...$(RESET)"
	@$(COMPOSE) up -d --build
	@echo ""
	@$(MAKE) status

down: ## Stop all services
	@echo "Stopping IWAS ORACLE..."
	@$(COMPOSE) down

restart: ## Restart ORACLE core only
	@$(COMPOSE) restart oracle

pull-models: ## Pull required Ollama models (~20GB)
	@echo "$(GOLD)Pulling LLM models... (this takes a while)$(RESET)"
	@docker exec iwas-ollama ollama pull $${LLM_MODEL:-qwen2.5:32b}
	@docker exec iwas-ollama ollama pull nomic-embed-text
	@echo "Models ready."

# ─── MONITORING ───

logs: ## Tail logs for all services
	@$(COMPOSE) logs -f --tail=100

logs-oracle: ## Tail ORACLE core logs only
	@$(COMPOSE) logs -f oracle

status: ## Health check all services
	@echo ""
	@echo "$(GOLD)IWAS ORACLE — Service Status$(RESET)"
	@echo "────────────────────────────────────"
	@for service in oracle mirofish neo4j ollama openclaw redis; do \
		STATUS=$$($(COMPOSE) ps $$service --format json 2>/dev/null | python3 -c "import sys,json; d=json.load(sys.stdin); print(d.get('Health','unknown') if isinstance(d,dict) else d[0].get('Health','unknown'))" 2>/dev/null || echo "unknown"); \
		if [ "$$STATUS" = "healthy" ]; then \
			echo "  ✓ $$service"; \
		elif [ "$$STATUS" = "starting" ]; then \
			echo "  ⟳ $$service (starting)"; \
		else \
			echo "  ✗ $$service ($$STATUS)"; \
		fi; \
	done
	@echo ""

neo4j-browser: ## Open Neo4j browser
	@open http://localhost:7474 || xdg-open http://localhost:7474

grafana: ## Open Grafana dashboard
	@open http://localhost:3001 || xdg-open http://localhost:3001

# ─── ORACLE CLI ───

germinate: ## Run a germination cycle (GOAL="your goal here")
	@if [ -z "$(GOAL)" ]; then \
		echo "Usage: make germinate GOAL=\"your goal here\""; \
		exit 1; \
	fi
	@echo "$(GOLD)Germinating: $(GOAL)$(RESET)"
	@curl -s -X POST $(ORACLE_URL)/germinate \
		-H "Content-Type: application/json" \
		-d '{"goal":"$(GOAL)","channel":"cli","sender":"human"}' \
		| python3 -m json.tool

status-oracle: ## Check ORACLE health and recent cycles
	@curl -s $(ORACLE_URL)/health | python3 -m json.tool

recent-cycles: ## Show recent germination cycles
	@curl -s $(ORACLE_URL)/cycles | python3 -m json.tool

# ─── DEVELOPMENT ───

shell: ## Shell into ORACLE container
	@$(COMPOSE) exec oracle bash

shell-neo4j: ## Shell into Neo4j container
	@$(COMPOSE) exec neo4j cypher-shell -u $${NEO4J_USER:-neo4j} -p $${NEO4J_PASSWORD:-oracle_secret}

test: ## Run test suite
	@$(COMPOSE) exec oracle python -m pytest tests/ -v --tb=short

lint: ## Lint Python code
	@$(COMPOSE) exec oracle python -m ruff check oracle/ --fix
	@$(COMPOSE) exec oracle python -m mypy oracle/ --ignore-missing-imports

# ─── DEPLOYMENT ───

deploy: ## Deploy to production server (SSH_HOST required)
	@if [ -z "$(SSH_HOST)" ]; then \
		echo "Usage: make deploy SSH_HOST=user@your-server.com"; \
		exit 1; \
	fi
	@echo "$(GOLD)Deploying to $(SSH_HOST)...$(RESET)"
	@rsync -avz --exclude='.git' --exclude='__pycache__' \
		--exclude='*.pyc' --exclude='.env' \
		. $(SSH_HOST):/opt/iwas-oracle/
	@ssh $(SSH_HOST) "cd /opt/iwas-oracle && make up"
	@echo "Deployed."

# ─── CLEANUP ───

clean: ## Remove containers and volumes (DESTRUCTIVE)
	@echo "WARNING: This will destroy all data. Press Ctrl+C to cancel."
	@sleep 5
	@$(COMPOSE) down -v --remove-orphans
	@docker system prune -f

clean-workspace: ## Clear ORACLE workspace only
	@$(COMPOSE) exec oracle rm -rf /workspace/*
	@echo "Workspace cleared."

# ─── BINARY BUILD ───

build-binary: ## Compile ORACLE to a single standalone binary (no Python required)
	@echo "$(GOLD)Building ORACLE binary...$(RESET)"
	@pip install pyinstaller --quiet
	@pyinstaller \
		--onefile \
		--name oracle \
		--hidden-import apscheduler.jobstores.sqlalchemy \
		--hidden-import apscheduler.executors.asyncio \
		--hidden-import uvicorn.logging \
		--hidden-import uvicorn.loops.auto \
		--hidden-import uvicorn.protocols.http.auto \
		oracle/runtime.py
	@echo "$(GOLD)Binary built: dist/oracle$(RESET)"
	@echo "  Deploy: cp dist/oracle /usr/local/bin/oracle"
	@echo "  Run:    oracle start --daemon"

install-binary: build-binary ## Install oracle binary to /usr/local/bin
	@cp dist/oracle /usr/local/bin/oracle
	@chmod +x /usr/local/bin/oracle
	@echo "$(GOLD)✓ oracle installed to /usr/local/bin/oracle$(RESET)"
	@echo "  Run: oracle version"
