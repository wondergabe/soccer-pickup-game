#!/usr/bin/env bash

set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo_root"

supabase_config="Game Finded/Config/SupabaseConfig.swift"
stripe_config="Game Finded/Config/StripeConfig.swift"

if [[ ! -f "$supabase_config" ]]; then
    cp SupabaseConfig.example.swift "$supabase_config"
fi
if [[ ! -f "$stripe_config" ]]; then
    cp StripeConfig.example.swift "$stripe_config"
fi

temp_root="${TMPDIR:-/tmp}"
minimum_free_gb="${KICKR_MIN_FREE_GB:-8}"
if [[ ! "$minimum_free_gb" =~ ^[0-9]+$ ]]; then
    echo "KICKR_MIN_FREE_GB must be a whole number." >&2
    exit 1
fi

available_kb="$(df -Pk "$temp_root" | awk 'NR == 2 { print $4 }')"
minimum_kb="$((minimum_free_gb * 1024 * 1024))"
if [[ "$available_kb" -lt "$minimum_kb" ]]; then
    echo "iOS tests require at least ${minimum_free_gb} GB free in $temp_root." >&2
    echo "Available: $((available_kb / 1024 / 1024)) GB." >&2
    exit 1
fi

cleanup_derived_data=0
if [[ -n "${KICKR_DERIVED_DATA_PATH:-}" ]]; then
    derived_data="$KICKR_DERIVED_DATA_PATH"
else
    derived_data="$(mktemp -d "$temp_root/kickr-derived-data.XXXXXX")"
    cleanup_derived_data=1
fi

cleanup() {
    if [[ "$cleanup_derived_data" -eq 1 ]]; then
        rm -rf "$derived_data"
    fi
}
trap cleanup EXIT

destination="${KICKR_TEST_DESTINATION:-platform=iOS Simulator,name=iPhone 17,OS=latest}"

xcodebuild \
    -project "Game Finded.xcodeproj" \
    -scheme "Game Finded" \
    -destination "$destination" \
    -derivedDataPath "$derived_data" \
    test
