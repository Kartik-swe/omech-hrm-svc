using OmechHrm.Svc.Models.DefaultParameters;

namespace OmechHrm.Svc.Models.Attendance;

/// <summary>
/// Request models of the Attendance module: daily attendance and muster roll (FID 2) and Settings > Holidays (FID 10).
/// One nested class per API. Property names are the SP parameter names. Dates are dd/MM/yyyy, times are HH:mm (24-hour).
/// </summary>
public class AttendanceComModel
{
    /// <summary>Pl_At_Attendance: Attendance page load. Only SEC_KEY and FID.</summary>
    public class PlAtAttendanceModel : DefaultComParaModel
    {
    }

    /// <summary>Dg_At_Attendance: daily attendance list for one date.</summary>
    public class DgAtAttendanceModel : DefaultComParaModel
    {
        /// <summary>Date as dd/MM/yyyy. Empty = today.</summary>
        public string? ATT_DATE { get; set; }

        /// <summary>Department filter from Pl_At_Attendance T1. 0 = all departments.</summary>
        public long DEPARTMENT_SRNO { get; set; }

        /// <summary>Search text: matches worker code or name. Empty = all.</summary>
        public string? COM_SEARCH { get; set; }
    }

    /// <summary>Disp_At_Attendance: one worker's day (works for days not yet marked).</summary>
    public class DispAtAttendanceModel : DefaultComParaModel
    {
        /// <summary>Worker key.</summary>
        public long EMPLOYEE_SRNO { get; set; }

        /// <summary>Date as dd/MM/yyyy. Required.</summary>
        public string? ATT_DATE { get; set; }
    }

    /// <summary>One day's mark for one worker. Used by Iu_At_Attendance and, as a list, by Iu_At_Attendance_Bulk.</summary>
    public class AttendanceEntry
    {
        /// <summary>Worker key.</summary>
        public long EMPLOYEE_SRNO { get; set; }

        /// <summary>Date as dd/MM/yyyy. Cannot be in the future or before the joining date.</summary>
        public string? ATT_DATE { get; set; }

        /// <summary>In time as HH:mm (24-hour), e.g. 06:05. Empty = no in time.</summary>
        public string? IN_TIME { get; set; }

        /// <summary>Out time as HH:mm. Earlier than the in time = next day (night shift). Empty = no out time.</summary>
        public string? OUT_TIME { get; set; }

        /// <summary>
        /// Status from Pl_At_Attendance T0: 1 Present, 2 Absent, 3 Half day, 4 Leave, 5 Holiday, 6 Weekly off.
        /// 0 = work it out from the times (no times = Absent; in + out under half the shift = Half day; else Present).
        /// </summary>
        public long ATT_STATUS_SRNO { get; set; }

        /// <summary>Optional note, up to 250 characters.</summary>
        public string? REMARKS { get; set; }
    }

    /// <summary>Iu_At_Attendance: marks one worker for one day (adds the day's row or updates it).</summary>
    public class IuAtAttendanceModel : DefaultComParaModel
    {
        /// <inheritdoc cref="AttendanceEntry.EMPLOYEE_SRNO"/>
        public long EMPLOYEE_SRNO { get; set; }

        /// <inheritdoc cref="AttendanceEntry.ATT_DATE"/>
        public string? ATT_DATE { get; set; }

        /// <inheritdoc cref="AttendanceEntry.IN_TIME"/>
        public string? IN_TIME { get; set; }

        /// <inheritdoc cref="AttendanceEntry.OUT_TIME"/>
        public string? OUT_TIME { get; set; }

        /// <inheritdoc cref="AttendanceEntry.ATT_STATUS_SRNO"/>
        public long ATT_STATUS_SRNO { get; set; }

        /// <inheritdoc cref="AttendanceEntry.REMARKS"/>
        public string? REMARKS { get; set; }

        /// <summary>The same values as one entry.</summary>
        public AttendanceEntry ToEntry() => new()
        {
            EMPLOYEE_SRNO = EMPLOYEE_SRNO, ATT_DATE = ATT_DATE, IN_TIME = IN_TIME,
            OUT_TIME = OUT_TIME, ATT_STATUS_SRNO = ATT_STATUS_SRNO, REMARKS = REMARKS
        };
    }

    /// <summary>Iu_At_Attendance_Bulk: many marks saved together (bulk mark, daily muster book entry). All or nothing.</summary>
    public class IuAtAttendanceBulkModel : DefaultComParaModel
    {
        /// <summary>The marks, 1 to 1000 entries. One worker + date should appear only once.</summary>
        public List<AttendanceEntry> ENTRIES { get; set; } = new();
    }

    /// <summary>Del_At_Attendance: clears one day's mark.</summary>
    public class DelAtAttendanceModel : DefaultComParaModel
    {
        /// <summary>ATTENDANCE_SRNO from the list (0 = the day is not marked, nothing to clear).</summary>
        public long ATTENDANCE_SRNO { get; set; }
    }

    /// <summary>Rpt_At_Muster_Roll: monthly muster roll.</summary>
    public class RptAtMusterRollModel : DefaultComParaModel
    {
        /// <summary>Month 1-12. 0 = current month.</summary>
        public long MONTH_NO { get; set; }

        /// <summary>Year, e.g. 2026. 0 = current year.</summary>
        public long YEAR_NO { get; set; }

        /// <summary>Department filter. 0 = all departments.</summary>
        public long DEPARTMENT_SRNO { get; set; }

        /// <summary>Search text: matches worker code or name. Empty = all.</summary>
        public string? COM_SEARCH { get; set; }
    }

    /// <summary>Dg_M_Holiday: holidays of one year.</summary>
    public class DgMHolidayModel : DefaultComParaModel
    {
        /// <summary>Year, e.g. 2026. 0 = current year.</summary>
        public long YEAR_NO { get; set; }
    }

    /// <summary>Iu_M_Holiday: add or edit a holiday.</summary>
    public class IuMHolidayModel : DefaultComParaModel
    {
        /// <summary>A = add, E = edit.</summary>
        public string V_FLAG { get; set; } = "A";

        /// <summary>0 when adding; the holiday's key when editing.</summary>
        public long HOLIDAY_SRNO { get; set; }

        /// <summary>Date as dd/MM/yyyy. Only one holiday per date.</summary>
        public string? HOLIDAY_DATE { get; set; }

        /// <summary>Name, e.g. Diwali. Required.</summary>
        public string HOLIDAY_NAME { get; set; } = "";

        /// <summary>Yes = paid holiday (counts in payable days), No = unpaid.</summary>
        public string IS_PAID { get; set; } = "Yes";
    }

    /// <summary>Del_M_Holiday: deletes a holiday.</summary>
    public class DelMHolidayModel : DefaultComParaModel
    {
        /// <summary>Holiday key from the grid.</summary>
        public long HOLIDAY_SRNO { get; set; }
    }
}
