# Contributing

## .NET support policy

- `.NET 11` is the primary/current development and validation target.
- Libraries publish compatibility assets for the current .NET release plus the two previous LTS releases supported by this policy. Today that is `net11.0`, `net10.0`, and `net8.0`.
- When the current .NET release is LTS, publish only the current LTS and the previous LTS.
- When support rolls forward, retire the oldest TFM in the next major package release after consumer-impact review and CI consumer validation.
- `net8.0` is retained as legacy LTS compatibility; it is no longer Microsoft-serviced, so new applications must not deploy on .NET 8.
- Package dependency groups are aligned to each TFM's Microsoft major version. Net10/Net8 consumers are never required to absorb .NET 11 dependencies merely because the package author develops with the current SDK.

Contributions are welcome through focused pull requests.

## Development

1. Install the SDK pinned in global.json.
2. Run dotnet restore src\Goodtocode.Mediator.sln.
3. Run dotnet build src\Goodtocode.Mediator.sln --configuration Release.
4. Run every test target with dotnet run --project src\Goodtocode.Mediator.Tests --framework <tfm> --configuration Release for 
et8.0, 
et10.0, and 
et11.0.
5. Pack and validate the package before submitting changes.

Keep changes backward compatible, preserve package identity and public APIs, add tests for behavior changes, and update README or release notes when user-visible behavior changes. Do not commit generated build, package, or coverage outputs.

Formatting is verified in CI but normal builds never rewrite source files. Run dotnet format src\Goodtocode.Mediator.sln --verify-no-changes --no-restore before submitting.
