#!/usr/bin/env bash
set -euo pipefail

# Invoke OpenAI Codex CLI non-interactively for the dual-agent-review workflow (macOS/Linux).
REPO_DIR="$(pwd)"
PROMPT_FILE=""
OUTPUT_FILE=""
SANDBOX="read-only"
MODEL=""
KEEP_SESSION=0
SKIP_GIT_CHECK=0
CHECK_ONLY=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --repo-dir) REPO_DIR="$2"; shift 2 ;;
    --prompt-file) PROMPT_FILE="$2"; shift 2 ;;
    --output-file) OUTPUT_FILE="$2"; shift 2 ;;
    --sandbox) SANDBOX="$2"; shift 2 ;;
    --model) MODEL="$2"; shift 2 ;;
    --keep-session) KEEP_SESSION=1; shift ;;
    --skip-git-check) SKIP_GIT_CHECK=1; shift ;;
    --check-only) CHECK_ONLY=1; shift ;;
    *) echo "Unknown argument: $1" >&2; exit 2 ;;
  esac
done

if [[ "$SANDBOX" != "read-only" && "$SANDBOX" != "workspace-write" ]]; then
  echo "INVALID_SANDBOX: must be 'read-only' or 'workspace-write'." >&2
  exit 2
fi

if ! CODEX_BIN="$(command -v codex 2>/dev/null)"; then
  echo "CODEX_STATUS=NOT_FOUND"
  echo "CODEX_NOT_FOUND: Could not find 'codex' on PATH. Install with 'npm install -g @openai/codex'." >&2
  exit 10
fi

CODEX_HOME_DIR="${CODEX_HOME:-$HOME/.codex}"
CONFIG_TOML="$CODEX_HOME_DIR/config.toml"
USES_CUSTOM_NO_AUTH=0
CONFIGURED_PROVIDER=""
CONFIGURED_MODEL=""
CONFIGURED_EFFORT=""

if [[ -f "$CONFIG_TOML" ]]; then
  CURRENT_SECTION=""
  while IFS= read -r line || [[ -n "$line" ]]; do
    if [[ "$line" =~ ^[[:space:]]*\[([^\]]+)\] ]]; then
      CURRENT_SECTION="${BASH_REMATCH[1]}"
      continue
    fi
    if [[ -z "$CURRENT_SECTION" ]]; then
      if [[ "$line" =~ ^[[:space:]]*model_provider[[:space:]]*=[[:space:]]*\"([^\"]+)\" ]]; then
        CONFIGURED_PROVIDER="${BASH_REMATCH[1]}"
      elif [[ "$line" =~ ^[[:space:]]*model[[:space:]]*=[[:space:]]*\"([^\"]+)\" ]]; then
        CONFIGURED_MODEL="${BASH_REMATCH[1]}"
      elif [[ "$line" =~ ^[[:space:]]*model_reasoning_effort[[:space:]]*=[[:space:]]*\"([^\"]+)\" ]]; then
        CONFIGURED_EFFORT="${BASH_REMATCH[1]}"
      fi
    elif [[ -n "$CONFIGURED_PROVIDER" && "$CURRENT_SECTION" == "model_providers.$CONFIGURED_PROVIDER" ]]; then
      if [[ "$line" =~ ^[[:space:]]*requires_openai_auth[[:space:]]*=[[:space:]]*false ]]; then
        USES_CUSTOM_NO_AUTH=1
      fi
    fi
  done < "$CONFIG_TOML"
fi

AUTH_INFO=""
if [[ "$USES_CUSTOM_NO_AUTH" -eq 1 ]]; then
  AUTH_INFO="custom provider '$CONFIGURED_PROVIDER' (requires_openai_auth = false)"
elif [[ -n "${OPENAI_API_KEY:-}" ]]; then
  AUTH_INFO="OPENAI_API_KEY environment variable"
else
  set +e
  LOGIN_OUT="$("$CODEX_BIN" login status 2>&1)"
  LOGIN_CODE=$?
  set -e
  if [[ $LOGIN_CODE -ne 0 || "$LOGIN_OUT" == *"Not logged in"* ]]; then
    echo "CODEX_BIN=$CODEX_BIN"
    echo "CODEX_STATUS=NOT_LOGGED_IN"
    echo "CODEX_NOT_LOGGED_IN: Codex CLI is not authenticated. Run 'codex login' once to enable Auto Mode." >&2
    exit 11
  fi
  AUTH_INFO="$LOGIN_OUT"
fi

if [[ "$CHECK_ONLY" -eq 1 ]]; then
  echo "CODEX_BIN=$CODEX_BIN"
  echo "CODEX_STATUS=READY"
  echo "AUTH_MODE=$AUTH_INFO"
  [[ -n "$CONFIGURED_MODEL" ]] && echo "DEFAULT_MODEL=$CONFIGURED_MODEL"
  [[ -n "$CONFIGURED_EFFORT" ]] && echo "DEFAULT_REASONING_EFFORT=$CONFIGURED_EFFORT"
  exit 0
fi

if [[ -z "$PROMPT_FILE" || ! -f "$PROMPT_FILE" ]]; then
  echo "PROMPT_FILE_MISSING: Provide an existing --prompt-file path." >&2
  exit 12
fi
if [[ -z "$OUTPUT_FILE" ]]; then
  echo "OUTPUT_FILE_MISSING: Provide --output-file path." >&2
  exit 13
fi

mkdir -p "$(dirname "$OUTPUT_FILE")"

ARGS=(exec -s "$SANDBOX" -C "$REPO_DIR" -o "$OUTPUT_FILE" --color never)
[[ "$KEEP_SESSION" -eq 0 ]] && ARGS+=(--ephemeral)
[[ "$SKIP_GIT_CHECK" -eq 1 ]] && ARGS+=(--skip-git-repo-check)
[[ -n "$MODEL" ]] && ARGS+=(-m "$MODEL")
ARGS+=(-)

"$CODEX_BIN" "${ARGS[@]}" < "$PROMPT_FILE"

echo "CODEX_EXEC_OK"
echo "OUTPUT_FILE=$OUTPUT_FILE"
