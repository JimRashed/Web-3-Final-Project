using Microsoft.EntityFrameworkCore;
using QuizArena.Identity.Data.Context;
using QuizArena.ServiceDefaults;
using System.Text.Json.Serialization;
using QuizArena.Identity.Api.Controllers;
using QuizArena.Identity.Api.Security;
using QuizArena.Identity.Api.Services;
using QuizArena.Identity.Data;

namespace QuizArena.Identity.Api;

public sealed class Program
{
    public static async Task Main(string[] args)
    {
        var builder = WebApplication.CreateBuilder(args);
        builder.AddServiceDefaults();
        builder.Services.AddProblemDetails();
        // Unknown JSON properties (e.g. a spoofed userId) are rejected with 400.
        builder.Services.AddControllers()
            .AddJsonOptions(options => options.JsonSerializerOptions.UnmappedMemberHandling = JsonUnmappedMemberHandling.Disallow);
        builder.Services.AddExceptionHandler<IdentityExceptionHandler>();
        builder.Services.AddOpenApi(options => options.AddOperationTransformer<ImageRequestBodyTransformer>());
        builder.Services.AddQuizArenaSecurity(builder.Configuration);
        builder.Services.AddIdentityPersistence(builder.Configuration.GetConnectionString("DefaultConnection"));
        builder.Services.AddSingleton(TimeProvider.System);
        builder.Services.AddScoped<IProfileApplication, ProfileApplication>();

        var app = builder.Build();
        app.UseExceptionHandler();
        app.UsePrivatePictureHeaders();
        app.UseStatusCodePages();
        app.UseQuizArenaSecurity();

        app.MapGet("/health", () => Results.Ok(new { status = "ok" }))
            .AllowAnonymous();
        app.MapDefaultEndpoints();
        app.MapControllers();
        if (app.Environment.IsDevelopment())
        {
            app.MapOpenApi().AllowAnonymous();
        }

        if (app.Environment.IsDevelopment() && app.Configuration.GetValue<bool>("Database:MigrateOnStartup"))
        {
            await using var scope = app.Services.CreateAsyncScope();
            await scope.ServiceProvider.GetRequiredService<IdentityDbContext>().Database.MigrateAsync();
        }

        await app.RunAsync();
    }
}
