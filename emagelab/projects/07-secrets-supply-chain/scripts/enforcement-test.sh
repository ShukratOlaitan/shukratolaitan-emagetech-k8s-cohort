#!/usr/bin/env bash

set -uo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
source cosign/images.env

NS=project-07
PASS=0
FAIL=0

run_test() {
    local description="$1"
    local expected="$2"
    local policy="$3"
    shift 3

    local output
    local rc

    output=$("$@" 2>&1)
    rc=$?

    if [[ "$expected" == "allow" ]] &&
       [[ "$rc" -eq 0 ]] &&
       ! grep -qi 'Warning: Policy' <<< "$output"; then

        echo "PASS: $description"
        PASS=$((PASS + 1))

    elif [[ "$expected" == "deny" ]] &&
         [[ "$rc" -ne 0 ]] &&
         grep -qi 'denied' <<< "$output" &&
         grep -Eq "Policy ($policy) failed" <<< "$output"; then

        echo "PASS: $description"
        PASS=$((PASS + 1))

    else
        echo "FAIL: $description"
        echo "  Expected: $expected"
        echo "  Exit code: $rc"
        echo "  Output: $output"
        FAIL=$((FAIL + 1))
    fi
}

test_image() {
    local name="$1"
    local image="$2"
    local expected="$3"
    local policy="$4"

    run_test "$name" "$expected" "$policy" \
        kubectl run "$name" \
        -n "$NS" \
        --image="$image" \
        --restart=Never \
        --dry-run=server \
        -o name
}

echo "=== Project 7: Kyverno Enforcement Tests ==="
echo

test_image trusted-signed "$SIGNED_IMAGE" allow ""
test_image trusted-alias "$ALIAS_IMAGE" allow ""
test_image trusted-digest "$SIGNED_REF" allow ""

test_image unsigned-tag "$UNSIGNED_IMAGE" deny \
    verify-image-signature

test_image unsigned-digest "$UNSIGNED_REF" deny \
    verify-image-signature

test_image untrusted-tag "$UNTRUSTED_IMAGE" deny \
    verify-image-signature

test_image untrusted-digest "$UNTRUSTED_REF" deny \
    verify-image-signature

test_image unauthorized-repo nginx:alpine deny \
    "restrict-image-repository|verify-image-signature"

test_image similar-repo \
    "${IMAGE_REPO}-malicious:1.0.0" deny \
    "restrict-image-repository|verify-image-signature"

run_test "Signed init container" allow "" \
    kubectl apply --dry-run=server \
    -f kyverno/tests/signed-init-container.yaml

run_test "Unsigned init container" deny \
    verify-image-signature \
    kubectl apply --dry-run=server \
    -f kyverno/tests/unsigned-init-container.yaml

run_test "Signed Deployment" allow "" \
    kubectl create deployment signed-enforce-test \
    -n "$NS" --image="$SIGNED_IMAGE" \
    --dry-run=server -o name

run_test "Unsigned Deployment" deny \
    verify-image-signature \
    kubectl create deployment unsigned-enforce-test \
    -n "$NS" --image="$UNSIGNED_IMAGE" \
    --dry-run=server -o name

run_test "Namespace isolation" allow "" \
    kubectl run namespace-isolation-test \
    -n default \
    --image=nginx:alpine \
    --restart=Never \
    --dry-run=server -o name

echo
echo "Passed: $PASS | Failed: $FAIL"

if [[ "$FAIL" -gt 0 ]]; then
    exit 1
fi

exit 0
