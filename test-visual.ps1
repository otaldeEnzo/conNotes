param(
    [string]$Branch = ""
)

Write-Host "`n=== conNotes: Sincronizacao e Teste Visual ===" -ForegroundColor Cyan

# Buscar novidades do GitHub
Write-Host "1. Verificando atualizacoes no GitHub..." -ForegroundColor Yellow
git fetch origin

if ($Branch -ne "") {
    Write-Host "Alternando para a branch '$Branch'..." -ForegroundColor Yellow
    git checkout $Branch
}

$currentBranch = (git branch --show-current).Trim()
Write-Host "Branch ativa: $currentBranch" -ForegroundColor Green

Write-Host "2. Puxando alteracoes mais recentes (git pull)..." -ForegroundColor Yellow
git pull origin $currentBranch

Write-Host "3. Iniciando execucao visual no Windows (flutter run -d windows)..." -ForegroundColor Cyan
Set-Location -Path "app"
flutter run -d windows
Set-Location -Path ".."
