# Start OpenJarvis on this Windows PC: makes sure Ollama is running,
# then starts the local API + browser GUI (http://127.0.0.1:5173).
# With -Talk: opens the GUI in hands-free Talk mode (?talk=1).
# Terminal-only voice chat: .venv\Scripts\jarvis.exe chat --hands-free
# Close this window to stop Jarvis.
param([switch]$Talk)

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
    uv sync --python 3.12 --extra desktop --extra voice
}
# Kokoro's English voices need spaCy's small English model (no pip in uv venvs)
$ErrorActionPreference = 'Continue'
& .\.venv\Scripts\python.exe -c "import en_core_web_sm" 2>$null
$hasEnModel = ($LASTEXITCODE -eq 0)
$ErrorActionPreference = 'Stop'
if (-not $hasEnModel) {
    Write-Host 'Installing English speech model (first run)...'
    uv pip install --python .venv 'en_core_web_sm @ https://github.com/explosion/spacy-models/releases/download/en_core_web_sm-3.8.0/en_core_web_sm-3.8.0-py3-none-any.whl'
}
# Kokoro (spoken replies) uses espeak-ng for unknown words
if (-not (Get-Command espeak-ng -ErrorAction SilentlyContinue) -and
    (Test-Path 'C:\Program Files\eSpeak NG')) {
    $env:Path += ';C:\Program Files\eSpeak NG'
}

# 3. Frontend deps (needs npm >= 11.19, so use a pinned npm via npx)
if (-not (Test-Path 'frontend\node_modules\.bin\vite.cmd')) {
    Write-Host 'Installing frontend dependencies (first run)...'
    Push-Location frontend
    npx -y npm@11 install --no-audit --no-fund
    Pop-Location
}

# 4. API server + GUI, opens the default browser
if ($Talk) {
    # Open the GUI straight into hands-free Talk mode once it is up.
    Write-Host 'Starting OpenJarvis Talk mode ...'
    Start-Job -ScriptBlock {
        for ($i = 0; $i -lt 180; $i++) {
            try {
                Invoke-WebRequest -UseBasicParsing http://127.0.0.1:5173 -TimeoutSec 2 | Out-Null
                Invoke-WebRequest -UseBasicParsing http://127.0.0.1:8000/health -TimeoutSec 2 | Out-Null
                Start-Process 'http://127.0.0.1:5173/?talk=1'
                return
            } catch { Start-Sleep -Seconds 2 }
        }
    } | Out-Null
    & .\.venv\Scripts\jarvis.exe gui --no-browser
} else {
    Write-Host 'Starting OpenJarvis GUI at http://127.0.0.1:5173 ...'
    & .\.venv\Scripts\jarvis.exe gui
}
