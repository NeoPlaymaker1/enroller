# Enrollador local compatible con v13

Agente para el Back Office de Club Esmeralda basado en la API local de la v13: `GET /health`, `POST /capture` y `POST /read-card`. Captura fotos y tarjetas mediante HCNetSDK en la PC donde se instala.

## Instalación por PC

1. Descarga el ZIP de la sección **Releases** y extráelo completo en la PC que tiene el enrollador Hikvision conectado a su red.
2. Ejecuta `Instalar.cmd`. El instalador pide autorización de administrador porque crea una tarea de Windows para toda la PC.
3. Si la v13 está instalada en esa PC, toma su configuración y su SDK. Si no, ejecuta `install.ps1 -SdkZip 'C:\ruta\ClubEsmeralda-HikEnroller-Automatico-LAN-v13.zip'` y proporciona la IP, puerto y credenciales del equipo.
4. Ejecuta `Comprobar.cmd` en la misma PC. El agente debe responder en `http://127.0.0.1:49176/health`.
5. Abre el Back Office en **esa misma PC** para capturar. El navegador elige este agente automáticamente; no muestra el selector de varios equipos de la v20.

La tarea arranca al iniciar Windows como `SYSTEM`, sin ventana ni sesión de usuario, y se reinicia tras un fallo. El agente solo escucha en `127.0.0.1`. El instalador quita la antigua regla de firewall del agente; otras PCs no pueden llamar a su API. Cada PC que deba capturar necesita su propio enrollador o acceso de red al dispositivo Hikvision y una instalación local del agente.

La contraseña del equipo se migra de la configuración v13 y queda cifrada con DPAPI para la máquina. La carpeta en `ProgramData\ClubEsmeralda\HikEnrollerAgent` se limita a `SYSTEM` y administradores. El paquete público no contiene el SDK propietario ni credenciales. Para quitarlo, ejecuta `Desinstalar.cmd`.

**No ejecutes este agente y la v20 simultáneamente en la misma PC:** ambos usan el puerto 49176. Sí pueden funcionar en PCs distintas durante la migración. La captura física y el reinicio tras encender Windows deben comprobarse en la PC de instalación.

## Compilación

Requiere Windows y .NET 10 SDK. Ejecuta `./package.ps1` para generar `dist/ClubEsmeralda-Enrollador-v13-Compatible-SIN-SDK-SIN-FIRMA.zip`. El ZIP contiene el instalador y los ejecutables, pero toma HCNetSDK de la v13 instalada o del ZIP original en cada PC.
