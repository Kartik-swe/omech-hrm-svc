using System.Data;
using System.Data.Common;
using Dapper;
using Microsoft.Data.SqlClient;
using Newtonsoft.Json;
using OmechHrm.Svc.Database;
using OmechHrm.Svc.Models.DefaultParameters;
using OmechHrm.Svc.Models.Response_Model;
using OmechHrm.Svc.Service.Background_Task;
using OmechHrm.Svc.Service.DF_VD;
using OmechHrm.Svc.Service.Log_Service;
using OmechHrm.Svc.Service.UserPermission;
using OmechHrm.Svc.Utils;

namespace OmechHrm.Svc.Service.Api_Executor;

/// <summary>
/// The one common function behind every API. It runs the eight standard steps from the SVC template doc,
/// so each repository method only says which SP to call and with which page parameters:
/// 1 null check, 2 API log start, 3 DF_PARA, 4 SEC_KEY, 5 permission, 6 SP call, 7 API log end, 8 errors and clean-up.
/// </summary>
public interface IApiExecutor
{
    /// <summary>
    /// Read API (Pl_, Dg_, Disp_, Get_, Rpt_): runs one SP and returns all its result sets as T0..Tn.
    /// </summary>
    /// <param name="obj">The request model (SEC_KEY and FID are read from it).</param>
    /// <param name="apiName">API name, written to the API log (use nameof(method)).</param>
    /// <param name="spName">Stored procedure to run.</param>
    /// <param name="permFlag">PermissionFlags.LoadFlag for reads.</param>
    /// <param name="addPageParams">Adds the page parameters; the default parameters are added after them automatically.</param>
    Task<IMsgResponse> ExecuteSp(DefaultComParaModel? obj, string apiName, string spName, string permFlag,
        Action<DynamicParameters>? addPageParams = null);

    /// <summary>
    /// Save API (Iu_, Del_): steps 1–5, then your <paramref name="save"/> code with a <see cref="SaveContext"/>
    /// (run SPs, begin / commit the transaction, queue the edit log). Any error rolls the transaction back.
    /// </summary>
    Task<IMsgResponse> ExecuteSave(DefaultComParaModel? obj, string apiName, string permFlag,
        Func<SaveContext, Task<MsgResponse>> save);
}

/// <inheritdoc/>
public class ApiExecutor : IApiExecutor
{
    private const string GenericError = "Something went wrong. Please try again.";
    private const int SqlUserMessage = 50000;   // RAISERROR('<text>', 16, 1) from an SP

    private readonly IDapperRepository _dapper;
    private readonly IDFValidationService _dfValidation;
    private readonly IUserPermissionService _permission;
    private readonly ILogService _logService;
    private readonly IHttpContextAccessor _http;
    private readonly ILogger<ApiExecutor> _logger;

    public ApiExecutor(IDapperRepository dapper, IDFValidationService dfValidation, IUserPermissionService permission,
        ILogService logService, IHttpContextAccessor http, ILogger<ApiExecutor> logger)
    {
        _dapper = dapper;
        _dfValidation = dfValidation;
        _permission = permission;
        _logService = logService;
        _http = http;
        _logger = logger;
    }

    /// <inheritdoc/>
    public Task<IMsgResponse> ExecuteSp(DefaultComParaModel? obj, string apiName, string spName, string permFlag,
        Action<DynamicParameters>? addPageParams = null)
    {
        return Execute(obj, apiName, permFlag, async ctx =>
        {
            return await ctx.RunSp(spName, addPageParams);
        });
    }

    /// <inheritdoc/>
    public Task<IMsgResponse> ExecuteSave(DefaultComParaModel? obj, string apiName, string permFlag,
        Func<SaveContext, Task<MsgResponse>> save)
    {
        return Execute(obj, apiName, permFlag, save);
    }

    private async Task<IMsgResponse> Execute(DefaultComParaModel? obj, string apiName, string permFlag,
        Func<SaveContext, Task<MsgResponse>> work)
    {
        // 1. Null check
        if (obj == null) return new MsgResponse("No Data Received!", MsgResponse.Codes.Error);

        long logSrno = CommonUtils.NewLogSrno();
        DefaultParameterModel? df = null;
        SaveContext? ctx = null;
        MsgResponse response;

        try
        {
            // 3. DF_PARA from the token (read first so the API log row knows the user)
            var dfCheck = _dfValidation.Validate_Df_Para();
            df = dfCheck.Msg as DefaultParameterModel;

            // 2. API log start (background, never blocks)
            string requestJson = JsonConvert.SerializeObject(obj, new JsonSerializerSettings { ContractResolver = new SecKeyHidingResolver() });
            var logDf = df;
            BackgroundTask.Run(() => _logService.InsertApiLog(logSrno, apiName, obj.FID, logDf, requestJson, ClientIp()), _logger);

            if (dfCheck.MsgId != MsgResponse.Codes.Success || df == null)
                return EndLog(logSrno, dfCheck);

            // 4. SEC_KEY
            var keyCheck = _dfValidation.IsValidKey(obj.SEC_KEY);
            if (keyCheck.MsgId != MsgResponse.Codes.Success)
                return EndLog(logSrno, keyCheck);

            // 5. Permission
            ctx = new SaveContext(_dapper, _logService, _logger, df, obj.FID);
            await ((DbConnection)ctx.Connection).OpenAsync();
            if (!await _permission.UserPermission(ctx.Connection, df, obj.FID, permFlag))
                return EndLog(logSrno, new MsgResponse("User Not Permitted!", MsgResponse.Codes.NotPermitted));

            // 6. SP call(s)
            response = await work(ctx);
        }
        catch (SqlException ex) when (ex.Number == SqlUserMessage)
        {
            // Message written in the SP with RAISERROR: show it to the user as it is
            ctx?.Rollback();
            response = new MsgResponse(ex.Message, MsgResponse.Codes.Error);
        }
        catch (Exception ex)
        {
            // Anything else: full detail in the server log, short text to the user
            ctx?.Rollback();
            _logger.LogError(ex, "API {Api} failed (log {LogSrno})", apiName, logSrno);
            response = new MsgResponse(GenericError, MsgResponse.Codes.Error);
        }
        finally
        {
            // 8. Clean-up
            ctx?.Dispose();
        }

        // 7. API log end
        return EndLog(logSrno, response);
    }

    private MsgResponse EndLog(long logSrno, MsgResponse response)
    {
        string responseJson = JsonConvert.SerializeObject(response.Msg);
        BackgroundTask.Run(() => _logService.UpdateApiLog(logSrno, responseJson, response.MsgId), _logger);
        return response;
    }

    private string ClientIp() => _http.HttpContext?.Connection.RemoteIpAddress?.ToString() ?? "";

    /// <summary>Keeps SEC_KEY out of the API log.</summary>
    private sealed class SecKeyHidingResolver : Newtonsoft.Json.Serialization.DefaultContractResolver
    {
        protected override IList<Newtonsoft.Json.Serialization.JsonProperty> CreateProperties(Type type, MemberSerialization memberSerialization)
            => base.CreateProperties(type, memberSerialization).Where(p => p.PropertyName != nameof(DefaultComParaModel.SEC_KEY)).ToList();
    }
}

/// <summary>
/// What a repository method gets inside <see cref="IApiExecutor.ExecuteSave"/>: one open connection,
/// the user's default parameters, and helpers to run SPs inside or outside a transaction.
/// </summary>
public sealed class SaveContext : IDisposable
{
    private readonly IDapperRepository _dapper;
    private readonly ILogService _logService;
    private readonly ILogger _logger;
    private IDbTransaction? _transaction;

    /// <summary>Open connection for this call.</summary>
    public IDbConnection Connection { get; }

    /// <summary>User's default parameters from the token.</summary>
    public DefaultParameterModel Df { get; }

    /// <summary>Form ID sent by the page.</summary>
    public int Fid { get; }

    internal SaveContext(IDapperRepository dapper, ILogService logService, ILogger logger, DefaultParameterModel df, int fid)
    {
        _dapper = dapper;
        _logService = logService;
        _logger = logger;
        Df = df;
        Fid = fid;
        Connection = dapper.CreateConnection();
    }

    /// <summary>
    /// Runs an SP with the page parameters, then the default parameters. Inside the transaction once
    /// <see cref="BeginTransaction"/> has been called. Returns T0..Tn.
    /// </summary>
    public Task<MsgResponse> RunSp(string spName, Action<DynamicParameters>? addPageParams = null)
    {
        var p = new DynamicParameters();
        addPageParams?.Invoke(p);
        SpParams.AddDefaultParams(p, Fid, Df);
        return _dapper.MultiTableData(Connection, spName, p, _transaction);
    }

    /// <summary>Starts the save transaction. The API owns it; SPs never open their own.</summary>
    public void BeginTransaction() => _transaction = Connection.BeginTransaction();

    /// <summary>Commits the save transaction.</summary>
    public void Commit()
    {
        _transaction?.Commit();
        _transaction?.Dispose();
        _transaction = null;
    }

    /// <summary>Rolls back if a transaction is still open (called by the executor on any error).</summary>
    internal void Rollback()
    {
        try { _transaction?.Rollback(); } catch { /* connection may already be broken */ }
        _transaction?.Dispose();
        _transaction = null;
    }

    /// <summary>Writes the edit log in the background. Call only after <see cref="Commit"/>, so a log failure never undoes a save.</summary>
    public void WriteEditLog(string tableName, long recordSrno, string recordRef, string actionFlag, string logText)
    {
        if (string.IsNullOrWhiteSpace(logText)) return;
        var df = Df;
        var fid = Fid;
        BackgroundTask.Run(() => _logService.InsertEditLog(fid, df, tableName, recordSrno, recordRef, actionFlag, logText), _logger);
    }

    /// <inheritdoc/>
    public void Dispose()
    {
        Rollback();
        Connection.Close();
        Connection.Dispose();
    }
}
