param(
    [string]$Branch = ""
)

Write-Host "`n=== conNotes: Consolidacao de Versao Estavel ===" -ForegroundColor Cyan

if ($Branch -eq "") {
    $Branch = (git branch --show-current).Trim()
    if ($Branch -eq "main") {
        Write-Host "Aviso: Voce ja esta na branch 'main'. Para consolidar uma feature, informe a branch (ex: .\merge-stable.ps1 feat/minha-feature)." -ForegroundColor Red
        exit 1
    }
}

Write-Host "1. Alternando para a branch 'main' e atualizando..." -ForegroundColor Yellow
git checkout main
git pull origin main

Write-Host "2. Mesclando '$Branch' para a 'main'..." -ForegroundColor Yellow
git merge $Branch --no-ff -m "merge($Branch): consolidacao de versao estavel testada visualmente no Windows"

Write-Host "3. Enviando versao estavel para o GitHub..." -ForegroundColor Yellow
git push origin main

Write-Host "Sucesso! A branch '$Branch' foi consolidada na 'main' com seguranca." -ForegroundColor Green
