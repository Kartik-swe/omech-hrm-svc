using System.Data;
using Microsoft.Data.SqlClient;

namespace OmechHrm.Svc.Database;

/// <summary>Creates SQL Server connections from ConnectionStrings:DBWeb.</summary>
public interface IDbConnectionFactory
{
    /// <summary>New, closed connection. The caller opens and disposes it.</summary>
    IDbConnection CreateConnection();
}

/// <inheritdoc/>
public class DbConnectionFactory : IDbConnectionFactory
{
    private readonly string _connectionString;

    public DbConnectionFactory(IConfiguration configuration)
    {
        _connectionString = configuration.GetConnectionString("DBWeb")
            ?? throw new InvalidOperationException("ConnectionStrings:DBWeb is not set.");
    }

    /// <inheritdoc/>
    public IDbConnection CreateConnection() => new SqlConnection(_connectionString);
}
