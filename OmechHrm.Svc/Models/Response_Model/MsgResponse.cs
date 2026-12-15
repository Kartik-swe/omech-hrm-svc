namespace OmechHrm.Svc.Models.Response_Model;

/// <summary>
/// The one response shape every API returns: { "msgId": ..., "msg": ... }.
/// </summary>
public interface IMsgResponse
{
    /// <summary>1 = success, 0 = validation failed / no data, -1 = SQL or unexpected error, -2 = user not permitted.</summary>
    int MsgId { get; }

    /// <summary>On success: data, e.g. { "T0": [...], "T1": [...] }. Otherwise: message text for the user.</summary>
    object? Msg { get; }
}

/// <summary>Standard API response. The UI decides success from <see cref="MsgId"/>, never from the HTTP code.</summary>
public class MsgResponse : IMsgResponse
{
    /// <inheritdoc/>
    public int MsgId { get; set; }

    /// <inheritdoc/>
    public object? Msg { get; set; }

    /// <summary>Creates a response. Argument order follows the ROCHE pattern: message first, then id.</summary>
    public MsgResponse(object? msg, int msgId)
    {
        Msg = msg;
        MsgId = msgId;
    }

    /// <summary>Response codes, so code never uses bare numbers.</summary>
    public static class Codes
    {
        public const int Success = 1;
        public const int Validation = 0;
        public const int Error = -1;
        public const int NotPermitted = -2;
    }
}
