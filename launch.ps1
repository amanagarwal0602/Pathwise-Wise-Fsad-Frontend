param()

Push-Location $PSScriptRoot

Write-Host "=============================================" -ForegroundColor Cyan
Write-Host "  PathWise - One-Command Launch" -ForegroundColor Cyan
Write-Host "=============================================" -ForegroundColor Cyan

# ─────────────────────────────────────────────
# STEP 1: Kill anything on port 9090
# ─────────────────────────────────────────────
Write-Host "`n[1/3] Clearing port 9090 ..." -ForegroundColor Yellow
try {
    $conns = Get-NetTCPConnection -LocalPort 9090 -State Listen -ErrorAction SilentlyContinue
    if ($conns) {
        $conns | Select-Object -ExpandProperty OwningProcess -Unique | ForEach-Object {
            Stop-Process -Id $_ -Force -ErrorAction SilentlyContinue
        }
        Write-Host "     Stopped existing process(es) on port 9090." -ForegroundColor DarkYellow
    }
} catch {}

# ─────────────────────────────────────────────
# STEP 2: Start BACKEND in a new CMD window
# ─────────────────────────────────────────────
Write-Host "`n[2/3] Starting Spring Boot backend in a new CMD window ..." -ForegroundColor Yellow

$javaHomeCandidate = "C:\Program Files\Eclipse Adoptium\jdk-21.0.10.7-hotspot"
if (Test-Path $javaHomeCandidate) {
    $javaExe = Join-Path $javaHomeCandidate "bin\java.exe"
} else {
    $javaExe = "java.exe"
}

$backendDir = Join-Path $PSScriptRoot "backend"
$jarPath    = Join-Path $backendDir "target\career-guidance-api-1.0.0.jar"

# Build JAR if missing
if (-not (Test-Path $jarPath)) {
    Write-Host "     JAR not found. Building with Maven ..." -ForegroundColor DarkYellow
    $mvnPath = Join-Path $backendDir "apache-maven-3.9.6\bin\mvn.cmd"
    if (Test-Path $mvnPath) {
        & $mvnPath -f (Join-Path $backendDir "pom.xml") clean package -DskipTests
    } else {
        Write-Host "     Maven not found! Please build the backend manually." -ForegroundColor Red
    }
}

if (Test-Path $jarPath) {
    # Launch backend in a NEW CMD window so it stays visible separately
    $cmdArgs = "/k title PathWise-Backend && `"$javaExe`" -jar `"$jarPath`""
    Start-Process -FilePath "cmd.exe" -ArgumentList $cmdArgs -WorkingDirectory $backendDir
    Write-Host "     Backend started in CMD window (port 9090)." -ForegroundColor Green
} else {
    Write-Host "     Backend JAR still not found. Skipping." -ForegroundColor Red
}

# ─────────────────────────────────────────────
# STEP 3: Start FRONTEND in background (this terminal)
# ─────────────────────────────────────────────
Write-Host "`n[3/3] Starting Vite frontend in background ..." -ForegroundColor Yellow

$npmPath = Join-Path $PSScriptRoot "node\node-v20.11.1-win-x64\npm.cmd"
if (-not (Test-Path $npmPath)) { $npmPath = "npm.cmd" }

try {
    Start-Process -FilePath $npmPath -ArgumentList "run","dev" -WorkingDirectory $PSScriptRoot -NoNewWindow
    Write-Host "     Frontend started at http://localhost:5173" -ForegroundColor Green
} catch {
    Write-Warning "Failed to start frontend: $($_.Exception.Message)"
}

# ─────────────────────────────────────────────
# STEP 4: Start CLOUDFLARE and auto-update .env.local
# ─────────────────────────────────────────────
Write-Host "`nStarting Cloudflare tunnel (this terminal will show tunnel output) ..." -ForegroundColor Cyan
Write-Host "Watching for tunnel URL to auto-update .env.local ..." -ForegroundColor DarkCyan

$cloudflaredPath = Join-Path $PSScriptRoot "cloudflared.exe"
if (-not (Test-Path $cloudflaredPath)) {
    $cloudflaredPath = "C:\Program Files (x86)\cloudflared\cloudflared.exe"
}

if (-not (Test-Path $cloudflaredPath)) {
    Write-Warning "cloudflared.exe not found. Tunnel not started."
    Pop-Location
    exit 0
}

$envFilePath = Join-Path $PSScriptRoot ".env.local"
$urlPattern  = 'https://[a-zA-Z0-9.-]+\.trycloudflare\.com'
$tunnelUrl   = $null

& $cloudflaredPath tunnel --url http://localhost:9090 2>&1 | ForEach-Object {
    $line = $_.ToString()
    Write-Host $line

    if (-not $tunnelUrl -and $line -match $urlPattern) {
        $tunnelUrl = $Matches[0]
        $apiUrl    = "$tunnelUrl/api"

        try {
            if (Test-Path $envFilePath) {
                [string[]]$content = Get-Content -Path $envFilePath
                $match = $content | Select-String -Pattern '^VITE_API_URL=' | Select-Object -First 1
                if ($match) {
                    $content[$match.LineNumber - 1] = "VITE_API_URL=$apiUrl"
                } else {
                    $content += "VITE_API_URL=$apiUrl"
                }
                $content | Set-Content -Path $envFilePath -Encoding UTF8
            } else {
                "VITE_API_URL=$apiUrl" | Set-Content -Path $envFilePath -Encoding UTF8
            }

            Write-Host ""
            Write-Host "==========================================" -ForegroundColor Green
            Write-Host "  .env.local updated!" -ForegroundColor Green
            Write-Host "  VITE_API_URL=$apiUrl" -ForegroundColor Green
            Write-Host "  Restart Vite if it was already running." -ForegroundColor Yellow
            Write-Host "==========================================" -ForegroundColor Green
        } catch {
            Write-Warning "Failed to update .env.local: $($_.Exception.Message)"
        }
    }
}

Pop-Location
