@echo off
chcp 65001 >nul
cd /d "%~dp0"

echo ========================================================================
echo  CampusCred - Restaurando Dados Limpos para Demonstracao
echo ========================================================================
echo.

if not exist ".venv\Scripts\python.exe" (
    echo [ERRO] Ambiente virtual .venv nao encontrado.
    pause
    exit /b 1
)

.\.venv\Scripts\python.exe -m app.reset_demo
echo.
pause
