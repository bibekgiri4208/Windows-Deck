namespace WinDeck.Agent;

internal static class Program
{
    private const string MutexName = @"Local\WinDeck.Agent.SingleInstance";

    [STAThread]
    private static void Main()
    {
        using var mutex = new Mutex(initiallyOwned: true, MutexName, out var createdNew);
        if (!createdNew)
        {
            MessageBox.Show(
                "WinDeck Agent is already running. Look for its icon in the notification area.",
                AgentInfo.Name,
                MessageBoxButtons.OK,
                MessageBoxIcon.Information);
            return;
        }

        ApplicationConfiguration.Initialize();
        var config = AgentConfig.Load();
        using var context = new AgentContext(config);
        Application.Run(context);
    }
}
