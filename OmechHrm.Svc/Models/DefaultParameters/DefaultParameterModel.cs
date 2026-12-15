namespace OmechHrm.Svc.Models.DefaultParameters;

/// <summary>
/// Default parameters read from the token's df_para claim (CUST_SRNO~UT_SRNO~USER_SRNO~ROLE_SRNO).
/// Passed to every SP as the last parameters: @FID, @CUST_SRNO, @UT_SRNO, @USER_SRNO, @ROLE_SRNO.
/// </summary>
public class DefaultParameterModel
{
    /// <summary>Plant / customer. Fixed at 1 for Omech (AppSettings:CUST_SRNO).</summary>
    public long CUST_SRNO { get; set; }

    /// <summary>User type: 1 = Employee, 2 = System.</summary>
    public long UT_SRNO { get; set; }

    /// <summary>Logged-in user.</summary>
    public long USER_SRNO { get; set; }

    /// <summary>Role: 1 = Admin, 2 = HR, 3 = Supervisor, 4 = Worker.</summary>
    public long ROLE_SRNO { get; set; }

    /// <summary>Builds the df_para claim text, in this exact order.</summary>
    public string ToDfPara() => $"{CUST_SRNO}~{UT_SRNO}~{USER_SRNO}~{ROLE_SRNO}";
}
