using System.Data;
using Dapper;
using OmechHrm.Svc.Models.Response_Model;

namespace OmechHrm.Svc.Database;

/// <summary>The only place that runs SQL: it calls a stored procedure and returns every result set.</summary>
public interface IDapperRepository
{
    /// <summary>New, closed connection.</summary>
    IDbConnection CreateConnection();

    /// <summary>
    /// Runs <paramref name="spName"/> and returns msgId 1 with msg = { "T0": [...], "T1": [...], ... }:
    /// first SELECT = T0, next = T1 and so on. Columns keep the SP's names, so a new column or a new SELECT
    /// in the SP needs no change in the API.
    /// </summary>
    Task<MsgResponse> MultiTableData(IDbConnection connection, string spName, DynamicParameters parameters, IDbTransaction? transaction = null);
}

/// <inheritdoc/>
public class DapperRepository : IDapperRepository
{
    private readonly IDbConnectionFactory _factory;
    private readonly int _commandTimeout;

    public DapperRepository(IDbConnectionFactory factory, IConfiguration configuration)
    {
        _factory = factory;
        _commandTimeout = configuration.GetValue("DatabaseSettings:CommandTimeout", 60);
    }

    /// <inheritdoc/>
    public IDbConnection CreateConnection() => _factory.CreateConnection();

    /// <inheritdoc/>
    public async Task<MsgResponse> MultiTableData(IDbConnection connection, string spName, DynamicParameters parameters, IDbTransaction? transaction = null)
    {
        using var grid = await connection.QueryMultipleAsync(
            spName, parameters, transaction, _commandTimeout, CommandType.StoredProcedure);

        var tables = new Dictionary<string, IEnumerable<dynamic>>();
        int index = 0;
        while (!grid.IsConsumed)
        {
            tables["T" + index] = (await grid.ReadAsync()).ToList();
            index++;
        }
        return new MsgResponse(tables, MsgResponse.Codes.Success);
    }
}
