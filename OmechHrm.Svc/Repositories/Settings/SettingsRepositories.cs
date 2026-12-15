using OmechHrm.Svc.Database;
using OmechHrm.Svc.Models.Response_Model;
using OmechHrm.Svc.Service.Api_Executor;
using OmechHrm.Svc.Service.EditLog_Service;
using OmechHrm.Svc.Service.UserPermission;
using static OmechHrm.Svc.Models.Settings.SettingsComModel;

namespace OmechHrm.Svc.Repositories.Settings;

/// <summary>Settings module (Users page). One method per API, named as the API.</summary>
public interface ISettingsRepositories
{
    Task<IMsgResponse> Pl_M_User(PlMUserModel obj);
    Task<IMsgResponse> Dg_M_User(DgMUserModel obj);
    Task<IMsgResponse> Disp_M_User(DispMUserModel obj);
    Task<IMsgResponse> Iu_M_User(IuMUserModel obj);
}

/// <inheritdoc/>
public class SettingsRepositories : ISettingsRepositories
{
    private const int MinPasswordLength = 8;
    private readonly IApiExecutor _api;

    public SettingsRepositories(IApiExecutor api) => _api = api;

    /// <inheritdoc/>
    public Task<IMsgResponse> Pl_M_User(PlMUserModel obj)
        => _api.ExecuteSp(obj, nameof(Pl_M_User), "PL_M_USER", PermissionFlags.LoadFlag);

    /// <inheritdoc/>
    public Task<IMsgResponse> Dg_M_User(DgMUserModel obj)
        => _api.ExecuteSp(obj, nameof(Dg_M_User), "DG_M_USER", PermissionFlags.LoadFlag, p =>
        {
            p.Add("@COM_SEARCH", obj?.COM_SEARCH ?? "");
        });

    /// <inheritdoc/>
    public Task<IMsgResponse> Disp_M_User(DispMUserModel obj)
        => _api.ExecuteSp(obj, nameof(Disp_M_User), "DISP_M_USER", PermissionFlags.LoadFlag, p =>
        {
            p.Add("@v_USER_SRNO", obj?.v_USER_SRNO ?? 0);
        });

    /// <inheritdoc/>
    public async Task<IMsgResponse> Iu_M_User(IuMUserModel obj)
    {
        // Password rule is checked here because only the API ever sees the plain password
        string password = obj?.PASSWORD ?? "";
        bool newPassword = password.Length > 0;
        if (obj != null && newPassword && password.Length < MinPasswordLength)
            return new MsgResponse($"Password must be at least {MinPasswordLength} characters", MsgResponse.Codes.Validation);

        string passwordHash = newPassword ? BCrypt.Net.BCrypt.HashPassword(password) : "";

        // The plain password must never reach the API log
        if (obj != null) obj.PASSWORD = newPassword ? "***" : "";

        return await _api.ExecuteSave(obj, nameof(Iu_M_User), PermissionFlags.SaveFlag, async ctx =>
        {
            bool isEdit = obj!.V_FLAG == "E";

            // Edit: read the old record before the transaction (for the edit log)
            MsgResponse? before = null;
            if (isEdit)
                before = await ctx.RunSp("DISP_M_USER", p => p.Add("@v_USER_SRNO", obj.v_USER_SRNO));

            // Save inside one transaction
            ctx.BeginTransaction();
            var saved = await ctx.RunSp("IU_M_USER", p =>
            {
                p.Add("@V_FLAG", obj.V_FLAG);
                p.Add("@v_USER_SRNO", obj.v_USER_SRNO);
                p.Add("@USER_NAME", obj.USER_NAME ?? "");
                p.Add("@PASSWORD_HASH", passwordHash);
                p.Add("@DISPLAY_NAME", obj.DISPLAY_NAME ?? "");
                p.Add("@EMAIL", obj.EMAIL ?? "");
                p.Add("@MOBILE_NO", obj.MOBILE_NO ?? "");
                p.Add("@v_ROLE_SRNO", obj.v_ROLE_SRNO);
                p.Add("@EMPLOYEE_SRNO", obj.EMPLOYEE_SRNO);
                p.Add("@IS_ACTIVE", string.IsNullOrEmpty(obj.IS_ACTIVE) ? "Y" : obj.IS_ACTIVE);
            });
            ctx.Commit();

            // Edit log after commit (a password change is noted, never its value)
            if (isEdit)
            {
                var after = await ctx.RunSp("DISP_M_USER", p => p.Add("@v_USER_SRNO", obj.v_USER_SRNO));
                string text = EditLogComparison.Users_Comp(SpParams.FirstRow(before!, "T0"), SpParams.FirstRow(after, "T0"), newPassword);
                ctx.WriteEditLog("M_USER", obj.v_USER_SRNO, obj.USER_NAME ?? "", "E", text);
            }

            // T0 = USER_SRNO, USER_NAME; T1 = edit-log metadata
            return saved;
        });
    }
}
