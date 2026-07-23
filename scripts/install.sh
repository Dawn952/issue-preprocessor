#!/usr/bin/env bash
# ============================================================================
# install.sh — First-time setup wizard for issue-preprocessor
#
# Walks you through reviewing and customizing:
#   - Target GitHub repo
#   - Labels to include / exclude
#   - Your GitHub username (for "already handled" detection)
#   - Team members (triagers, maintainers) — review defaults, add/remove
#   - Model ↔ owner mapping — review defaults, add new models
#
# All defaults are read from config.json.template. Just press Enter
# to accept, or type to override.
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
DIM='\033[2m'
RESET='\033[0m'

print_header() {
    echo ""
    echo -e "${CYAN}${BOLD}╔══════════════════════════════════════════════════╗${RESET}"
    echo -e "${CYAN}${BOLD}║     Issue Preprocessor — First-Time Setup        ║${RESET}"
    echo -e "${CYAN}${BOLD}╚══════════════════════════════════════════════════╝${RESET}"
    echo ""
}

print_step() {
    echo ""
    echo -e "${YELLOW}${BOLD}┌──────────────────────────────────────────────────┐${RESET}"
    echo -e "${YELLOW}${BOLD}│  $*${RESET}"
    echo -e "${YELLOW}${BOLD}└──────────────────────────────────────────────────┘${RESET}"
}

print_substep() {
    echo -e "  ${CYAN}${BOLD}▸ $*${RESET}"
}

ask() {
    local prompt="$1"
    local default="${2:-}"
    local answer

    if [ -n "$default" ]; then
        read -r -p "$(echo -e "  ${prompt} ${DIM}[${default}]${RESET}: ")" answer
        answer="${answer:-$default}"
    else
        read -r -p "$(echo -e "  ${prompt}: ")" answer
    fi
    echo "$answer"
}

ask_yesno() {
    local prompt="$1"
    local default="${2:-y}"
    local answer

    if [ "$default" = "y" ]; then
        read -r -p "$(echo -e "  ${prompt} ${DIM}[Y/n]${RESET}: ")" answer
        answer="${answer:-y}"
    else
        read -r -p "$(echo -e "  ${prompt} ${DIM}[y/N]${RESET}: ")" answer
        answer="${answer:-n}"
    fi

    case "$answer" in
        y|Y|yes|YES) return 0 ;;
        *) return 1 ;;
    esac
}

# ── Edit a multi-value list interactively ────────────────────────────────────
# Shows each item with its index, lets user delete individual items,
# then add new ones. Returns the final comma-separated list.
edit_list() {
    local label="$1"       # e.g. "triager" or "maintainer"
    local default_csv="$2" # comma-separated defaults
    local result_csv="$default_csv"

    # ---- Round 1: Review current ----
    # Parse into array (handle empty case)
    local -a items=()
    if [ -n "$result_csv" ]; then
        IFS=',' read -ra items <<< "$result_csv"
        # Trim whitespace
        for idx in "${!items[@]}"; do
            items[idx]=$(echo "${items[idx]}" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
        done
    fi

    echo ""
    if [ "${#items[@]}" -eq 0 ]; then
        echo -e "  ${BOLD}Current ${label}s:${RESET} ${DIM}(empty — none defined)${RESET}"
    else
        echo -e "  ${BOLD}Current ${label}s (from template):${RESET}"
        # Display numbered list
        local i=1
        for item in "${items[@]}"; do
            echo -e "    ${DIM}[${i}]${RESET} ${item}"
            ((i++))
        done
    fi

    # Ask to remove any
    echo ""
    if ask_yesno "  Remove any ${label}?" "n"; then
        while true; do
            local to_remove
            to_remove=$(ask "  Number to remove (or Enter to finish)" "")
            if [ -z "$to_remove" ]; then
                break
            fi
            if [[ "$to_remove" =~ ^[0-9]+$ ]] && [ "$to_remove" -ge 1 ] && [ "$to_remove" -le "${#items[@]}" ]; then
                local removed="${items[$((to_remove - 1))]}"
                echo -e "    ${RED}✗ Removed: ${removed}${RESET}"
                unset 'items[$((to_remove - 1))]'
                # Re-index and re-display
                local -a tmp=()
                for item in "${items[@]}"; do
                    [ -n "$item" ] && tmp+=("$item")
                done
                items=("${tmp[@]}")
                if [ "${#items[@]}" -eq 0 ]; then
                    echo -e "    ${DIM}(list is now empty)${RESET}"
                    break
                fi
                local j=1
                for item in "${items[@]}"; do
                    echo -e "    ${DIM}[${j}]${RESET} ${item}"
                    ((j++))
                done
            else
                echo -e "    ${RED}Invalid number. Try again.${RESET}"
            fi
        done
    fi

    # ---- Round 2: Add new ----
    echo ""
    if ask_yesno "  Add any new ${label}?" "n"; then
        while true; do
            local new_item
            new_item=$(ask "  New ${label} GitHub handle (or Enter to finish)" "")
            if [ -z "$new_item" ]; then
                break
            fi
            items+=("$new_item")
            echo -e "    ${GREEN}✓ Added: ${new_item}${RESET}"
        done
    fi

    # Rebuild CSV
    result_csv=$(printf '%s,' "${items[@]}" | sed 's/,$//')
    echo "$result_csv"
}

# ── Prerequisite checks ─────────────────────────────────────────────────────
check_prereqs() {
    print_step "Checking prerequisites"

    if ! command -v jq &>/dev/null; then
        echo ""
        echo -e "${RED}  ✗ jq not found. Please install jq first:${RESET}"
        echo "    Windows: winget install jqlang.jq"
        echo "    macOS:   brew install jq"
        echo "    Linux:   apt install jq"
        exit 1
    fi
    echo -e "${GREEN}  ✓ jq found${RESET}"

    if ! command -v gh &>/dev/null; then
        echo ""
        echo -e "${RED}  ✗ gh (GitHub CLI) not found. Please install:${RESET}"
        echo "    Windows: winget install GitHub.cli"
        echo "    macOS:   brew install gh"
        echo "    Linux:   see https://github.com/cli/cli/blob/trunk/docs/install_linux.md"
        exit 1
    fi
    echo -e "${GREEN}  ✓ gh found${RESET}"

    if ! gh auth status &>/dev/null 2>&1; then
        echo ""
        echo -e "${RED}  ✗ Not authenticated with GitHub. Run 'gh auth login' first.${RESET}"
        exit 1
    fi
    echo -e "${GREEN}  ✓ gh authenticated${RESET}"
}

# ── Detect GitHub username ───────────────────────────────────────────────────
detect_username() {
    gh api user --jq '.login' 2>/dev/null || echo ""
}

# ── Step 1: Repo ─────────────────────────────────────────────────────────────
configure_repo() {
    print_step "Step 1/6: Target Repository"
    echo ""
    echo -e "  ${DIM}Which GitHub repo should be scanned for issues?${RESET}"
    echo ""

    local repo
    repo=$(ask "Repo (owner/name)" "vllm-project/vllm-ascend")
    echo "$repo"
}

# ── Step 2: Labels ───────────────────────────────────────────────────────────
configure_labels() {
    print_step "Step 2/6: Label Rules"
    echo ""
    echo -e "  ${DIM}Issues must have the INCLUDE label and NONE of the EXCLUDE labels.${RESET}"
    echo ""

    # Show current rules from template
    local tpl_include tpl_exclude
    tpl_include=$(jq -r '.include_label' "$TEMPLATE_FILE" 2>/dev/null || echo "llm-model")
    tpl_exclude=$(jq -r '.exclude_labels | join(", ")' "$TEMPLATE_FILE" 2>/dev/null || echo "wait-feedback, closed, stale")

    echo -e "  ${BOLD}Current label rules (from template):${RESET}"
    echo -e "    Include: ${GREEN}${tpl_include}${RESET}"
    echo -e "    Exclude: ${RED}${tpl_exclude}${RESET}"
    echo ""

    if ask_yesno "  Keep these label rules?" "y"; then
        echo "${tpl_include}|${tpl_exclude}"
    else
        echo ""
        local include
        include=$(ask "  Label to INCLUDE (issues must have this)" "$tpl_include")
        local exclude
        exclude=$(ask "  Labels to EXCLUDE (comma-separated)" "$tpl_exclude")
        echo "${include}|${exclude}"
    fi
}

# ── Step 3: Your handle ──────────────────────────────────────────────────────
configure_user() {
    print_step "Step 3/6: Your GitHub Handle"
    echo ""
    echo -e "  ${DIM}Used to detect when you (the triager) have already engaged with an issue,${RESET}"
    echo -e "  ${DIM}so the preprocessor can slim down its reply and avoid duplicate questions.${RESET}"
    echo ""

    local detected
    detected=$(detect_username)
    local user
    user=$(ask "Your GitHub username" "$detected")
    echo "$user"
}

# ── Step 4: Triagers & Maintainers ───────────────────────────────────────────
configure_team() {
    print_step "Step 4/6: Triagers & Maintainers"
    echo ""
    echo -e "  ${DIM}Triagers — people who actively process issues (ask for info, set /wait-feedback).${RESET}"
    echo -e "  ${DIM}When a triager has already engaged, the preprocessor won't re-ask basic info.${RESET}"
    echo ""

    # ---- Triagers ----
    local default_triagers
    default_triagers=$(jq -r '.triagers | join(", ")' "$TEMPLATE_FILE" 2>/dev/null || echo "")

    echo -e "  ${BOLD}▶ Triagers${RESET}"
    local triagers_raw
    triagers_raw=$(edit_list "triager" "$default_triagers")

    # ---- Maintainers ----
    echo ""
    echo -e "  ${DIM}Maintainers — people authorized to close issues.${RESET}"
    echo -e "  ${DIM}The first maintainer to distribute an issue (\"@xxx Please check this\") will be @-mentioned to close.${RESET}"
    echo ""

    local default_maintainers
    default_maintainers=$(jq -r '.maintainers | join(", ")' "$TEMPLATE_FILE" 2>/dev/null || echo "")

    echo -e "  ${BOLD}▶ Maintainers${RESET}"
    local maintainers_raw
    maintainers_raw=$(edit_list "maintainer" "$default_maintainers")

    echo "${triagers_raw}|${maintainers_raw}"
}

# ── Step 5: Model → Owner mapping ────────────────────────────────────────────
configure_models() {
    print_step "Step 5/6: Model ↔ Owner Mapping"
    echo ""
    echo -e "  ${DIM}For each model series, the preprocessor will @-mention the owner in replies.${RESET}"
    echo -e "  ${DIM}Patterns are used to match issue titles/bodies to a model series.${RESET}"
    echo ""

    # Read default models from template
    local default_models
    default_models=$(jq -c '.models' "$TEMPLATE_FILE" 2>/dev/null || echo "[]")

    # ---- Round 1: Show current table ----
    echo -e "  ${BOLD}Current model mapping (from template):${RESET}"
    echo ""
    printf "  ${DIM}%-14s %-20s %-40s${RESET}\n" "Series" "Owner" "Patterns (title)"
    printf "  ${DIM}%-14s %-20s %-40s${RESET}\n" "------" "-----" "--------"

    local model_count
    model_count=$(echo "$default_models" | jq 'length' 2>/dev/null || echo "0")

    for i in $(seq 0 $((model_count - 1))); do
        local series owner patterns
        series=$(echo "$default_models" | jq -r ".[$i].series" 2>/dev/null)
        owner=$(echo "$default_models" | jq -r ".[$i].owner // \"(none)\"" 2>/dev/null)
        patterns=$(echo "$default_models" | jq -r ".[$i].title_patterns | join(\", \")" 2>/dev/null)
        # Truncate patterns to 38 chars
        if [ ${#patterns} -gt 38 ]; then
            patterns="${patterns:0:35}..."
        fi
        printf "  ${BOLD}%-14s${RESET} ${GREEN}%-20s${RESET} ${DIM}%-40s${RESET}\n" "$series" "@${owner}" "$patterns"
    done

    # ---- Round 2: Review each model's owner ----
    echo ""
    print_substep "Review each model's owner (Enter = keep, type = override, '-' = remove)"

    local models_json="["
    local first=true

    for i in $(seq 0 $((model_count - 1))); do
        local series default_owner title_pats body_pats
        series=$(echo "$default_models" | jq -r ".[$i].series" 2>/dev/null)
        default_owner=$(echo "$default_models" | jq -r ".[$i].owner // \"\"" 2>/dev/null)
        title_pats=$(echo "$default_models" | jq -c ".[$i].title_patterns" 2>/dev/null)
        body_pats=$(echo "$default_models" | jq -c ".[$i].body_patterns" 2>/dev/null)

        echo ""
        local owner
        if [ -n "$default_owner" ] && [ "$default_owner" != "null" ] && [ "$default_owner" != "(none)" ]; then
            echo -e "  ${BOLD}${series}${RESET}  →  current owner: ${GREEN}@${default_owner}${RESET}"
            owner=$(ask "    New owner (Enter=keep, '-'=remove)" "$default_owner")
        else
            echo -e "  ${BOLD}${series}${RESET}  →  current owner: ${RED}(unassigned)${RESET}"
            owner=$(ask "    New owner (Enter=skip, '-'=keep unassigned)" "")
        fi

        # Handle '-' → remove owner
        if [ "$owner" = "-" ]; then
            owner=""
            echo -e "    ${YELLOW}  (owner removed)${RESET}"
        fi

        if [ "$first" = true ]; then
            first=false
        else
            models_json+=","
        fi

        models_json+="{\"series\":\"$series\",\"title_patterns\":$title_pats,\"body_patterns\":$body_pats,\"owner\":\"$owner\"}"
    done

    # ---- Round 3: Add new models ----
    echo ""
    echo ""
    print_substep "Add new model series?"

    while ask_yesno "  Add a model?" "n"; do
        echo ""
        local custom_series
        custom_series=$(ask "  Model series name (e.g. Llama4)" "")

        if [ -z "$custom_series" ]; then
            break
        fi

        local custom_title_pats custom_body_pats
        custom_title_pats=$(ask "  Title patterns (comma-separated, e.g. llama4, llama-4)" "")

        if [ -z "$custom_title_pats" ]; then
            echo -e "    ${RED}  Patterns required — skipping this model.${RESET}"
            continue
        fi

        local custom_body_pats
        custom_body_pats=$(ask "  Body patterns (comma-separated, or Enter = same as title)" "$custom_title_pats")

        local custom_owner
        custom_owner=$(ask "  Owner GitHub handle" "")

        # Convert comma-separated patterns to JSON arrays
        local tp_json bp_json
        tp_json=$(echo "$custom_title_pats" | jq -R 'split(",") | map(sub("^\\s+";"") | sub("\\s+$";""))')
        bp_json=$(echo "$custom_body_pats" | jq -R 'split(",") | map(sub("^\\s+";"") | sub("\\s+$";""))')

        if [ "$first" = true ]; then
            first=false
        else
            models_json+=","
        fi

        models_json+="{\"series\":\"$custom_series\",\"title_patterns\":$tp_json,\"body_patterns\":$bp_json,\"owner\":\"$custom_owner\"}"
        echo -e "    ${GREEN}✓ Added model series: ${custom_series}${RESET}"
    done

    # ---- Round 4: Remove models? ----
    echo ""
    if ask_yesno "  Remove any model series from the list above?" "n"; then
        # Show current list with indices
        local tmp_models="$models_json]"
        local tmp_count
        tmp_count=$(echo "$tmp_models" | jq 'length' 2>/dev/null || echo "0")
        echo ""
        for i in $(seq 0 $((tmp_count - 1))); do
            local s o
            s=$(echo "$tmp_models" | jq -r ".[$i].series" 2>/dev/null)
            o=$(echo "$tmp_models" | jq -r ".[$i].owner // \"(none)\"" 2>/dev/null)
            echo -e "    ${DIM}[$((i + 1))]${RESET} ${BOLD}${s}${RESET} → @${o}"
        done

        while true; do
            local to_remove
            to_remove=$(ask "  Number to remove (or Enter to finish)" "")
            if [ -z "$to_remove" ]; then
                break
            fi
            if [[ "$to_remove" =~ ^[0-9]+$ ]] && [ "$to_remove" -ge 1 ] && [ "$to_remove" -le "$tmp_count" ]; then
                local removed_series
                removed_series=$(echo "$tmp_models" | jq -r ".[$((to_remove - 1))].series")
                tmp_models=$(echo "$tmp_models" | jq "del(.[$((to_remove - 1))])")
                tmp_count=$((tmp_count - 1))
                echo -e "    ${RED}✗ Removed: ${removed_series}${RESET}"
                if [ "$tmp_count" -eq 0 ]; then
                    echo -e "    ${DIM}(model list is now empty)${RESET}"
                    break
                fi
                for i in $(seq 0 $((tmp_count - 1))); do
                    local s o
                    s=$(echo "$tmp_models" | jq -r ".[$i].series" 2>/dev/null)
                    o=$(echo "$tmp_models" | jq -r ".[$i].owner // \"(none)\"" 2>/dev/null)
                    echo -e "    ${DIM}[$((i + 1))]${RESET} ${BOLD}${s}${RESET} → @${o}"
                done
            else
                echo -e "    ${RED}Invalid number. Try again.${RESET}"
            fi
        done
        # Strip the trailing ']' wrapper
        models_json="${tmp_models%]}"
        first=false
    fi

    models_json+="]"
    echo "$models_json"
}

# ── Step 6: Schedule ─────────────────────────────────────────────────────────
configure_schedule() {
    print_step "Step 6/6: Daily Quotas"
    echo ""
    echo -e "  ${DIM}Max issues to fetch per day. Sorted by most recently updated.${RESET}"
    echo ""

    local tpl_mon tpl_wd tpl_sat
    tpl_mon=$(jq -r '.schedule.monday_quota' "$TEMPLATE_FILE" 2>/dev/null || echo "35")
    tpl_wd=$(jq -r '.schedule.weekday_quota' "$TEMPLATE_FILE" 2>/dev/null || echo "25")
    tpl_sat=$(jq -r '.schedule.month_end_saturday_quota' "$TEMPLATE_FILE" 2>/dev/null || echo "25")

    echo -e "  ${BOLD}Current schedule (from template):${RESET}"
    echo -e "    Monday:              ${tpl_mon} issues"
    echo -e "    Tue–Fri + last Sat:  ${tpl_wd} issues"
    echo -e "    Sunday / other Sat:  ${DIM}skipped${RESET}"
    echo ""

    if ask_yesno "  Keep this schedule?" "y"; then
        echo "${tpl_mon}|${tpl_wd}|${tpl_sat}"
    else
        local mon
        mon=$(ask "  Monday quota (max issues to process)" "$tpl_mon")
        local weekday
        weekday=$(ask "  Tue–Fri + last Saturday quota" "$tpl_wd")
        echo "${mon}|${weekday}|${tpl_sat}"
    fi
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

    echo -e "  Repo:          ${BOLD}${repo}${RESET}"
    echo -e "  Include label: ${BOLD}${include}${RESET}"
    echo -e "  Your handle:   ${BOLD}${user}${RESET}"
    echo -e "  Triagers:      ${CYAN}${triagers}${RESET}"
    echo -e "  Maintainers:   ${CYAN}${maintainers}${RESET}"
    echo -e "  Models:        ${models_count} series"
    echo ""
    echo -e "  Schedule:"
    echo -e "    Monday:      ${mon} issues"
    echo -e "    Tue–Fri:     ${weekday} issues"
    echo -e "    Last Sat:    ${sat} issues"
    echo ""
    echo -e "  ${BOLD}Model → Owner:${RESET}"
    jq -r '.models[] | "    \(.series):  @\(.owner // "(unassigned)")"' "$CONFIG_FILE"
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
        overwrite=$(ask "  Overwrite? (y/n)" "n")
        if [ "$overwrite" != "y" ] && [ "$overwrite" != "Y" ]; then
            echo -e "${GREEN}  Keeping existing config. Done.${RESET}"
            exit 0
        fi
    fi

    # ── Gather configuration ──────────────────────────────────────────────────
    local repo
    repo=$(configure_repo)

    local labels_info
    labels_info=$(configure_labels)
    local include_label="${labels_info%%|*}"
    local exclude_labels_raw="${labels_info#*|}"

    local user
    user=$(configure_user)

    local team_info
    team_info=$(configure_team)
    local triagers_raw="${team_info%%|*}"
    local maintainers_raw="${team_info##*|}"

    local models_json
    models_json=$(configure_models)

    local schedule_info
    schedule_info=$(configure_schedule)
    local mon="${schedule_info%%|*}"
    local rest="${schedule_info#*|}"
    local weekday="${rest%%|*}"
    local sat="${rest##*|}"

    # ── Write config ──────────────────────────────────────────────────────────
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
