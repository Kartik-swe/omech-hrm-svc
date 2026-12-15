using OmechHrm.Svc.Models.DefaultParameters;
using OmechHrm.Svc.Models.Response_Model;

namespace OmechHrm.Svc.Service.DF_VD;

/// <summary>Reads and checks the default parameters (df_para claim) and the shared SEC_KEY.</summary>
public interface IDFValidationService
{
    /// <summary>
    /// Reads df_para (CUST_SRNO~UT_SRNO~USER_SRNO~ROLE_SRNO) from the token. Returns msgId 1 with a
    /// <see cref="DefaultParameterModel"/> in msg, or msgId -1 with the reason.
    /// </summary>
    MsgResponse Validate_Df_Para();

    /// <summary>Checks SEC_KEY against AppSettings:SecKey. Returns msgId 1, or -1 "Invalid Key!".</summary>
    MsgResponse IsValidKey(string? secKey);
}

/// <inheritdoc/>
public class DFValidationService : IDFValidationService
{
    public const string DfParaClaim = "df_para";
    private const int DfParaParts = 4;

    private readonly IHttpContextAccessor _http;
    private readonly string _secKey;

    public DFValidationService(IHttpContextAccessor http, IConfiguration configuration)
    {
        _http = http;
        _secKey = configuration["AppSettings:SecKey"] ?? "";
    }

    /// <inheritdoc/>
    public MsgResponse Validate_Df_Para()
    {
        var claim = _http.HttpContext?.User.FindFirst(DfParaClaim)?.Value;
        if (string.IsNullOrWhiteSpace(claim))
            return new MsgResponse("Invalid session. Please log in again.", MsgResponse.Codes.Error);

        var parts = claim.Split('~');
        if (parts.Length != DfParaParts)
            return new MsgResponse("Invalid session. Please log in again.", MsgResponse.Codes.Error);

        var numbers = new long[DfParaParts];
        for (int i = 0; i < DfParaParts; i++)
        {
            if (!long.TryParse(parts[i], out numbers[i]) || numbers[i] < 0)
                return new MsgResponse("Invalid session. Please log in again.", MsgResponse.Codes.Error);
        }

        var df = new DefaultParameterModel
        {
            CUST_SRNO = numbers[0],
            UT_SRNO = numbers[1],
            USER_SRNO = numbers[2],
            ROLE_SRNO = numbers[3]
        };
        return new MsgResponse(df, MsgResponse.Codes.Success);
    }

    /// <inheritdoc/>
    public MsgResponse IsValidKey(string? secKey)
    {
        bool valid = !string.IsNullOrEmpty(_secKey) && string.Equals(secKey, _secKey, StringComparison.Ordinal);
        return valid
            ? new MsgResponse("Valid", MsgResponse.Codes.Success)
            : new MsgResponse("Invalid Key!", MsgResponse.Codes.Error);
    }
}
