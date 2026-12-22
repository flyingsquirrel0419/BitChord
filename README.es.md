<div align="center">
  <a href="README.ko.md">한국어</a> · <a href="README.md">English</a> · <strong>Español</strong> · <a href="README.zh-CN.md">简体中文</a> · <a href="README.ja.md">日本語</a>
</div>

<div align="center">

<img src="artwork/readme/icon.png" width="88" alt="">

# BitChord

**Cliente de código abierto para YouTube Music en iPhone y iPad**

Busca, explora y reproduce música de YouTube Music. Escucha también tus descargas, archivos locales y bibliotecas WebDAV.

[![iOS y iPadOS 18 o posterior](https://img.shields.io/badge/iOS_%26_iPadOS-18%2B-30363D?style=flat-square&logo=apple)](#instalación)
[![GPL v3](https://img.shields.io/badge/License-GPLv3-30363D?style=flat-square)](LICENSE)

<a href="https://github.com/flyingsquirrel0419/BitChord/releases/latest"><img src="artwork/readme/download-ios.svg" width="195" alt="Descargar BitChord para iPhone y iPad"></a>

[**Funciones**](#funciones) · [Instalación](#instalación) · [Compilar desde el código fuente](#compilar-desde-el-código-fuente) · [Documentación](docs/README.md)

<a href="artwork/readme/iphone-listen-now.jpg"><img src="artwork/readme/iphone-listen-now.jpg" width="31%" alt="Inicio en iPhone con temas recientes y minirreproductor"></a>&nbsp;&nbsp;<a href="artwork/readme/iphone-explore.jpg"><img src="artwork/readme/iphone-explore.jpg" width="31%" alt="Explorar en iPhone con tarjetas de estados de ánimo y géneros"></a>

<sub>Inicio y Explorar en iPhone</sub>

</div>

<a id="features"></a>
<a id="modos-de-reproducción"></a>

## Funciones

### Música y biblioteca

- Búsqueda, exploración y reproducción de **YouTube Music**, con inicio de sesión opcional.
- **Descargas sin conexión**, archivos locales y bibliotecas WebDAV.
- **Letras sincronizadas** cuando el proveedor incluye marcas de tiempo.

### Reproducción e integraciones

- Reproducción sin pausas, Crossfade y **AutoMix** opcional. Consulta los [modos de reproducción](docs/PLAYBACK.md).
- **Audio Pipeline** muestra el formato de origen y la salida. El audio sin pérdida depende de la fuente.
- Controles del sistema y registro de escuchas en Last.fm o ListenBrainz.

<a id="download"></a>


## Instalación

1. En la [última versión](https://github.com/flyingsquirrel0419/BitChord/releases/latest), abre **Assets** y descarga el archivo que termina en `-ios-unsigned.ipa`. Necesitas iOS o iPadOS 18 o posterior.
2. Firma e instala el archivo IPA con [AltStore](https://altstore.io), [SideStore](https://sidestore.io) o [Sideloadly](https://sideloadly.io). Si el dispositivo lo solicita, marca el perfil del desarrollador como de confianza.
3. Abre BitChord, busca una canción y reprodúcela. Iniciar sesión con Google es opcional.

<details>
<summary>Actualizaciones, firma y iCloud</summary>

Para conservar tus datos, instala la nueva IPA sobre la aplicación existente con la misma identidad de firma. Algunos métodos exigen renovar la firma periódicamente. Si tu equipo de desarrollo no tiene permisos para iCloud, los ajustes compatibles se guardan en el dispositivo.

</details>

## Compilar desde el código fuente

En un Mac con Apple Silicon, instala Xcode 27 con sus herramientas de línea de comandos, XcodeGen, JDK 21, Rust mediante rustup y CMake. Consulta el [flujo de publicación para iOS](.github/workflows/release.yml).

```sh
git clone https://github.com/flyingsquirrel0419/BitChord.git
cd BitChord
rustup target add aarch64-apple-darwin aarch64-apple-ios aarch64-apple-ios-sim
./scripts/build-native-core.sh
./scripts/build-shared-framework.sh
(cd AppleApp && xcodegen generate --spec project.yml)
open AppleApp/BitChord.xcodeproj
```

En Xcode, selecciona el esquema **BitChord** y un iPhone, un iPad o un simulador de Apple Silicon. Para un dispositivo físico, configura el equipo de desarrollo y el App Group tanto en la app como en el widget desde **Signing & Capabilities**.

El framework compartido se compila en modo Debug de forma predeterminada. Para Release, ejecuta `CONFIG=release ./scripts/build-shared-framework.sh`. Si modificas `shared/` o `native-core/`, vuelve a compilar el framework correspondiente. Consulta la [guía de publicación](APPLE_RELEASES.md).

## Cómo contribuir

[Informar de un error o proponer una función](https://github.com/flyingsquirrel0419/BitChord/issues/new/choose) · [Abrir una solicitud de cambios](https://github.com/flyingsquirrel0419/BitChord/compare) · [Guía de contribución](CONTRIBUTING.md) · [Código de conducta](CODE_OF_CONDUCT.md)

Si falla la reproducción, indica cómo reproducir el problema, el modelo del dispositivo, la versión del sistema, la versión y el número de compilación de BitChord y la salida de audio. Revisa el informe de **Diagnostic Reports** en Ajustes antes de compartirlo.

## Créditos

Este proyecto se basa en la [adaptación de Martin BAGUMA para Apple](https://github.com/bagumamartin/BitChord) de [BitChord de Kushagra Singh y sus colaboradores](https://github.com/kushagrasinghx/BitChord). Consulta los [créditos y avisos de autoría](README.md#credits) y el [origen de las capturas](artwork/Sources.md).

## Licencia y aviso legal

BitChord es un cliente independiente y no oficial, sin afiliación ni respaldo de YouTube o Google.

Se distribuye bajo la [GNU GPL v3.0](LICENSE). Algunos componentes tienen condiciones adicionales. Consulta los [avisos de terceros](THIRD_PARTY_NOTICES.md), las [licencias](LICENSES/), las [licencias de audio](AppleApp/Resources/AudioLicenses/) y las cabeceras del código. Las licencias también están en Ajustes y el código de cada versión en su etiqueta de Git.

BitChord no aloja un catálogo musical ni concede derechos sobre el contenido. Respeta las leyes de derechos de autor y las condiciones de cada servicio. La disponibilidad y la publicidad pueden cambiar. El software se ofrece sin garantía.
