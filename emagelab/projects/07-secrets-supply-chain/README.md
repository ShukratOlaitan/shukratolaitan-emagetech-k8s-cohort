# Project 07 — Secrets Management & Supply Chain Security

## Overview

This project implements a layered Kubernetes security architecture
using Sealed Secrets, Cosign and Kyverno.

The objective is to protect sensitive configuration stored in Git,
establish cryptographic trust in container images, and enforce
security requirements at Kubernetes admission time.

The implementation follows an incremental Audit-to-Deny approach
with positive and negative security validation.

## Objectives

- Store encrypted application credentials safely in Git.
- Validate strict SealedSecret namespace and name binding.
- Demonstrate Secret reconciliation and credential rotation.
- Sign and verify container images using Cosign.
- Restrict workloads to an approved container repository.
- Reject unsigned images and images signed by untrusted keys.
- Prevent mutable-tag risks through digest pinning.
- Validate regular, init and ephemeral containers.
- Transition security policies from Audit to Deny.
- Automate admission enforcement testing.
- Integrate encrypted credentials with a trusted signed workload.

## Technology Stack

| Technology | Purpose |
|---|---|
| Kubernetes | Container orchestration |
| Docker Desktop | Local Kubernetes environment |
| Docker Hub | Container registry |
| Helm | Controller installation |
| Sealed Secrets | Git-safe encrypted credentials |
| Cosign | Cryptographic image signing |
| Kyverno | Admission policy enforcement |
| CEL | Policy validation expressions |
| Bash | Automated security testing |
| Node.js | Credential-consumer workload |

## Environment

- Kubernetes: v1.34.3
- Cluster context: docker-desktop
- Kyverno: v1.20.0
- Kyverno Helm chart: 3.10.0
- Sealed Secrets controller: v0.38.4
- Cosign: v3.1.4
- Project namespace: project-07

## Architecture

```mermaid
flowchart TD
    A[Application Credentials] --> B[kubeseal]
    B --> C[Encrypted SealedSecret in Git]
    C --> D[Sealed Secrets Controller]
    D --> E[Kubernetes Secret]

    F[Container Image] --> G[Docker Hub]
    G --> H[Cosign Signing]
    H --> I[Signature Artifact]

    J[Deployment Manifest] --> K[Kubernetes API Server]
    K --> L[Kyverno Mutating Admission]
    L --> M[Image Digest Pinning]
    M --> N[Kyverno Validating Admission]

    G --> N
    I --> N
    O[Trusted Public Key] --> N

    N --> P{Security Requirements Met?}
    P -->|Yes| Q[Admitted Workload]
    P -->|No| R[Admission Denied]

    E -->|secretKeyRef| Q
```

## Repository Structure

```text
07-secrets-supply-chain/
├── README.md
├── .gitignore
├── manifests/
│   └── namespace.yaml
├── sealed-secrets/
│   ├── sealed-db-creds.yaml
│   └── deployment.yaml
├── images/
│   └── Dockerfile
├── cosign/
│   ├── cosign.pub
│   ├── images.env
│   └── README.md
├── kyverno/
│   ├── values.yaml
│   ├── restrict-image-repository.yaml
│   ├── verify-image-signature.yaml
│   ├── rbac/
│   │   └── reports-ephemeralcontainers.yaml
│   └── tests/
│       ├── signed-init-container.yaml
│       ├── unsigned-init-container.yaml
│       └── unauthorized-init-container.yaml
└── scripts/
    └── enforcement-test.sh
```

## Part A — Secrets Management

Application credentials are encrypted using the Sealed Secrets
controller's public certificate before being committed to Git.

The encrypted SealedSecret is reconciled into a Kubernetes Secret
named db-creds in the project-07 namespace.

Applications consume the resulting Secret through secretKeyRef.

### Validated Behaviors

- Successful encryption and decryption.
- Strict namespace and resource-name binding.
- Decryption failure when the namespace or name is changed.
- Automatic recreation of a deleted managed Secret.
- Credential rotation through an updated SealedSecret.
- Deployment restart required to refresh Secret-backed
  environment variables.

Plaintext credentials and private signing keys are not intentionally
stored in Git.

## Part B — Container Image Signing

Three independently identifiable container images were created
using distinct image configurations.

| Image Tag | Signature Status |
|---|---|
| signed-1.0.0 | Signed with the trusted key |
| signed-alias-1.0.0 | Alias of the trusted signed digest |
| unsigned-1.0.0 | Unsigned |
| untrusted-1.0.0 | Signed with an independent untrusted key |

The original signed tag and its alias resolve to the same digest.
Both pass verification without requiring a separate signature.

Cosign signatures are associated with image digests rather than
mutable image tags.

Private signing keys are stored outside the repository.
Only the trusted public verification key is committed.

### Verify Images

```bash
source cosign/images.env

cosign verify --key cosign/cosign.pub "$SIGNED_REF"

cosign verify --key cosign/cosign.pub "$UNSIGNED_REF"

cosign verify --key cosign/cosign.pub "$UNTRUSTED_REF"
```

The first command is expected to succeed.
The unsigned and untrusted image checks are expected to fail.

## Part C — Kyverno Admission Control

Kyverno was installed using Helm with a single replica per
controller for the local lab environment.

Two namespace-scoped CEL policies were implemented.

### Repository Restriction

Policy: restrict-image-repository

Kind: NamespacedValidatingPolicy

Restricts container image references to:

```text
docker.io/shukratolaitan/cohort-api
```

The policy validates regular, init and ephemeral containers.

### Signature Verification

Policy: verify-image-signature

Kind: NamespacedImageValidatingPolicy

Requires container images to satisfy the configured Cosign
public-key trust policy.

Security configurations include:

- Signature verification.
- Digest mutation.
- Digest verification.
- Required image verification.
- Fail-closed admission behavior.

Both policies were initially evaluated in Audit and Warn mode
before being transitioned to Deny.

## Deployment Instructions

### Prerequisites

- Running Kubernetes cluster.
- kubectl and Helm.
- Cosign and kubeseal.
- Access to the referenced container images.
- Compatible Sealed Secrets controller.

The existing SealedSecret was encrypted for the original lab
controller. A different cluster requires resealing credentials
with its own certificate unless the original sealing keys have
been securely restored.

Review existing controllers and Helm releases before installing
additional components.

### Create the Namespace

```bash
kubectl apply -f manifests/namespace.yaml
```

### Install Kyverno

```bash
helm repo add kyverno https://kyverno.github.io/kyverno/
helm repo update

helm upgrade --install kyverno kyverno/kyverno \
  --namespace kyverno \
  --create-namespace \
  --version 3.10.0 \
  -f kyverno/values.yaml \
  --wait \
  --timeout 15m
```

### Configure Security Policies

```bash
kubectl apply -f kyverno/rbac/

kubectl apply -f kyverno/restrict-image-repository.yaml
kubectl apply -f kyverno/verify-image-signature.yaml

kubectl get nvpol,nivpol -n project-07
```

Both policies must be ready before proceeding.

### Deploy the Encrypted Credentials

```bash
kubectl apply -f sealed-secrets/sealed-db-creds.yaml

kubectl get sealedsecrets -n project-07
kubectl get secret db-creds -n project-07
```

Confirm the SealedSecret is synced before deploying the consumer.

### Deploy the Signed Workload

```bash
kubectl apply -f sealed-secrets/deployment.yaml

kubectl rollout status deployment/secret-consumer \
  -n project-07 --timeout=180s

kubectl logs deployment/secret-consumer -n project-07
```

Expected application log:

```text
Database credentials loaded successfully.
```

## Automated Security Testing

Run the enforcement test suite after both policies are ready
and configured in Deny mode.

```bash
bash -n scripts/enforcement-test.sh

./scripts/enforcement-test.sh
```

Recorded result:

```text
Passed: 14 | Failed: 0
Exit code: 0
```

### Enforcement Test Matrix

| Scenario | Expected Result | Recorded Result |
|---|---|---|
| Trusted signed image | Allow | PASS |
| Trusted alias tag | Allow | PASS |
| Trusted digest | Allow | PASS |
| Unsigned tag | Deny | PASS |
| Unsigned digest | Deny | PASS |
| Untrusted signed tag | Deny | PASS |
| Untrusted signed digest | Deny | PASS |
| Unauthorized repository | Deny | PASS |
| Similar repository name | Deny | PASS |
| Signed init container | Allow | PASS |
| Unsigned init container | Deny | PASS |
| Signed Deployment | Allow | PASS |
| Unsigned Deployment | Deny | PASS |
| Namespace isolation | Allow | PASS |

The test script verifies explicit policy denial messages rather
than treating every nonzero exit code as a security success.

This prevents infrastructure errors from being incorrectly
classified as successful policy enforcement.

## Additional Manual Security Tests

The following were independently validated:

- Signed ephemeral container admission.
- Automatic ephemeral container digest pinning.
- Unsigned ephemeral container rejection.
- Unauthorized ephemeral container rejection.
- Confirmation that server-side dry runs did not modify the Pod.
- Existing noncompliant Pods were not automatically evicted.
- New requests using the previous noncompliant image were denied.

## Workload Remediation

An existing BusyBox credential-consumer Deployment was migrated
to the approved signed Node.js image.

The Deployment uses:

- An explicit trusted image digest.
- Secret-backed environment variables.
- Readiness validation.
- Disabled automatic ServiceAccount token mounting.
- RollingUpdate with maxSurge 1 and maxUnavailable 0.

The rollout completed successfully, and the replacement Pod
loaded its credentials without exposing their values.

The obsolete noncompliant ReplicaSets were removed after the
successful migration.

## Troubleshooting and Operational Lessons

During implementation, the local Kubernetes environment
experienced intermittent control-plane latency.

Observed symptoms included:

- Kyverno webhook connection refusals.
- Controller leader-election lease renewal failures.
- Slow etcd operations.
- Temporary Metrics API unavailability.
- Container image pull failures.

Troubleshooting included controller logs, EndpointSlices,
API server readiness, resource utilization, Helm release status
and restart-count comparisons.

The immediate cause of several controller restarts was confirmed
as leader-election renewal failure. The underlying cause of
control-plane latency was not conclusively established.

Security enforcement tests distinguished explicit policy
rejections from infrastructure failures.

## Final Validation

- Signed workload successfully deployed.
- SealedSecret synced.
- Both security policies configured in Deny mode.
- Both policies configured with failurePolicy Fail.
- All 14 automated enforcement tests passed.
- Manual ephemeral container enforcement tests passed.
- Final PolicyReports showed zero failures, warnings or errors.

## Security Limitations and Future Improvements

This implementation is a local learning environment rather
than a production-ready security platform.

Potential improvements include:

- Highly available Kyverno admission controllers.
- KMS-backed or keyless signing.
- Automated CI/CD image signing.
- Vulnerability scanning and SBOM generation.
- Build provenance attestations.
- Automated signing-key rotation.
- Sealed Secrets controller key backup and recovery.
- Continuous signature verification and compliance monitoring.
- Production resource sizing and availability testing.

The credential-consumer demonstrates credential injection,
not an actual PostgreSQL connection.

Signature background scanning is disabled in this lab.
Image signatures establish artifact integrity and signer trust,
but do not establish that an image is vulnerability-free.

## Conclusion

This project demonstrates a layered Kubernetes security workflow
combining encrypted credentials, cryptographic artifact trust,
immutable image references and admission policy enforcement.

The completed implementation validates security controls through
repeatable positive and negative tests and demonstrates controlled
migration of a noncompliant workload into a compliant environment.
