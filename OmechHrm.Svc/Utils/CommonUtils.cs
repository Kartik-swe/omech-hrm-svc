using System.Globalization;

namespace OmechHrm.Svc.Utils;

/// <summary>Small shared helpers.</summary>
public static class CommonUtils
{
    private static readonly string[] AppFormats = { "dd/MM/yyyy hh:mm tt", "dd/MM/yyyy HH:mm", "dd/MM/yyyy" };

    /// <summary>
    /// Parses a date sent by the UI in the app format (dd/MM/yyyy or dd/MM/yyyy hh:mm tt).
    /// Empty or invalid text returns null, and the SP applies its own default or raises its own message.
    /// </summary>
    public static DateTime? ParseAppDateTime(string? value)
    {
        if (string.IsNullOrWhiteSpace(value)) return null;
        return DateTime.TryParseExact(value.Trim(), AppFormats, CultureInfo.InvariantCulture, DateTimeStyles.None, out var date)
            ? date
            : null;
    }

    /// <summary>Log key used by the API log: yyMMddHHmmssfff (15 digits).</summary>
    public static long NewLogSrno() => long.Parse(DateTime.Now.ToString("yyMMddHHmmssfff"));
}
