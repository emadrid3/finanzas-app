# Finanzas Personales

Aplicación multiplataforma (**iOS · Android · Web**) en Flutter para llevar el presupuesto mensual:
salario e ingresos, gastos fijos, bolsas de gasto con consumos fechados, cierre de mes, reparto
por quincenas y trazabilidad de **dónde está cada peso** (efectivo, Nequi, Bancolombia, bolsillos…).

Arranca con el historial real importado desde una hoja de cálculo (52 meses, abril 2022 → enero 2027)
y, hacia adelante, permite **programar** el ingreso base y los gastos fijos para generar los meses
futuros.

![Flutter](https://img.shields.io/badge/Flutter-3.x-02569B?logo=flutter)
![Dart](https://img.shields.io/badge/Dart-3-0175C2?logo=dart)
![Riverpod](https://img.shields.io/badge/estado-Riverpod-5A45FF)
![Drift](https://img.shields.io/badge/persistencia-Drift%20%2F%20SQLite-003B57)

---

## Funcionalidades

| Módulo | Qué hace |
|---|---|
| **Inicio** | El mes en curso de un vistazo: una barra con lo pagado, lo que falta por pagar y lo libre; las bolsas como recipientes de color que se vacían al gastar; y el pago más urgente, que se marca ahí mismo. **Ver todo el mes** abre ingresos, gastos fijos, quincenas y notas. |
| **Registrar gasto** | Tocando una bolsa o con el botón **+** del menú: teclado grande, montos rápidos, fecha, cuenta y nota. El nivel de la bolsa baja mientras escribes. |
| **Pagos** | Los pagos del mes ordenados por fecha: pendientes, sin fecha y ya pagados. |
| **Presupuesto mensual** | Ingresos, gastos fijos (con check de pagado y cuotas `11/24`), otros gastos/suscripciones y ahorros — los mismos bloques del Excel original. Cualquier rubro puede calcularse como **% de los ingresos**: el **Diezmo es siempre el 10 %** y se recalcula al cambiar los ingresos (los meses cerrados conservan el valor histórico). |
| **Pendiente por pagar** | Total de lo que falta pagar en el mes, **bolsas incluidas**: baja al marcar un rubro como pagado, con cada **abono** y con cada consumo registrado en una bolsa (barra de avance y conteo "n de m completos"). |
| **Compras en cuotas** | Un gasto "Cuota 1/4" pasa solo a los meses siguientes (2/4, 3/4, 4/4) y desaparece al terminar; la fila dice hasta cuándo va ("termina en Marzo 2027"). Los meses ya planeados se ponen al día al guardar el gasto y al abrirlos. **Pagar todo lo que falta** lo deja pagado y terminado en el mes actual ("Pagada por completo, iba en la cuota 1/4") y lo quita de los meses siguientes; se puede deshacer. |
| **Abonos** | Pagos parciales a un gasto (ej. $100.000 de los $350.000 de la tarjeta), con fecha y cuenta. La fila muestra "Van $X de $Y" con una barra de avance; el gasto queda pagado solo al completar el valor y vuelve a pendiente si se borra un abono. El valor de la fila es **lo que falta**. Con **No sale de mi ingreso** (lo puso otra persona o salió de otra plata) el abono baja la deuda sin descontar del Disponible. Distinto de las **cuotas** (`3 de 12`), que son números de cuota, no pesos, y avanzan solas cada mes. |
| **Bolsas de gasto** | Tope mensual por categoría (ej. Gasolina $300.000) y consumos parciales con fecha; muestra saldo, % consumido e historial con saldo corrido. **Ajustar tope** permite subirlo/bajarlo o agregar un monto, mostrando antes el efecto en el disponible del mes. |
| **Cierre de mes** | Archiva el mes en el historial y abre el siguiente con un borrador editable: clona los fijos, avanza las cuotas, descarta las terminadas, reinicia los consumos de las bolsas. También avisa cuando el mes calendario ya terminó. |
| **Quincenas** | Reparte el disponible entre Quincena 1 y 2 (o 50/50 con un toque), cada parte asociada a una cuenta. |
| **Fechas de pago** | Cada gasto puede tener un día de pago (se repite cada mes y pasa al mes siguiente) o "Sin fecha límite". La tarjeta **Próximos pagos** cuenta los días desde hoy (reloj del dispositivo) y marca en rojo lo que vence en menos de 3 días o ya venció. |
| **Notificaciones** | (Web) Avisa en el computador o en el iPhone los pagos pendientes que vencen en menos de 3 días o ya vencieron, con lo que falta por pagar ("Tc vence mañana · Faltan $250.000"). Una vez por pago y por día; se revisa al abrir la app, al volver a ella y al cambiar el día. Se activa en **Cuentas → Notificaciones de pagos**, que también tiene "Enviar notificación de prueba". En iPhone solo funciona con la app abierta desde el ícono de la pantalla de inicio (iOS 16.4+). **Con la app cerrada**: cada mañana (7:00 a. m. Colombia) GitHub Actions revisa el `datos.json` guardado en el repositorio privado y envía los avisos por Web Push a los dispositivos activados (ver *Avisos con la app cerrada*). |
| **Meses** | Tabla con una línea por mes: estado (en curso / planeado / cerrado), ingresos, comprometido, disponible y por pagar. Permite cerrar, reabrir, abrir un mes planeado o devolver el mes en curso a planeado, sin borrar nada. Si ya hay un mes en curso, pregunta si cerrarlo o devolverlo a planeado. |
| **Guardar en GitHub** | Conecta un repositorio **privado** con un token de acceso y cada cambio se guarda **solo**, unos segundos después, como un commit de `datos.json`. Lo que cambies en un dispositivo aparece en los demás al abrir la app, al volver a ella o en máximo 5 minutos. Si dos dispositivos cambian a la vez se mezclan los cambios de ambos; sin internet, se guarda cuando vuelva. El historial de commits sirve para volver a cualquier versión. |
| **Varias pestañas (Web)** | Todas las pestañas comparten la misma base. Si una pestaña tiene una versión anterior abierta, la nueva lo detecta y muestra un aviso para cerrarla y recargar (en vez de fallar al guardar); si la base quedó a medio actualizar, una pantalla explica qué hacer. |
| **Avance al guardar/traer** | El guardado automático es silencioso: se ve en la nube de arriba y en el pie de página. Solo se abre una ventana, con el avance y sus registros, si tú pides traer o sobrescribir datos, o si hay que decidir algo. |
| **Pie de página de versión** | En el computador, siempre visible abajo: si todo está guardado, si hay cambios por guardar o si algo falló (se toca para ver el detalle), y la **Versión 1.N** de tus datos (N = número de guardados). En el celular aparece solo si algo necesita atención; lo demás lo muestra la nube de Inicio, y la versión está en Cuentas. |
| **Copia de seguridad** | Exporta todos los datos a un archivo `.json` y lo restaura en el mismo u otro dispositivo (computador → celular). Muestra la fecha de la última copia y avisa si pasó más de un mes. La restauración es atómica: un archivo dañado no cambia nada. |
| **Cuentas y bolsillos** | Cuentas y bolsillos anidados (`Bancolombia › Gasolina`). Vista **¿Dónde está el dinero?**: saldo de bolsas, pagos pendientes y dinero libre por cuenta. |
| **Planificación** | (Dentro de **Meses**) Reglas recurrentes: "Sueldo base $3.000.000 por 3 meses", "Crédito de estudio indefinido", "Computador cuota 12 de 24" (termina sola). Genera meses planeados y permite crear reglas desde el último mes o desde la plantilla *Gastos Minimo Mes*. |
| **Historial** | Filtro **Mes actual** (comparado con el mes anterior y con su composición) o 6/12/24 meses/todo: gráficas de ingresos vs. comprometido y de restante por mes, promedios y tabla de todos los meses. |
| **UI** | Material 3 con tipografía Bricolage Grotesque, responsiva (menú de íconos abajo en móvil, riel lateral en escritorio/web), modo claro/oscuro/sistema persistido. |

## Arquitectura

*Feature-first* con capas de **Clean Architecture** dentro de cada funcionalidad:

```
presentation  →  application (casos de uso)  →  domain (entidades, reglas, interfaces)
                                                   ↑
                                   data (Drift)  ──┘  implementa los repositorios
```

- **domain**: Dart puro, sin Flutter ni base de datos — `PeriodSummary` (fórmulas del mes),
  `MonthPlanner` (reglas, cierre de mes, cuotas), `MoneyLocator` (¿dónde está el dinero?).
  Es la parte con más pruebas unitarias.
- **application**: `PeriodService` orquesta los casos de uso (iniciar/cerrar mes, planear N meses,
  crear reglas desde un mes).
- **data**: repositorios Drift; las lecturas son *streams* reactivos que se re-emiten cuando cambia
  cualquier tabla involucrada, así la UI se recalcula sola.
- **presentation**: Riverpod (`StreamProvider`, `Notifier`) + go_router (`StatefulShellRoute`).

### Estructura

```
finanzas_app/
├── assets/seed/historico.json        # historial del Excel (opcional, NO se sube: datos personales)
├── lib/
│   ├── main.dart                     # abre la BD, siembra el historial, arranca la app
│   ├── app.dart                      # MaterialApp.router, temas, localización es-CO
│   ├── core/
│   │   ├── database/                 # tablas Drift, conexión nativa/web, helper reactivo
│   │   ├── di/providers.dart         # inyección de dependencias (Riverpod)
│   │   ├── router/                   # rutas (go_router)
│   │   ├── seed/seed_loader.dart     # carga del historial en el primer arranque
│   │   ├── theme/                    # Material 3 + colores de datos claro/oscuro
│   │   ├── utils/                    # YearMonth, formato COP
│   │   └── widgets/                  # shell responsivo y componentes comunes
│   └── features/
│       ├── budget/                   # periodos, ingresos, rubros, quincenas
│       │   ├── domain/   data/   presentation/
│       ├── movements/                # bolsas de gasto y consumos con fecha
│       ├── period_close/             # cierre de mes / inicio del siguiente
│       ├── planning/                 # reglas recurrentes y meses planeados
│       │   ├── domain/   application/   data/   presentation/
│       ├── accounts/                 # cuentas, bolsillos, ¿dónde está el dinero?
│       ├── dashboard/                # resumen del mes en curso
│       └── history/                  # gráficas e historial
├── test/
│   ├── domain/                       # fórmulas, cuotas, reglas, cierre de mes
│   └── data/                         # integración con SQLite en memoria + historial real
├── tool/
│   ├── import_excel.py               # Excel → assets/seed/historico.json (valida totales)
│   ├── iconos.py                     # genera los íconos de Web, iOS y Android
│   └── vercel_install.sh
├── web/                              # incluye sqlite3.wasm y drift_worker.js
├── .github/workflows/                # CI (analyze + test) y deploy a GitHub Pages
└── vercel.json
```

## Modelo de datos

```
accounts          id, name, type(cash|bank|wallet|pocket), parent_id → accounts, color, archived
periods           id, year, month, status(planned|open|closed|template), title, sheet_name, notes, closed_at
incomes           id, period_id, name, amount, account_id, counts_in_total, rule_id
budget_items      id, period_id, name, kind(fixed|envelope|subscription|savings), planned_amount,
                  account_id, is_paid, installment_current, installment_total, counts_in_total, sort_order, rule_id
movements         id, item_id → budget_items, date, amount, account_id, note, outside_income
fortnight_splits  id, period_id, fortnight(1|2), amount, account_id, note
recurring_rules   id, target, name, amount, start_year, start_month, duration_months,
                  installment_start, installment_total, account_id, active
settings          key, value
```

Montos en **pesos enteros (COP)**. Fórmula del mes, idéntica a la del Excel:

```
Comprometido = Gastos fijos + Bolsas (tope) + Otros gastos + Ahorros − Abonos que no salen del ingreso
Disponible   = Ingresos − Comprometido
Saldo bolsa  = Tope − Σ consumos
```

## Importación del Excel

`tool/import_excel.py` (sólo librería estándar de Python) lee cada pestaña **por etiquetas**
(los bloques cambian de fila entre meses), separa cuotas del nombre (`Cuota Computador 11/24`),
toma las marcas ✔️/x como pagado, conserva las anotaciones sueltas (deudas, "Nequi", pendientes)
como notas del mes y **valida cada total contra el resumen de la hoja**; si algo no cuadra, falla.
Si una fórmula `SUM` del Excel dejaba un rubro por fuera, se importa marcado como *no sumado*
para que el restante histórico sea exactamente el mismo.

```bash
python3 tool/import_excel.py ../Finanzas.xlsx assets/seed/historico.json
```

`historico.json` contiene datos personales: está en `.gitignore`, así que **no se sube al
repositorio ni a la versión publicada**. Sin él la app arranca vacía. Las pruebas que dependen del
Excel real viven en `test/private/` (también ignorado); las pruebas públicas usan datos de ejemplo
(`test/fixtures/sample_seed.json`).

## Puesta en marcha

Requisitos: Flutter 3.x estable (Dart 3), y Xcode / Android Studio para móvil.

```bash
flutter pub get
dart run build_runner build    # sólo si cambias las tablas
flutter run -d chrome        # Web
flutter run -d ios           # iOS (simulador)
flutter run -d android       # Android
flutter test                 # pruebas
```

Si existe `assets/seed/historico.json`, el historial se carga en el primer arranque. Los datos quedan en SQLite local (en Web, SQLite WASM
sobre OPFS/IndexedDB del navegador).

### ¿Dónde quedan los datos?

| Cómo la usas | Dónde se guarda | ¿Persiste? |
|---|---|---|
| App instalada en el celular (`flutter run --release` / build) | SQLite en el almacenamiento privado de la app | Sí, hasta desinstalarla |
| Web publicada (GitHub Pages / Vercel) en tu navegador habitual | Almacenamiento del sitio en ese navegador | Sí, mientras no borres los datos del sitio |
| `flutter run -d chrome` (desarrollo) | Perfil temporal de Chrome en un puerto aleatorio | **No es confiable**: usa `--web-port=5000` fijo para conservarlos entre corridas |

Los datos son locales a cada dispositivo/navegador. Para tenerlos en todos lados:

- **Cuentas → Guardar en GitHub** (recomendado): se guarda y se sincroniza solo, en un repositorio privado.
- **Cuentas → Copia de seguridad**: exportar / importar un archivo `.json`.

### Guardar en GitHub

1. Crea un repositorio **privado** (ej. `finanzas-datos`). La app rechaza repositorios públicos.
2. Crea un *fine-grained token* en <https://github.com/settings/personal-access-tokens/new>:
   *Repository access → Only select repositories →* `finanzas-datos`;
   *Permissions → Contents: Read and write*. Ponle fecha de expiración.
3. En la app: **Cuentas → Conectar repositorio** → `usuario/finanzas-datos` + el token.
4. Listo: desde ahí se guarda solo. En otro dispositivo, conecta el mismo repositorio y elige
   **Traer de GitHub** la primera vez. Tocar la nube de Inicio sincroniza de inmediato.

#### Cómo funciona

| Archivo (`lib/core/sync/`) | Responsabilidad |
|---|---|
| `auto_sync.dart` | **Cuándo**: 4 s después del último cambio, al abrir, volver o salir de la app, cada 5 min, y cada 30 s si falta internet. |
| `github_sync_service.dart` | **Cómo**: compara versiones por su `sha`, guarda, trae o mezcla. Solo descarga los datos si otro dispositivo los cambió. |
| `merge.dart` | **Mezcla de tres vías** contra la última versión en común, que se pide al historial de GitHub. |

Reglas de la mezcla: lo que cambió un solo lado se conserva, campo por campo; si ambos cambiaron
el mismo campo, gana el dispositivo que está guardando; si uno borró algo que el otro modificó, se
conserva. Los ids son autoincrementales, así que las filas nuevas que coinciden en id se renumeran
junto con lo que apunta a ellas.

El token se guarda solo en ese dispositivo (nunca en el código, en `datos.json` ni en las copias de
seguridad). Las llamadas van directo del navegador a `api.github.com`; no hay servidor intermedio.

### Avisos con la app cerrada

Funcionan sin servidor propio, con GitHub Actions en el repositorio **privado** de datos:

1. En la app: **Cuentas → Notificaciones de pagos → Activar notificaciones** y luego **Avisos con la app cerrada**. El dispositivo se suscribe (Web Push) y queda registrado en `suscripciones.json` del repo de datos; llega un aviso de confirmación.
2. En el repo de datos, `.github/workflows/avisos.yml` (copia de `tool/avisos/avisos.yml`) corre todos los días a las 7:00 a. m., ejecuta `avisos/avisos.py` (copia de `tool/avisos/avisos.py`) sobre `datos.json` y envía los avisos. Quita solo los dispositivos que ya no los reciben.
3. La clave privada VAPID vive solo como secreto `VAPID_PRIVATE_KEY` de ese repo; la pública está en `lib/core/notifications/push_config.dart`.
4. Prueba manual: en GitHub, *Actions → Avisos de pagos → Run workflow* (con "prueba" marcado envía una notificación de ejemplo a todos los dispositivos).

Los avisos usan lo **último guardado en GitHub**: con el guardado automático basta con que la app haya tenido internet después de marcar el pago. En iPhone requiere iOS 16.4+ y la app abierta desde el ícono de la pantalla de inicio.

## Ramas y pull requests

`main` (producción, se despliega) y `develop` (integración) están protegidas: todo cambio entra
por PR con la CI en verde. Ver [CONTRIBUTING.md](CONTRIBUTING.md).

## Despliegue Web

### GitHub Pages
1. Sube el repositorio a GitHub.
2. *Settings → Pages → Build and deployment → Source: **GitHub Actions***.
3. Cada push a `main` ejecuta `.github/workflows/deploy-pages.yml` y publica en
   `https://<usuario>.github.io/<repositorio>/`.

### Vercel
1. Importa el repositorio en Vercel (Framework preset: **Other**).
2. `vercel.json` ya define instalación de Flutter, build y carpeta de salida (`build/web`).

La app usa URLs con hash (`/#/historial`), así que no necesita reglas de reescritura en ninguno de
los dos servicios.

## Stack

Flutter · Dart 3 · Riverpod · go_router · Drift (SQLite nativo y WASM) · fl_chart · intl (es-CO)
