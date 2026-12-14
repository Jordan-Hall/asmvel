## Summary
- Describe what changed and why.
- Follow [Conventional Commits v1.0.0](https://www.conventionalcommits.org/en/v1.0.0/) for the PR title and commits (e.g. `feat(surreal): ...`, `fix(http): ...`, `docs(registry): ...`).

## Testing
- [ ] `make test-specs` passes (native pure-assembly unit tests + official upstream spec submodules)
- [ ] `make test` passes (end-to-end integration tests)
- [ ] No C or Python added to `packages/` or `tools/` (100% pure assembly)

> Submitting a community package or custom hardware target to the official Asmvel registry?
> Use the dedicated **[Submit Package PR Template](?template=submit_package.md)**!
