using System;
using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Reflection;

internal static class HomeLinkInstaller
{
    private static readonly string Work = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData), "HomeLinkInstaller");

    public static int Main(string[] args)
    {
        try
        {
            Console.Title = "HomeLink Automatic Setup";
            Console.ForegroundColor = ConsoleColor.Cyan;
            Console.WriteLine("========================================");
            Console.WriteLine("       HomeLink Automatic Setup");
            Console.WriteLine("========================================\n");
            Console.ResetColor();

            if (args.Length > 0 && args[0].Equals("--self-test", StringComparison.OrdinalIgnoreCase))
                return SelfTest();
            if (args.Length > 1 && args[0].Equals("--extract-only", StringComparison.OrdinalIgnoreCase))
            {
                Extract(Path.GetFullPath(args[1]), false);
                Console.WriteLine("Payload extracted to " + Path.GetFullPath(args[1]));
                return 0;
            }

            Directory.CreateDirectory(Work);
            string package = Path.Combine(Work, "package");
            Extract(package, true);
            string script = Path.Combine(package, "Install-HomeLink.ps1");
            string resume = args.Length > 0 && args[0].Equals("--resume", StringComparison.OrdinalIgnoreCase) ? " -Resume" : "";
            ProcessStartInfo start = new ProcessStartInfo(
                "powershell.exe",
                "-NoLogo -NoProfile -ExecutionPolicy Bypass -File \"" + script + "\" -Launcher \"" + Assembly.GetExecutingAssembly().Location + "\"" + resume);
            start.UseShellExecute = false;
            Process process = Process.Start(start);
            process.WaitForExit();
            return process.ExitCode;
        }
        catch (Exception ex)
        {
            Console.ForegroundColor = ConsoleColor.Red;
            Console.WriteLine("Setup stopped: " + ex.Message);
            Console.ResetColor();
            Console.WriteLine("Press Enter to close.");
            Console.ReadLine();
            return 1;
        }
    }

    private static int SelfTest()
    {
        int count = 0;
        using (Stream stream = Assembly.GetExecutingAssembly().GetManifestResourceStream("HomeLinkPayload.zip"))
        {
            if (stream == null) throw new InvalidDataException("Embedded payload is missing.");
            using (ZipArchive archive = new ZipArchive(stream, ZipArchiveMode.Read))
            {
                count = archive.Entries.Count;
                string[] required = { "Install-HomeLink.ps1", "project/docker-compose.yml", "project/backend/main.py", "project/frontend/src/App.jsx" };
                foreach (string item in required)
                {
                    bool found = false;
                    foreach (ZipArchiveEntry candidate in archive.Entries)
                        if (candidate.FullName.Replace('\\', '/').Equals(item, StringComparison.OrdinalIgnoreCase)) found = true;
                    if (!found) throw new InvalidDataException("Payload is missing " + item);
                }
                foreach (ZipArchiveEntry entry in archive.Entries)
                {
                    string n = entry.FullName.Replace('\\', '/');
                    if (n.Equals(".env", StringComparison.OrdinalIgnoreCase) || n.StartsWith("config/", StringComparison.OrdinalIgnoreCase))
                        throw new InvalidDataException("Private runtime data was included: " + n);
                }
            }
        }
        Console.ForegroundColor = ConsoleColor.Green;
        Console.WriteLine("SELF-TEST PASSED");
        Console.ResetColor();
        Console.WriteLine("Embedded files: " + count);
        return 0;
    }

    private static void Extract(string destination, bool overwrite)
    {
        Directory.CreateDirectory(destination);
        string root = Path.GetFullPath(destination) + Path.DirectorySeparatorChar;
        using (Stream stream = Assembly.GetExecutingAssembly().GetManifestResourceStream("HomeLinkPayload.zip"))
        {
            if (stream == null) throw new InvalidDataException("Embedded payload is missing.");
            using (ZipArchive archive = new ZipArchive(stream, ZipArchiveMode.Read))
            {
                foreach (ZipArchiveEntry entry in archive.Entries)
                {
                    string target = Path.GetFullPath(Path.Combine(destination, entry.FullName.Replace('/', Path.DirectorySeparatorChar)));
                    if (!target.StartsWith(root, StringComparison.OrdinalIgnoreCase)) throw new InvalidDataException("Unsafe payload path.");
                    if (String.IsNullOrEmpty(entry.Name)) { Directory.CreateDirectory(target); continue; }
                    Directory.CreateDirectory(Path.GetDirectoryName(target));
                    if (!overwrite && File.Exists(target)) continue;
                    using (Stream input = entry.Open())
                    using (FileStream output = File.Create(target)) input.CopyTo(output);
                }
            }
        }
    }
}
