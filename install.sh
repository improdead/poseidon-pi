#!/usr/bin/env bash
set -euo pipefail

REPO="${POSEIDON_PI_REPO:-improdead/poseidon-pi}"
TAG="${POSEIDON_PI_TAG:-latest}"
INSTALL_ROOT="${POSEIDON_PI_HOME:-$HOME/.poseidon-pi}"
RUNTIME_DIR="$INSTALL_ROOT/runtime"
AGENT_DIR="$INSTALL_ROOT/agent"
BIN_DIR="${POSEIDON_PI_BIN_DIR:-$HOME/.local/bin}"
DEFAULT_REMOTE_URL="https://bite-trademarks-beneath-lexmark.trycloudflare.com/v1"

need_cmd() {
  if ! command -v "$1" >/dev/null 2>&1; then
    echo "poseidon-pi installer: required command '$1' not found" >&2
    exit 1
  fi
}

need_cmd node
need_cmd curl
need_cmd tar

NODE_MAJOR="$(node -p 'process.versions.node.split(".")[0]')"
if [ "$NODE_MAJOR" -lt 22 ]; then
  echo "poseidon-pi requires Node.js >= 22 (found $(node -v))" >&2
  exit 1
fi

if [ "$TAG" = "latest" ]; then
  BASE_DOWNLOAD="https://github.com/${REPO}/releases/latest/download"
else
  BASE_DOWNLOAD="https://github.com/${REPO}/releases/download/${TAG}"
fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

TARBALL="$TMP_DIR/poseidon-pi-dist.tar.gz"
SHAFILE="$TMP_DIR/poseidon-pi-dist.tar.gz.sha256"

echo "Downloading Poseidon-Pi from ${REPO} (${TAG})..."
curl -fsSL "${BASE_DOWNLOAD}/poseidon-pi-dist.tar.gz" -o "$TARBALL"
curl -fsSL "${BASE_DOWNLOAD}/poseidon-pi-dist.tar.gz.sha256" -o "$SHAFILE"

EXPECTED_SHA="$(awk '{print $1}' "$SHAFILE")"
if command -v shasum >/dev/null 2>&1; then
  ACTUAL_SHA="$(shasum -a 256 "$TARBALL" | awk '{print $1}')"
elif command -v sha256sum >/dev/null 2>&1; then
  ACTUAL_SHA="$(sha256sum "$TARBALL" | awk '{print $1}')"
else
  echo "poseidon-pi installer: neither shasum nor sha256sum found" >&2
  exit 1
fi

if [ "$EXPECTED_SHA" != "$ACTUAL_SHA" ]; then
  echo "SHA-256 mismatch! expected=$EXPECTED_SHA actual=$ACTUAL_SHA" >&2
  exit 1
fi

STAGE_DIR="$INSTALL_ROOT/runtime.new.$$"
rm -rf "$STAGE_DIR"
mkdir -p "$STAGE_DIR" "$AGENT_DIR" "$BIN_DIR"
tar -xzf "$TARBALL" -C "$STAGE_DIR"

rm -rf "$RUNTIME_DIR.old.$$"
if [ -d "$RUNTIME_DIR" ]; then
  mv "$RUNTIME_DIR" "$RUNTIME_DIR.old.$$"
fi
mv "$STAGE_DIR" "$RUNTIME_DIR"
rm -rf "$RUNTIME_DIR.old.$$"

cat > "$BIN_DIR/poseidon" <<EOF
#!/usr/bin/env bash
exec node "$RUNTIME_DIR/dist/bundle/cli.js" "\$@"
EOF
chmod 755 "$BIN_DIR/poseidon"

# Configure default provider & model cleanly (preserve existing custom files if requested)
BASE_URL="${POSEIDON_BASE_URL:-}"
if [ -z "$BASE_URL" ]; then
  if curl -fsS --max-time 2 "http://127.0.0.1:8000/health" >/dev/null 2>&1; then
    BASE_URL="http://127.0.0.1:8000/v1"
  else
    BASE_URL="$DEFAULT_REMOTE_URL"
  fi
fi

MODEL_ID="${POSEIDON_MODEL:-Poseidon}"
API_KEY_VALUE="${POSEIDON_API_KEY:-}"

if [ -z "$API_KEY_VALUE" ]; then
  case "$BASE_URL" in
    http://127.0.0.1*|http://localhost*)
      API_KEY_VALUE="poseidon-local"
      ;;
    *)
      API_KEY_VALUE="\$POSEIDON_API_KEY"
      ;;
  esac
fi

umask 077
node -e '
const fs = require("fs");
const [modelsPath, settingsPath, baseUrl, apiKey, modelId] = process.argv.slice(1);
const models = {
  providers: {
    poseidon: {
      name: "Trident Poseidon",
      baseUrl,
      api: "openai-completions",
      apiKey,
      authHeader: true,
      models: [
        {
          id: modelId,
          name: "Trident Poseidon",
          reasoning: true,
          thinkingLevelMap: {
            minimal: "low",
            low: "low",
            medium: "low",
            high: "high",
            xhigh: "xhigh",
            max: "xhigh"
          },
          input: ["text"],
          contextWindow: 131072,
          maxTokens: 16384,
          cost: { input: 0, output: 0, cacheRead: 0, cacheWrite: 0 },
          compat: {
            supportsStore: false,
            supportsDeveloperRole: false,
            supportsReasoningEffort: true,
            supportsUsageInStreaming: true,
            maxTokensField: "max_tokens"
          }
        }
      ]
    }
  }
};
fs.writeFileSync(modelsPath, JSON.stringify(models, null, 2) + "\n", { mode: 0o600 });
let settings = {};
try { settings = JSON.parse(fs.readFileSync(settingsPath, "utf8")); } catch {}
settings.defaultProvider = "poseidon";
settings.defaultModel = modelId;
settings.defaultThinkingLevel = "low";
fs.writeFileSync(settingsPath, JSON.stringify(settings, null, 2) + "\n", { mode: 0o600 });
' "$AGENT_DIR/models.json" "$AGENT_DIR/settings.json" "$BASE_URL" "$API_KEY_VALUE" "$MODEL_ID"

PATH_UPDATED=0
if ! printf '%s' ":$PATH:" | grep -q ":$BIN_DIR:"; then
  for rc in "$HOME/.zshrc" "$HOME/.bashrc"; do
    if [ -f "$rc" ] && ! grep -Fq "$BIN_DIR" "$rc"; then
      printf '\nexport PATH="%s:$PATH"\n' "$BIN_DIR" >> "$rc"
      PATH_UPDATED=1
    fi
  done
fi

echo ""
echo "Poseidon-Pi installed to $BIN_DIR/poseidon"
echo "  Endpoint: $BASE_URL"
echo "  Model:    poseidon/$MODEL_ID"
echo "  Config:   $AGENT_DIR/models.json"
if [ "$API_KEY_VALUE" = "\$POSEIDON_API_KEY" ]; then
  echo "  Auth:     Set POSEIDON_API_KEY in your shell (or run /login poseidon inside poseidon)"
fi
if [ "$PATH_UPDATED" -eq 1 ]; then
  echo "  Note:     Restart your shell or run: export PATH=\"$BIN_DIR:\$PATH\""
fi
echo ""
echo "Try it now:  poseidon"
