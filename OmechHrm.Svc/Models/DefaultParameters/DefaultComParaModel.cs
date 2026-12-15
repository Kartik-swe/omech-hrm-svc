namespace OmechHrm.Svc.Models.DefaultParameters;

/// <summary>
/// Base class of every request model. The UI sends these two values with every call.
/// Who the user is never comes from the request: it comes from the token (see <see cref="DefaultParameterModel"/>).
/// </summary>
public class DefaultComParaModel
{
    /// <summary>Shared API key (AppSettings:SecKey). The value lives only in configuration, never in code or comments.</summary>
    public string SEC_KEY { get; set; } = "";

    /// <summary>Form ID of the page making the call (M_FORM_MASTER.FORM_SRNO, e.g. 4 = Workers). Drives permission and the API log.</summary>
    public int FID { get; set; }
}
