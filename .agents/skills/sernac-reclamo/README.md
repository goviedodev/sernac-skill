<p align="center">
  <img src="https://img.shields.io/badge/SERNAC-Reclamo%20Automatizado-003366?style=for-the-badge&logo=chile&logoColor=white" alt="SERNAC Reclamo">
  <img src="https://img.shields.io/badge/versión-1.1.0-00BFFF?style=for-the-badge" alt="Versión">
  <img src="https://img.shields.io/badge/licencia-MIT-green?style=for-the-badge" alt="Licencia MIT">
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Claude%20Code-ready-8A2BE2?style=flat-square" alt="Claude Code">
  <img src="https://img.shields.io/badge/OpenCode-ready-000000?style=flat-square" alt="OpenCode">
  <img src="https://img.shields.io/badge/Cline-ready-FF6B35?style=flat-square" alt="Cline">
  <img src="https://img.shields.io/badge/Cursor-ready-000000?style=flat-square" alt="Cursor">
  <img src="https://img.shields.io/badge/Windsurf-ready-0066FF?style=flat-square" alt="Windsurf">
  <img src="https://img.shields.io/badge/Freebuff-ready-00C853?style=flat-square" alt="Freebuff">
</p>

<h1 align="center">🏛️ SERNAC Reclamo</h1>
<p align="center"><strong>Skill portable para AI Coding Assistants</strong><br>
Automatiza la presentación de Reclamos ante el SERNAC (Chile)</p>

<p align="center">
  <a href="#-instalación">🚀 Instalación</a> •
  <a href="#-cómo-funciona">🗣️ Cómo funciona</a> •
  <a href="#-ejemplo-real">📋 Ejemplo real</a> •
  <a href="#-estructura">📁 Estructura</a> •
  <a href="#-contribuir">🤝 Contribuir</a>
</p>

---

> 🎥 *¿Quieres verlo en acción? Hay un ejemplo real más abajo con el folio R2026W11298159*

<br>

## 🧠 ¿Qué hace esta skill?

Carga estas instrucciones en tu AI assistant favorito y **en minutos tendrás un reclamo presentado ante SERNAC**, sin repetir datos mil veces ni navegar entre mil pantallas.

| Capacidad | Detalle |
|-----------|---------|
| 🎤 **Escucha activa** | El AI conversa contigo para entender tu problema |
| ✍️ **Redacción automática** | Redacta el texto formal del reclamo basado en tu relato |
| ✅ **Aprobación previa** | Te muestra el texto para que lo apruebes o edites **antes** de enviar |
| 🔐 **Login automático** | ClaveÚnica o Clave SERNAC — sin copiar/pegar manual |
| 🤖 **Navegación automatizada** | Recorre el portal paso a paso mientras te explica |
| 📄 **Folio de confirmación** | Te entrega el número de seguimiento del reclamo |

---

## 🚀 Instalación

### Claude Code (recomendado)

```bash
# Un solo comando y ya está lista
npx skills add goviedodev/sernac-skill --yes
```

> Luego solo dile a Claude: *"Carga la skill sernac-reclamo y ayúdame a hacer un reclamo"*

### OpenCode

```bash
# Copia el archivo a la carpeta de reglas
cp .agents/skills/sernac-reclamo/SKILL.md .opencode/rules/sernac-reclamo.md
```

### Cline

```bash
cp .agents/skills/sernac-reclamo/SKILL.md .clinerules/sernac-reclamo.md
```

### Cursor

```bash
cp .agents/skills/sernac-reclamo/SKILL.md .cursorrules/sernac-reclamo.md
```

### Windsurf

```bash
cp .agents/skills/sernac-reclamo/SKILL.md .windsurfrules/sernac-reclamo.md
```

### Freebuff / Buffy

```javascript
// Solo escribe esto y la skill se carga automáticamente
skill("sernac-reclamo")
```

### Manual (universal)

Si tu herramienta no está en la lista, simplemente dile al AI al inicio:

```
Tienes acceso a las instrucciones en [ruta]/SKILL.md.
Léelas y síguelas para ayudarme con mi reclamo en SERNAC.
```

---

## 🗣️ Cómo funciona

Cuando cargues la skill y le digas al AI *"quiero hacer un reclamo"*, la experiencia es fluida y conversacional:

### 🎤 Paso 1: Te pregunta qué pasó

> *"Cuéntame qué pasó, ¿cuál es el problema que tuviste?"*

Tú cuentas tu problema con tus propias palabras. Sin formularios, sin estructura rígida.

### ❓ Paso 2: Pregunta solo lo que falte

El AI analiza tu relato, identifica qué datos ya tienes y pregunta solo lo que falta, de forma natural.

| Si no diste... | Pregunta |
|:---|---|
| **Empresa** | "¿Sabes el nombre de la empresa? Si no lo sabes, dime el rubro y te ayudo a encontrarla." |
| **Fecha** | "¿Cuándo pasó? Si no sabes el día exacto, dime aproximadamente (mes y año)." |
| **Producto** | "¿Qué producto o servicio contrataste exactamente?" |
| **Solicitud** | "¿Qué esperas? ¿Reembolso, cambio, reparación, indemnización?" |

### ✍️ Paso 3: Redacta y muestra el texto (para aprobación)

**Esta es la clave de la skill.** El AI redacta un texto formal basado en lo que contaste y te lo muestra para que lo apruebes:

> 📝 **Esto es lo que voy a poner en el reclamo. Revísalo:**
>
> **Descripción:** *[texto redactado por el AI]*<br>
> **Solicitud:** *[lo que pides]*<br>
> **Monto:** $xxx
>
> ¿Está bien así o quieres cambiar algo?

Tú puedes decir *"cambia esto"*, *"agrégale tal cosa"*. El AI itera hasta que digas *"está bien"*.

### 🤖 Paso 4: Automatiza el proceso

El AI abre el navegador, inicia sesión con tus credenciales, navega el portal de SERNAC y completa el formulario con los datos que aprobaste — mientras te explica cada paso.

### ✅ Paso 5: Resultado

Te entrega el **número de folio** del reclamo y te explica qué sigue:

> ✅ **Reclamo enviado exitosamente**
> **Folio:** R2026W11298159
> **Empresa:** Phoenix
> **Monto reclamado:** $5.000.000
>
> SERNAC se contactará con la empresa para iniciar la mediación.

---

## 📋 Ejemplo real

El primer reclamo se hizo con esta skill el **26 de julio de 2026**:

| Dato | Valor |
|------|-------|
| 🏢 **Empresa** | Phoenix (servicio de cobranza) |
| 📂 **Categoría** | No me hostiguen (Cobranzas) |
| 📅 **Fecha del incidente** | Sábado 25 de julio 2026 |
| 📝 **Problema** | Hostigamiento telefónico reiterado sin respetar plazo mínimo de 1 mes |
| 💰 **Solicitud** | $5.000.000 por daños psicológicos |
| ✅ **Folio asignado** | **`R2026W11298159`** |
| ⏱️ **Tiempo total** | ~3 minutos (conversación + automatización) |

---

## 📋 Datos que necesitas tener a mano

| Dato | Ejemplo | Obligatorio |
|------|---------|:-----------:|
| RUT | `11.111.111-1` (con guión y DV) | ✅ |
| Clave ClaveÚnica | Tu contraseña | ✅ |
| Nombre de la empresa | "Phoenix", "Entel", "Banco Estado" | ✅ |
| Fecha del problema | 25/07/2026 | ✅ |
| Producto/Servicio | "Celular Samsung", "Plan internet" | ✅ |
| Descripción | Lo que pasó (con detalles) | ✅ |
| Solicitud | Reembolso, cambio, indemnización | ✅ |
| Monto (si aplica) | $5.000.000 | Opcional |
| Documentos | Boleta, contrato, capturas | Opcional |

> 💡 **¿No tienes ClaveÚnica?** Crea una cuenta "Clave SERNAC" con tu correo en el portal. La skill también lo cubre.

---

## 👨‍💻 Para desarrolladores

### Script Playwright autónomo

Si quieres ejecutar la automatización sin un AI assistant:

```bash
mkdir sernac-bot && cd sernac-bot
npm init -y
npm install playwright
npx playwright install chromium
```

```javascript
// sernac-automation.js
const { chromium } = require('playwright');
// ... (ver el script completo en .agents/skills/sernac-reclamo/SKILL.md)
```

> ⚠️ ClaveÚnica puede pedir Captcha o 2FA. Usa `headless: false` para sesiones interactivas.

---

## 📁 Estructura del repositorio

```
📦 sernac-skill
├── 📄 README.md                    ← Este archivo
├── 📄 .gitignore
├── 📄 package.json                 ← Metadata del skill
└── 📁 .agents/
    └── 📁 skills/
        └── 📁 sernac-reclamo/
            ├── 📄 SKILL.md         ← 🧠 La skill (el corazón)
            └── 📄 README.md        ← README interno
```

---

## ⚖️ Consideraciones legales

| Principio | Regla |
|-----------|-------|
| 🔐 **Datos sensibles** | RUT y ClaveÚnica = identidad digital nacional. Extremo cuidado |
| 👤 **Uso personal** | Para que consumidores chilenos ejerzan sus derechos |
| ⚖️ **Veracidad** | El reclamo es una gestión legal. Datos veraces |
| 🚦 **Rate limiting** | Máximo 1-2 intentos/min. Respeta servidores públicos |
| 🚫 **No abuses** | No uses para spam o ataques de fuerza bruta |

> ⚠️ Esta skill es para que **TÚ** hagas tu reclamo. No para hacer reclamos en nombre de terceros sin consentimiento.

---

## 🔗 Links oficiales

| Recurso | Link |
|---------|------|
| 🌐 SERNAC | [sernac.cl](https://www.sernac.cl) |
| 🔑 Portal del Consumidor | [sernac.cl/app/consumidor](https://www.sernac.cl/app/consumidor/) |
| 🆔 ClaveÚnica | [claveunica.gob.cl](https://claveunica.gob.cl) |
| 🔄 Recuperar ClaveÚnica | [recuperar.claveunica.gob.cl](https://recuperar.claveunica.gob.cl) |
| 📞 Teléfono SERNAC | `800 700 100` (gratuito nacional) |

---

## 🤝 Contribuir

¿Los selectores del sitio cambiaron? ¿Se te ocurre una mejora?

1. Haz [fork](https://github.com/goviedodev/sernac-skill/fork) del repo
2. Crea tu rama: `git checkout -b mi-mejora`
3. Actualiza `SKILL.md`
4. Commit y push
5. Abre un [Pull Request](https://github.com/goviedodev/sernac-skill/pulls)

---

## ⭐ Apoya el proyecto

Si esta skill te sirvió, **dale estrella al repo** ⭐ para que más personas la encuentren.

---

<p align="center">
  <sub>Hecho con ❤️ para los consumidores chilenos</sub><br>
  <sub>
    <a href="https://github.com/goviedodev/sernac-skill">github.com/goviedodev/sernac-skill</a> •
    <strong>v1.1.0</strong> •
    Julio 2026 •
    <a href="https://opensource.org/licenses/MIT">MIT License</a>
  </sub>
</p>
