#!/usr/bin/env bash

set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo_root"

if ! command -v deno >/dev/null 2>&1; then
    echo "Deno is required. Install the version used by CI before continuing." >&2
    exit 1
fi

deno fmt --check supabase/functions
deno lint supabase/functions
deno test supabase/functions/_shared/*.test.ts
