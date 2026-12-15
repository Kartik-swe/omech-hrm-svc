using OmechHrm.Svc.Models.DefaultParameters;

namespace OmechHrm.Svc.Models.Settings;

/// <summary>
/// Request models of the Settings module (Users page, FID 9), one nested class per API.
/// Property names are the SP parameter names. v_ marks a value that clashes with a default parameter
/// (v_USER_SRNO = the user being edited, v_ROLE_SRNO = the role being given; the logged-in user comes from the token).
/// </summary>
public class SettingsComModel
{
    /// <summary>Pl_M_User: Add / edit user page load. Only SEC_KEY and FID.</summary>
    public class PlMUserModel : DefaultComParaModel
    {
    }

    /// <summary>Dg_M_User: Users grid.</summary>
    public class DgMUserModel : DefaultComParaModel
    {
        /// <summary>Search text: matches user name, display name, role or worker code. Empty = all users.</summary>
        public string? COM_SEARCH { get; set; }
    }

    /// <summary>Disp_M_User: one user for edit.</summary>
    public class DispMUserModel : DefaultComParaModel
    {
        /// <summary>User key (USER_SRNO from the grid).</summary>
        public long v_USER_SRNO { get; set; }
    }

    /// <summary>Iu_M_User: add a login or edit one.</summary>
    public class IuMUserModel : DefaultComParaModel
    {
        /// <summary>A = add new user, E = edit existing user.</summary>
        public string V_FLAG { get; set; } = "A";

        /// <summary>0 when adding; the user's key when editing.</summary>
        public long v_USER_SRNO { get; set; }

        /// <summary>Login name, unique, e.g. priya.hr.</summary>
        public string USER_NAME { get; set; } = "";

        /// <summary>Password as typed, at least 8 characters. Required on add; leave empty on edit to keep the current one.
        /// Hashed by the API (BCrypt); never stored or logged as text.</summary>
        public string? PASSWORD { get; set; }

        /// <summary>Name shown in the app, e.g. Priya Sharma.</summary>
        public string DISPLAY_NAME { get; set; } = "";

        /// <summary>Email.</summary>
        public string? EMAIL { get; set; }

        /// <summary>Mobile number.</summary>
        public string? MOBILE_NO { get; set; }

        /// <summary>From Pl_M_User T0: 1 = Admin, 2 = HR, 3 = Supervisor, 4 = Worker.</summary>
        public long v_ROLE_SRNO { get; set; }

        /// <summary>Optional: worker this login belongs to (from Pl_M_User T1). 0 = none.</summary>
        public long EMPLOYEE_SRNO { get; set; }

        /// <summary>Y = can log in, N = blocked.</summary>
        public string IS_ACTIVE { get; set; } = "Y";
    }
}
