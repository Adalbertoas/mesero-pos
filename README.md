# Monaco Meseros

Aplicación Flutter para la mesera de la barra. Es un cliente del **POS Touch** de Barsistem: habla con las mismas rutas `/api/pos/*` que la pantalla web `/pos`.

Lo que hace:

- Entrada con **PIN** (el equipo se activa una vez con un administrador). También deja entrar con usuario y contraseña.
- Mesas del local con su estado: libre, ocupada, cuenta solicitada, pendiente de cobro, pagada.
- **Nueva mesa** y **cliente sin mesa** (una cuenta a nombre del cliente).
- Tomar la orden por categorías, con cantidad y **nota** por producto, y **enviar**.
- Agregar después a una orden abierta; cancelar algo ya enviado con el **PIN de un supervisor**.
- **Crear factura**, **solicitar cobro**, cambiar de mesa y anular la orden.
- **Bloquear** y bloqueo por inactividad (el tiempo lo fija Configuración en Barsistem). Lo que quedó sin enviar sigue ahí al volver con el PIN.

La app no cobra ni puede: no manda precios ni totales (los pone el servidor) y el usuario de mesera no tiene permiso para registrar ventas ni pagos. El cobro lo hace caja en **Cobros pendientes**.

## Ejecutar

```powershell
flutter pub get
flutter run
```

Por defecto usa producción (`https://barsistem.aquinosr12.workers.dev`). El servidor se cambia al compilar con `--dart-define=POS_API_URL=...`.

### Probar contra el Barsistem local

Con `npm run server` corriendo en la PC (puerto 3001) y la tablet conectada por USB:

```powershell
adb reverse tcp:3001 tcp:3001
flutter run --dart-define=POS_API_URL=http://127.0.0.1:3001
```

`adb reverse` hace que el `127.0.0.1:3001` de la tablet sea el de la PC; hay que repetirlo cada vez que se reconecta el cable. Sin cable, la tablet y la PC tienen que estar en la misma red y se usa la IP de la PC en vez de `127.0.0.1`.

La compilación de pruebas (debug) permite `http`; la de producción (release) sigue exigiendo `https`.

## Usuarios

En Barsistem → Usuarios: rol **Mesera**, con su local y su **PIN** (4 a 6 dígitos). Para autorizar cancelaciones hace falta el PIN de alguien con el permiso de autorizar (el cajero o el administrador).

## Cómo se conecta

| Acción | Llamada |
|---|---|
| Activar el equipo | `POST /api/auth/login` + `POST /api/pos/terminales` |
| Entrar / bloquear | `POST /api/auth/pin`, `POST /api/auth/logout` |
| Mesas, catálogo y configuración | `GET /api/pos/estado` |
| Ver una orden | `GET /api/pos/orden?mesa=` |
| Nueva mesa / cliente sin mesa | `POST /api/pos/mesas`, `POST /api/pos/clientes` |
| Enviar orden | `POST /api/pos/enviar` |
| Cancelar o anular (con supervisor) | `POST /api/pos/cancelar` |
| Factura / solicitar cobro / cambiar mesa | `POST /api/pos/factura`, `/solicitar-cobro`, `/mover` |
| Refresco | `GET /api/cambios` cada 5 segundos |
