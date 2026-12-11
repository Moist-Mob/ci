# ci

Shared GitHub Actions for building and publishing container images.

- **`image`**: builds the checked-out repo's image and smoke-tests it; on `main` and `dev`
  (or the branch its `dev-branch` names), pushes it to GHCR and signs it with cosign
  (keyless).
- **`prune`**: deletes old versions of an image from GHCR.

Inputs and outputs are described in each `action.yml`; the details are in `scripts/`.

```yaml
      - id: image
        uses: Moist-Mob/ci/image@<sha> # vN
        with:
          token: ${{ secrets.GITHUB_TOKEN }}
```

Tests: `tests/scripts.sh` (needs docker).
