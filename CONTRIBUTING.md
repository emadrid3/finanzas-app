# Flujo de trabajo

| Rama | Para qué | Cómo entra un cambio |
|---|---|---|
| `main` | Producción. Cada cambio aquí se despliega en GitHub Pages. | Solo por PR desde `develop` (una "versión"). |
| `develop` | Integración: lo terminado que aún no está publicado. Es la rama por defecto. | Solo por PR desde una rama `feature/…` o `fix/…`. |
| `feature/…`, `fix/…` | Un cambio concreto (ej. `feature/abonos`, `fix/fecha-de-pago`). | Commits normales; se borra sola al fusionar. |

Ambas ramas permanentes están protegidas (reglas del repositorio): no se puede subir directo,
no se pueden borrar ni reescribir, y para fusionar un PR la CI (`test`: build_runner,
`flutter analyze` y `flutter test`) tiene que pasar y las conversaciones deben estar resueltas.

## Paso a paso

```bash
git switch develop && git pull
git switch -c feature/mi-cambio
# … cambios, commits …
git push -u origin feature/mi-cambio
gh pr create --base develop --fill        # usa la plantilla de PR
```

Cuando la CI pase, fusiona con **Squash and merge** (un commit por cambio en `develop`).

Para publicar: abre un PR `develop → main` (ej. "Versión 2026-12-06") y fusiónalo con
**Create a merge commit**; el despliegue a GitHub Pages arranca solo.

## Privacidad

El repositorio es público. Nunca subas `assets/seed/historico.json`, `*.xlsx`, `test/private/`,
respaldos `finanzas-respaldo-*.json`, tokens ni claves. Los datos reales viven en el repositorio
privado `finanzas-datos`.
