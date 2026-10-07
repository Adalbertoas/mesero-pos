@echo off
rem Mantiene a la tablet hablando con el Barsistem LOCAL de esta PC sin cable.
rem
rem La app de pruebas llama a http://127.0.0.1:3001. Este script hace que ese
rem puerto de la tablet llegue al de la PC, por WiFi (depuracion inalambrica de
rem Android). La conexion la abre la PC hacia la tablet, asi que no hace falta
rem tocar el firewall ni el router.
rem
rem Hay que dejar esta ventana abierta mientras se prueba: si la tablet se
rem duerme o cambia de red, vuelve a conectar sola.
rem
rem   tablet-sin-cable.bat              usa la IP de siempre
rem   tablet-sin-cable.bat 192.168.10.150   si la tablet cambio de IP
rem
rem Si la tablet se REINICIA, hay que conectarla por cable una vez y correr:
rem   adb tcpip 5555

setlocal
set "ADB=%LOCALAPPDATA%\Android\Sdk\platform-tools\adb.exe"
set "IP=%~1"
if "%IP%"=="" set "IP=192.168.10.148"
set "ESTADO="

title Tablet sin cable - %IP%
echo Conectando la tablet %IP% con el Barsistem local (puerto 3001)...
echo Deja esta ventana abierta. Para terminar: Ctrl+C o cierrala.
echo.

:bucle
"%ADB%" connect %IP%:5555 >nul 2>&1
"%ADB%" -s %IP%:5555 reverse tcp:3001 tcp:3001 >nul 2>&1
if errorlevel 1 (
    if not "%ESTADO%"=="mal" echo %time:~0,8%  SIN CONEXION con la tablet. Reintentando...
    set "ESTADO=mal"
    rem Una conexion que se quedo colgada no se recupera sola: se suelta.
    "%ADB%" disconnect %IP%:5555 >nul 2>&1
) else (
    if not "%ESTADO%"=="bien" echo %time:~0,8%  Tablet conectada. La app ya puede usarse.
    set "ESTADO=bien"
)
timeout /t 4 /nobreak >nul
goto bucle
