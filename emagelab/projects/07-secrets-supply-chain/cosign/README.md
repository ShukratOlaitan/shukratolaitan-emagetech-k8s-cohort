# Container Image Signing

## Signing configuration

- Cosign version: v3.1.4
- Signing method: Key-based signing
- Registry: Docker Hub
- Signature storage: OCI referrers
- Transparency log: Sigstore Rekor
- Public key: cosign.pub
- Private key: Stored outside the Git repository

## Image verification results

| Image tag | Digest prefix | Exit code | Result |
|---|---|---|---|
| signed-1.0.0 | sha256:d8a707 | 0 | Verified |
| signed-alias-1.0.0 | sha256:d8a707 | 0 | Verified |
| unsigned-1.0.0 | sha256:277535 | 10 | No signatures found |

## Key findings

- Signatures are associated with image digests, not tags.
- Signing does not modify the original image digest.
- Multiple tags referencing the same digest can verify
  against the same signature.
- Unsigned images fail signature verification.
- Public keys can be distributed to verification systems.
- Private signing keys must never be committed to Git.
- Image signing does not replace vulnerability scanning.
