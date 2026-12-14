## Submit Package to the Official Asmvel Registry

Thank you for publishing an Asmvel package! Adding your entry to `docs/registry/community.json` automatically publishes it on the official [Asmvel Package Registry](https://jordan-hall.github.io/asmvel/packages/) once merged.

### Package Details
- **Package Name:** `<!-- e.g. asmvel-jwt or pal-esp32s3 -->`
- **GitHub Repository:** `<!-- e.g. github.com/yourname/asmvel-jwt -->`
- **Latest Tag / Version:** `<!-- e.g. v0.1.0 -->`
- **Category:** `<!-- e.g. Auth / Database / Target PAL / Utilities -->`
- **Supported Targets:** `<!-- e.g. linux-x86_64, linux-aarch64, wasm32 -->`

### Checklist
- [ ] Added my package entry to `docs/registry/community.json` (valid JSON, unique `name`)
- [ ] My repository contains `package.conf`, `README.md`, and `tests/*.s`
- [ ] Verified installation works with `anvil package:add github.com/<owner>/<repo>@<tag>`
- [ ] Verified pure-assembly unit tests pass with `anvil test:unit`
- [ ] PR title uses Conventional Commits format (e.g. `feat(registry): add asmvel-jwt package`)

### Example `docs/registry/community.json` Entry
```json
{
  "name": "asmvel-jwt",
  "repo": "github.com/yourname/asmvel-jwt",
  "version": "0.1.0",
  "category": "Auth",
  "targets": ["linux-x86_64"],
  "author": "yourname",
  "description": "Zero-allocation RFC 7519 JWT HS256/EdDSA signer & verifier in pure x86-64 assembly.",
  "docs_url": "https://github.com/yourname/asmvel-jwt#readme"
}
```
