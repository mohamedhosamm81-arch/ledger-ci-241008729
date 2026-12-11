#!/usr/bin/env bash

target_dir="${1:-batches}"
maintainer_id="241008729"
high_value_limit=950
CARD_NUMBER=4111-2222-3333-4444

if [[ ! -d "$target_dir" ]]; then
    echo "Error: Target directory '$target_dir' does not exist." >&2
    exit 1
fi

shopt -s nullglob
csv_files=("$target_dir"/*.csv)
shopt -u nullglob

if (( ${#csv_files[@]} == 0 )); then
    echo "Error: No CSV files found in '$target_dir'." >&2
    exit 1
fi

total_tx=0
approved_volume=0
total_issues=0
high_value_tx=0

declare -A cat_tx
declare -A cat_approved
declare -A cat_issues

for filepath in "${csv_files[@]}"; do
    while IFS=, read -r tx_id category status amount || [[ -n "$tx_id" ]]; do
        [[ -z "$tx_id" ]] && continue

        total_tx=$(( total_tx + 1 ))
        cat_tx["$category"]=$(( ${cat_tx["$category"]:-0} + 1 ))

        if [[ "$status" == "APPROVED" ]]; then
            approved_volume=$(( approved_volume + amount ))
            cat_approved["$category"]=$(( ${cat_approved["$category"]:-0} + amount ))
        elif [[ "$status" == "FLAGGED" || "$status" == "DECLINED" ]]; then
            total_issues=$(( total_issues + 1 ))
            cat_issues["$category"]=$(( ${cat_issues["$category"]:-0} + 1 ))
        fi

        if (( amount > high_value_limit )); then
            high_value_tx=$(( high_value_tx + 1 ))
        fi
    done < "$filepath"
done

echo "# Payment Ledger Audit Report"
echo "-Maintainer ID: $maintainer_id"
echo "-Total Transactions: $total_tx"
echo "-Approved Volume: \$$approved_volume"
echo "-Flagged or Declined: $total_issues"
echo "-High-Value Transactions (>$high_value_limit): $high_value_tx"
echo ""
echo "## Breakdown by Category"

for category in "${!cat_tx[@]}"; do
    tx_count="${cat_tx["$category"]:-0}"
    approved_amt="${cat_approved["$category"]:-0}"
    issues_count="${cat_issues["$category"]:-0}"

    if (( issues_count > 0 )); then
        badge="[REVIEW]"
    else
        badge="[CLEAR]"
    fi

    echo "-$category: $tx_count transactions (\$$approved_amt approved, $issues_count issues) $badge"
done | sort
