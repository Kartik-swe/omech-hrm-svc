using System.Data.Common;
using Dapper;
using Microsoft.Data.SqlClient;
using OmechHrm.Svc.Database;
using OmechHrm.Svc.Models.DefaultParameters;
using OmechHrm.Svc.Models.Response_Model;
using OmechHrm.Svc.Service.DF_VD;
using OmechHrm.Svc.Service.JWT_Service;
using static OmechHrm.Svc.Models.Auth.AuthComModel;

namespace OmechHrm.Svc.Repositories.Auth;

/// <summary>Login, relogin and logout.</summary>
public interface IAuthRepositories
{
    Task<IMsgResponse> Get_user_login(GetUserLoginModel obj, string ipAddress);
    Task<IMsgResponse> Get_user_Relogin(string ipAddress);
    Task<IMsgResponse> Get_user_Logout(string ipAddress);
}

/// <inheritdoc/>
public class AuthRepositories : IAuthRepositories
{
    private const string InvalidLogin = "Invalid user name or password";
    private const int SqlUserMessage = 50000;

    private readonly IDapperRepository _dapper;
    private readonly IDFValidationService _dfValidation;
    private readonly JwtService _jwt;
    private readonly IConfiguration _configuration;
    private readonly ILogger<AuthRepositories> _logger;

    public AuthRepositories(IDapperRepository dapper, IDFValidationService dfValidation, JwtService jwt,
        IConfiguration configuration, ILogger<AuthRepositories> logger)
    {
        _dapper = dapper;
        _dfValidation = dfValidation;
        _jwt = jwt;
        _configuration = configuration;
        _logger = logger;
    }

    /// <inheritdoc/>
    public async Task<IMsgResponse> Get_user_login(GetUserLoginModel obj, string ipAddress)
    {
        if (obj == null || string.IsNullOrWhiteSpace(obj.USER_NAME) || string.IsNullOrEmpty(obj.PASSWORD))
            return new MsgResponse("Enter user name and password", MsgResponse.Codes.Validation);

        var key = _dfValidation.IsValidKey(obj.SEC_KEY);
        if (key.MsgId != MsgResponse.Codes.Success) return key;

        try
        {
            using var connection = _dapper.CreateConnection();
            await ((DbConnection)connection).OpenAsync();

            // 1. User row (SP decides block reasons: unknown, inactive ...)
            var p = new DynamicParameters();
            p.Add("@USER_NAME", obj.USER_NAME.Trim());
            MsgResponse details;
            try
            {
                details = await _dapper.MultiTableData(connection, "GET_USER_LOGIN_DETAILS", p);
            }
            catch (SqlException ex) when (ex.Number == SqlUserMessage)
            {
                await WriteLoginLog(connection, 0, obj.USER_NAME, "Failed", ex.Message, ipAddress, obj.DEVICE_INFO);
                return new MsgResponse(ex.Message, MsgResponse.Codes.Validation);
            }

            var user = SpParams.FirstRow(details, "T0");
            string hash = user?["PASSWORD_HASH"]?.ToString() ?? "";

            // 2. Password check (BCrypt). Same message as an unknown user.
            if (user == null || hash == "" || !BCrypt.Net.BCrypt.Verify(obj.PASSWORD, hash))
            {
                long failedSrno = user == null ? 0 : Convert.ToInt64(user["USER_SRNO"]);
                await WriteLoginLog(connection, failedSrno, obj.USER_NAME, "Failed", "Wrong password", ipAddress, obj.DEVICE_INFO);
                return new MsgResponse(InvalidLogin, MsgResponse.Codes.Validation);
            }

            // 3. Token with df_para
            var df = new DefaultParameterModel
            {
                CUST_SRNO = _configuration.GetValue<long>("AppSettings:CUST_SRNO", 1),
                UT_SRNO = Convert.ToInt64(user["UT_SRNO"]),
                USER_SRNO = Convert.ToInt64(user["USER_SRNO"]),
                ROLE_SRNO = Convert.ToInt64(user["ROLE_SRNO"])
            };
            string token = _jwt.GenerateToken(df, obj.USER_NAME.Trim());
            await WriteLoginLog(connection, df.USER_SRNO, obj.USER_NAME, "Success", "", ipAddress, obj.DEVICE_INFO);

            // 4. Never send the hash back
            user.Remove("PASSWORD_HASH");
            var tables = (Dictionary<string, IEnumerable<dynamic>>)details.Msg!;
            // Dictionary keeps the key names exactly as written (no camelCase), same as T0..Tn everywhere
            var msg = new Dictionary<string, object>
            {
                ["Token"] = token,
                ["Token_Exp_Duration"] = _jwt.DurationInMinutes,
                ["T0"] = tables["T0"],
                ["T1"] = tables.TryGetValue("T1", out var forms) ? forms : Enumerable.Empty<dynamic>()
            };
            return new MsgResponse(msg, MsgResponse.Codes.Success);
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Login failed for {User}", obj.USER_NAME);
            return new MsgResponse("Something went wrong. Please try again.", MsgResponse.Codes.Error);
        }
    }

    /// <inheritdoc/>
    public Task<IMsgResponse> Get_user_Relogin(string ipAddress)
    {
        var check = _dfValidation.Validate_Df_Para();
        if (check.MsgId != MsgResponse.Codes.Success) return Task.FromResult<IMsgResponse>(check);

        var df = (DefaultParameterModel)check.Msg!;
        string token = _jwt.GenerateToken(df, "");
        var msg = new Dictionary<string, object> { ["Token"] = token, ["Token_Exp_Duration"] = _jwt.DurationInMinutes };
        IMsgResponse result = new MsgResponse(msg, MsgResponse.Codes.Success);
        return Task.FromResult(result);
    }

    /// <inheritdoc/>
    public async Task<IMsgResponse> Get_user_Logout(string ipAddress)
    {
        var check = _dfValidation.Validate_Df_Para();
        if (check.MsgId != MsgResponse.Codes.Success) return check;
        var df = (DefaultParameterModel)check.Msg!;
        try
        {
            using var connection = _dapper.CreateConnection();
            await ((DbConnection)connection).OpenAsync();
            await WriteLoginLog(connection, df.USER_SRNO, "", "Logout", "", ipAddress, "");
            return new MsgResponse("Logged out", MsgResponse.Codes.Success);
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Logout failed for user {User}", df.USER_SRNO);
            return new MsgResponse("Something went wrong. Please try again.", MsgResponse.Codes.Error);
        }
    }

    /// <summary>Login log row; a failure here never blocks the login.</summary>
    private async Task WriteLoginLog(System.Data.IDbConnection connection, long userSrno, string userName, string status,
        string reason, string ip, string? device)
    {
        try
        {
            var p = new DynamicParameters();
            p.Add("@USER_SRNO", userSrno);
            p.Add("@USER_NAME", userName ?? "");
            p.Add("@LOGIN_STATUS", status);
            p.Add("@FAIL_REASON", reason ?? "");
            p.Add("@IP_ADDRESS", ip ?? "");
            p.Add("@DEVICE_INFO", device ?? "");
            await _dapper.MultiTableData(connection, "IU_LG_LOGIN", p);
        }
        catch (Exception ex)
        {
            _logger.LogWarning(ex, "Login log write failed");
        }
    }
}
