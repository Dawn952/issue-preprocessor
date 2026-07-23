#!/usr/bin/env bash
# ============================================================================
# install.sh — First-time setup wizard for issue-preprocessor
#
# Walks you through configuring:
#   - Target GitHub repo
#   - Labels to include / exclude
#   - Your GitHub username (for "already handled" detection)
#   - Team members (model owners, triagers, maintainers)
#
# Generates config.json in the project root.
# ============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
CONFIG_FILE="${PROJECT_DIR}/config.json"
TEMPLATE_FILE="${PROJECT_DIR}/config.json.template"

# ── Color helpers ────────────────────────────────────────────────────────────
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
BOLD='\033[1m'
RESET='\033[0m'

print_header() {
    echo ""
    echo -e "${CYAN}${BOLD}╔══════════════════════════════════════════════════╗${RESET}"
    echo -e "${CYAN}${BOLD}║     Issue Preprocessor — First-Time Setup        ║${RESET}"
    echo -e "${CYAN}${BOLD}╚══════════════════════════════════════════════════╝${RESET}"
    echo ""
}

print_step() {
    echo -e "${YELLOW}${BOLD}▶ $*${RESET}"
}

ask() {
    local prompt="$1"
    local default="${2:-}"
    local answer

    if [ -n "$default" ]; then
        read -r -p "$(echo -e "  ${prompt} [${default}]: ")" answer
        answer="${answer:-$default}"
    else
        read -r -p "$(echo -e "  ${prompt}: ")" answer
    fi
    echo "$answer"
}

ask_list() {
    local prompt="$1"
    local default="${2:-}"
    local answer

    if [ -n "$default" ]; then
        read -r -p "$(echo -e "  ${prompt} (comma-separated) [${default}]: ")" answer
        answer="${answer:-$default}"
    else
        read -r -p "$(echo -e "  ${prompt} (comma-separated): ")" answer
    fi
    echo "$answer"
}

# ── Prerequisite checks ─────────────────────────────────────────────────────
check_prereqs() {
    print_step "Checking prerequisites..."

    if ! command -v jq &>/dev/null; then
        echo -e "${RED}  ✗ jq not found. Please install jq first:${RESET}"
        echo "    Windows: winget install jqlang.jq"
        echo "    macOS:   brew install jq"
        echo "    Linux:   apt install jq"
        exit 1
    fi
    echo -e "${GREEN}  ✓ jq found${RESET}"

    if ! command -v gh &>/dev/null; then
        echo -e "${RED}  ✗ gh (GitHub CLI) not found. Please install:${RESET}"
        echo "    Windows: winget install GitHub.cli"
        echo "    macOS:   brew install gh"
        echo "    Linux:   see https://github.com/cli/cli/blob/trunk/docs/install_linux.md"
        exit 1
    fi
    echo -e "${GREEN}  ✓ gh found${RESET}"

    if ! gh auth status &>/dev/null 2>&1; then
        echo -e "${RED}  ✗ Not authenticated with GitHub. Run 'gh auth login' first.${RESET}"
        exit 1
    fi
    echo -e "${GREEN}  ✓ gh authenticated${RESET}"
}

# ── Detect GitHub username ───────────────────────────────────────────────────
detect_username() {
    gh api user --jq '.login' 2>/dev/null || echo ""
}

# ── Prompt for repo ──────────────────────────────────────────────────────────
configure_repo() {
    echo ""
    print_step "Step 1/5: Target Repository"

    local repo
    repo=$(ask "GitHub repo to scan (owner/repo)" "vllm-project/vllm-ascend")
    echo "$repo"
}

# ── Prompt for labels ────────────────────────────────────────────────────────
configure_labels() {
    echo ""
    print_step "Step 2/5: Label Configuration"

    local include
    include=$(ask "Label to INCLUDE (issues must have this)" "llm-model")

    local exclude
    exclude=$(ask_list "Labels to EXCLUDE (comma-separated)" "wait-feedback, closed, stale")

    echo "${include}|${exclude}"
}

# ── Prompt for user identity ─────────────────────────────────────────────────
configure_identity() {
    echo ""
    print_step "Step 3/5: Team Identity"

    local detected
    detected=$(detect_username)
    local user
    user=$(ask "Your GitHub username" "$detected")

    # Read default triagers/maintainers from template
    local default_triagers default_maintainers
    default_triagers=$(jq -r '.triagers | join(", ")' "$TEMPLATE_FILE" 2>/dev/null || echo "")
    default_maintainers=$(jq -r '.maintainers | join(", ")' "$TEMPLATE_FILE" 2>/dev/null || echo "")

    local triagers_raw
    triagers_raw=$(ask_list "Triagers who actively process issues" "$default_triagers")

    local maintainers_raw
    maintainers_raw=$(ask_list "Maintainers who can distribute/close issues" "$default_maintainers")

    echo "${user}|${triagers_raw}|${maintainers_raw}"
}

# ── Prompt for model-owner mapping ───────────────────────────────────────────
configure_models() {
    echo ""
    print_step "Step 4/5: Model ↔ Owner Mapping"

    echo -e "  ${CYAN}For each model series, enter the GitHub handle of the person${RESET}"
    echo -e "  ${CYAN}responsible for issues related to that model.${RESET}"
    echo -e "  ${CYAN}Leave blank to keep the model, press Enter on an empty line to stop adding.${RESET}"
    echo ""

    # Read default models from template
    local default_models
    default_models=$(jq -c '.models' "$TEMPLATE_FILE" 2>/dev/null || echo "[]")

    local models_json="["
    local first=true
    local count=0

    # Iterate through default models as a starting point
    local model_count
    model_count=$(echo "$default_models" | jq 'length' 2>/dev/null || echo "0")

    for i in $(seq 0 $((model_count - 1))); do
        local series default_owner patterns
        series=$(echo "$default_models" | jq -r ".[$i].series" 2>/dev/null)
        default_owner=$(echo "$default_models" | jq -r ".[$i].owner // \"\"" 2>/dev/null)
        patterns=$(echo "$default_models" | jq -r ".[$i].title_patterns | join(\", \")" 2>/dev/null)

        echo -e "  ${BOLD}Model: ${series}${RESET} (patterns: ${patterns})"
        local owner
        if [ -n "$default_owner" ] && [ "$default_owner" != "null" ]; then
            owner=$(ask "  → Owner GitHub handle" "$default_owner")
        else
            owner=$(ask "  → Owner GitHub handle" "")
        fi
        if [ -z "$owner" ]; then
            echo -e "  ${YELLOW}  (skipped — no owner assigned)${RESET}"
        fi

        if [ "$first" = true ]; then
            first=false
        else
            models_json+=","
        fi

        models_json+="{\"series\":\"$series\",\"title_patterns\":$(echo "$default_models" | jq ".[$i].title_patterns"),\"body_patterns\":$(echo "$default_models" | jq ".[$i].body_patterns"),\"owner\":\"$owner\"}"
        count=$((count + 1))
    done

    # Allow adding custom models
    echo ""
    echo -e "  ${CYAN}Add custom model series? (Enter series name, or leave blank to finish)${RESET}"
    while true; do
        local custom_series
        custom_series=$(ask "  Custom model series name" "")
        if [ -z "$custom_series" ]; then
            break
        fi

        local custom_patterns
        custom_patterns=$(ask "  → Title patterns (comma-separated)" "")

        local custom_owner
        custom_owner=$(ask "  → Owner GitHub handle" "")

        # Convert comma-separated patterns to JSON array
        local patterns_json
        patterns_json=$(echo "$custom_patterns" | jq -R 'split(",") | map(sub("^\\s+";"") | sub("\\s+$";""))')

        if [ "$first" = true ]; then
            first=false
        else
            models_json+=","
        fi

        models_json+="{\"series\":\"$custom_series\",\"title_patterns\":$patterns_json,\"body_patterns\":$patterns_json,\"owner\":\"$custom_owner\"}"
        count=$((count + 1))
    done

    models_json+="]"
    echo "$models_json"
}

# ── Prompt for schedule ──────────────────────────────────────────────────────
configure_schedule() {
    echo ""
    print_step "Step 5/5: Schedule Configuration"

    local mon
    mon=$(ask "Monday quota (max issues to process)" "35")
    local weekday
    weekday=$(ask "Tue–Fri quota" "25")
    local sat
    sat=$(ask "Month-end Saturday quota" "25")

    echo "${mon}|${weekday}|${sat}"
}

# ── Write config.json ────────────────────────────────────────────────────────
write_config() {
    local repo="$1"
    local include_label="$2"
    local exclude_labels_raw="$3"
    local user="$4"
    local triagers_raw="$5"
    local maintainers_raw="$6"
    local models_json="$7"
    local mon="$8"
    local weekday="$9"
    local sat="${10}"

    # Convert comma-separated strings to JSON arrays
    local exclude_json triagers_json maintainers_json
    exclude_json=$(echo "$exclude_labels_raw" | jq -R 'split(",") | map(sub("^\\s+";"") | sub("\\s+$";""))')
    triagers_json=$(echo "$triagers_raw" | jq -R 'split(",") | map(sub("^\\s+";"") | sub("\\s+$";""))')
    maintainers_json=$(echo "$maintainers_raw" | jq -R 'split(",") | map(sub("^\\s+";"") | sub("\\s+$";""))')

    jq -n \
        --arg repo "$repo" \
        --arg include_label "$include_label" \
        --argjson exclude_labels "$exclude_json" \
        --arg user "$user" \
        --argjson triagers "$triagers_json" \
        --argjson maintainers "$maintainers_json" \
        --argjson models "$models_json" \
        --argjson mon "$mon" \
        --argjson weekday "$weekday" \
        --argjson sat "$sat" \
        '{
            repo: $repo,
            include_label: $include_label,
            exclude_labels: $exclude_labels,
            user: $user,
            triagers: $triagers,
            maintainers: $maintainers,
            models: $models,
            schedule: {
                monday_quota: $mon,
                weekday_quota: $weekday,
                month_end_saturday_quota: $sat
            }
        }' > "$CONFIG_FILE"
}

# ── Print summary and confirm ────────────────────────────────────────────────
print_summary() {
    echo ""
    echo -e "${CYAN}${BOLD}╔══════════════════════════════════════════════════╗${RESET}"
    echo -e "${CYAN}${BOLD}║               Configuration Summary              ║${RESET}"
    echo -e "${CYAN}${BOLD}╚══════════════════════════════════════════════════╝${RESET}"
    echo ""

    local repo include user triagers maintainers mon weekday sat models_count
    repo=$(jq -r '.repo' "$CONFIG_FILE")
    include=$(jq -r '.include_label' "$CONFIG_FILE")
    user=$(jq -r '.user' "$CONFIG_FILE")
    triagers=$(jq -r '.triagers | join(", ")' "$CONFIG_FILE")
    maintainers=$(jq -r '.maintainers | join(", ")' "$CONFIG_FILE")
    mon=$(jq -r '.schedule.monday_quota' "$CONFIG_FILE")
    weekday=$(jq -r '.schedule.weekday_quota' "$CONFIG_FILE")
    sat=$(jq -r '.schedule.month_end_saturday_quota' "$CONFIG_FILE")
    models_count=$(jq '.models | length' "$CONFIG_FILE")

    echo -e "  Repo:         ${BOLD}${repo}${RESET}"
    echo -e "  Include label: ${BOLD}${include}${RESET}"
    echo -e "  Your handle:  ${BOLD}${user}${RESET}"
    echo -e "  Triagers:     ${triagers}"
    echo -e "  Maintainers:  ${maintainers}"
    echo -e "  Models:       ${models_count} series"
    echo ""
    echo -e "  Schedule:"
    echo -e "    Monday:     ${mon} issues"
    echo -e "    Tue–Fri:    ${weekday} issues"
    echo -e "    Last Sat:   ${sat} issues"
    echo ""
    echo -e "  Model → Owner:"
    jq -r '.models[] | "    \(.series): @\(.owner // "(unassigned)")"' "$CONFIG_FILE"
    echo ""
}

# ── Main ─────────────────────────────────────────────────────────────────────
main() {
    print_header

    check_prereqs

    # Check for existing config
    if [ -f "$CONFIG_FILE" ]; then
        echo -e "${YELLOW}  ⚠ config.json already exists.${RESET}"
        local overwrite
        overwrite=$(ask "Overwrite? (y/n)" "n")
        if [ "$overwrite" != "y" ] && [ "$overwrite" != "Y" ]; then
            echo -e "${GREEN}  Keeping existing config. Done.${RESET}"
            exit 0
        fi
    fi

    # Gather configuration
    local repo labels_info identity_info models_json schedule_info
    repo=$(configure_repo)

    labels_info=$(configure_labels)
    local include_label="${labels_info%%|*}"
    local exclude_labels_raw="${labels_info#*|}"

    identity_info=$(configure_identity)
    local user="${identity_info%%|*}"
    local rest="${identity_info#*|}"
    local triagers_raw="${rest%%|*}"
    local maintainers_raw="${rest##*|}"

    models_json=$(configure_models)

    schedule_info=$(configure_schedule)
    local mon="${schedule_info%%|*}"
    local rest2="${schedule_info#*|}"
    local weekday="${rest2%%|*}"
    local sat="${rest2##*|}"

    # Write config
    write_config "$repo" "$include_label" "$exclude_labels_raw" "$user" \
        "$triagers_raw" "$maintainers_raw" "$models_json" \
        "$mon" "$weekday" "$sat"

    print_summary

    local confirm
    confirm=$(ask "Save this configuration? (y/n)" "y")
    if [ "$confirm" != "y" ] && [ "$confirm" != "Y" ]; then
        rm -f "$CONFIG_FILE"
        echo -e "${RED}  Configuration discarded.${RESET}"
        exit 0
    fi

    echo ""
    echo -e "${GREEN}${BOLD}✓ Setup complete!${RESET}"
    echo ""
    echo -e "  Config saved to: ${CONFIG_FILE}"
    echo -e "  Next step: run ${CYAN}bash scripts/scan-issues.sh --test 10${RESET}"
    echo -e "  Or in Claude Code, say: ${CYAN}scan issues${RESET}"
    echo ""
}

main
