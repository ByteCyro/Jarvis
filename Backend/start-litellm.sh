#!/bin/zsh
set -e

BACKEND_DIR="${0:A:h}"
VENV_PYTHON="$BACKEND_DIR/.venv/bin/python"
LITELLM="$BACKEND_DIR/.venv/bin/litellm"
CONFIG="$BACKEND_DIR/config.yaml"
LOG_DIR="$HOME/Library/Logs/JARVIS"
LOG_FILE="$LOG_DIR/litellm.log"

mkdir -p "$LOG_DIR"

if [[ ! -x "$VENV_PYTHON" ]]; then
  echo "ERROR: Python virtual environment not found:"
  echo "  $BACKEND_DIR/.venv"
  echo "Check that the JARVIS backend virtual environment is installed."
  exit 1
fi

if [[ ! -f "$CONFIG" ]]; then
  echo "ERROR: LiteLLM config not found: $CONFIG"
  exit 1
fi

if [[ ! -x "$LITELLM" ]]; then
  echo "ERROR: LiteLLM executable not found: $LITELLM"
  echo "Activate the backend venv and install LiteLLM in it first."
  exit 1
fi

# Avoid starting a second copy if port 4000 is already listening.
if /usr/sbin/lsof -nP -iTCP:4000 -sTCP:LISTEN >/dev/null 2>&1; then
  echo "LiteLLM already appears to be listening on port 4000."
  exit 0
fi

export LITELLM_MASTER_KEY="sk-jarvis-local-dev"
cd "$BACKEND_DIR"

echo "Starting JARVIS LiteLLM on http://127.0.0.1:4000"
exec "$LITELLM" --config "$CONFIG" --host 127.0.0.1 --port 4000
