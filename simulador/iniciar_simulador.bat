@echo off
rem Simulador MoncoDairy en modo demo: una lectura cada 10 s, cambia de escenario cada 2 minutos.
rem Escribe un escenario (normal, calor, frio, cama_mojada, aire, ruido, noche, demo) y Enter para cambiarlo.
chcp 65001 >nul
cd /d "%~dp0"
python simulador_nodos.py --escenario demo --intervalo 10 --minutos-escenario 2 %*
pause
