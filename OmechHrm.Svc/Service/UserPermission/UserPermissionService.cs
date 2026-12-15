using System.Data;
using Dapper;
using OmechHrm.Svc.Database;
using OmechHrm.Svc.Models.DefaultParameters;

namespace OmechHrm.Svc.Service.UserPermission;

/// <summary>What the call wants to do on the form; sent to GET_USER_PERMISSION as @PERM_FLAG.</summary>
public static class PermissionFlags
{
    /// <summary>Open / read (Pl_, Dg_, Disp_, Get_, Rpt_).</summary>
    public const string LoadFlag = "L";
    /// <summary>Add or edit (Iu_).</summary>
    public const string SaveFlag = "S";
    /// <summary>Delete (Del_).</summary>
    public const string DeleteFlag = "D";
}

/// <summary>Checks the role's rights on a form (M_FORM_ROLE_MAP) through GET_USER_PERMISSION.</summary>
public interface IUserPermissionService
{
    /// <summary>True when permitted. Skipped (always true) unless AppSettings:PERM_REQ = Y. Any error = not permitted.</summary>
    Task<bool> UserPermission(IDbConnection connection, DefaultParameterModel df, int fid, string permFlag);
}

/// <inheritdoc/>
public class UserPermissionService : IUserPermissionService
{
    private readonly IDapperRepository _dapper;
    private readonly ILogger<UserPermissionService> _logger;
    private readonly bool _required;

    public UserPermissionService(IDapperRepository dapper, IConfiguration configuration, ILogger<UserPermissionService> logger)
    {
        _dapper = dapper;
        _logger = logger;
        _required = string.Equals(configuration["AppSettings:PERM_REQ"], "Y", StringComparison.OrdinalIgnoreCase);
    }

    /// <inheritdoc/>
    public async Task<bool> UserPermission(IDbConnection connection, DefaultParameterModel df, int fid, string permFlag)
    {
        if (!_required) return true;
        try
        {
            var p = new DynamicParameters();
            p.Add("@PERM_FLAG", permFlag);
            SpParams.AddDefaultParams(p, fid, df);

            var result = await _dapper.MultiTableData(connection, "GET_USER_PERMISSION", p);
            var row = SpParams.FirstRow(result, "T0");
            return row != null && string.Equals((string?)row["IS_PERMITTED"], "Yes", StringComparison.OrdinalIgnoreCase);
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Permission check failed for FID {Fid}", fid);
            return false;
        }
    }
}
