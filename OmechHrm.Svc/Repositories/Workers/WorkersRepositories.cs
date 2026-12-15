using OmechHrm.Svc.Database;
using OmechHrm.Svc.Models.Response_Model;
using OmechHrm.Svc.Service.Api_Executor;
using OmechHrm.Svc.Service.EditLog_Service;
using OmechHrm.Svc.Service.UserPermission;
using OmechHrm.Svc.Utils;
using static OmechHrm.Svc.Models.Workers.WorkersComModel;

namespace OmechHrm.Svc.Repositories.Workers;

/// <summary>Workers module (employee registration). One method per API, named as the API.</summary>
public interface IWorkersRepositories
{
    Task<IMsgResponse> Pl_M_Employee(PlMEmployeeModel obj);
    Task<IMsgResponse> Dg_M_Employee(DgMEmployeeModel obj);
    Task<IMsgResponse> Disp_M_Employee(DispMEmployeeModel obj);
    Task<IMsgResponse> Iu_M_Employee(IuMEmployeeModel obj);
}

/// <inheritdoc/>
public class WorkersRepositories : IWorkersRepositories
{
    private readonly IApiExecutor _api;

    public WorkersRepositories(IApiExecutor api) => _api = api;

    /// <inheritdoc/>
    public Task<IMsgResponse> Pl_M_Employee(PlMEmployeeModel obj)
        => _api.ExecuteSp(obj, nameof(Pl_M_Employee), "PL_M_EMPLOYEE", PermissionFlags.LoadFlag);

    /// <inheritdoc/>
    public Task<IMsgResponse> Dg_M_Employee(DgMEmployeeModel obj)
        => _api.ExecuteSp(obj, nameof(Dg_M_Employee), "DG_M_EMPLOYEE", PermissionFlags.LoadFlag, p =>
        {
            p.Add("@COM_SEARCH", obj?.COM_SEARCH ?? "");
        });

    /// <inheritdoc/>
    public Task<IMsgResponse> Disp_M_Employee(DispMEmployeeModel obj)
        => _api.ExecuteSp(obj, nameof(Disp_M_Employee), "DISP_M_EMPLOYEE", PermissionFlags.LoadFlag, p =>
        {
            p.Add("@EMPLOYEE_SRNO", obj?.EMPLOYEE_SRNO ?? 0);
        });

    /// <inheritdoc/>
    public Task<IMsgResponse> Iu_M_Employee(IuMEmployeeModel obj)
        => _api.ExecuteSave(obj, nameof(Iu_M_Employee), PermissionFlags.SaveFlag, async ctx =>
        {
            bool isEdit = obj.V_FLAG == "E";

            // Edit: read the old record before the transaction (for the edit log)
            MsgResponse? before = null;
            if (isEdit)
                before = await ctx.RunSp("DISP_M_EMPLOYEE", p => p.Add("@EMPLOYEE_SRNO", obj.EMPLOYEE_SRNO));

            // Save inside one transaction
            ctx.BeginTransaction();
            var saved = await ctx.RunSp("IU_M_EMPLOYEE", p =>
            {
                p.Add("@V_FLAG", obj.V_FLAG);
                p.Add("@EMPLOYEE_SRNO", obj.EMPLOYEE_SRNO);
                p.Add("@EMPLOYEE_NAME", obj.EMPLOYEE_NAME ?? "");
                p.Add("@DESIGNATION", obj.DESIGNATION ?? "");
                p.Add("@EMP_CATEGORY_SRNO", obj.EMP_CATEGORY_SRNO);
                p.Add("@DEPARTMENT_SRNO", obj.DEPARTMENT_SRNO);
                p.Add("@SHIFT_SRNO", obj.SHIFT_SRNO);
                p.Add("@WAGE_AMT", obj.WAGE_AMT);
                p.Add("@JOINING_DATE", CommonUtils.ParseAppDateTime(obj.JOINING_DATE));
                p.Add("@MOBILE_NO", obj.MOBILE_NO ?? "");
                p.Add("@EMAIL", obj.EMAIL ?? "");
                p.Add("@WEEKLY_OFF_DAY", obj.WEEKLY_OFF_DAY);
                p.Add("@UAN_NO", obj.UAN_NO ?? "");
                p.Add("@PF_NO", obj.PF_NO ?? "");
                p.Add("@ESI_NO", obj.ESI_NO ?? "");
                p.Add("@BANK_NAME", obj.BANK_NAME ?? "");
                p.Add("@BANK_ACC_NO", obj.BANK_ACC_NO ?? "");
                p.Add("@IFSC_CODE", obj.IFSC_CODE ?? "");
                p.Add("@IS_ACTIVE", string.IsNullOrEmpty(obj.IS_ACTIVE) ? "Y" : obj.IS_ACTIVE);
            });
            ctx.Commit();

            // Edit log after commit: compare old and new display rows
            if (isEdit)
            {
                var after = await ctx.RunSp("DISP_M_EMPLOYEE", p => p.Add("@EMPLOYEE_SRNO", obj.EMPLOYEE_SRNO));
                var meta = SpParams.FirstRow(saved, "T1");
                string text = EditLogComparison.Workers_Comp(SpParams.FirstRow(before!, "T0"), SpParams.FirstRow(after, "T0"));
                ctx.WriteEditLog("M_EMPLOYEE", obj.EMPLOYEE_SRNO, meta?["RECORD_REF"]?.ToString() ?? "", "E", text);
            }

            // T0 = EMPLOYEE_SRNO, EMPLOYEE_CODE; T1 = edit-log metadata
            return saved;
        });
}
