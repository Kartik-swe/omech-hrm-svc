using System.Reflection;
using Microsoft.OpenApi.Models;

namespace OmechHrm.Svc.Service.Swagger_Services;

/// <summary>Swagger setup: XML comments, Bearer login button, APIs grouped by [Tags] module.</summary>
public static class SwaggerServiceExtensions
{
    /// <summary>Registers Swagger. Turned on in Development, or anywhere with AppSettings:EnableSwagger = Y.</summary>
    public static IServiceCollection AddSwaggerDocumentation(this IServiceCollection services)
    {
        services.AddSwaggerGen(options =>
        {
            options.SwaggerDoc("v1", new OpenApiInfo
            {
                Title = "Omech HRM SVC",
                Version = "v1",
                Description =
                    "Omech HRM API. Every API returns HTTP 200 with { msgId, msg }: " +
                    "1 = success (msg = { T0: [...], T1: [...] }), 0 = validation / no data, -1 = error (msg = text), -2 = user not permitted. " +
                    "Log in with Auth > Get_user_login, then click Authorize and paste the token. " +
                    "Every request also sends SEC_KEY and FID (the page's form number)."
            });

            // XML comments (/// <summary>) of controllers and models
            string xmlFile = $"{Assembly.GetExecutingAssembly().GetName().Name}.xml";
            string xmlPath = Path.Combine(AppContext.BaseDirectory, xmlFile);
            if (File.Exists(xmlPath)) options.IncludeXmlComments(xmlPath, includeControllerXmlComments: true);

            // Nested model classes (WorkersComModel.IuMEmployeeModel) get readable, unique schema names
            options.CustomSchemaIds(type => type.FullName!.Replace("+", ".").Replace("OmechHrm.Svc.Models.", ""));

            // Bearer token button
            options.AddSecurityDefinition("Bearer", new OpenApiSecurityScheme
            {
                Name = "Authorization",
                Type = SecuritySchemeType.Http,
                Scheme = "bearer",
                BearerFormat = "JWT",
                In = ParameterLocation.Header,
                Description = "Paste the token from Get_user_login (without the word Bearer)."
            });
            options.AddSecurityRequirement(new OpenApiSecurityRequirement
            {
                {
                    new OpenApiSecurityScheme { Reference = new OpenApiReference { Type = ReferenceType.SecurityScheme, Id = "Bearer" } },
                    Array.Empty<string>()
                }
            });
        });
        return services;
    }
}
