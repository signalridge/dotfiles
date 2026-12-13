#!/bin/bash

set -euo pipefail

# Sync Codex plugin bundles that provide official app connectors.

echo ":: [13] Syncing Codex connector plugins"

PATH="$HOME/.nix-profile/bin:/opt/homebrew/bin:$HOME/.local/share/aquaproj-aqua/bin:$PATH"
# aqua shims need AQUA_GLOBAL_CONFIG too (code 004 on a fresh machine, where
# ~/.zshenv has not been sourced yet).
# shellcheck source=/dev/null
. "${CHEZMOI_SOURCE_DIR:-$HOME/.local/share/chezmoi}/.chezmoitemplates/shell/source_aqua_env.sh"
codex_cmd="$(command -v codex 2>/dev/null || true)"

if [[ -z "$codex_cmd" ]]; then
    echo "    Skipped (codex not found)"
    exit 0
fi

ensure_plugin() {
    local plugin="$1"
    local plugin_list

    if ! plugin_list="$("$codex_cmd" plugin list)"; then
        echo "    Error: failed to list Codex plugins" >&2
        return 1
    fi
    if printf '%s\n' "$plugin_list" | awk -v p="$plugin" '$1 == p && $2 ~ /^installed,?$/ { found = 1 } END { exit found ? 0 : 1 }'; then
        echo "    Plugin exists: $plugin"
        return 0
    fi

    if ! printf '%s\n' "$plugin_list" | awk -v p="$plugin" '$1 == p { found = 1 } END { exit found ? 0 : 1 }'; then
        echo "    Skipped: $plugin (not available in current Codex marketplace)"
        return 0
    fi

    "$codex_cmd" plugin add "$plugin" >/dev/null
    echo "    Plugin installed: $plugin"
}

ensure_plugin "slack@openai-curated-remote"
