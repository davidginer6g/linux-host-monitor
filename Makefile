# linux-host-monitor — run `make` to list the targets.
#
# Nothing here changes your system except `install`/`uninstall`, which you
# run yourself with sudo. Everything else uses Docker.

SHELL := bash
.SHELLFLAGS := -euo pipefail -c
.DEFAULT_GOAL := help

# Installation paths. DESTDIR lets you "install" into a staging directory
# (used by the tests) instead of the real /.
DESTDIR    ?=
PREFIX     ?= /opt/linux-host-monitor
CONFDIR    ?= /etc/linux-host-monitor
UNITDIR    ?= /etc/systemd/system

# Tool versions are pinned so results are the same everywhere.
SHELLCHECK_IMAGE := koalaman/shellcheck:v0.11.0
GITLEAKS_IMAGE   := zricethezav/gitleaks:v8.30.1
ACTIONLINT_IMAGE := rhysd/actionlint:1.7.12
TEST_IMAGE       := linux-host-monitor:test

# "=" (not ":=") defers running git until a target actually needs the list.
SHELL_FILES = $(shell git ls-files '*.sh' '*.bats')

.PHONY: help
help: ## Show this help
	@grep -E '^[a-zA-Z_-]+:.*## ' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  \033[36m%-18s\033[0m %s\n", $$1, $$2}'

## --- Quality -------------------------------------------------------------

.PHONY: lint
lint: ## Run shellcheck (scripts, tests) and actionlint (CI workflow)
	docker run --rm -v "$(CURDIR):/mnt:ro" -w /mnt $(SHELLCHECK_IMAGE) -x $(SHELL_FILES)
	docker run --rm -v "$(CURDIR):/repo:ro" -w /repo $(ACTIONLINT_IMAGE) -no-color

.PHONY: secrets
secrets: ## Scan every commit in git history for leaked secrets (gitleaks)
	docker run --rm -v "$(CURDIR):/repo:ro" $(GITLEAKS_IMAGE) git /repo --redact --no-banner

.PHONY: test
test: ## Run unit tests (bats) in a container
	docker build -q --target test -t $(TEST_IMAGE) . >/dev/null
	docker run --rm $(TEST_IMAGE) bats --print-output-on-failure tests/unit

.PHONY: test-integration
test-integration: ## Run the end-to-end test with Docker Compose
	tests/integration/compose_test.sh

.PHONY: verify-units
verify-units: ## Check systemd units (syntax + sandboxing score)
	tests/verify_units.sh

.PHONY: check
check: lint secrets test verify-units test-integration ## Everything CI runs

## --- Demo ----------------------------------------------------------------

.env:
	@echo "Missing .env: run 'cp .env.example .env' and set the passwords." >&2
	@exit 1

.PHONY: demo
demo: .env ## Start PostgreSQL, monitor, fake Telegram and Grafana
	docker compose up -d --build --wait
	@echo
	@echo "Grafana:        http://localhost:$${GRAFANA_PORT:-3000}  (admin / GRAFANA_ADMIN_PASSWORD)"
	@echo "Fake Telegram:  http://localhost:$${TELEGRAM_MOCK_PORT:-8081}/messages"
	@echo "Logs:           make logs"

.PHONY: logs
logs: ## Follow the monitor and fake Telegram logs
	docker compose logs -f monitor telegram-mock

.PHONY: down
down: ## Stop the demo (keeps the data)
	docker compose down

.PHONY: clean
clean: ## Stop the demo and delete its data volumes
	docker compose down -v

## --- Real host (run with sudo) ---------------------------------------------

.PHONY: install
install: ## Install script, config template and systemd units
	install -d -m 755 $(DESTDIR)$(PREFIX)/scripts/lib
	install -m 755 scripts/monitor.sh $(DESTDIR)$(PREFIX)/scripts/
	install -m 644 scripts/lib/*.sh $(DESTDIR)$(PREFIX)/scripts/lib/
	install -d -m 755 $(DESTDIR)$(UNITDIR)
	install -m 644 systemd/linux-host-monitor.service systemd/linux-host-monitor.timer $(DESTDIR)$(UNITDIR)/
	install -d -m 755 $(DESTDIR)$(CONFDIR)
	@# Never overwrite an existing config: it holds your real passwords.
	@if [ ! -e $(DESTDIR)$(CONFDIR)/monitor.env ]; then \
		install -m 600 .env.example $(DESTDIR)$(CONFDIR)/monitor.env; \
		echo "Created $(CONFDIR)/monitor.env: edit it before enabling the timer."; \
	fi
	@echo "Next: sudo systemctl daemon-reload && sudo systemctl enable --now linux-host-monitor.timer"

.PHONY: uninstall
uninstall: ## Remove what install added (keeps your config file)
	-systemctl disable --now linux-host-monitor.timer
	rm -f $(DESTDIR)$(UNITDIR)/linux-host-monitor.service $(DESTDIR)$(UNITDIR)/linux-host-monitor.timer
	rm -rf $(DESTDIR)$(PREFIX)
	@echo "Kept $(CONFDIR)/monitor.env. Run 'sudo systemctl daemon-reload'."
