using System.Data;
using Dapper;
using OmechHrm.Svc.Database;
using OmechHrm.Svc.Models.DefaultParameters;

namespace OmechHrm.Svc.Service.Log_Service;

/// <summary>
/// Writes the API log (LG_API_LOG via IU_LG_API_LOG) and the edit log (LG_EDIT_LOG via IU_LG_EDIT_LOG).
/// Each call uses its own connection and swallows errors: logging never slows or breaks an API.
/// Call it through BackgroundTask.Run.
/// </summary>
public interface ILogService
{
    /// <summary>Start of a call ('A'): request JSON and the API name.</summary>
    Task InsertApiLog(long logSrno, string apiName, int fid, DefaultParameterModel? df, string requestJson, string ipAddress);

    /// <summary>End of a call ('E'): response JSON and msgId.</summary>
    Task UpdateApiLog(long logSrno, string responseJson, int msgId);

    /// <summary>Readable "what changed" text, written only after the save is committed.</summary>
    Task InsertEditLog(int fid, DefaultParameterModel df, string tableName, long recordSrno, string recordRef, string actionFlag, string logText);
}

/// <inheritdoc/>
public class LogService : ILogService
{
    private readonly IDapperRepository _dapper;
    private readonly ILogger<LogService> _logger;

    public LogService(IDapperRepository dapper, ILogger<LogService> logger)
    {
        _dapper = dapper;
        _logger = logger;
    }

    /// <inheritdoc/>
    public Task InsertApiLog(long logSrno, string apiName, int fid, DefaultParameterModel? df, string requestJson, string ipAddress)
    {
        var p = new DynamicParameters();
        p.Add("@V_FLAG", "A");
        p.Add("@API_LOG_SRNO", logSrno);
        p.Add("@API_NAME", apiName);
        p.Add("@REQUEST_JSON", requestJson);
        p.Add("@RESPONSE_JSON", "");
        p.Add("@MSG_ID", 0);
        p.Add("@IP_ADDRESS", ipAddress);
        SpParams.AddDefaultParams(p, fid, df ?? new DefaultParameterModel());
        return RunSafe("IU_LG_API_LOG", p);
    }

    /// <inheritdoc/>
    public Task UpdateApiLog(long logSrno, string responseJson, int msgId)
    {
        var p = new DynamicParameters();
        p.Add("@V_FLAG", "E");
        p.Add("@API_LOG_SRNO", logSrno);
        p.Add("@API_NAME", "");
        p.Add("@REQUEST_JSON", "");
        p.Add("@RESPONSE_JSON", responseJson);
        p.Add("@MSG_ID", msgId);
        p.Add("@IP_ADDRESS", "");
        SpParams.AddDefaultParams(p, 0, new DefaultParameterModel());
        return RunSafe("IU_LG_API_LOG", p);
    }

    /// <inheritdoc/>
    public Task InsertEditLog(int fid, DefaultParameterModel df, string tableName, long recordSrno, string recordRef, string actionFlag, string logText)
    {
        var p = new DynamicParameters();
        p.Add("@TABLE_NAME", tableName);
        p.Add("@RECORD_SRNO", recordSrno);
        p.Add("@RECORD_REF", recordRef);
        p.Add("@ACTION_FLAG", actionFlag);
        p.Add("@LOG_TEXT", logText);
        SpParams.AddDefaultParams(p, fid, df);
        return RunSafe("IU_LG_EDIT_LOG", p);
    }

    private async Task RunSafe(string spName, DynamicParameters p)
    {
        try
        {
            using var connection = _dapper.CreateConnection();
            connection.Open();
            await _dapper.MultiTableData(connection, spName, p);
        }
        catch (Exception ex)
        {
            _logger.LogWarning(ex, "Log write failed in {Sp}", spName);
        }
    }
}
