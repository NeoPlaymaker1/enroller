@echo off
echo Iniciando el instalador del enrollador en esta PC...
echo La copia del SDK puede tardar unos minutos.
echo.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0install.ps1"
if errorlevel 1 (
  echo.
  echo La instalacion NO termino correctamente. Revisa el error que aparece arriba.
) else (
  echo.
  echo Instalacion finalizada y agente local comprobado.
)
echo.
pause
