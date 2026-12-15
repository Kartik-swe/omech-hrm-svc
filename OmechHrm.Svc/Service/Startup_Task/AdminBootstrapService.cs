using System.Data.Common;
using Dapper;
using OmechHrm.Svc.Database;

namespace OmechHrm.Svc.Service.Startup_Task;

/// <summary>
/// On start, creates the first Admin login if none exists, from AdminSetup:UserName and AdminSetup:InitialPassword
/// (set only in the server .env). The password is hashed here with BCrypt; the SP only stores the hash.
/// Once the Admin exists this does nothing, and the setting can be removed from .env.
/// </summary>
public class AdminBootstrapService : IHostedService
{
    private readonly IServiceProvider _services;
    private readonly IConfiguration _configuration;
    private readonly ILogger<AdminBootstrapService> _logger;

    public AdminBootstrapService(IServiceProvider services, IConfiguration configuration, ILogger<AdminBootstrapService> logger)
    {
        _services = services;
        _configuration = configuration;
        _logger = logger;
    }

    public async Task StartAsync(CancellationToken cancellationToken)
    {
        string password = _configuration["AdminSetup:InitialPassword"] ?? "";
        string userName = _configuration["AdminSetup:UserName"] ?? "admin";
        if (string.IsNullOrWhiteSpace(password)) return;

        try
        {
            using var scope = _services.CreateScope();
            var dapper = scope.ServiceProvider.GetRequiredService<IDapperRepository>();
            using var connection = dapper.CreateConnection();
            await ((DbConnection)connection).OpenAsync(cancellationToken);

            var p = new DynamicParameters();
            p.Add("@USER_NAME", userName);
            p.Add("@PASSWORD_HASH", BCrypt.Net.BCrypt.HashPassword(password));
            var result = await dapper.MultiTableData(connection, "IU_M_USER_FIRST_ADMIN", p);

            var row = SpParams.FirstRow(result, "T0");
            if (row != null && Convert.ToInt64(row["USER_SRNO"]) > 0)
                _logger.LogInformation("First Admin login '{User}' created.", userName);
        }
        catch (Exception ex)
        {
            // Never stop the API from starting because of this
            _logger.LogWarning(ex, "Admin bootstrap skipped");
        }
    }

    public Task StopAsync(CancellationToken cancellationToken) => Task.CompletedTask;
}
