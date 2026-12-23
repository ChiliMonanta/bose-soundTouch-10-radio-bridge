# Root Makefile used by SAM and local development.
#
# SAM sets ARTIFACTS_DIR to the staging directory for the function artifact.
# The binary must be named "bootstrap" for the provided.al2023 runtime.

BIN_NAME ?= bose-cloud-bridge
OUT_DIR ?= dist
GOOS_TARGET ?= linux
GOARCH_TARGET ?= arm64
CGO_ENABLED_TARGET ?= 0
AWS_REGION ?= eu-north-1
STACK_NAME ?= bose-bridge
# Any account ID works; it is only used once for pairing (see pair-speaker).
ACCOUNT_ID ?= 1234567

.PHONY: help build build-local test lint fmt-check fix run-local sam-build deploy destroy configure-speaker pair-speaker clean build-BridgeFunction

help:
	@echo "Targets:"
	@echo "  make build-local   Build local binary to $(OUT_DIR)/$(BIN_NAME)"
	@echo "  make test          Run all tests (Go)"
	@echo "  make lint          Run static checks (fmt-check + go vet)"
	@echo "  make fmt-check     Fail if Go files are not gofmt-formatted"
	@echo "  make fix           Run go fix and format Go files"
	@echo "  make run-local     Run server locally"
	@echo "  make sam-build     Run SAM build in infra/aws"
	@echo "  make deploy        Deploy stack manually via SAM"
	@echo "  make destroy       Destroy stack manually via SAM"
	@echo "  make configure-speaker SPEAKER_IP=<ip>  Configure speaker via ETAP using deployed Lambda URL, then pair it"
	@echo "  make pair-speaker SPEAKER_IP=<ip>       One-time pairing for LOCAL_INTERNET_RADIO, then write presets"
	@echo "  make clean         Remove local build artifacts"
	@echo "  make build         Alias for build-local"

build: build-local

test:
	go test ./...

fmt-check:
	@files="$$(find cmd -type f -name '*.go')"; \
	if [ -n "$$files" ]; then \
		unformatted="$$(gofmt -l $$files)"; \
		if [ -n "$$unformatted" ]; then \
			echo "Unformatted Go files:"; \
			echo "$$unformatted"; \
			exit 1; \
		fi; \
	fi

lint: fmt-check
	go vet ./...

fix:
	go fix ./...
	@files="$$(find cmd -type f -name '*.go')"; \
	if [ -n "$$files" ]; then \
		gofmt -w $$files; \
	fi

build-local:
	@mkdir -p "$(OUT_DIR)"
	@echo "==> Building $(BIN_NAME) ($(GOOS_TARGET)/$(GOARCH_TARGET))"
	CGO_ENABLED="$(CGO_ENABLED_TARGET)" GOOS="$(GOOS_TARGET)" GOARCH="$(GOARCH_TARGET)" \
		go build -ldflags="-s -w" -o "$(OUT_DIR)/$(BIN_NAME)" ./cmd/bose-cloud-bridge
	@echo "==> Build complete: $(OUT_DIR)/$(BIN_NAME)"

run-local:
	go run ./cmd/bose-cloud-bridge

sam-build:
	cd infra/aws && sam build --template-file template.yaml --build-in-source

deploy: sam-build
	cd infra/aws && sam deploy \
		--stack-name "$(STACK_NAME)" \
		--capabilities CAPABILITY_IAM \
		--no-confirm-changeset \
		--no-fail-on-empty-changeset \
		--resolve-s3 \
		--region "$(AWS_REGION)"

destroy:
	cd infra/aws && sam delete \
		--stack-name "$(STACK_NAME)" \
		--region "$(AWS_REGION)" \
		--no-prompts

configure-speaker:
	@if [ -z "$(SPEAKER_IP)" ]; then \
		echo "Error: SPEAKER_IP is required, e.g.: make configure-speaker SPEAKER_IP=192.168.1.xxx"; \
		exit 1; \
	fi
	echo "Get bridge_url"; \
	function_name="$$(aws cloudformation describe-stack-resource \
		--stack-name "$(STACK_NAME)" \
		--region "$(AWS_REGION)" \
		--logical-resource-id BridgeFunction \
		--query "StackResourceDetail.PhysicalResourceId" \
		--output text)"; \
	bridge_url="$$(aws lambda get-function-url-config \
		--function-name "$$function_name" \
		--region "$(AWS_REGION)" \
		--query "FunctionUrl" \
		--output text | sed 's|/$$||')"; \
	echo "Set margeServerUrl"; \
	printf "sys configuration margeServerUrl $${bridge_url}/marge\r\n" | nc -w3 "$(SPEAKER_IP)" 17000; \
	echo "Set bmxRegistryUrl"; \
	printf "sys configuration bmxRegistryUrl $${bridge_url}/bmx/registry/v1/services\r\n" | nc -w3 "$(SPEAKER_IP)" 17000; \
	echo "Set envswitchs"; \
	printf "envswitch boseurls set $${bridge_url} $${bridge_url}\r\n" | nc -w3 "$(SPEAKER_IP)" 17000; \
	echo "Reboot"; \
	printf "sys reboot\r\n" | nc -w3 "$(SPEAKER_IP)" 17000; \
	echo "Speaker configured and rebooting."
	@echo "Waiting for speaker to come back up..."; \
	sleep 30; \
	for i in $$(seq 1 36); do \
		curl -s -m 3 -o /dev/null "http://$(SPEAKER_IP):8090/info" && break; \
		sleep 5; \
	done
	@$(MAKE) --no-print-directory pair-speaker SPEAKER_IP="$(SPEAKER_IP)"

# One-time pairing that gives the speaker the LOCAL_INTERNET_RADIO source.
# The bridge never lists the speaker in the account, so the speaker drops the
# account on the next boot but keeps the source. Presets then stay local
# (scripts/setup-presets.sh) and survive reboots and power loss.
pair-speaker:
	@if [ -z "$(SPEAKER_IP)" ]; then \
		echo "Error: SPEAKER_IP is required, e.g.: make pair-speaker SPEAKER_IP=192.168.1.xxx"; \
		exit 1; \
	fi
	@echo "Pair speaker with account $(ACCOUNT_ID)"; \
	result="$$(curl -s -m 15 -X POST "http://$(SPEAKER_IP):8090/setMargeAccount" \
		-d "<PairDeviceWithAccount><accountId>$(ACCOUNT_ID)</accountId><userAuthToken>bridge</userAuthToken></PairDeviceWithAccount>")"; \
	if ! echo "$$result" | grep -q "<margeAccountUUID>$(ACCOUNT_ID)</margeAccountUUID>"; then \
		echo "Error: pairing failed: $$result"; \
		exit 1; \
	fi; \
	sleep 10; \
	echo "Reboot (the speaker drops the account and keeps the source)"; \
	printf "sys reboot\r\n" | nc -w3 "$(SPEAKER_IP)" 17000; \
	sleep 30; \
	for i in $$(seq 1 36); do \
		curl -s -m 3 -o /dev/null "http://$(SPEAKER_IP):8090/info" && break; \
		sleep 5; \
	done; \
	sleep 20; \
	if curl -s -m 5 "http://$(SPEAKER_IP):8090/sources" | grep -q 'LOCAL_INTERNET_RADIO"[^>]*status="READY"'; then \
		echo "LOCAL_INTERNET_RADIO is READY."; \
	else \
		echo "Error: LOCAL_INTERNET_RADIO is not READY, check http://$(SPEAKER_IP):8090/sources"; \
		exit 1; \
	fi
	./scripts/setup-presets.sh "$(SPEAKER_IP)"
	@echo "If the physical preset buttons do not respond, unplug the speaker for 30 seconds."

clean:
	rm -rf "$(OUT_DIR)"

build-BridgeFunction:
	GOOS=linux GOARCH=arm64 CGO_ENABLED=0 \
		go build -ldflags="-s -w" -o "$(ARTIFACTS_DIR)/bootstrap" \
		./cmd/bose-cloud-bridge
