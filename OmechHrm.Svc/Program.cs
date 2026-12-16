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

app.UseCors("AllowUi");
app.UseAuthentication();                                        // always before UseAuthorization
app.UseAuthorization();
app.MapControllers();

// Health check for Docker / deploy (no DB call, no login)
app.MapGet("/api/health", () => Results.Ok(new { status = "ok" })).AllowAnonymous().ExcludeFromDescription();

app.Run();
