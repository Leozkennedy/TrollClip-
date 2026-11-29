# TrollClip — Portapapeles Global para TrollStore (iOS 14.0 – 17.0)

Gestor de historial de portapapeles con **teclado global personalizado** y sincronización mediante App Group, compatible desde **iOS 14.0 en adelante** (incluyendo **iPhone 7 con iOS 14 / 15** y TrollStore) y pensado para compilarse automáticamente en **GitHub Actions** sin necesitar Mac.

## Qué incluye

- **App principal (`TrollClip` en SwiftUI):**
  - Historial automático de textos, enlaces, correos y teléfonos con detección de tipo.
  - Búsqueda instantánea y filtros (`Todo`, `Fijados`, `Enlaces`).
  - Elementos fijados (favoritos/snippets) que no se borran al limpiar el historial.
  - Botón directo `Pegar` (`PasteButton` en iOS 16+) para capturar sin alertas.
  - Monitor opcional en segundo plano (`AVAudioSession` silencioso mezclable + notificaciones Darwin `com.apple.pasteboard.notify.changed`).
  - Exportación de respaldo en JSON.
- **Teclado global (`TrollClipKeyboard` en UIKit):**
  - Captura automáticamente cambios nuevos del portapapeles cada vez que se abre en cualquier app (con *Permitir acceso completo*).
  - Pega cualquier elemento del historial con un toque directamente en WhatsApp, Safari, Notas, etc.
  - Botones rápidos de `Pegar actual`, `Espacio`, `Intro`, `Borrar` y cambio de teclado (`🌐`).

## Cómo compilar el `.tipa` desde Windows (GitHub Actions)

1. Crea un repositorio en GitHub (público o privado) y sube el contenido de esta carpeta a la rama `main`:
   ```powershell
   git init
   git add .
   git commit -m "Inicializar TrollClip"
   git branch -M main
   git remote add origin https://github.com/TU_USUARIO/TrollClip.git
   git push -u origin main
   ```
2. En GitHub, entra a la pestaña **Actions**. El workflow **Build TrollClip (TrollStore TIPA)** arrancará solo (también puedes lanzarlo manualmente con **Run workflow**).
3. Cuando termine, descarga el artifact **`TrollClip-TIPA`**, descomprímelo para obtener **`TrollClip.tipa`** y envíalo a tu iPhone (AirDrop, Telegram, Drive, etc.).

## Instalación y configuración en el iPhone

1. Abre **`TrollClip.tipa`** con **TrollStore** e instálalo.
   - *(Si el teclado no aparece enseguida en Ajustes, abre TrollStore → Settings → **Rebuild Icon Cache**).*
2. Activa el teclado global:
   - Ve a **Ajustes → General → Teclado → Teclados → Añadir nuevo teclado → TrollClip**.
   - Toca **TrollClip** en la lista y activa **Permitir acceso completo**.
3. En **iOS 16 o superior** (recomendado para evitar avisos repetidos):
   - Ve a **Ajustes → TrollClip → Pegar desde otras apps** y selecciona **Permitir**.
4. *(Opcional)* Dentro de **TrollClip → Ajustes**, activa **Monitor en segundo plano** si quieres escuchar notificaciones Darwin de copiado mientras estás en otras apps.
