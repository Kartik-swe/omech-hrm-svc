namespace OmechHrm.Svc.Service.Background_Task;

/// <summary>Fire-and-forget work (API log, edit log). It never slows the API, and its errors never reach the caller.</summary>
public static class BackgroundTask
{
    /// <summary>Starts <paramref name="work"/> on the thread pool and swallows (but logs) any error.</summary>
    public static void Run(Func<Task> work, ILogger? logger = null)
    {
        _ = Task.Run(async () =>
        {
            try { await work(); }
            catch (Exception ex) { logger?.LogWarning(ex, "Background task failed"); }
        });
    }
}
