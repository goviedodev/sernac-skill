# 🏛️ SERNAC Reclamo — Skill para AI Coding Assistants

> Automatiza la presentación de **Reclamos ante el SERNAC** (Servicio Nacional del Consumidor de Chile) usando tu AI coding assistant favorito.

---

## 📦 ¿Qué incluye esta skill?

Una **skill portable** que cualquier AI coding assistant (Claude Code, Cline, OpenCode, Cursor, Windsurf, Freebuff, etc.) puede cargar para:

1. Conversar contigo de forma natural para entender tu problema
2. Redactar el texto del reclamo y **mostrártelo para que lo apruebes o edites**
3. **Pedirte tu RUT** (cada persona ingresa el suyo — no hay RUT fijo)
4. Iniciar sesión automáticamente con **tu ClaveÚnica** en el portal de SERNAC
5. Navegar por el portal: Reclamo → Ingresar → Aceptar términos
6. Guiarte paso a paso mientras completa el formulario
7. Enviar el reclamo y mostrarte el **número de folio** de confirmación

---

## 🚀 Instalación

### Claude Code

```bash
# Opción 1: Desde este repositorio GitHub (recomendado)
npx skills add goviedodev/sernac-skill --yes

# Opción 2: Desde directorio local
git clone https://github.com/goviedodev/sernac-skill.git
cd sernac-skill
npx skills add . --list
npx skills add . --skill sernac-reclamo --yes
```

### OpenCode

Copia el archivo `.agents/skills/sernac-reclamo/SKILL.md` a tu carpeta de reglas:

```bash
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
skill("sernac-reclamo")
```

### Manual (universal)

Incluye esto al inicio de tu conversación con el AI:

```
Tienes acceso a las instrucciones en [ruta]/SKILL.md.
Léelas y síguelos para ayudarme con mi reclamo en SERNAC.
```

---

## 🗣️ Cómo funciona (experiencia de usuario)

Cuando cargues la skill y le digas al AI "quiero hacer un reclamo", esto es lo que pasará:

### Paso 1: Te pregunta qué pasó 🎤

> "Cuéntame qué pasó, ¿cuál es el problema que tuviste?"

Tú cuentas tu problema con tus propias palabras, como si hablaras con un asistente.

### Paso 2: Pregunta solo lo que falte ❓

El AI revisa si faltan datos (empresa, fecha, etc.) y pregunta uno por uno de forma natural.

### Paso 3: Redacta el reclamo y te lo muestra para aprobación ✍️

**Esta es la parte clave.** El AI NO envía nada sin tu aprobación. Te va a mostrar algo como:

> "Esto es lo que voy a poner en el reclamo. Revísalo y dime si quieres cambiar algo:
>
> 📝 **Descripción del problema:**
> *[texto redactado por el AI basado en lo que contaste]*
>
> 📋 **Solicitud:**
> *[lo que pides: reembolso, indemnización, etc.]*
>
> 💰 **Monto reclamado:** $xxx
>
> ¿Está bien así? ¿Quieres que ajuste algo?"

Tú puedes decir "cambia esto", "agrégale tal cosa", y el AI ajusta. Solo cuando tú digas "está bien", continúa.

### Paso 4: Automatiza el proceso 🤖

El AI abre el navegador, inicia sesión con tu ClaveÚnica, navega el portal y completa el formulario con los datos que aprobaste — todo mientras te va explicando lo que hace.

### Paso 5: Te da el resultado ✅

Te entrega el **número de folio** del reclamo y te explica qué sigue.

---

## 📋 Datos que necesitas tener a mano

| Dato | Ejemplo | ¿Obligatorio? |
|------|---------|---------------|
| RUT | `11.111.111-1` (con guión y DV) | ✅ Sí |
| Clave ClaveÚnica | La del usuario | ✅ Sí |
| Empresa/Proveedor | Nombre de la empresa | ✅ Sí |
| Fecha del incidente | 25/07/2026 | ✅ Sí |
| Descripción del problema | Lo que pasó | ✅ Sí |
| Qué solución esperas | Reembolso, cambio, indemnización | ✅ Sí |
| Producto/Servicio | Lo que compraste o contrataste | ✅ Sí |
| Monto (si aplica) | $5.000.000 | Depende |

> 💡 **¿No tienes ClaveÚnica?** También puedes crear una cuenta directo en SERNAC ("Clave SERNAC") con tu correo electrónico. La skill cubre ambas opciones, pero ClaveÚnica es más rápida porque ya la mayoría de los chilenos la tiene.

---

## 👨‍💻 Para desarrolladores: Script Playwright

Si quieres ejecutar la automatización directamente sin un AI assistant, la skill incluye un script base en **Playwright** (Node.js):

```bash
mkdir sernac-bot && cd sernac-bot
npm init -y
npm install playwright
npx playwright install chromium
node sernac-automation.js 11.111.111-1 tu-clave
```

> ⚠️ ClaveÚnica puede pedir Captcha o 2FA. Si pasa, usa `headless: false` para ver el navegador e interactuar manualmente.

Este repo también incluye una implementación más completa en `elixir/sernac_jido/`: una
app Phoenix con LiveView + LLM que conversa, redacta el reclamo y lo deja aprobado, y un
comando (`mix sernac.presentar`) que corre la automatización de Playwright de verdad
sobre ese texto ya aprobado. Ver [`elixir/sernac_jido/README.md`](elixir/sernac_jido/README.md)
para instalarla y correrla en tu propia máquina.

---

## 🚫 ¿Por qué no hay una versión web pública hosteada?

Sería más cómodo publicar esto en un servidor y que cualquiera lo use desde una URL, sin
instalar nada — pero la parte que automatiza el portal **no puede correr ahí** sin
comprometer algo que no vale la pena comprometer:

- La automatización necesita abrir un navegador visible y que una persona escriba su RUT
  y su ClaveÚnica en él. En un servidor no hay a quién mostrarle esa ventana — la única
  forma de que "funcione para cualquiera" sería que el servidor capturara el usuario y la
  clave de cada visitante para loguearse por ellos.
- ClaveÚnica es la identidad digital nacional de Chile (SII, Registro Civil, Fonasa,
  bancos). Un servidor que la recibe y la reenvía a un agente automatizado, aunque sea con
  buena intención, es estructuralmente lo mismo que un sitio de phishing: junta usuario y
  clave de un sistema estatal para actuar en nombre de la persona. Una sola brecha (una
  inyección, un log mal configurado, una dependencia comprometida) expondría la identidad
  completa de todos los que lo hayan usado — no solo su reclamo SERNAC. Automatizar ese
  login a nombre de terceros y a escala tampoco respeta los términos del portal ni de
  ClaveÚnica.

Por eso el diseño, tanto acá como en `elixir/sernac_jido/`, mantiene la automatización
corriendo **en la máquina de cada persona**, con su propia sesión gráfica: las
credenciales nunca salen de ahí ni tocan un servidor central. Para que le sirva a
cualquiera, no solo a quien tiene la máquina donde corre, cada persona corre su propia
instancia local siguiendo estos mismos pasos — empaquetar esto como un CLI instalable
(`npx ...`) para bajar esa fricción es un paso pendiente, no algo que exista todavía.

---

## 📁 Estructura del repositorio

```
sernac-skill/
├── README.md                              ← Este archivo (instrucciones de instalación)
├── .gitignore
├── package.json                           ← Metadata del skill
└── .agents/
    └── skills/
        └── sernac-reclamo/
            ├── SKILL.md                   ← 🧠 La skill principal (el corazón del proyecto)
            └── README.md                  ← README interno de la skill
```

---

## ⚖️ Consideraciones legales y éticas

| Principio | Regla |
|-----------|-------|
| 🔐 **Datos sensibles** | RUT y ClaveÚnica son identidad digital nacional. Trátalos con extremo cuidado |
| 👤 **Uso personal** | Diseñada para que consumidores chilenos ejerzan sus derechos |
| ⚖️ **Veracidad** | Cada reclamo es una gestión legal. Los datos deben ser veraces |
| 🚦 **Rate limiting** | Máximo 1-2 intentos por minuto. Respeta los servidores públicos |
| 📝 **No abuses** | No uses para spam, fuerza bruta, o pruebas de carga |

**⚠️ Importante:** Esta skill está diseñada para que **TÚ** (el usuario afectado) hagas tu reclamo. No la uses para hacer reclamos en nombre de otros sin su consentimiento explícito.

---

## 🔗 Links oficiales

| Recurso | URL |
|---------|-----|
| 🌐 **SERNAC** | https://www.sernac.cl |
| 🔑 **Portal del Consumidor** | https://www.sernac.cl/app/consumidor/ |
| 🆔 **ClaveÚnica** | https://claveunica.gob.cl |
| 🔄 **Recuperar ClaveÚnica** | https://recuperar.claveunica.gob.cl |
| 📞 **Teléfono SERNAC** | `800 700 100` (gratuito nacional) |

---

## 🤝 Contribuir

¿Encontraste un error? ¿Los selectores del sitio cambiaron? ¿Quieres mejorar algo?

1. Haz fork del repo
2. Crea tu rama: `git checkout -b mi-mejora`
3. Actualiza los selectores o instrucciones en `SKILL.md`
4. Haz commit y push
5. Abre un Pull Request

---

## 📄 Licencia

MIT — Haz lo que quieras, pero úsalo con responsabilidad.

---

> **Versión**: 1.1.0 | **Actualización**: Julio 2026 | **Repo**: [github.com/goviedodev/sernac-skill](https://github.com/goviedodev/sernac-skill)
