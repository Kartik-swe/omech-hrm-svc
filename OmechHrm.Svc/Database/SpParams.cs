using Dapper;
using OmechHrm.Svc.Models.DefaultParameters;
using OmechHrm.Svc.Models.Response_Model;

namespace OmechHrm.Svc.Database;

/// <summary>Helpers for SP parameters and result sets.</summary>
public static class SpParams
{
    /// <summary>
    /// Adds the default parameters every SP takes, always last and always in this order:
    /// @FID, @CUST_SRNO, @UT_SRNO, @USER_SRNO, @ROLE_SRNO.
    /// </summary>
    public static void AddDefaultParams(DynamicParameters p, int fid, DefaultParameterModel df)
    {
        p.Add("@FID", fid);
        p.Add("@CUST_SRNO", df.CUST_SRNO);
        p.Add("@UT_SRNO", df.UT_SRNO);
        p.Add("@USER_SRNO", df.USER_SRNO);
        p.Add("@ROLE_SRNO", df.ROLE_SRNO);
    }

    /// <summary>First row of a result set (e.g. "T0") as column -> value, or null when the set is empty or missing.</summary>
    public static IDictionary<string, object?>? FirstRow(MsgResponse result, string table)
    {
        if (result.Msg is not Dictionary<string, IEnumerable<dynamic>> tables) return null;
        if (!tables.TryGetValue(table, out var rows)) return null;
        return rows.FirstOrDefault() as IDictionary<string, object?>;
    }
}
