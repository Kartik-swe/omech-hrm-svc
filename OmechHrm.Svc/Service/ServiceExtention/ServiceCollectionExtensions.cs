using OmechHrm.Svc.Database;
using OmechHrm.Svc.Repositories.Attendance;
using OmechHrm.Svc.Repositories.Auth;
using OmechHrm.Svc.Repositories.Settings;
using OmechHrm.Svc.Repositories.Workers;
using OmechHrm.Svc.Service.Api_Executor;
using OmechHrm.Svc.Service.DF_VD;
using OmechHrm.Svc.Service.Log_Service;
using OmechHrm.Svc.Service.Startup_Task;
using OmechHrm.Svc.Service.UserPermission;

namespace OmechHrm.Svc.Service.ServiceExtention;

/// <summary>All dependency registrations in one place. A new module = one line under "Module repositories".</summary>
public static class ServiceCollectionExtensions
{
    public static IServiceCollection AddProjectServices(this IServiceCollection services)
    {
        // Token claims are read through HttpContext
        services.AddHttpContextAccessor();

        // Validation (DF_PARA, SEC_KEY)
        services.AddScoped<IDFValidationService, DFValidationService>();

        // Database
        services.AddScoped<IDbConnectionFactory, DbConnectionFactory>();
        services.AddScoped<IDapperRepository, DapperRepository>();

        // Log, permission, and the common API executor
        services.AddScoped<ILogService, LogService>();
        services.AddScoped<IUserPermissionService, UserPermissionService>();
        services.AddScoped<IApiExecutor, ApiExecutor>();

        // Module repositories
        services.AddScoped<IAuthRepositories, AuthRepositories>();
        services.AddScoped<IWorkersRepositories, WorkersRepositories>();
        services.AddScoped<ISettingsRepositories, SettingsRepositories>();
        services.AddScoped<IAttendanceRepositories, AttendanceRepositories>();

        // Startup: create the first Admin login when the server .env asks for it
        services.AddHostedService<AdminBootstrapService>();

        return services;
    }
}
