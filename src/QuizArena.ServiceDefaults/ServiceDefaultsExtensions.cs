namespace QuizArena.ServiceDefaults;

/// <summary>
/// The shared Aspire service defaults (M5): health checks and service discovery, so every host is composed
/// the same way and reaches the others by logical name instead of a hard-coded localhost port.
/// </summary>
public static class ServiceDefaultsExtensions
{
    /// <summary>
    /// Registers the defaults every QuizArena host needs. Call it before <c>builder.Build()</c>.
    /// </summary>
    public static IHostApplicationBuilder AddServiceDefaults(this IHostApplicationBuilder builder)
    {
        ArgumentNullException.ThrowIfNull(builder);

        builder.Services.AddHealthChecks();
        builder.Services.AddServiceDiscovery();
        builder.Services.ConfigureHttpClientDefaults(http => http.AddServiceDiscovery());

        return builder;
    }

    /// <summary>
    /// Maps the liveness endpoint. Every host already publishes <c>/health</c> with its own readiness checks,
    /// so this adds <c>/alive</c> rather than a second handler on the same route.
    /// </summary>
    public static WebApplication MapDefaultEndpoints(this WebApplication app)
    {
        ArgumentNullException.ThrowIfNull(app);

        app.MapHealthChecks("/alive");

        return app;
    }
}
