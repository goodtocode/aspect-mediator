# Goodtocode.Mediator

## .NET support policy

- `.NET 11` is the primary/current development and validation target.
- Libraries publish compatibility assets for the current .NET release plus the two previous LTS releases supported by this policy. Today that is `net11.0`, `net10.0`, and `net8.0`.
- When the current .NET release is LTS, publish only the current LTS and the previous LTS.
- When support rolls forward, retire the oldest TFM in the next major package release after consumer-impact review and CI consumer validation.
- `net8.0` is retained as legacy LTS compatibility; it is no longer Microsoft-serviced, so new applications must not deploy on .NET 8.
- Package dependency groups are aligned to each TFM's Microsoft major version. Net10/Net8 consumers are never required to absorb .NET 11 dependencies merely because the package author develops with the current SDK.

## Framework policy

The package is built with **.NET 11 as the primary/current target**, plus the two previous LTS targets:

| Target | Role |
| --- | --- |
| `net11.0` | Primary/current STS target |
| `net10.0` | Previous LTS compatibility target |
| `net8.0` | Older LTS compatibility target; Microsoft no longer services .NET 8, so new deployments should not use it |

When the current .NET release is LTS, the package will support the current LTS plus the previous LTS. NuGet selects the matching asset, so net8/net10 consumers are not required to move to .NET 11.

[![NuGet CI/CD](https://github.com/goodtocode/aspect-mediator/actions/workflows/gtc-mediator-nuget.yml/badge.svg)](https://github.com/goodtocode/aspect-mediator/actions/workflows/gtc-mediator-nuget.yml)
## Compatibility and support

| Target framework | Package support | Test coverage |
| --- | --- | --- |
| `net8.0` | Supported | Every CI run |
| `net10.0` | Supported | Every CI run |
| `net11.0` | Supported | Every CI run |

Only the latest published package version receives fixes. The repository development toolchain is pinned to .NET SDK 11.0.101 in `global.json`; CI also installs the .NET 8 and .NET 10 SDKs used to validate consumers. See [SUPPORT.md](SUPPORT.md) for the support process and [SECURITY.md](SECURITY.md) for private vulnerability reporting.

Goodtocode.Mediator is a lightweight implementation of the mediator pattern for .NET, designed to enable CQRS (Command Query Responsibility Segregation) in clean architecture solutions. It provides a simple way to decouple request handling, validation, and business logic with only the Microsoft dependency-injection abstractions dependency.

### Core Abstractions
- **IRequest<TResponse> / IRequest**: Marker interfaces for queries and commands, with or without a return type.
- **IRequestHandler<TRequest, TResponse> / IRequestHandler<TRequest>**: Handlers that process requests and return a result (or not).
- **ISender**: The main interface for sending requests; exposes `Send` methods for both command and query patterns.
- **IRequestDispatcher**: Internal dispatcher that resolves handlers and pipeline behaviors from DI, and invokes them.
- **IPipelineBehavior<TRequest, TResponse> / IPipelineBehavior<TRequest>**: Optional middleware for cross-cutting concerns (validation, logging, etc.), chained before the handler.

### Pipeline Behaviors
Pipeline behaviors allow you to add cross-cutting logic around request handling, such as validation, logging, or transaction management. Behaviors are resolved from DI and executed in order before the handler.

```csharp
public class LoggingBehavior<TRequest, TResponse> : IPipelineBehavior<TRequest, TResponse>
    where TRequest : notnull
{
    public async Task<TResponse> Handle(TRequest request, RequestDelegateInvoker<TResponse> next, CancellationToken cancellationToken)
    {
        Console.WriteLine($"Handling {typeof(TRequest).Name}");
        var response = await next();
        Console.WriteLine($"Handled {typeof(TRequest).Name}");
        return response;
    }
}
```

### How It Works
1. Define a request (command or query) implementing `IRequest<TResponse>` or `IRequest`.
2. Implement a handler for the request, containing the logic in `.Handle`.
3. Optionally, implement pipeline behaviors for validation, logging, etc.
4. Register handlers and behaviors in DI.
5. Use `ISender.Send(request)` to dispatch from controllers or services.

### Example: Aggregator Controller Using Goodtocode.Mediator
```csharp
[ApiController]
[Route("api/v{version:apiVersion}/enrollments")]
public class EnrollmentController : ApiControllerBase
{
    // Query: Get details
    [HttpGet("{enrollmentId}")]
    public async Task<EnrollmentDto> GetEnrollment(Guid enrollmentId)
    {
        return await Mediator.Send(new GetMyEnrollmentQuery { Id = enrollmentId });
    }

    // Command: Create
    [HttpPost]
    public async Task<ActionResult> Post(EnrollCommand command)
    {
        var response = await Mediator.Send(command);
        return CreatedAtAction(nameof(GetMyEnrollment), new { enrollmentId = response.Id }, response);
    }

    // Command: Patch
    [HttpPatch("{enrollmentId}")]
    public async Task<ActionResult> Patch(Guid enrollmentId, UnenrollCommand command)
    {
        command.Id = enrollmentId;
        await Mediator.Send(command);
        return NoContent();
    }

    // Command: Delete
    [HttpDelete]
    public async Task<IActionResult> Delete(Guid enrollmentId)
    {
        await Mediator.Send(new DeleteEnrollmentCommand { Id = enrollmentId });
        return NoContent();
    }
}
```

### Benefits
- Decouples controllers from business logic and validation
- Supports CQRS by separating commands and queries
- Enables clean, testable, and maintainable code

## Features
- Simple integration with Blazor, ASP.NET Core, and .NET DI

## Installation
Install via NuGet:

```
dotnet add package Goodtocode.Mediator
```

## Dependency Injection Setup

To quickly register Goodtocode.Mediator handlers and core services, use the provided DI extension method:

```csharp
services.AddMediatorServices();
```

This will register all request handlers and core mediator abstractions. 

**Note:** You must still register your application's pipeline behaviors separately, as these are specific to your app and not included in the library (per SRP).
These pipeline behaiors can be copied from the following sample implementations below:
[Agent Framework Quick-start w/ Pipeline Behavior classes](https://github.com/goodtocode/agent-framework-quick-start/tree/main/src/Core.Application/Common/Behaviors)

```csharp
services.AddTransient(typeof(IPipelineBehavior<>), typeof(CustomUnhandledExceptionBehavior<>));
services.AddTransient(typeof(IPipelineBehavior<>), typeof(CustomValidationBehavior<>));
services.AddTransient(typeof(IPipelineBehavior<>), typeof(CustomPerformanceBehavior<>));

services.AddTransient(typeof(IPipelineBehavior<,>), typeof(CustomUnhandledExceptionBehavior<,>));
services.AddTransient(typeof(IPipelineBehavior<,>), typeof(CustomValidationBehavior<,>));
services.AddTransient(typeof(IPipelineBehavior<,>), typeof(CustomPerformanceBehavior<,>));
```

## Example Pipeline Behaviors

Below are example implementations of common pipeline behaviors you can use in your application. These are not included in the Goodtocode.Mediator library, but you can copy and adapt them as needed.

```csharp
// Logging
public class CustomLoggingBehavior<TRequest>(ILogger<TRequest> logger) : IRequestPreProcessor<TRequest> where TRequest : notnull
{
    public async Task Process(TRequest request, CancellationToken cancellationToken)
    {
        var requestName = typeof(TRequest).Name;
        await Task.Run(() => logger.LogRequest(requestName), cancellationToken);
    }
}

// Performance
public class CustomPerformanceBehavior<TRequest, TResponse>(ILogger<TRequest> logger) : IPipelineBehavior<TRequest, TResponse> where TRequest : notnull
{
    private readonly Stopwatch _timer = new();
    private readonly ILogger<TRequest> _logger = logger;

    public async Task<TResponse> Handle(TRequest request, RequestDelegateInvoker<TResponse> nextInvoker, CancellationToken cancellationToken)
    {
        _timer.Start();
        var response = await nextInvoker();
        _timer.Stop();
        var elapsedMilliseconds = _timer.ElapsedMilliseconds;
        if (elapsedMilliseconds > 500)
        {
            var requestName = typeof(TRequest).Name;
            await Task.Run(() => _logger.LogLongRunningRequest(requestName, elapsedMilliseconds), cancellationToken);
        }
        return response;
    }
}

// Exception Handling
public class CustomUnhandledExceptionBehavior<TRequest, TResponse>(ILogger<TRequest> logger) : IPipelineBehavior<TRequest, TResponse> where TRequest : notnull
{
    private readonly ILogger<TRequest> _logger = logger;

    public async Task<TResponse> Handle(TRequest request, RequestDelegateInvoker<TResponse> nextInvoker, CancellationToken cancellationToken)
    {
        try
        {
            return await nextInvoker();
        }
        catch (Exception ex)
        {
            var requestName = typeof(TRequest).Name;
            await Task.Run(() => _logger.LogUnhandledException(ex, requestName), cancellationToken);
            throw;
        }
    }
}

// Validation
public class CustomValidationBehavior<TRequest, TResponse>(IEnumerable<IValidator<TRequest>> validators) : IPipelineBehavior<TRequest, TResponse> where TRequest : notnull
{
    private readonly IEnumerable<IValidator<TRequest>> _validators = validators;

    public async Task<TResponse> Handle(TRequest request, RequestDelegateInvoker<TResponse> nextInvoker, CancellationToken cancellationToken)
    {
        foreach (var validator in _validators)
        {
            validator.ValidateAndThrow(request);
        }
        return await nextInvoker();
    }
}
```

See [Agent Framework Quick Start](https://github.com/goodtocode/agent-framework-quick-start) for full, working examples of these behaviors.

## License
MIT


## Contact
- [GitHub Repo](https://github.com/goodtocode/aspect-mediator)
- [@goodtocode](https://twitter.com/goodtocode)

## Version History

| Version | Date       | Changes                | .NET Version |
| ------- | ---------- | ---------------------- | ------------ |
| 1.0.0   | 2025-01-01 | Initial release        | 9            |
| 1.1.0   | 2026-01-22 | Version bump           | 10           |
