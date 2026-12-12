param(
  [Parameter(Mandatory = $true, Position = 0)]
  [string]$HtmlPath,
  [Parameter(Position = 1)]
  [string]$OutExe = ""
)

$ErrorActionPreference = "Stop"

if (-not (Test-Path -LiteralPath $HtmlPath)) {
  throw "HTML file not found: $HtmlPath"
}

$htmlFull = (Resolve-Path -LiteralPath $HtmlPath).Path
$baseName = [System.IO.Path]::GetFileNameWithoutExtension($htmlFull)
if ([string]::IsNullOrWhiteSpace($OutExe)) {
  $OutExe = Join-Path ([System.IO.Path]::GetDirectoryName($htmlFull)) ($baseName + ".exe")
} else {
  $OutExe = [System.IO.Path]::GetFullPath($OutExe)
}

$cscCandidates = @(
  "C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe",
  "C:\Windows\Microsoft.NET\Framework\v4.0.30319\csc.exe"
)
$csc = $cscCandidates | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $csc) {
  throw "Cannot find Windows .NET csc.exe compiler."
}

$tmpDir = Join-Path ([System.IO.Path]::GetTempPath()) ("coilfall_pack_" + [Guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $tmpDir -Force | Out-Null

try {
  $csPath = Join-Path $tmpDir "Launcher.cs"
  $csCode = @'
using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;

static class CoilfallLauncher
{
    [STAThread]
    static int Main()
    {
        try
        {
            string appDir = Path.Combine(Path.GetTempPath(), "COILFALL_Release");
            Directory.CreateDirectory(appDir);
            string exeName = Path.GetFileNameWithoutExtension(Assembly.GetExecutingAssembly().Location);
            string htmlFile = Path.Combine(appDir, exeName + ".html");

            using (Stream src = Assembly.GetExecutingAssembly().GetManifestResourceStream("game.html"))
            {
                if (src == null) return 1;
                using (FileStream dst = File.Create(htmlFile))
                {
                    src.CopyTo(dst);
                }
            }

            string fileUri = new Uri(htmlFile).AbsoluteUri;
            string[] browsers = new string[]
            {
                Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFilesX86), @"Microsoft\Edge\Application\msedge.exe"),
                Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), @"Microsoft\Edge\Application\msedge.exe"),
                Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), @"Google\Chrome\Application\chrome.exe"),
                Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFilesX86), @"Google\Chrome\Application\chrome.exe"),
                Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), @"Google\Chrome\Application\chrome.exe")
            };

            string browser = null;
            foreach (string cand in browsers)
            {
                if (File.Exists(cand)) { browser = cand; break; }
            }

            if (browser != null)
            {
                string profileDir = Path.Combine(appDir, "profile");
                ProcessStartInfo psi = new ProcessStartInfo();
                psi.FileName = browser;
                psi.Arguments = "--app=\"" + fileUri + "\" --window-size=1280,760 --user-data-dir=\"" + profileDir + "\" --no-first-run --disable-extensions";
                psi.UseShellExecute = false;
                Process.Start(psi);
            }
            else
            {
                ProcessStartInfo psi = new ProcessStartInfo();
                psi.FileName = htmlFile;
                psi.UseShellExecute = true;
                Process.Start(psi);
            }
            return 0;
        }
        catch
        {
            return 1;
        }
    }
}
'@
  Set-Content -LiteralPath $csPath -Value $csCode -Encoding UTF8

  $outDir = [System.IO.Path]::GetDirectoryName($OutExe)
  if ($outDir -and -not (Test-Path -LiteralPath $outDir)) {
    New-Item -ItemType Directory -Path $outDir -Force | Out-Null
  }

  $resArg = "/resource:`"$htmlFull`",game.html"
  $outArg = "/out:`"$OutExe`""
  & $csc /nologo /target:winexe /optimize+ $outArg $resArg $csPath
  if ($LASTEXITCODE -ne 0) {
    throw "csc.exe failed with exit code $LASTEXITCODE"
  }

  $sizeKb = [Math]::Round((Get-Item -LiteralPath $OutExe).Length / 1024.0, 1)
  Write-Host "Built standalone Windows executable: $OutExe ($sizeKb KB)"
} finally {
  if (Test-Path -LiteralPath $tmpDir) {
    Remove-Item -LiteralPath $tmpDir -Recurse -Force -ErrorAction SilentlyContinue
  }
}
