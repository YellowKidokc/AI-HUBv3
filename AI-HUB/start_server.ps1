# AI-HUB v3 - launch the FastAPI backend hidden, logging to logs\server.log
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
Push-Location $scriptDir

New-Item -ItemType Directory -Force -Path (Join-Path $scriptDir "logs") | Out-Null

# Already listening? Nothing to do.
$busy = $false
try {
    $probe = New-Object System.Net.Sockets.TcpClient
    $probe.Connect("127.0.0.1", 3456)
    $busy = $true
    $probe.Close()
} catch { }

if (-not $busy) {
    $python = "python"
    $venv = Join-Path $scriptDir ".venv\Scripts\python.exe"
    if (Test-Path $venv) { $python = $venv }

    Start-Process -FilePath $python `
        -ArgumentList "server.py" `
        -WorkingDirectory $scriptDir `
        -WindowStyle Hidden `
        -RedirectStandardOutput "logs\server.log" `
        -RedirectStandardError "logs\server.err.log"
}

Pop-Location
