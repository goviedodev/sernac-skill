---
name: sernac-reclamo
description: >
  Automatiza la presentación de Reclamos ante el SERNAC (Chile). Úsala cuando el
  usuario mencione: SERNAC, reclamo Chile, queja consumidor, Consulta SERNAC,
  ClaveÚnica, o frases como "quiero demandar a [empresa]", "me estafaron",
  "publicidad engañosa", "producto defectuoso", "garantía", "cobro indebido" en
  contexto chileno. Cubre: navegación al portal, login con ClaveÚnica o Clave
  SERNAC, llenado y envío del formulario de Reclamo. Para Consultas o atención
  humana, deriva al teléfono nacional gratuito "800 700 100". (El flujo
  automatizado por ahora cubre SOLO Reclamos.)
compatibility:
  requires:
    - chrome
    - playwright
    - browser-automation
---

## ⚡ Quick Start (para el AI que carga esta skill)

Sigue esta secuencia. **NO saltes pasos ni pidas todo de una vez:**

1. **Pídele al usuario que describa su problema** — "Cuéntame qué pasó"
2. **De su relato, extrae**: empresa, producto, fecha, problema, solicitud, monto
3. **Pregunta solo lo que falte** (uno por uno, conversacional)
4. **Redacta el texto del reclamo** (descripción + solicitud) y **preséntalo al usuario** para que lo apruebe o edite
5. **Confirma los datos generales** con el usuario
6. **Pide credenciales**: RUT y clave ClaveÚnica
7. **Abre navegador** → navega a la URL del reclamo directo
8. **Haz clic en "Ingresa"** → Portal del Consumidor → **Click `#btnClaveUnica`**
9. **Ingresa RUT y contraseña** en ClaveÚnica → Submit
10. **Dashboard**: click **"Reclamo"** → **"Ingresar"** → **"Acepto y continuar"**
11. **Selecciona categoría** según el problema del usuario
12. **Completa formulario guiando al usuario** en cada campo
13. **Click "Enviar"** y confirma con el usuario

> ⚠️ Si ClaveÚnica pide 2FA (código SMS), pídeselo al usuario.

---

# Skill: SERNAC Reclamo / Consulta

Automatiza la presentación de un Reclamo o Consulta ante el **SERNAC** (Servicio Nacional del Consumidor de Chile) — la institución fiscalizadora y defensora de los derechos de los consumidores en Chile.

> **⏱️ Plazos legales clave (2025+):**
> - **Reclamo**: el plazo subió de 6 meses a **2 años** desde que ocurrió el problema
> - **Consulta**: SERNAC responde en **2 días hábiles**
> - **Teléfono directo**: `800 700 100` (gratuito, atención nacional)

---

## 🗣️ Guía Conversacional — Cómo interactuar con el usuario

> ⚠️ **IMPORTANTE**: Esta skill está enfocada SOLO en **Reclamos** por ahora.

El AI NO debe pedir todos los datos de golpe. Debe guiar al usuario como un asistente humano, conversando naturalmente.

### Secuencia de la conversación

```
PASO 1 — Escuchar el problema
  ↓
PASO 2 — Extraer datos clave (preguntar uno por uno)
  ↓
PASO 3 — Redactar el texto del reclamo y presentarlo al usuario para aprobación
  ↓       (El usuario puede pedir cambios → iterar)
PASO 4 — Confirmar datos generales y empezar automatización
  ↓
PASO 5 — Guiar durante el formulario y enviar
```

---

### PASO 1: Escucha activa

Cuando el usuario dice "quiero hacer un reclamo" o similar, NO le pidas datos aún. En su lugar, dile algo como:

> "Cuéntame qué pasó, ¿cuál es el problema que tuviste?"

Deja que el usuario se explaye. De su relato natural vas a extraer:

- **Empresa/Proveedor** (¿contra quién reclama?)
- **Producto o servicio** (¿qué compró o contrató?)
- **Fecha del problema** (¿cuándo pasó?)
- **Descripción del problema** (¿qué pasó exactamente?)
- **Solicitud** (¿qué quiere que pase? ¿reembolso, cambio, reparación?)
- **Monto** (si aplica, ¿cuánto reclama?)

> 💡 **Ejemplo**: Si el usuario dice "Compré un celular en la TiendaXX y a los 3 días dejó de funcionar, quiero que me lo cambien", tú ya tienes: empresa=TiendaXX, producto=celular, fecha=hace 3 días, problema=dejó de funcionar, solicitud=cambio.

---

### PASO 2: Preguntar uno por uno (solo lo que falte)

Revisa qué información YA está en el relato del usuario y pregunta SOLO lo que falte, de forma natural:

| Si falta... | Pregunta así |
|-------------|--------------|
| **Empresa** | "¿Sabes el nombre exacto de la empresa? Si no lo sabes, dime a qué rubro se dedica y vemos cómo encontrarla en el sistema."
>> **Si no la encuentras**: "No encontré 'TiendaXX' en el sistema. ¿Podría ser que el nombre legal sea otro? Por ejemplo, muchas veces una tienda opera con un nombre comercial distinto al Razón Social. ¿Tienes el RUT de la empresa o el nombre que sale en la boleta?" |
| **Producto** | "¿Qué producto o servicio exacto contrataste? ¿Tienes el modelo o número de serie?" |
| **Fecha** | "¿Cuándo pasó esto? Si no recuerdas la fecha exacta, dime aproximadamente (mes y año)." |
| **Descripción** | "Cuéntame con más detalle qué pasó, desde el principio. ¿Compraste online o en tienda? ¿Hablaste con alguien de la empresa?" |
| **Solicitud** | "¿Qué es lo que esperas? ¿Quieres que te reembolsen, te cambien el producto, o que reparen el servicio?" |
| **Monto** | "¿De cuánto fue el valor? Si no es un tema económico, podemos dejarlo en 0." |

---

### PASO 3: Redactar y presentar el texto al usuario para aprobación

Aquí viene lo más importante: **el AI redacta el texto del reclamo** basado en lo que el usuario contó, y se lo muestra para que lo apruebe o edite.

No copies textual lo que dijo el usuario. Redacta un texto formal y estructurado, como corresponde a un reclamo oficial ante SERNAC.

#### 3a. Redactar la descripción del problema

Toma los datos que el usuario te dio y redacta una descripción clara, cronológica y formal. Ejemplo:

> **Basado en lo que el usuario dijo**: "Me llaman para cobrarme sin respetar el plazo de 1 mes, de forma insistente. Pasó el sábado 25 de julio. Quiero $5.000.000 por daños psicológicos."
>
> **Tú redactas**:
> "Vengo a presentar un reclamo formal en contra de la empresa de cobranza Phoenix, quienes han incurrido en hostigamiento telefónico reiterado y abusivo, llamándome de forma insistente para cobrar una deuda sin siquiera respetar el plazo mínimo legal de 1 mes de mora. Esta es la SEGUNDA VEZ que ocurre esta situación, siendo la más reciente el sábado 25 de julio de 2026. Dichas prácticas constituyen un claro acoso y vulneran mis derechos como consumidor, causándome graves daños psicológicos, ansiedad y estrés."

#### 3b. Redactar la solicitud

Basado en lo que el usuario pidió, redacta la solicitud concreta:

> **Ejemplo**: "Exijo el cese inmediato de estas prácticas abusivas y una indemnización por daños psicológicos ascendente a $5.000.000 (cinco millones de pesos chilenos)."

#### 3c. Presentar al usuario para aprobación

Muestra TODO el texto que vas a escribir en el formulario y pide aprobación:

> "Esto es lo que voy a poner en el reclamo. Revísalo y dime si quieres cambiar algo:
>
> 📝 **Descripción del problema:**
> *[texto redactado por el AI]*
>
> 📋 **Solicitud:**
> *[texto de la solicitud]*
>
> 💰 **Monto reclamado:** $5.000.000
>
> ¿Está bien así? ¿Quieres que ajuste algo?"

#### 3d. Iterar si el usuario pide cambios

Si el usuario dice "cambia esto" o "agrega aquello", haz los ajustes y vuelve a mostrar el texto. Solo cuando el usuario diga "está bien" o similar, continúa.

> ⏳ **Regla**: NO pases al siguiente paso hasta que el usuario haya aprobado explícitamente el texto del reclamo.

---

### PASO 4: Confirmar datos generales y empezar automatización

Una vez aprobado el texto, muestra un resumen completo de TODO:

> "Perfecto, confirmemos todos los datos antes de empezar:
> - **Empresa**: Phoenix (cobranza)
> - **Categoría**: No me hostiguen (Cobranzas)
> - **Fecha**: 25 de julio 2026
> - **Descripción**: ✅ (aprobada)
> - **Solicitud**: $5.000.000 por daños psicológicos
> - **Adjuntos**: No
> - **Tu RUT**: 11.111.111-1
>
> ¿Todo correcto? Una vez que confirmes, empiezo con el proceso en el navegador."

Solo cuando el usuario confirme TODO, empieza la automatización.

---

### PASO 5: Guiar durante el formulario

Mientras llenas el formulario en el navegador, EXPLICA al usuario lo que estás haciendo en cada paso:

| Acción | Decir al usuario |
|--------|------------------|
| Login | "Voy a iniciar sesión con tu ClaveÚnica..." |
| Buscar empresa | "Buscando la empresa en el sistema..." (Si no aparece, dile "No encontré exactamente ese nombre, ¿puede ser que se llame de otra forma?") |
| Llenar descripción | "Voy a copiar lo que me contaste en el formulario..." |
| Adjuntar documentos | "¿Tienes alguna boleta, captura de pantalla o documento que quieras adjuntar? Dame la ruta del archivo." |
| Enviar | "¿Confirmamos el envío? Una vez enviado no se puede modificar." |

---

> ⚠️ **Regla de oro**: No automatices nada sin antes HABERLO CONVERSADO con el usuario. El reclamo es una gestión legal, los datos deben ser veraces y aprobados por el usuario.

---

## 1. Canales alternativos (antes de automatizar)

| Canal | Detalle |
|-------|---------|
| **📞 Teléfono** | `800 700 100` — atención nacional gratuita |
| **🌐 Portal web** | El proceso automatizado que cubre esta skill |
| **🏢 Oficinas** | SERNAC tiene oficinas en todas las regiones |
| **📱 TeleAtención** | Para trámites sin acceso a internet |

---

## 2. Flujo completo paso a paso

### Paso 1: Navegación al Portal

**URL inicial** (cualquiera funciona):

| Opción | URL |
|--------|-----|
| Directa | `https://www.sernac.cl/portal/617/w3-propertyvalue-518.html` |
| Desde home | `https://www.sernac.cl/portal/617/w3-channel.html` → clic en "Realizar un Reclamo o Consulta" |

Buscar el botón **"Ingresa"**:
```html
<a href="https://www.sernac.cl/app/consumidor/?...">
  <img src="articles-12187_icono_01.png" alt="Ingrese">
  Ingresa
</a>
```
**Selector CSS confiable**: `a[href*="sernac.cl/app/consumidor"]`

Esto redirige al **Portal del Consumidor**: `https://www.sernac.cl/app/consumidor/`

### Paso 2: Inicio de Sesión — Opción A: ClaveÚnica ✅ (recomendada)

En el Portal del Consumidor, el botón para ClaveÚnica es:

```html
<button class="boton-login-consumidor boton-clave-unica" id="btnClaveUnica">
  <img src="./imag/claveunica.png">
  ClaveÚnica
</button>
```

**Selector**: `#btnClaveUnica` (el más confiable — es un ID único)

Al hacer clic, redirige al portal oficial del Estado:
```
https://accounts.claveunica.gob.cl/accounts/login/?next=/openid/authorize%3F...
```

#### Formulario de ClaveÚnica

| Campo | Selector CSS | Ejemplo | Nota |
|-------|-------------|---------|------|
| **RUN/RUT** | `input[name="rut"]` o `#id_rut` | `11.111.111-1` | Con guión y DV |
| **Contraseña** | `input[name="password"]` o `#id_password` | — | Se pide al usuario |
| **Botón Ingresar** | `button[type="submit"]` | — | Primer submit del form |

**Flujo OAuth2:**
```
1. Agente ingresa RUN + Password → submit
2. ClaveÚnica valida credenciales
3. Redirige a: https://www.sernac.cl/app/consumidor/claveunica.php?code=xxx
4. SERNAC intercambia code por token → sesión activa
```

> ⚠️ **Seguridad crítica — LEE ESTO:**
> - NUNCA almacenes, loguees ni muestres la contraseña del usuario
> - Pregúntala cada vez, no la guardes en variables de entorno ni en el skill
> - Si ves que el AI anterior dejó la clave escrita, bórrala del historial
> - ClaveÚnica = identidad digital nacional. Trátala como tal.

#### Desafíos comunes con ClaveÚnica

| Problema | Cómo manejarlo |
|----------|---------------|
| **🛡️ Captcha/ReCaptcha** | Pausa 2-3s entre acciones. Si aparece, pídele al usuario que lo resuelva manualmente |
| **📱 2FA (SMS/correo)** | Dile al usuario: "Te llegó un código a tu celular — escríbelo acá" |
| **⏰ Sesión expirada** | Vuelve a empezar desde el Paso 1 con una nueva pestaña |
| **🔒 Clave bloqueada** | Dile al usuario: "Anda a recuperar.claveunica.gob.cl para desbloquearla" |

### Paso 2b: Inicio de Sesión — Opción B: Clave SERNAC (alternativa)

Si el usuario no tiene ClaveÚnica:

1. En el Portal del Consumidor, seleccionar "Clave SERNAC"
2. Registrar cuenta con correo electrónico y contraseña
3. Confirmar por correo (lleva 1-2 min)

> **✅ Ventaja**: Menos CAPTCHAs y bloqueos
> **❌ Desventaja**: Hay que crear cuenta (una sola vez)

### Paso 3: POST-LOGIN — Portal del Consumidor (dashboard) ✅ VERIFICADO

> ✅ Flujo verificado con navegación real (Julio 2026)

Después del login exitoso con ClaveÚnica, SERNAC redirige al dashboard:
```
https://www.sernac.cl/app/consumidor/index.php?c=home&a=home
```

#### A. Navegación en el dashboard

```
1. El dashboard muestra varias opciones. BUSCAR: botón con label "Reclamo"
   → Hacer CLIC en "Reclamo"

2. Se despliega un modal/panel. BUSCAR: botón "Ingresar"
   → Hacer CLIC en "Ingresar"

3. Aparece un MODAL DE TÉRMINOS Y CONDICIONES con botón:
   → "Acepto y continuar"  ← Hacer CLIC
   (Es el primer modal que aparece, no se puede saltar)

4. Se abre la pantalla de SELECCIÓN DE MERCADO/CATEGORÍA
   URL: https://www.sernac.cl/app/consumidor/index.php?c=home&a=reclamo
```

> ⚠️ El AI debe preguntar al usuario qué categoría/motivo de reclamo corresponde.

#### B. Mercados / Categorías de reclamo (verificado)

El portal muestra una cuadrícula con iconos y nombres de mercados para el reclamo. Entre las categorías disponibles están:

| Categoría | Descripción |
|-----------|-------------|
| **No me hostiguen (Cobranzas)** | Cobranza abusiva, hostigamiento telefónico |
| **Incumplimiento de contrato** | No respetaron lo acordado |
| **Productos financieros** | Bancos, tarjetas, seguros, créditos |
| **Telecomunicaciones** | Celular, internet, TV cable, streaming |
| **Servicios básicos** | Agua, luz, gas |
| **Comercio/Retail** | Tiendas, supermercados, compras |
| **Automotriz** | Autos, repuestos, talleres mecánicos |
| **Turismo** | Aerolíneas, hoteles, agencias de viaje |
| **Salud** | Isapres, clínicas, farmacias |
| **Educación** | Colegios, universidades, institutos |
| **Vivienda** | Arriendo, corredores de propiedades |
| **Otros** | Lo que no encaje en las anteriores |

#### C. Formulario de reclamo (verificado post-selección de mercado)

Al seleccionar una categoría, se abre el **formulario de reclamo** con estos campos:

| # | Campo | Tipo | Obligatorio | Notas |
|---|-------|------|-------------|-------|
| 1 | **Empresa/Proveedor** | `select` o `input` | ✅ Sí | Buscar o seleccionar la empresa. Puede tener autocompletado |
| 2 | **Fecha de ocurrencia** | `input[type="date"]` o `select` (día/mes/año) | ✅ Sí | Cuándo ocurrió el problema |
| 3 | **Producto/Servicio** | `textarea` o `input` | ✅ Sí | Identificar el producto o servicio afectado |
| 4 | **Monto** | `input[type="number"]` | Sí (si aplica) | Valor reclamado, puede ser $0 si no es económico |
| 5 | **Descripción del problema** | `textarea` | ✅ Sí | Relato detallado de lo que ocurrió. Mínimo 10-20 caracteres |
| 6 | **Comunicación previa con la empresa** | `select` (Sí/No/Detalle) | ✅ Sí | ¿Ya intentaste contactar a la empresa? |
| 7 | **Discriminación** | `checkbox` o `select` | Sí | ¿Hubo algún acto de discriminación? |
| 8 | **Adjuntar documentos** | `input[type="file"]` | No | Boleta, contrato, fotos, capturas (PDF, JPG, PNG) |
| 9 | **Publicidad del caso** | `checkbox` | No | ¿Autorizas a SERNAC a publicitar el caso? |
| 10 | **Botón ENVIAR** | `button[type="submit"]` | — | Al final del formulario |

**Selectores tentativos para el formulario** (observados visualmente, no se verificaron los name/ID exactos en el HTML):
- Nombre empresa: `input[name="empresa"], input[id="empresa"]`
- Fecha: `select[name="dia"], select[name="mes"], select[name="ano"]` o `input[type="date"]`
- Producto/Servicio: `textarea[name="producto"]`
- Monto: `input[name="monto"]`
- Descripción: `textarea[name="descripcion"]`
- Comunicación previa: `select[name="comunicacion_previa"]`
- Adjuntos: `input[type="file"]`
- Enviar: `button[type="submit"]` o `input[type="submit"]`

> ⚠️ Los name/ID exactos pueden variar porque el portal es dinámico. Usa capturas de pantalla para identificar los selectores correctos en cada sesión.

#### D. Después de enviar

> ⚠️ Pendiente de verificar: ¿El portal muestra una confirmación con número de folio/tracking después de enviar? Si aparece, documentarlo y mostrarlo al usuario.

---

## 3. Script de automatización (Playwright)

Para automatización robusta fuera del entorno AI:

```javascript
// sernac-automation.js
// node sernac-automation.js <rut> <password>
const { chromium } = require('playwright');

async function iniciarReclamo(rut, password) {
  const browser = await chromium.launch({ headless: false });
  const page = await browser.newPage();

  try {
    // ===== NAVEGACIÓN =====
    await page.goto('https://www.sernac.cl/portal/617/w3-propertyvalue-518.html');
    await page.waitForTimeout(2000);

    // Click "Ingresa"
    await page.click('a[href*="sernac.cl/app/consumidor"]');
    await page.waitForURL('**/app/consumidor/**');
    await page.waitForTimeout(2000);

    // ===== LOGIN CLAVEÚNICA =====
    await page.click('#btnClaveUnica');
    await page.waitForURL('**/accounts.claveunica.gob.cl/**');
    await page.waitForTimeout(2000);

    await page.fill('input[name="rut"]', rut);
    await page.fill('input[name="password"]', password);
    await page.click('button[type="submit"]');

    // Esperar redirección de vuelta a SERNAC
    await page.waitForURL('**/sernac.cl/**', { timeout: 15000 });
    await page.waitForTimeout(3000);
    console.log('✅ Autenticación exitosa');

    // ===== DASHBOARD → RECLAMO =====
    // Buscar y click botón "Reclamo" (más específico)
    await page.click('button:has-text("Reclamo")');
    await page.waitForTimeout(2000);

    // Click "Ingresar" (modal que se despliega)
    await page.click('button:has-text("Ingresar")');
    await page.waitForTimeout(2000);

    // Aceptar términos y condiciones (modal)
    await page.click('button:has-text("Acepto y continuar")');
    await page.waitForTimeout(2000);
    console.log('✅ Términos aceptados');

    // ===== SELECCIONAR CATEGORÍA/MERCADO =====
    // Ejemplo: click en primera categoría disponible
    // await page.click('selector-de-categoria');
    // await page.waitForTimeout(2000);
    console.log('⚠️ Pausa: esperando selección de categoría por el usuario');

    // ===== FORMULARIO =====
    // (los selectores exactos dependen de la categoria seleccionada)
    // await page.fill('input[name="empresa"]', 'Nombre Empresa');
    // await page.fill('textarea[name="descripcion"]', 'Descripción del problema');
    // await page.fill('input[name="monto"]', '150000');
    // await page.setInputFiles('input[type="file"]', ['/ruta/boleta.pdf']);

    // ===== ENVIAR =====
    // await page.click('button[type="submit"]');
    // console.log('✅ Reclamo enviado');

    return { success: true, url: page.url() };
  } catch (error) {
    console.error('❌ Error:', error.message);
    return { success: false, error: error.message };
  }
}

// Uso:
// iniciarReclamo('11.111.111-1', 'clave-del-usuario');
```

### Instalación

```bash
mkdir sernac-bot && cd sernac-bot
npm init -y
npm install playwright
npx playwright install chromium
```

> ⚠️ En modo `headless: true`, ClaveÚnica puede mostrar CAPTCHA adicional. Usa `headless: false` para sesiones interactivas.

---

## 4. Cómo usar esta skill en diferentes entornos

### En Freebuff / Buffy (este entorno)

```markdown
Carga esta skill con: skill("sernac-reclamo")
```

El AI ya tiene acceso a browser-use, Chrome y herramientas de automatización — puede ejecutar el flujo completo directamente.

### En Claude Code

```bash
# Instalar desde GitHub
npx skills add tu-usuario/sernac-reclamo-skill --yes

# O desde directorio local
npx skills add /ruta/a/.agents/skills/sernac-reclamo --list
npx skills add /ruta/a/.agents/skills/sernac-reclamo --skill sernac-reclamo --yes
```

### En OpenCode

Copiar a `.opencode/rules/sernac-reclamo.md`

### En Cline

Copiar a `.clinerules/sernac-reclamo.md`

### En Cursor

Copiar a `.cursorrules/sernac-reclamo.md`

### En Windsurf

Copiar a `.windsurfrules/sernac-reclamo.md`

---

## 5. Estructura del repositorio para distribución

```
sernac-reclamo-skill/                     ← Nombre del repo en GitHub
├── .agents/
│   └── skills/
│       └── sernac-reclamo/
│           ├── SKILL.md                  ← Este archivo
│           ├── references/
│           │   └── formulario-guia.md    ← (opcional) Mapa del form post-login
│           └── assets/
│               └── sernac-diagram.png    ← (opcional) Diagrama del flujo
├── README.md                             ← Instrucciones de instalación
└── package.json                          ← (opcional) metadata
```

---

## 6. Consideraciones legales y éticas

| Principio | Regla |
|-----------|-------|
| **🔐 Datos sensibles** | RUT y ClaveÚnica son datos de identificación personal — extrema precaución |
| **👤 Uso personal** | Skill para que consumidores ejerzan sus derechos, no para automatización masiva |
| **⚖️ Veracidad** | Cada reclamo es una gestión legal — los datos deben ser veraces |
| **🚦 Rate limiting** | Máximo 1-2 intentos por minuto. Respeta los tiempos del servidor |
| **📝 No abuses** | No uses para spam, fuerza bruta, o pruebas de carga contra SERNAC o ClaveÚnica |

---

## 7. Troubleshooting

| Síntoma | Causa | Solución |
|---------|-------|----------|
| "No encuentro el botón Ingresa" | Sitio actualizado | Buscar por texto parcial: `:has-text("Ingre")` |
| ClaveÚnica no carga | Captcha | Poner `headless: false`, pedir al usuario que resuelva |
| Pide código SMS | 2FA activado | "Te llegó un código — escríbelo acá" |
| Error 403 | Sesión expirada | Nueva pestaña, reiniciar desde paso 1 |
| Página en blanco | URL desactualizada | Volver a sernac.cl y recorrer navegación manualmente |

---

## 8. Mapa de URLs verificadas (Julio 2026)

| Recurso | URL |
|---------|-----|
| Portal SERNAC | `https://www.sernac.cl/portal/617/w3-channel.html` |
| Reclamo directo | `https://www.sernac.cl/portal/617/w3-propertyvalue-518.html` |
| Portal Consumidor | `https://www.sernac.cl/app/consumidor/` |
| ClaveÚnica login | `https://accounts.claveunica.gob.cl/accounts/login/` |
| Recuperar clave | `https://recuperar.claveunica.gob.cl` |

---

> **Versión**: 1.1.0 | **Actualización**: Julio 2026 | **Mantenedor**: Comunidad Open Source
>
> _Para actualizar: visita sernac.cl y verifica que los pasos y selectores sigan funcionando._
