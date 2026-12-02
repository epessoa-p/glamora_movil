# Publicar Glamora en Google Play

Guía paso a paso para subir la app Android a Play Store.

- **Paquete:** `net.sczsoft.glamora`. Es fijo: no se puede cambiar después de la primera subida.
- **Nombre en el teléfono:** Glamora.
- **API:** `https://glamora.sczsoft.net/api/v1`, valor por defecto en [lib/config.dart](lib/config.dart).

---

## 1. Cuenta de desarrollador (una sola vez)

1. Entra a <https://play.google.com/console> y crea la cuenta. Es un pago único de 25 USD.
2. Elige el tipo de cuenta:

   | Tipo | Requisitos | Antes de publicar |
   |---|---|---|
   | **Personal** | Documento de identidad | **Prueba cerrada obligatoria**: al menos 12 personas con la app instalada durante 14 días seguidos. Recién después se puede pedir el acceso a producción. |
   | **Organización** | Número D-U-N-S de la empresa (gratuito, pero tarda días) | Puede publicar directamente. |

3. Completa la verificación de identidad y de un teléfono Android.

> Para un salón piloto alcanza con la cuenta personal. Para los 12 probadores sirven los dueños y empleados de los salones.

---

## 2. Clave de firma (una sola vez, **guardarla para siempre**)

Cada versión de la app se firma con esta clave. **Si se pierde, no se pueden publicar actualizaciones.**

1. Crea la clave. `keytool` viene con Android Studio. En PowerShell:

   ```powershell
   & "C:\Program Files\Android\Android Studio\jbr\bin\keytool.exe" -genkey -v `
     -keystore D:\claves\glamora-upload.jks `
     -keyalg RSA -keysize 2048 -validity 10000 -alias glamora
   ```

   Pide una contraseña y tus datos (nombre, organización, ciudad, país). **Anota la contraseña.**

2. Crea el archivo `android/key.properties`, sin comillas:

   ```properties
   storePassword=LA_CONTRASEÑA
   keyPassword=LA_CONTRASEÑA
   keyAlias=glamora
   storeFile=D:/claves/glamora-upload.jks
   ```

3. **Respaldo:** copia `glamora-upload.jks` y las contraseñas a un lugar seguro fuera de esta PC, por ejemplo un pendrive o un gestor de contraseñas.

- Ni el `.jks` ni `key.properties` van a git: los excluye `android/.gitignore`.
- [android/app/build.gradle.kts](android/app/build.gradle.kts) usa esta clave si existe `key.properties`. Si no existe, firma con la clave de debug, que sirve para probar pero Play la rechaza.

> Play usa **firma de apps de Google Play**: Google guarda la clave final, y la tuya es solo la «clave de subida». Si la pierdes, puedes pedir a soporte que la cambie, pero toma días. Mejor no perderla.

---

## 3. Antes de cada versión

1. **Sube la versión** en `pubspec.yaml`:

   ```yaml
   version: 1.0.0+1   # nombre visible + número interno
   ```

   - El número después de `+` (versionCode) debe **aumentar en cada subida**: 1, 2, 3…
   - El nombre (`1.0.0`) es el que ve el usuario.
   - Actualiza también `appVersion` en [lib/config.dart](lib/config.dart).

2. Comprueba que todo esté bien:

   ```powershell
   flutter analyze
   flutter test
   ```

3. Genera el paquete para Play, un `.aab` (no `.apk`):

   ```powershell
   flutter build appbundle --release
   ```

   Queda en `build/app/outputs/bundle/release/app-release.aab`.

4. *(Opcional)* Instala la versión de release en un teléfono para probarla:

   ```powershell
   flutter build apk --release
   flutter install --release
   ```

---

## 4. Ficha de la tienda (la primera vez)

En Play Console › **Crear app**: nombre «Glamora», idioma español, tipo **App**, **Gratis**.

### Ficha principal (Crecer › Presencia en la tienda)

| Campo | Qué poner |
|---|---|
| Nombre | Glamora (hasta 30 caracteres) |
| Descripción breve | Hasta 80 caracteres. Ej.: «Agenda, caja y ventas de tu salón de belleza en el celular». |
| Descripción completa | Hasta 4000 caracteres: qué hace, para quién y que requiere una cuenta del salón. |
| Ícono | 512 × 512 PNG. Se puede reutilizar `assets/images/glamora-icon-square.png`. |
| Gráfico destacado | 1024 × 500 PNG o JPG, sin transparencia. |
| Capturas de teléfono | Entre 2 y 8, verticales, lado mínimo 320 px. Agenda, caja, venta, etc. |
| Categoría | Empresa (o Productividad) |
| Correo de contacto | Un correo de soporte |
| Sitio web | https://glamora.sczsoft.net |

### Contenido de la app (Política › Contenido de la app)

Es obligatorio completar todo antes de publicar:

| Sección | Respuesta para Glamora |
|---|---|
| **Política de privacidad** | URL pública obligatoria. Se puede publicar una página `/privacidad` en el sitio. |
| **Acceso a la app** | «Toda o parte de la funcionalidad está restringida». Da **un usuario y contraseña de prueba** de un salón demo para que Google pueda revisarla. Si no, rechazan la app. |
| **Anuncios** | No contiene anuncios. |
| **Clasificación de contenido** | Completar el cuestionario: utilidad o productividad, sin contenido sensible. |
| **Público objetivo** | Mayores de 18 años. No está dirigida a niños. |
| **Seguridad de los datos** | Recopila nombre, correo, teléfono (usuarios y clientes del salón) e información financiera (ventas y pagos). Datos **cifrados en tránsito** (HTTPS). No se comparten con terceros. Indicar cómo pedir la eliminación de datos. |
| **Eliminación de cuentas** | Si la app no permite crear cuentas desde ella (las crea el salón en la web), indicarlo así. Igual conviene dar un correo o enlace para pedir la eliminación. |
| **Apps gubernamentales / financieras / salud** | No aplica. |

---

## 5. Subir la versión

1. **Prueba interna** (Probar › Prueba interna), opcional pero recomendada:
   - Crea la versión y sube el `.aab`.
   - Agrega correos de probadores.
   - Llega a sus teléfonos en minutos y no pasa por revisión completa.
2. **Prueba cerrada**, **obligatoria con cuenta personal**:
   - Crea una pista, sube el `.aab` y agrega a los probadores por lista de correos o grupo de Google.
   - Comparte el enlace de inscripción.
   - Mantén **12 o más probadores durante 14 días**.
3. **Producción**:
   - Con cuenta personal, primero solicita el acceso (Panel › «Solicitar acceso a producción»). Pide responder unas preguntas sobre la prueba.
   - Crea la versión, sube el `.aab`, escribe las notas de la versión («Novedades») y envíala a revisión.
4. La revisión tarda **de unas horas a 7 días**. Se puede publicar de forma gradual, por ejemplo al 20 % de los usuarios.

---

## 6. Actualizaciones

1. Sube `version:` en `pubspec.yaml` (el `+N` siempre mayor) y `appVersion`.
2. `flutter build appbundle --release`
3. Play Console › Producción › **Crear versión nueva** › sube el `.aab` › notas › revisión.

Si la actualización necesita cambios en el servidor (SQL o `git pull`), **sube primero el servidor** y después la app.

---

## Problemas frecuentes

| Mensaje | Causa |
|---|---|
| «You uploaded an APK or Android App Bundle that was signed in debug mode» | Falta `android/key.properties` o la ruta del `.jks` está mal. |
| «Version code 1 has already been used» | No subiste el número después de `+` en `pubspec.yaml`. |
| «Your app currently targets API level XX…» | Actualiza Flutter (`flutter upgrade`); el SDK objetivo lo define Flutter. |
| Rechazo por «acceso a la app» | Falta el usuario de prueba, o la cuenta demo no funciona (suscripción vencida). |
| Rechazo por política de privacidad | La URL no abre, o no menciona la app ni qué datos recopila. |
