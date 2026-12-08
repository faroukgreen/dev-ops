$ErrorActionPreference = "Stop"
$src = Join-Path $PSScriptRoot "src"

$missing = "java","go","gcc","node" | Where-Object { -not (Get-Command $_ -ErrorAction SilentlyContinue) }
if ($missing) { Write-Host "Outils manquants : $($missing -join ', ')" -ForegroundColor Red; exit 1 }

function Start-Svc($name, $dir, $command) {
    $full = "`$Host.UI.RawUI.WindowTitle = '$name'; $command"
    Start-Process powershell -WorkingDirectory (Join-Path $src $dir) -ArgumentList "-NoExit", "-ExecutionPolicy", "Bypass", "-Command", $full
}

Start-Svc "catalog :8081" "catalog" "`$env:PORT='8081'; `$env:CGO_ENABLED='1'; go run ."
Start-Svc "carts :8082" "cart" "`$env:SERVER_PORT='8082'; .\mvnw.cmd spring-boot:run"
Start-Svc "orders :8083" "orders" "`$env:SERVER_PORT='8083'; .\mvnw.cmd spring-boot:run"
Start-Svc "checkout :8085" "checkout" "`$env:PORT='8085'; `$env:RETAIL_CHECKOUT_ENDPOINTS_ORDERS='http://localhost:8083'; node .yarn/releases/yarn-4.11.0.cjs install; node .yarn/releases/yarn-4.11.0.cjs build; node dist/main.js"
Start-Svc "ui :8080" "ui" "`$env:SERVER_PORT='8090'; `$env:RETAIL_UI_ENDPOINTS_CATALOG='http://localhost:8081'; `$env:RETAIL_UI_ENDPOINTS_CARTS='http://localhost:8082'; `$env:RETAIL_UI_ENDPOINTS_ORDERS='http://localhost:8083'; `$env:RETAIL_UI_ENDPOINTS_CHECKOUT='http://localhost:8085'; .\mvnw.cmd spring-boot:run"

Write-Host "5 fenetres ouvertes. Attendez puis ouvrez http://localhost:8090"
