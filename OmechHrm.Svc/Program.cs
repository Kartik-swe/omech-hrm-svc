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
builder.Services.AddCors(o => o.AddPolicy("AllowUi", p => p
    .WithOrigins(builder.Configuration.GetSection("AppSettings:AllowedOrigins").Get<string[]>() ?? Array.Empty<string>())
    .AllowAnyMethod().AllowAnyHeader()));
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
