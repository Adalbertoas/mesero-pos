# Monaco Meseros

Aplicación Flutter móvil para el personal de sala. Trabaja contra la API de Barsistem, la misma que usa la pantalla web.

Lo que hace:

- Inicio de sesión con el usuario y la contraseña de Barsistem.
- Plano de mesas del local, con el total de cada mesa abierta.
- Catálogo del inventario por categorías y búsqueda, con el precio del local.
- Añadir consumo a la cuenta de una mesa (o de un puesto, si la mesa tiene varios).
- Bloqueo por inactividad.

La app no cobra: no registra ventas, no descuenta inventario, no mueve caja ni asigna NCF. Todo eso lo sigue haciendo caja desde la pantalla web al cobrar la mesa.

## Ejecutar

```powershell
flutter pub get
flutter run
```

Opciones al compilar:

- `--dart-define=POS_API_URL=https://otro-servidor` cambia el servidor. Por defecto usa `https://barsistem.aquinosr12.workers.dev`.
- `--dart-define=POS_IDLE_SECONDS=90` cambia el bloqueo por inactividad (60 segundos por defecto).

## Usuario de la app

Crea en la pantalla de Usuarios un usuario para cada mesera, atado a su local y con el permiso `ventas.operar`. La app rechaza usuarios sin local (administradores), porque el servidor decide el local por el usuario.

Al bloquearse o salir, la app cierra la sesión en el servidor. No guarda la contraseña ni el token; solo recuerda el último nombre de usuario.

## Cómo se conecta

| Acción | Llamada |
|---|---|
| Entrar / salir | `POST /api/auth/login`, `POST /api/auth/logout` |
| Tasa de ITBIS | `GET /api/config` (`itbisPct`) |
| Catálogo | `GET /api/inventario` |
| Plano de mesas | `GET /api/mesas` |
| Añadir consumo | `GET /api/mesas` y luego `PATCH /api/mesas` con solo la mesa cambiada |
| Refresco | `GET /api/cambios` cada 15 segundos |

Al enviar, la app vuelve a leer la mesa, le suma las líneas nuevas y la guarda. Como la API guarda la mesa entera, si caja edita la misma mesa en esos mismos segundos, el último que guarda pisa al otro. Para eliminar ese riesgo hace falta una ruta en el servidor que añada consumo a una mesa en una sola operación.

## Lo que la API todavía no permite

- Entrar con PIN.
- Enviar comandas a cocina o barra, y notas por producto.
- Avisar a caja que una mesa pidió la cuenta.
