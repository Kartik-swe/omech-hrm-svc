using System.Text.Json;
using Microsoft.AspNetCore.HttpOverrides;
using OmechHrm.Svc.Service.JWT_Service;
using OmechHrm.Svc.Service.ServiceExtention;
using OmechHrm.Svc.Service.Swagger_Services;

var builder = WebApplication.CreateBuilder(args);

// Wiring only: every registration lives in an extension method under Service/.
builder.Services.AddControllers().AddJsonOptions(o =>
    o.JsonSerializerOptions.PropertyNamingPolicy = JsonNamingPolicy.CamelCase);   // { msgId, msg }; SP columns keep their names
builder.Services.AddEndpointsApiExplorer();
// CORS: AppSettings:AllowedOrigins entries may each hold a comma-separated list
// (CORS_ORIGINS in .env; "*" = any, e.g. "http://localhost:5173,https://ais-dev-....run.app"). Exact origins only, no trailing slash.
var allowedOrigins = (builder.Configuration.GetSection("AppSettings:AllowedOrigins").Get<string[]>() ?? Array.Empty<string>())
    .SelectMany(v => v.Split(',', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries))
    .Select(v => v.TrimEnd('/'))
    .Distinct(StringComparer.OrdinalIgnoreCase)
    .ToArray();
bool allowAnyOrigin = allowedOrigins.Contains("*");             // "*" = any origin (dev only; bearer token, no cookies)
builder.Services.AddCors(o => o.AddPolicy("AllowUi", p =>
{
    if (allowAnyOrigin) p.AllowAnyOrigin(); else p.WithOrigins(allowedOrigins);
    p.AllowAnyMethod()                                            // includes the OPTIONS preflight
     .WithHeaders("Content-Type", "Authorization")
     .SetPreflightMaxAge(TimeSpan.FromHours(1));
}));
builder.Services.AddAuthorization();
builder.Services.AddJwtAuthentication(builder.Configuration);   // Service/JWT_Service
builder.Services.AddSwaggerDocumentation();                     // Service/Swagger_Services
builder.Services.AddProjectServices();                          // Service/ServiceExtention

// Behind Caddy: take the client IP and scheme from X-Forwarded-* headers
builder.Services.Configure<ForwardedHeadersOptions>(o =>
{
    o.ForwardedHeaders = ForwardedHeaders.XForwardedFor | ForwardedHeaders.XForwardedProto;
    o.KnownNetworks.Clear();
    o.KnownProxies.Clear();
});

var app = builder.Build();
app.Logger.LogInformation("CORS allowed origins: {Origins}", string.Join(", ", allowedOrigins));

app.UseForwardedHeaders();

// Swagger: always in Development; elsewhere only when AppSettings:EnableSwagger = Y
if (app.Environment.IsDevelopment() || app.Configuration["AppSettings:EnableSwagger"] == "Y")
{
    app.UseSwagger();
    app.UseSwaggerUI(o => o.DocumentTitle = "Omech HRM SVC");
}

// Web UI (React build from Kartik-swe/omech-hrm-aistudio), deployed by the "Deploy UI" workflow into
// /opt/omechhrm/ui on the droplet, mounted here as wwwroot. Hashed /assets files are cached for a year.
app.UseStaticFiles(new StaticFileOptions
{
    OnPrepareResponse = ctx =>
    {
        if (ctx.Context.Request.Path.StartsWithSegments("/assets"))
            ctx.Context.Response.Headers.CacheControl = "public, max-age=31536000, immutable";
    }
});

app.UseCors("AllowUi");
app.UseAuthentication();                                        // always before UseAuthorization
app.UseAuthorization();
app.MapControllers();

// Health check for Docker / deploy (no DB call, no login)
app.MapGet("/api/health", () => Results.Ok(new { status = "ok" })).AllowAnonymous().ExcludeFromDescription();

// Any other path (except /api and /swagger) gets the UI's index.html, so React Router deep links work.
app.MapFallback(async ctx =>
{
    var index = app.Environment.WebRootFileProvider.GetFileInfo("index.html");
    if (ctx.Request.Path.StartsWithSegments("/api") || ctx.Request.Path.StartsWithSegments("/swagger") || !index.Exists)
    {
        ctx.Response.StatusCode = StatusCodes.Status404NotFound;
        return;
    }
    ctx.Response.ContentType = "text/html; charset=utf-8";
    ctx.Response.Headers.CacheControl = "no-cache";
    await ctx.Response.SendFileAsync(index);
}).AllowAnonymous();

app.Run();
