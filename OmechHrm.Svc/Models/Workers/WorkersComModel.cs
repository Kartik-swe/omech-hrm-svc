using OmechHrm.Svc.Models.DefaultParameters;

namespace OmechHrm.Svc.Models.Workers;

/// <summary>
/// Request models of the Workers module (employee registration, FID 4), one nested class per API.
/// Property names are the SP parameter names, so mapping is one-to-one.
/// </summary>
public class WorkersComModel
{
    /// <summary>Pl_M_Employee: Add / edit worker page load. Only SEC_KEY and FID.</summary>
    public class PlMEmployeeModel : DefaultComParaModel
    {
    }

    /// <summary>Dg_M_Employee: Workers grid.</summary>
    public class DgMEmployeeModel : DefaultComParaModel
    {
        /// <summary>Search text: matches code, name, designation or mobile. Empty = all workers.</summary>
        public string? COM_SEARCH { get; set; }
    }

    /// <summary>Disp_M_Employee: one worker for view / edit.</summary>
    public class DispMEmployeeModel : DefaultComParaModel
    {
        /// <summary>Worker key (EMPLOYEE_SRNO from the grid).</summary>
        public long EMPLOYEE_SRNO { get; set; }
    }

    /// <summary>Iu_M_Employee: add or edit a worker.</summary>
    public class IuMEmployeeModel : DefaultComParaModel
    {
        /// <summary>A = add new worker, E = edit existing worker.</summary>
        public string V_FLAG { get; set; } = "A";

        /// <summary>0 when adding; the worker's key when editing.</summary>
        public long EMPLOYEE_SRNO { get; set; }

        /// <summary>Full name. Required.</summary>
        public string EMPLOYEE_NAME { get; set; } = "";

        /// <summary>Job title, e.g. Welder.</summary>
        public string? DESIGNATION { get; set; }

        /// <summary>From Pl_M_Employee T0: 1 = Permanent staff, 2 = Contractual, 3 = Contractual worker. Decides the code prefix; not changed on edit.</summary>
        public long EMP_CATEGORY_SRNO { get; set; }

        /// <summary>From Pl_M_Employee T1.</summary>
        public long DEPARTMENT_SRNO { get; set; }

        /// <summary>From Pl_M_Employee T2.</summary>
        public long SHIFT_SRNO { get; set; }

        /// <summary>Monthly salary (staff) or daily wage (contract worker), in rupees.</summary>
        public decimal WAGE_AMT { get; set; }

        /// <summary>Joining date as dd/MM/yyyy, e.g. 15/12/2026. Required.</summary>
        public string? JOINING_DATE { get; set; }

        /// <summary>Mobile number.</summary>
        public string? MOBILE_NO { get; set; }

        /// <summary>Email.</summary>
        public string? EMAIL { get; set; }

        /// <summary>Weekly off: 0 = Sunday, 1 = Monday ... 6 = Saturday.</summary>
        public long WEEKLY_OFF_DAY { get; set; }

        /// <summary>12-digit UAN. Must be unique when given.</summary>
        public string? UAN_NO { get; set; }

        /// <summary>PF number.</summary>
        public string? PF_NO { get; set; }

        /// <summary>ESI number.</summary>
        public string? ESI_NO { get; set; }

        /// <summary>Bank name.</summary>
        public string? BANK_NAME { get; set; }

        /// <summary>Bank account number.</summary>
        public string? BANK_ACC_NO { get; set; }

        /// <summary>11-character IFSC code.</summary>
        public string? IFSC_CODE { get; set; }

        /// <summary>Y = active, N = inactive.</summary>
        public string IS_ACTIVE { get; set; } = "Y";
    }
}
