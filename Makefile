# PayBridge developer commands. Run `make` to list them.

SHELL := /bin/bash
.DEFAULT_GOAL := help

COMPOSE := docker compose
BASE_URL ?= http://localhost:3000
AMOUNT ?= 1

.PHONY: help setup install env up down ps logs reset-db dev health docs \
	migrate migration studio psql redis-cli demo smoke tunnel load \
	lint format format-check typecheck test test-watch migrations-check \
	build check start image clean

help: ## List all commands
	@awk 'BEGIN {FS = ":.*## "} \
		/^##@ / {printf "\n%s\n", substr($$0, 5)} \
		/^[a-z-]+:.*## / {printf "  %-18s %s\n", $$1, $$2}' $(MAKEFILE_LIST)

##@ Getting started

setup: install env migrate ## First-time setup: packages, .env, databases, migrations
	@echo "Ready. Add your Daraja credentials to .env, then run: make dev"

install: ## Install packages exactly as locked
	npm ci

env: ## Create .env from the example (never overwrites yours)
	@if [ -f .env ]; then echo ".env already exists, left alone"; \
	else cp .env.example .env && echo "Created .env"; fi

dev: migrate ## Start the databases, migrate and run the API with hot reload
	npm run dev

health: ## Check that the API, Postgres and Redis are up
	@curl -sS --fail-with-body --max-time 5 $(BASE_URL)/health && echo

docs: ## Print the address of the API docs
	@echo "$(BASE_URL)/docs"

##@ Databases

up: ## Start Postgres and Redis and wait until they are healthy
	$(COMPOSE) up -d --wait

down: ## Stop Postgres and Redis (keeps your data)
	$(COMPOSE) down

ps: ## Show container status
	$(COMPOSE) ps

logs: ## Follow the Postgres and Redis logs
	$(COMPOSE) logs -f --tail=100

migrate: up ## Apply migrations
	npm run db:migrate

migration: ## Generate a migration after editing src/db/schema.ts
	npm run db:generate

studio: up ## Browse the database in Drizzle Studio
	npm run db:studio

psql: up ## Open a SQL shell
	$(COMPOSE) exec postgres psql -U paybridge paybridge

redis-cli: up ## Open a Redis shell
	$(COMPOSE) exec redis redis-cli

reset-db: ## Delete ALL local data and start fresh (asks first)
	@read -r -p "Delete all local PayBridge data? Type yes: " answer; \
		[ "$$answer" = "yes" ] || { echo "Cancelled"; exit 1; }
	$(COMPOSE) down -v
	$(MAKE) migrate

##@ M-Pesa (PHONE=0712345678, optional AMOUNT=1)

demo: ## Walk through a payment as a merchant (needs the API running)
	@test -n "$(PHONE)" || { echo "Usage: make demo PHONE=0712345678"; exit 1; }
	BASE_URL="$(BASE_URL)" npm run demo -- "$(PHONE)" "$(AMOUNT)"

smoke: up ## Test your Daraja sandbox credentials
	@test -n "$(PHONE)" || { echo "Usage: make smoke PHONE=0712345678"; exit 1; }
	npm run mpesa:smoke -- "$(PHONE)" "$(AMOUNT)"

tunnel: ## Public URL for callbacks; put it in .env as PUBLIC_BASE_URL
	cloudflared tunnel --url http://localhost:3000

##@ Quality

check: lint format-check typecheck migrations-check test build ## Run the CI checks (except secret scanning)

lint: ## Run ESLint
	npm run lint

format: ## Format the code
	npm run format

format-check: ## Check formatting without changing files
	npx prettier --check .

typecheck: ## Check types
	npm run typecheck

migrations-check: ## Fail if drizzle/ has uncommitted or missing migrations
	npm run db:generate
	@test -z "$$(git status --porcelain -- drizzle)" || { \
		git status --short -- drizzle; \
		echo "Commit the migration files above."; exit 1; }

test: ## Run the tests (needs Docker, not your local databases)
	npm test

test-watch: ## Run the tests on every change
	npm run test:watch

load: ## Load test the rate limiter: make load API_KEY=pb_test_... (needs k6)
	@test -n "$(API_KEY)" || { echo "Usage: make load API_KEY=pb_test_..."; exit 1; }
	@BASE_URL="$(BASE_URL)" API_KEY="$(API_KEY)" k6 run load/rate-limit.js

##@ Production build

build: ## Compile to dist/
	npm run build

start: build up ## Run the compiled build with your .env
	node --env-file=.env dist/db/migrate.js
	node --env-file=.env dist/server.js

image: ## Build the Docker image
	docker build -t paybridge .

clean: ## Delete build output and test coverage
	rm -rf dist coverage
