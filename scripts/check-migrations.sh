#!/usr/bin/env bash

set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo_root"

status=0
deployed_manifest="supabase/deployed_migrations.sha256"
timestamps_file="$(mktemp "${TMPDIR:-/tmp}/kickr-migration-timestamps.XXXXXX")"
manifest_paths_file="$(mktemp "${TMPDIR:-/tmp}/kickr-deployed-migrations.XXXXXX")"
trap 'rm -f "$timestamps_file" "$manifest_paths_file"' EXIT

sha256_for_file() {
    if command -v sha256sum >/dev/null 2>&1; then
        sha256sum "$1" | awk '{ print $1 }'
    else
        shasum -a 256 "$1" | awk '{ print $1 }'
    fi
}

while IFS= read -r migration; do
    filename="$(basename "$migration")"
    if [[ ! "$filename" =~ ^[0-9]{14}_[a-z0-9_]+\.sql$ ]]; then
        echo "Invalid migration filename: $migration" >&2
        status=1
        continue
    fi
    printf '%s\n' "${filename:0:14}" >> "$timestamps_file"
done < <(find supabase/migrations -maxdepth 1 -type f -name '*.sql' | sort)

duplicates="$(sort "$timestamps_file" | uniq -d)"
if [[ -n "$duplicates" ]]; then
    echo "Duplicate migration timestamps:" >&2
    echo "$duplicates" >&2
    status=1
fi

if [[ ! -f "$deployed_manifest" ]]; then
    echo "Missing deployed migration manifest: $deployed_manifest" >&2
    status=1
else
    hash_status=0
    manifest_count=0
    while read -r expected_hash migration extra; do
        [[ -z "${expected_hash:-}" ]] && continue

        if [[ -n "${extra:-}" ]] ||
            [[ ! "$expected_hash" =~ ^[0-9a-f]{64}$ ]] ||
            [[ ! "$migration" == supabase/migrations/*.sql ]]; then
            echo "Invalid deployed migration manifest entry: $expected_hash ${migration:-} ${extra:-}" >&2
            status=1
            hash_status=1
            continue
        fi

        printf '%s\n' "$migration" >> "$manifest_paths_file"
        manifest_count=$((manifest_count + 1))

        if [[ ! -f "$migration" ]]; then
            echo "Deployed migration was deleted: $migration" >&2
            status=1
            hash_status=1
            continue
        fi

        actual_hash="$(sha256_for_file "$migration")"
        if [[ "$actual_hash" != "$expected_hash" ]]; then
            echo "Deployed migration was modified: $migration" >&2
            status=1
            hash_status=1
        fi

        if command -v git >/dev/null 2>&1 &&
            git rev-parse --is-inside-work-tree >/dev/null 2>&1 &&
            ! git ls-files --error-unmatch "$migration" >/dev/null 2>&1; then
            echo "Deployed migration is not tracked by Git: $migration" >&2
            status=1
        fi
    done < "$deployed_manifest"

    duplicate_manifest_paths="$(sort "$manifest_paths_file" | uniq -d)"
    if [[ -n "$duplicate_manifest_paths" ]]; then
        echo "Duplicate deployed migration manifest paths:" >&2
        echo "$duplicate_manifest_paths" >&2
        status=1
        hash_status=1
    fi

    if [[ "$manifest_count" -eq 0 ]]; then
        echo "Deployed migration manifest is empty: $deployed_manifest" >&2
        status=1
        hash_status=1
    elif [[ "$hash_status" -eq 0 ]]; then
        echo "Verified $manifest_count deployed migration hashes."
    fi
fi

required_base_tables=(
    facilities
    fields
    availability_rules
    slots
    matches
    reservations
    profiles
    game_stats
    field_blackouts
    host_applications
)

missing_base_tables=()
for table in "${required_base_tables[@]}"; do
    if ! grep -Eiq \
        "create[[:space:]]+table([[:space:]]+if[[:space:]]+not[[:space:]]+exists)?[[:space:]]+public\\.${table}([[:space:](]|$)" \
        supabase/migrations/*.sql; then
        missing_base_tables+=("$table")
    fi
done

if [[ "${#missing_base_tables[@]}" -gt 0 ]]; then
    echo "Migration history cannot create the core schema from an empty database." >&2
    echo "Missing CREATE TABLE migrations:" >&2
    printf '  - %s\n' "${missing_base_tables[@]}" >&2
    echo "Pull the canonical remote schema into an initial baseline migration." >&2
    status=1
fi

if [[ "$status" -ne 0 ]]; then
    exit "$status"
fi

echo "Migration filenames, deployed history, and baseline coverage are valid."
