# Enrollador local compatible con v13

Agente para el Back Office de Club Esmeralda basado en la API local de la v13: `GET /health`, `POST /capture` y `POST /read-card`. Captura fotos y tarjetas mediante HCNetSDK en la PC donde se instala.

## Instalación por PC

1. Descarga el ZIP de la sección **Releases** y extráelo completo en la PC que tiene el enrollador Hikvision conectado a su red. Si descargaste el ZIP de **Code** (fuentes), también puedes ejecutar `installer\Instalar.cmd`: descargará y verificará el paquete completo de Releases.
2. Ejecuta `Instalar.cmd`. El instalador pide autorización de administrador porque crea una tarea de Windows para toda la PC.
3. El instalador ya incluye el SDK. Si la v13 está instalada en esa PC, conserva la IP, el puerto, el usuario y la contraseña protegida. Si se desinstaló, pide esos datos.
4. Ejecuta `Comprobar.cmd` en la misma PC. El agente debe responder en `http://127.0.0.1:49176/health`. Si la tarea no aparece con tu cuenta, prueba `Comprobar.cmd` como administrador; el estado de la API local se muestra primero. Si la instalación falla, la ventana de administrador permanecerá abierta para mostrar el error exacto.
5. Abre el Back Office en **esa misma PC** para capturar. El navegador elige este agente automáticamente; no muestra el selector de varios equipos de la v20.

La tarea arranca al iniciar sesión en Windows con el usuario que instaló el agente, sin ventana, y se reinicia tras un fallo. Este modo mantiene la compatibilidad con la v13 y requiere que ese usuario tenga la sesión iniciada para capturar desde el navegador. El agente solo escucha en `127.0.0.1`. El instalador quita la antigua regla de firewall del agente; otras PCs no pueden llamar a su API. Cada PC que deba capturar necesita su propio enrollador o acceso de red al dispositivo Hikvision y una instalación local del agente.

La contraseña del equipo se migra de la configuración v13 y queda cifrada con DPAPI para la máquina. La carpeta en `ProgramData\ClubEsmeralda\HikEnrollerAgent` se limita a `SYSTEM` y administradores. El instalador incluye el SDK Hikvision, pero no contiene credenciales. Para quitarlo, ejecuta `Desinstalar.cmd`.

**No ejecutes este agente y la v20 simultáneamente en la misma PC:** ambos usan el puerto 49176. Sí pueden funcionar en PCs distintas durante la migración. La captura física y el reinicio tras encender Windows deben comprobarse en la PC de instalación.

## Compilación

Requiere Windows, .NET 10 SDK y el ZIP original con HCNetSDK. Ejecuta `./package.ps1 -SdkZip 'C:\ruta\ClubEsmeralda-HikEnroller-Automatico-LAN-v13.zip'` para generar el ZIP completo en `dist/`. El SDK se incluye en el instalador publicado, no en los archivos fuente de Git.
