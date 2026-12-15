using System.Globalization;

namespace OmechHrm.Svc.Service.EditLog_Service;

/// <summary>
/// Builds the readable edit-log text, standard format:
/// "&lt;Record&gt; changed as : &lt;Field&gt; changed from &lt;old&gt; to &lt;new&gt;. ... against &lt;Ref name&gt;: &lt;Ref value&gt;".
/// Unchanged fields are left out; empty values read Blank; Y/N reads Yes/No; 10.00 and 10 are the same.
/// One &lt;Page&gt;_Comp method per page, all using <see cref="BuildLog"/>.
/// </summary>
public static class EditLogComparison
{
    /// <summary>
    /// Workers page. Compares the DISP_M_EMPLOYEE row read before the save with the one read after it,
    /// so department and shift show names, not numbers. Returns "" when nothing changed.
    /// </summary>
    public static string Workers_Comp(IDictionary<string, object?>? oldRow, IDictionary<string, object?>? newRow)
    {
        var fields = new (string Column, string Label)[]
        {
            ("EMPLOYEE_NAME", "Name"), ("DESIGNATION", "Designation"), ("DEPARTMENT_NAME", "Department"),
            ("SHIFT_NAME", "Shift"), ("WAGE_AMT", "Wage"), ("JOINING_DATE", "Joining date"),
            ("MOBILE_NO", "Mobile"), ("EMAIL", "Email"), ("WEEKLY_OFF_DAY", "Weekly off"),
            ("UAN_NO", "UAN"), ("PF_NO", "PF no"), ("ESI_NO", "ESI no"), ("BANK_NAME", "Bank"),
            ("BANK_ACC_NO", "Account no"), ("IFSC_CODE", "IFSC"), ("IS_ACTIVE", "Active")
        };
        return BuildLog("Worker", oldRow, newRow, fields, "Code", newRow?["EMPLOYEE_CODE"]?.ToString());
    }

    /// <summary>Shared builder: one "&lt;Label&gt; changed from &lt;old&gt; to &lt;new&gt;" line per changed field.</summary>
    public static string BuildLog(string recordName, IDictionary<string, object?>? oldRow, IDictionary<string, object?>? newRow,
        IEnumerable<(string Column, string Label)> fields, string refName, string? refValue)
    {
        if (oldRow == null || newRow == null) return "";

        var changes = new List<string>();
        foreach (var (column, label) in fields)
        {
            string oldText = Display(oldRow.TryGetValue(column, out var o) ? o : null);
            string newText = Display(newRow.TryGetValue(column, out var n) ? n : null);
            if (!SameValue(oldText, newText))
                changes.Add($"{label} changed from {oldText} to {newText}");
        }

        return changes.Count == 0
            ? ""
            : $"{recordName} changed as : {string.Join(". ", changes)}. against {refName}: {refValue}";
    }

    private static string Display(object? value)
    {
        string text = value switch
        {
            null => "",
            DateTime d => d.ToString("dd/MMM/yyyy", CultureInfo.InvariantCulture),
            decimal m => m.ToString("0.##", CultureInfo.InvariantCulture),
            _ => value.ToString()?.Trim() ?? ""
        };
        if (text == "") return "Blank";
        if (text == "Y") return "Yes";
        if (text == "N") return "No";
        return text;
    }

    private static bool SameValue(string a, string b)
    {
        if (decimal.TryParse(a, NumberStyles.Number, CultureInfo.InvariantCulture, out var x) &&
            decimal.TryParse(b, NumberStyles.Number, CultureInfo.InvariantCulture, out var y))
            return x == y;
        return string.Equals(a, b, StringComparison.Ordinal);
    }
}
