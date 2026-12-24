# Reporte de Cumplimiento — `mjmirza/app-store-compliance`

Proyecto auditado: `D:\Proyectos\carreras-trineos\mobile`  
Fecha de auditoría: `2026-12-23`  
Herramienta oficial: [`mjmirza/app-store-compliance`](https://github.com/mjmirza/app-store-compliance) (`Rule pack v2.6.0`, 122 fuentes fechadas verificadas entre `2026-07-13` y `2026-12-23`).

---

## 1. Comandos exactos ejecutados

### Guard principal (iOS + Android + Web / Flutter)
```powershell
& "C:\Program Files\Git\bin\bash.exe" `
  "/d/Proyectos/_tools/app-store-compliance/agent-os/hooks/app-store-compliance-guard.sh" `
  "/d/Proyectos/carreras-trineos/mobile"
```

### Validador interno de Apple Privacy Manifest (`TN3181` / `ITMS-91064`)
```powershell
& "D:\Proyectos\_tools\blender\blender-5.3.1-windows-x64\5.3\python\bin\python.exe" `
  "D:\Proyectos\_tools\app-store-compliance\scripts\validate-privacy-manifest.py" `
  "D:\Proyectos\carreras-trineos\mobile\ios\Runner\PrivacyInfo.xcprivacy"
```

---

## 2. Resultado del Validador de Privacy Manifest

```text
MANIFEST EXIT CODE: 0
```
*(0 hallazgos en `mobile/ios/Runner/PrivacyInfo.xcprivacy`: `NSPrivacyTracking = false`, `NSPrivacyTrackingDomains = []`, `NSPrivacyCollectedDataTypes = []`, `NSPrivacyAccessedAPITypes` con categoría `NSPrivacyAccessedAPICategoryFileTimestamp` y razón `C617.1`.)*

---

## 3. Comparativa Antes y Después de Correcciones (`app-store-compliance-guard.sh`)

### Corrida inicial (tras `flutter create`)
```text
Platforms. iOS=1 Android=1 Web=1
Frameworks. Flutter=1
  [HIGH]     APPLE-5.1.1-MISSING-PRIVACY-POLICY  No privacy policy reference found in sources
  [HIGH]     APPLE-EXPORT-COMPLIANCE-MISSING     ITSAppUsesNonExemptEncryption not set
  [HIGH]     ANDROID-R8-OPTIMIZATION-MISSING     No release build type with minifyEnabled true
  [HIGH]     GOOGLE-MISSING-PRIVACY-POLICY       No privacy policy reference found
  [MEDIUM]   APPLE-2.3-AGE-RATING-2026           Verify the 2026 age rating questionnaire
  [MEDIUM]   GOOGLE-12-TESTER-RULE               Verify the closed testing requirement

Summary. critical=0 high=4 medium=2
Coverage. complete ios=1 android=1 web=1
GUARD EXIT CODE: 0
```

### Correcciones aplicadas
1. **`APPLE-EXPORT-COMPLIANCE-MISSING` resuelto**: se agregó `<key>ITSAppUsesNonExemptEncryption</key><false/>` y `CFBundleDisplayName = Carreras de Trineos` en `mobile/ios/Runner/Info.plist`.
2. **`ANDROID-R8-OPTIMIZATION-MISSING` resuelto**: se habilitó R8 (`isMinifyEnabled = true`, `isShrinkResources = true`) en `buildTypes.release` dentro de `mobile/android/app/build.gradle.kts`.
3. **Política de privacidad redactada**: se creó [PRIVACY_POLICY.md](PRIVACY_POLICY.md) lista para publicarse en HTTPS al momento de subir a tiendas.

### Corrida final (verificación post-corrección)
```text
== App Store Compliance Guard ==
Project. /d/Proyectos/carreras-trineos/mobile
Rule pack. v2.6.0. Its 122 dated sources were verified between 2026-07-13 and 2026-12-23 (newest 0 days ago).
Platforms. iOS=1 Android=1 Web=1
Frameworks. Flutter=1 ReactNative/Expo=0 Ionic/Capacitor/Cordova=0 Unity=0 MAUI=0 Tauri=0 KotlinMultiplatform=0

  [HIGH]     APPLE-5.1.1-MISSING-PRIVACY-POLICY  No privacy policy reference found in sources
      fix. Publish a privacy policy, link it in App Store Connect, and reach it from inside the app.
  [HIGH]     GOOGLE-MISSING-PRIVACY-POLICY  No privacy policy reference found
      fix. Publish a privacy policy and set its URL in the Play Console store listing.
  [MEDIUM]   APPLE-2.3-AGE-RATING-2026  Verify the 2026 age rating questionnaire
      fix. Answer the updated age rating questions (13 plus, 16 plus, 18 plus) in App Store Connect.
  [MEDIUM]   GOOGLE-12-TESTER-RULE  Verify the closed testing requirement
      fix. A new personal account needs 12 testers over 14 consecutive days before production.

Summary. critical=0 high=2 medium=2
Coverage. complete ios=1 android=1 web=1
Scan time. 23s

CLEAR. 0 critical risks in the code scan.
GUARD EXIT CODE: 0
```

---

## 4. Matriz de Cumplimiento Apple App Store & Google Play

| Área | Estado | Evidencia en el repositorio |
| --- | --- | --- |
| **Apple Privacy Manifest (`PrivacyInfo.xcprivacy`)** | ✅ Aprobado | `validate-privacy-manifest.py` → Exit code `0`, `NSPrivacyTracking = false`. |
| **Export Compliance iOS (`ITSAppUsesNonExemptEncryption`)** | ✅ Corregido | Declarado como `<false/>` en `mobile/ios/Runner/Info.plist`. |
| **Android R8 Minificación / Shrinking** | ✅ Corregido | `isMinifyEnabled = true`, `isShrinkResources = true` en `mobile/android/app/build.gradle.kts`. |
| **Seguridad de Red Android (`cleartextTrafficPermitted`)** | ✅ Aprobado | `mobile/android/app/src/main/res/xml/network_security_config.xml` bloquea HTTP global y permite solo `localhost`, `127.0.0.1` y `10.0.2.2`. |
| **Minimización de Permisos Android** | ✅ Aprobado | Solo `INTERNET` y `ACCESS_NETWORK_STATE`; `android:allowBackup="false"` en `AndroidManifest.xml`. |
| **Resiliencia Offline-First** | ✅ Aprobado | En modo avión o sin red, las vueltas se guardan en SQLite local sin bloqueos ni pérdida de datos; pantalla de Leaderboard siempre operativa. |
| **Data Safety / Transparencia en la app** | ✅ Aprobado | Diálogo `Privacidad y Conexión del Servidor` accesible desde la barra superior (`lib/widgets/compliance_sheet.dart`). |
| **URL Pública de Política de Privacidad** | ⏳ Pre-publicación | Documento creado en [PRIVACY_POLICY.md](PRIVACY_POLICY.md). Requiere alojarse en HTTPS y registrarse en App Store Connect / Play Console antes de envío real. |
| **Cuestionario de edad / 12 testers cerrados** | ⏳ Pre-publicación | Acciones administrativas de cuenta en App Store Connect y Google Play Console (no automatizables desde código). |
