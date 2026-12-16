using System.Globalization;
using OmechHrm.Svc.Database;
using OmechHrm.Svc.Models.Response_Model;
using OmechHrm.Svc.Service.Api_Executor;
using OmechHrm.Svc.Service.EditLog_Service;
using OmechHrm.Svc.Service.UserPermission;
using OmechHrm.Svc.Utils;
using static OmechHrm.Svc.Models.Attendance.AttendanceComModel;

namespace OmechHrm.Svc.Repositories.Attendance;

/// <summary>Attendance module: daily attendance, muster roll (FID 2) and holidays (FID 10). One method per API, named as the API.</summary>
public interface IAttendanceRepositories
{
    Task<IMsgResponse> Pl_At_Attendance(PlAtAttendanceModel obj);
    Task<IMsgResponse> Dg_At_Attendance(DgAtAttendanceModel obj);
    Task<IMsgResponse> Disp_At_Attendance(DispAtAttendanceModel obj);
    Task<IMsgResponse> Iu_At_Attendance(IuAtAttendanceModel obj);
    Task<IMsgResponse> Iu_At_Attendance_Bulk(IuAtAttendanceBulkModel obj);
    Task<IMsgResponse> Del_At_Attendance(DelAtAttendanceModel obj);
    Task<IMsgResponse> Rpt_At_Muster_Roll(RptAtMusterRollModel obj);
    Task<IMsgResponse> Dg_M_Holiday(DgMHolidayModel obj);
    Task<IMsgResponse> Iu_M_Holiday(IuMHolidayModel obj);
    Task<IMsgResponse> Del_M_Holiday(DelMHolidayModel obj);
}

/// <inheritdoc/>
public class AttendanceRepositories : IAttendanceRepositories
{
    /// <summary>Most marks one bulk call may save.</summary>
    public const int MaxBulkEntries = 1000;

    private static readonly string[] TimeFormats = { @"hh\:mm", @"h\:mm", @"hh\:mm\:ss" };

    private readonly IApiExecutor _api;

    public AttendanceRepositories(IApiExecutor api) => _api = api;

    #region Attendance (FID 2)

    /// <inheritdoc/>
    public Task<IMsgResponse> Pl_At_Attendance(PlAtAttendanceModel obj)
        => _api.ExecuteSp(obj, nameof(Pl_At_Attendance), "PL_AT_ATTENDANCE", PermissionFlags.LoadFlag);

    /// <inheritdoc/>
    public Task<IMsgResponse> Dg_At_Attendance(DgAtAttendanceModel obj)
        => _api.ExecuteSp(obj, nameof(Dg_At_Attendance), "DG_AT_ATTENDANCE", PermissionFlags.LoadFlag, p =>
        {
            p.Add("@ATT_DATE", CommonUtils.ParseAppDateTime(obj?.ATT_DATE));
            p.Add("@DEPARTMENT_SRNO", obj?.DEPARTMENT_SRNO ?? 0);
            p.Add("@COM_SEARCH", obj?.COM_SEARCH ?? "");
        });

    /// <inheritdoc/>
    public Task<IMsgResponse> Disp_At_Attendance(DispAtAttendanceModel obj)
        => _api.ExecuteSp(obj, nameof(Disp_At_Attendance), "DISP_AT_ATTENDANCE", PermissionFlags.LoadFlag, p =>
        {
            p.Add("@EMPLOYEE_SRNO", obj?.EMPLOYEE_SRNO ?? 0);
            p.Add("@ATT_DATE", CommonUtils.ParseAppDateTime(obj?.ATT_DATE));
        });

    /// <inheritdoc/>
    public Task<IMsgResponse> Iu_At_Attendance(IuAtAttendanceModel obj)
        => _api.ExecuteSave(obj, nameof(Iu_At_Attendance), PermissionFlags.SaveFlag, async ctx =>
        {
            var entry = obj.ToEntry();
            string? error = ValidateEntry(entry, out var inTime, out var outTime);
            if (error != null) return new MsgResponse(error, MsgResponse.Codes.Validation);

            // Read the day before the save (for the edit log)
            var before = await ctx.RunSp("DISP_AT_ATTENDANCE", p => AddDayKey(p, entry));

            // Save inside one transaction
            ctx.BeginTransaction();
            var saved = await RunSave(ctx, entry, inTime, outTime);
            ctx.Commit();

            // Edit log after commit, only when an existing mark was changed
            var meta = SpParams.FirstRow(saved, "T1");
            if (meta?["ACTION_FLAG"]?.ToString() == "E")
            {
                var after = await ctx.RunSp("DISP_AT_ATTENDANCE", p => AddDayKey(p, entry));
                string recordRef = meta["RECORD_REF"]?.ToString() ?? "";
                string text = EditLogComparison.Attendance_Comp(SpParams.FirstRow(before, "T0"), SpParams.FirstRow(after, "T0"), recordRef);
                ctx.WriteEditLog("AT_ATTENDANCE", ToLong(meta["RECORD_SRNO"]), recordRef, "E", text);
            }

            // T0 = saved row summary (status, late, hours); T1 = edit-log metadata
            return saved;
        });

    /// <inheritdoc/>
    public Task<IMsgResponse> Iu_At_Attendance_Bulk(IuAtAttendanceBulkModel obj)
        => _api.ExecuteSave(obj, nameof(Iu_At_Attendance_Bulk), PermissionFlags.SaveFlag, async ctx =>
        {
            var entries = obj.ENTRIES ?? new List<AttendanceEntry>();
            if (entries.Count == 0)
                return new MsgResponse("Select at least one worker and date", MsgResponse.Codes.Validation);
            if (entries.Count > MaxBulkEntries)
                return new MsgResponse($"Save at most {MaxBulkEntries} marks at a time", MsgResponse.Codes.Validation);

            // Check every entry before touching the database
            var parsed = new List<(AttendanceEntry Entry, TimeSpan? In, TimeSpan? Out)>();
            var seen = new HashSet<string>();
            for (int i = 0; i < entries.Count; i++)
            {
                var e = entries[i];
                string? error = ValidateEntry(e, out var inTime, out var outTime);
                if (error != null) return new MsgResponse($"Row {i + 1}: {error}", MsgResponse.Codes.Validation);
                if (!seen.Add($"{e.EMPLOYEE_SRNO}|{e.ATT_DATE}"))
                    return new MsgResponse($"Row {i + 1}: the same worker and date appear twice", MsgResponse.Codes.Validation);
                parsed.Add((e, inTime, outTime));
            }

            // All marks in one transaction: one bad row (e.g. before joining) saves nothing, and its message is shown
            ctx.BeginTransaction();
            foreach (var (entry, inTime, outTime) in parsed)
                await RunSave(ctx, entry, inTime, outTime);
            ctx.Commit();

            // T0 = how many marks were saved
            var result = new Dictionary<string, IEnumerable<dynamic>>
            {
                ["T0"] = new List<dynamic> { new Dictionary<string, object?> { ["SAVED_COUNT"] = parsed.Count } }
            };
            return new MsgResponse(result, MsgResponse.Codes.Success);
        });

    /// <inheritdoc/>
    public Task<IMsgResponse> Del_At_Attendance(DelAtAttendanceModel obj)
        => _api.ExecuteSave(obj, nameof(Del_At_Attendance), PermissionFlags.DeleteFlag, async ctx =>
        {
            if (obj.ATTENDANCE_SRNO <= 0)
                return new MsgResponse("This day is not marked", MsgResponse.Codes.Validation);

            ctx.BeginTransaction();
            var deleted = await ctx.RunSp("DEL_AT_ATTENDANCE", p => p.Add("@ATTENDANCE_SRNO", obj.ATTENDANCE_SRNO));
            ctx.Commit();

            var meta = SpParams.FirstRow(deleted, "T1");
            string recordRef = meta?["RECORD_REF"]?.ToString() ?? "";
            ctx.WriteEditLog("AT_ATTENDANCE", obj.ATTENDANCE_SRNO, recordRef, "D", $"Attendance deleted. against Worker: {recordRef}");
            return deleted;
        });

    /// <inheritdoc/>
    public Task<IMsgResponse> Rpt_At_Muster_Roll(RptAtMusterRollModel obj)
        => _api.ExecuteSp(obj, nameof(Rpt_At_Muster_Roll), "RPT_AT_MUSTER_ROLL", PermissionFlags.LoadFlag, p =>
        {
            p.Add("@MONTH_NO", obj?.MONTH_NO ?? 0);
            p.Add("@YEAR_NO", obj?.YEAR_NO ?? 0);
            p.Add("@DEPARTMENT_SRNO", obj?.DEPARTMENT_SRNO ?? 0);
            p.Add("@COM_SEARCH", obj?.COM_SEARCH ?? "");
        });

    #endregion

    #region Holidays (FID 10)

    /// <inheritdoc/>
    public Task<IMsgResponse> Dg_M_Holiday(DgMHolidayModel obj)
        => _api.ExecuteSp(obj, nameof(Dg_M_Holiday), "DG_M_HOLIDAY", PermissionFlags.LoadFlag, p =>
        {
            p.Add("@YEAR_NO", obj?.YEAR_NO ?? 0);
        });

    /// <inheritdoc/>
    public Task<IMsgResponse> Iu_M_Holiday(IuMHolidayModel obj)
        => _api.ExecuteSave(obj, nameof(Iu_M_Holiday), PermissionFlags.SaveFlag, async ctx =>
        {
            bool isEdit = obj.V_FLAG == "E";
            if (!string.IsNullOrWhiteSpace(obj.HOLIDAY_DATE) && CommonUtils.ParseAppDateTime(obj.HOLIDAY_DATE) == null)
                return new MsgResponse("Holiday date must be dd/MM/yyyy", MsgResponse.Codes.Validation);

            MsgResponse? before = null;
            if (isEdit)
                before = await ctx.RunSp("DISP_M_HOLIDAY", p => p.Add("@HOLIDAY_SRNO", obj.HOLIDAY_SRNO));

            ctx.BeginTransaction();
            var saved = await ctx.RunSp("IU_M_HOLIDAY", p =>
            {
                p.Add("@V_FLAG", obj.V_FLAG);
                p.Add("@HOLIDAY_SRNO", obj.HOLIDAY_SRNO);
                p.Add("@HOLIDAY_DATE", CommonUtils.ParseAppDateTime(obj.HOLIDAY_DATE));
                p.Add("@HOLIDAY_NAME", obj.HOLIDAY_NAME ?? "");
                p.Add("@IS_PAID", string.IsNullOrEmpty(obj.IS_PAID) ? "Yes" : obj.IS_PAID);
            });
            ctx.Commit();

            if (isEdit)
            {
                var after = await ctx.RunSp("DISP_M_HOLIDAY", p => p.Add("@HOLIDAY_SRNO", obj.HOLIDAY_SRNO));
                var meta = SpParams.FirstRow(saved, "T1");
                string text = EditLogComparison.Holidays_Comp(SpParams.FirstRow(before!, "T0"), SpParams.FirstRow(after, "T0"));
                ctx.WriteEditLog("M_HOLIDAY", obj.HOLIDAY_SRNO, meta?["RECORD_REF"]?.ToString() ?? "", "E", text);
            }

            // T0 = HOLIDAY_SRNO; T1 = edit-log metadata
            return saved;
        });

    /// <inheritdoc/>
    public Task<IMsgResponse> Del_M_Holiday(DelMHolidayModel obj)
        => _api.ExecuteSave(obj, nameof(Del_M_Holiday), PermissionFlags.DeleteFlag, async ctx =>
        {
            ctx.BeginTransaction();
            var deleted = await ctx.RunSp("DEL_M_HOLIDAY", p => p.Add("@HOLIDAY_SRNO", obj.HOLIDAY_SRNO));
            ctx.Commit();

            var meta = SpParams.FirstRow(deleted, "T1");
            string recordRef = meta?["RECORD_REF"]?.ToString() ?? "";
            ctx.WriteEditLog("M_HOLIDAY", obj.HOLIDAY_SRNO, recordRef, "D", $"Holiday deleted. against Holiday: {recordRef}");
            return deleted;
        });

    #endregion

    #region Helpers

    /// <summary>Format checks the SP cannot do (it receives typed values). Returns the message, or null when fine.</summary>
    private static string? ValidateEntry(AttendanceEntry e, out TimeSpan? inTime, out TimeSpan? outTime)
    {
        inTime = null;
        outTime = null;
        if (e.EMPLOYEE_SRNO <= 0) return "Select a worker";
        if (CommonUtils.ParseAppDateTime(e.ATT_DATE) == null) return "Date must be dd/MM/yyyy";
        if (!TryParseTime(e.IN_TIME, out inTime)) return "In time must be HH:mm (24-hour), e.g. 06:05";
        if (!TryParseTime(e.OUT_TIME, out outTime)) return "Out time must be HH:mm (24-hour), e.g. 14:10";
        if ((e.REMARKS?.Length ?? 0) > 250) return "Remarks can be at most 250 characters";
        return null;
    }

    /// <summary>Empty text = no time (true, null). HH:mm between 00:00 and 23:59 = that time.</summary>
    private static bool TryParseTime(string? text, out TimeSpan? time)
    {
        time = null;
        if (string.IsNullOrWhiteSpace(text)) return true;
        if (TimeSpan.TryParseExact(text.Trim(), TimeFormats, CultureInfo.InvariantCulture, out var t) && t < TimeSpan.FromDays(1))
        {
            time = new TimeSpan(t.Hours, t.Minutes, 0);
            return true;
        }
        return false;
    }

    private static void AddDayKey(Dapper.DynamicParameters p, AttendanceEntry e)
    {
        p.Add("@EMPLOYEE_SRNO", e.EMPLOYEE_SRNO);
        p.Add("@ATT_DATE", CommonUtils.ParseAppDateTime(e.ATT_DATE));
    }

    private static Task<MsgResponse> RunSave(SaveContext ctx, AttendanceEntry e, TimeSpan? inTime, TimeSpan? outTime)
        => ctx.RunSp("IU_AT_ATTENDANCE", p =>
        {
            AddDayKey(p, e);
            p.Add("@IN_TIME", inTime, System.Data.DbType.Time);
            p.Add("@OUT_TIME", outTime, System.Data.DbType.Time);
            p.Add("@ATT_STATUS_SRNO", e.ATT_STATUS_SRNO);
            p.Add("@REMARKS", e.REMARKS ?? "");
        });

    private static long ToLong(object? value) => value == null ? 0 : Convert.ToInt64(value, CultureInfo.InvariantCulture);

    #endregion
}
