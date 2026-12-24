# Política de Privacidad — Carreras de Trineos

Última actualización: 23 de diciembre de 2026

**Carreras de Trineos** es una aplicación académica de demostración de arquitectura de 3 capas y funcionamiento offline-first.

## Datos almacenados
- Alias de piloto seleccionado (ej. Max Frost, Luna Glaciar).
- Circuito seleccionado y tiempos de vuelta en milisegundos.
- Identificador UUID v4 generado localmente por cada vuelta para garantizar idempotencia.

## Uso y almacenamiento
- Los datos se guardan primero localmente en **SQLite** en el dispositivo del usuario.
- Solo se envían al backend configurado por el usuario al pulsar manualmente **Sincronizar**.
- La aplicación **no realiza rastreo**, **no muestra publicidad**, **no utiliza SDKs de analítica de terceros** ni recopila ubicación, contactos, cámara o micrófono.

## Publicación en tiendas
Antes de publicar en Apple App Store o Google Play Store, este documento debe alojarse en una URL HTTPS pública y registrarse en App Store Connect y Play Console.
