# Enfoque

App de iOS 16 o posterior, en SwiftUI. El mismo código genera dos versiones:

| IPA | Incluye | Firma |
|---|---|---|
| `Enfoque.ipa` | Temporizador, registro de uso, metas, rachas y gráficas | Cualquier certificado válido, incluido un Apple ID gratuito |
| `EnfoqueScreenTime.ipa` | Lo anterior más bloqueo de apps y webs | El perfil debe incluir `com.apple.developer.family-controls` |

## Obtener los IPA

1. Sube el contenido de esta carpeta a la raíz de un repositorio de GitHub, incluida la carpeta oculta `.github`.
2. Abre **Actions > Compilar IPA** y espera a que termine.
3. Descarga `ipas` en la sección **Artifacts** de esa ejecución.
4. Firma el IPA con tu herramienta y tu certificado.

No subas tu `.p12` ni tu `.mobileprovision` al repositorio.

## En una Mac

    brew install xcodegen
    xcodegen generate
    open Enfoque.xcodeproj

## Limitaciones

- El registro de uso es manual en las dos versiones.
- El bloqueo de una sesión se quita al abrir la app después de que termine. Hacerlo en segundo plano requiere una extensión Device Activity con su propio perfil.
