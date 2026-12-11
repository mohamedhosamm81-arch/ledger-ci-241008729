#!/usr/bin/env bash

failures=0

check_structure() {
    echo "=== Phase 1: Repository Structure Check ==="
    local dir
    for dir in batches scripts tests/sample_batches; do
        if [[ -d "$dir" ]]; then
            echo "[PASS] Directory '$dir' exists."
        else
            echo "[FAIL] Missing required directory '$dir'." >&2
            failures=$(( failures + 1 ))
        fi
    done

    if [[ -f "tests/expected_output.txt" ]]; then
        echo "[PASS] File 'tests/expected_output.txt' exists."
    else
        echo "[FAIL] Missing required file 'tests/expected_output.txt'." >&2
        failures=$(( failures + 1 ))
    fi
}

check_scripts() {
    echo "=== Phase 2: Script Hygiene & Syntax Check ==="
    shopt -s nullglob
    local scripts=(scripts/*.sh)
    shopt -u nullglob

    if (( ${#scripts[@]} == 0 )); then
        echo "[FAIL] No shell scripts found in 'scripts/'." >&2
        failures=$(( failures + 1 ))
        return
    fi

    local script first_line
    for script in "${scripts[@]}"; do
        IFS= read -r first_line < "$script"
        if [[ "$first_line" == "#!/usr/bin/env bash" || "$first_line" == "#!/bin/bash" ]]; then
            echo "[PASS] '$script' has a valid Bash shebang."
        else
            echo "[FAIL] '$script' has invalid or missing shebang: '$first_line'." >&2
            failures=$(( failures + 1 ))
        fi

        if [[ -x "$script" ]]; then
            echo "[PASS] '$script' is executable."
        else
            echo "[FAIL] '$script' is not executable (missing +x permission)." >&2
            failures=$(( failures + 1 ))
        fi

        if bash -n "$script"; then
            echo "[PASS] '$script' passed 'bash -n' syntax check."
        else
            echo "[FAIL] '$script' failed 'bash -n' syntax check." >&2
            failures=$(( failures + 1 ))
        fi
    done
}

check_secrets() {
    echo "=== Phase 3: Secret Scan ==="
    local matches
    matches=$(grep -rnE --exclude="check_ledger.sh" "(CARD_NUMBER=|CVV=|SECRET_KEY=)" batches/ scripts/ 2>/dev/null)
    if [[ -n "$matches" ]]; then
        echo "[FAIL] Potential leaked secrets detected:" >&2
        echo "$matches" >&2
        failures=$(( failures + 1 ))
    else
        echo "[PASS] No hardcoded secrets found in 'batches/' or 'scripts/'."
    fi
}

check_batches() {
    echo "=== Phase 4: CSV Schema Validation ==="
    shopt -s nullglob
    local batch_files=(batches/*.csv)
    shopt -u nullglob

    if (( ${#batch_files[@]} == 0 )); then
        echo "[FAIL] No CSV batch files found in 'batches/'." >&2
        failures=$(( failures + 1 ))
        return
    fi

    local file line_num file_failed tx_id category status amount extra
    for file in "${batch_files[@]}"; do
        if [[ ! -s "$file" ]]; then
            echo "[FAIL] Batch file '$file' is empty." >&2
            failures=$(( failures + 1 ))
            continue
        fi

        line_num=0
        file_failed=0
        while IFS=, read -r tx_id category status amount extra || [[ -n "$tx_id" || -n "$category" || -n "$status" || -n "$amount" || -n "$extra" ]]; do
            line_num=$(( line_num + 1 ))

            if [[ -z "$tx_id" || -z "$category" || -n "$extra" ]]; then
                echo "[FAIL] '$file' line $line_num: Expected exactly 4 non-empty CSV columns." >&2
                failures=$(( failures + 1 ))
                file_failed=1
                continue
            fi

            if [[ ! "$status" =~ ^(APPROVED|DECLINED|FLAGGED)$ ]]; then
                echo "[FAIL] '$file' line $line_num: Invalid status '$status' (must be APPROVED, DECLINED, or FLAGGED)." >&2
                failures=$(( failures + 1 ))
                file_failed=1
            fi

            if [[ ! "$amount" =~ ^[0-9]+$ ]] || (( 10#$amount <= 0 )); then
                echo "[FAIL] '$file' line $line_num: Invalid amount '$amount' (must be a positive integer)." >&2
                failures=$(( failures + 1 ))
                file_failed=1
            fi
        done < "$file"

        if (( file_failed == 0 )); then
            echo "[PASS] '$file' ($line_num rows) passed CSV schema validation."
        fi
    done
}

check_functional_test() {
    echo "=== Phase 5: Automated Functional Test ==="
    if diff -u <(./scripts/generate_ledger.sh tests/sample_batches) tests/expected_output.txt; then
        echo "[PASS] Functional test output matches 'tests/expected_output.txt'."
    else
        echo "[FAIL] Functional test output did not match 'tests/expected_output.txt'." >&2
        failures=$(( failures + 1 ))
    fi
}

check_structure
check_scripts
check_secrets
check_batches
check_functional_test

echo "=========================================="
if (( failures == 0 )); then
    echo "RESULT: ALL CHECKS PASSED!"
    exit 0
else
    echo "RESULT: $failures CHECK(S) FAILED!" >&2
    exit 1
fi
