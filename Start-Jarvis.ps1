# Start OpenJarvis on this Windows PC: makes sure Ollama is running,
# then starts the local API + browser GUI (http://127.0.0.1:5173).
# With -Talk: hands-free voice conversation in this window instead of the GUI.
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

if ($Talk) {
    Write-Host 'Starting hands-free voice chat. Just talk; say "bye Jarvis" to stop.'
    & .\.venv\Scripts\jarvis.exe chat --hands-free --skip-runtime-panel
    exit $LASTEXITCODE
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
