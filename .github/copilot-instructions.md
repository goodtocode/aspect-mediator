# Repository instructions

- Make focused, backward-compatible changes and preserve package versions and public APIs unless the task explicitly approves a breaking release.
- Treat the target frameworks and package metadata as supported contracts. Do not add or remove target frameworks casually.
- Use the SDK pinned in global.json; keep Directory.Build.props and Directory.Build.targets as the build-policy source of truth.
- Do not introduce formatting mutations into normal builds. Verify formatting explicitly with dotnet format --verify-no-changes.
- Run dotnet build, all test target frameworks, package validation, and consumer restore/build before reporting completion.
- Keep documentation at the repository root current when build, package, security, support, or compatibility behavior changes.

## NuGet CI/CD release controls
- Treat the NuGet CI job (`development`) as the required validation gate; CD (`production`) must `need` CI and may publish only after protected-environment approval.
- Stable releases publish only after successful CI on `main`; manual feature-branch runs always produce preview versions and require explicit CD plus production approval.
- Keep OIDC trusted publishing through `NuGet/login`; never add a long-lived NuGet API key.
- Keep package, symbol, vulnerability, coverage, TFM, and real consumer restore/build validation gates intact. Documentation-only changes under `docs/**` do not trigger NuGet CI.
- GitHub production reviewers and NuGet.org trusted publishing approval are external environment configuration, not guarantees in workflow YAML.
