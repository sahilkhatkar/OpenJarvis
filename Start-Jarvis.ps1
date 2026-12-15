# Start OpenJarvis on this Windows PC: makes sure Ollama is running,
# then starts the local API + browser GUI (http://127.0.0.1:5173).
# Close this window to stop Jarvis.

$ErrorActionPreference = 'Stop'
$Host.UI.RawUI.WindowTitle = 'OpenJarvis'
$env:Path = [Environment]::GetEnvironmentVariable('Path', 'User') + ';' +
            [Environment]::GetEnvironmentVariable('Path', 'Machine')
$env:PYTHONIOENCODING = 'utf-8'
Set-Location $PSScriptRoot

# 1. Ollama (local model server)
$ollama = (Get-Command ollama -ErrorAction SilentlyContinue).Source
if (-not $ollama) { $ollama = "$env:LOCALAPPDATA\Programs\Ollama\ollama.exe" }
try {
    Invoke-RestMethod http://127.0.0.1:11434/api/version -TimeoutSec 3 | Out-Null
} catch {
    Write-Host 'Starting Ollama...'
    Start-Process $ollama -ArgumentList 'serve' -WindowStyle Hidden
    Start-Sleep -Seconds 4
}

# 2. Python deps (first run, or after a git pull)
if (-not (Test-Path '.venv\Scripts\jarvis.exe')) {
    Write-Host 'Installing Python dependencies (first run)...'
    uv sync --python 3.12 --extra desktop
}

# 3. Frontend deps (needs npm >= 11.19, so use a pinned npm via npx)
if (-not (Test-Path 'frontend\node_modules\.bin\vite.cmd')) {
    Write-Host 'Installing frontend dependencies (first run)...'
    Push-Location frontend
    npx -y npm@11 install --no-audit --no-fund
    Pop-Location
}

# 4. API server + GUI, opens the default browser
Write-Host 'Starting OpenJarvis GUI at http://127.0.0.1:5173 ...'
& .\.venv\Scripts\jarvis.exe gui
