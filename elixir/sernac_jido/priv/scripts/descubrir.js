// Descubrimiento de la estructura real del portal SERNAC.
//
// El SKILL.md tiene verificados los pasos hasta la pantalla de categorías, pero los
// selectores del formulario están anotados como "observados visualmente, no se
// verificaron los name/ID exactos". Este script no adivina: recorre lo verificado y
// después vuelca la estructura real de cada pantalla, para poder escribir el llenado
// del formulario con selectores ciertos.
//
// NUNCA recibe ni manipula credenciales: abre el navegador, te deja en la pantalla de
// ClaveÚnica y espera a que vuelvas autenticado. El RUT y la clave los escribís vos,
// en el navegador real.
//
// Después del login, recorre TODAS las categorías de la cuadrícula (o el subconjunto
// pedido) en una sola sesión: entra a cada una, inventaria su formulario, y vuelve a la
// cuadrícula para seguir con la próxima. No hace falta que la persona elija una — ya no
// hay una segunda pausa humana.
//
// stdout = solo el JSON del resultado (lo consume Sernac.Browser.Bridge)
// stderr = progreso legible para la persona que está mirando la terminal
//
//   node descubrir.js
//   node descubrir.js "Telecomunicaciones,Salud"   ← limita a esas categorías

const { chromium } = require("playwright");
const path = require("path");
const fs = require("fs");
const { inventario } = require("./inventario");

const PORTAL = "https://www.sernac.cl/portal/617/w3-propertyvalue-518.html";
const ESPERA_HUMANO = 5 * 60 * 1000; // login y captcha los resuelve la persona
const ESPERA_CORTA = 15 * 1000;
const CAPTURAS = path.join(__dirname, "capturas");

// Categorías tal como las lista el SKILL.md (sección "Mercados / Categorías de reclamo").
// El texto real en pantalla puede venir recortado o con otra tilde: coincide/1 compara
// normalizado y en ambas direcciones, no exige que sea idéntico.
const CATEGORIAS = [
  "No me hostiguen (Cobranzas)",
  "Incumplimiento de contrato",
  "Productos financieros",
  "Telecomunicaciones",
  "Servicios básicos",
  "Comercio/Retail",
  "Automotriz",
  "Turismo",
  "Salud",
  "Educación",
  "Vivienda",
  "Otros",
];

const log = (msg) => process.stderr.write(`${msg}\n`);

const normalizar = (s) =>
  (s || "")
    .toLowerCase()
    .normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "")
    .trim();

const coincide = (texto, categoria) => {
  const a = normalizar(texto);
  const b = normalizar(categoria);
  return a.length > 0 && b.length > 0 && (a.includes(b) || b.includes(a));
};

const slug = (texto) =>
  normalizar(texto)
    .replace(/[^a-z0-9]+/g, "-")
    .replace(/(^-|-$)/g, "");

const pasos = [];
// A nivel de módulo para que el reporte final se emita aunque main() termine por error.
const pantallasGlobal = {};

function registrar(nombre, estado, extra = {}) {
  pasos.push({ paso: nombre, estado, ...extra });
  log(`${estado === "ok" ? "✓" : "✗"} ${nombre}${extra.detalle ? ` — ${extra.detalle}` : ""}`);
}

async function capturar(page, nombre) {
  try {
    fs.mkdirSync(CAPTURAS, { recursive: true });
    const archivo = path.join(CAPTURAS, `${nombre}.png`);
    await page.screenshot({ path: archivo, fullPage: true });
    return archivo;
  } catch {
    return null;
  }
}

async function volcar(page, nombre) {
  const datos = await inventario(page);
  const captura = await capturar(page, nombre);
  return { url: page.url(), captura, ...datos };
}

/**
 * Ejecuta un paso ya verificado en el SKILL.md. Si falla, no aborta: deja registrada
 * la falla junto con el inventario de la pantalla, que es justamente lo que necesitamos
 * para corregir el selector.
 */
async function intentar(page, nombre, accion) {
  try {
    await accion();
    registrar(nombre, "ok", { url: page.url() });
    return true;
  } catch (error) {
    registrar(nombre, "falla", { detalle: error.message.split("\n")[0] });
    return false;
  }
}

/**
 * Sale del formulario de una categoría y espera a que la cuadrícula de categorías
 * vuelva a estar en pantalla, para poder seguir con la próxima. No asume un selector
 * fijo de "volver" (el portal es dinámico): si hay un botón con ese tipo de texto lo usa,
 * y si no, recurre a la navegación del historial del navegador.
 */
async function volverACategorias(page, textosConocidos) {
  const boton = page
    .locator(
      'button:has-text("Volver"), a:has-text("Volver"), ' +
        'button:has-text("Atrás"), a:has-text("Atrás"), ' +
        'button:has-text("Cancelar"), a:has-text("Cancelar")'
    )
    .first();

  if (await boton.count()) {
    await boton.click();
  } else {
    await page.goBack();
  }

  // Se espera por el texto REAL que ya vimos en la cuadrícula (no el nombre canónico
  // del SKILL.md, que puede venir recortado en pantalla) — es la señal de que volvimos.
  await page.waitForFunction(
    (textos) => textos.some((t) => document.body.innerText.includes(t)),
    textosConocidos,
    { timeout: ESPERA_CORTA }
  );
  await page.waitForTimeout(500);
}

/**
 * El navegador tiene que ser visible: la persona escribe ahí su RUT y su clave. Sin
 * sesión gráfica no hay forma de seguir, y conviene decirlo antes de que Playwright
 * escupa su volcado de error, que no orienta sobre qué hacer.
 */
function verificarPantalla() {
  if (process.env.DISPLAY || process.env.WAYLAND_DISPLAY) return null;

  return {
    ok: false,
    motivo: "sin_pantalla",
    detalle:
      "No hay sesión gráfica en esta terminal (falta $DISPLAY). El navegador tiene que " +
      "ser visible para que escribas tu RUT y tu clave.",
  };
}

async function main() {
  const sinPantalla = verificarPantalla();
  if (sinPantalla) return sinPantalla;

  const browser = await chromium.launch({ headless: false, slowMo: 250 });
  const page = await browser.newPage();
  const pantallas = pantallasGlobal;

  try {
    log("\nAbriendo el portal del SERNAC…\n");
    await page.goto(PORTAL, { waitUntil: "domcontentloaded" });
    registrar("abrir portal", "ok", { url: page.url() });

    const entro = await intentar(page, 'clic en "Ingresa"', async () => {
      await page.click('a[href*="sernac.cl/app/consumidor"]', { timeout: ESPERA_CORTA });
      await page.waitForURL("**/app/consumidor/**", { timeout: ESPERA_CORTA });
    });

    if (!entro) {
      pantallas.portal = await volcar(page, "01-portal");
      return { ok: false, motivo: "no se encontró el acceso al portal del consumidor" };
    }

    await intentar(page, 'clic en "ClaveÚnica"', async () => {
      await page.click("#btnClaveUnica", { timeout: ESPERA_CORTA });
      await page.waitForURL("**/claveunica.gob.cl/**", { timeout: ESPERA_CORTA });
    });

    // ── Acá se detiene la automatización: las credenciales las escribe la persona ──
    log("\n" + "─".repeat(68));
    log("  Escribí tu RUT y tu clave EN EL NAVEGADOR que se abrió.");
    log("  Este script no ve ni guarda tus credenciales.");
    log("  Resolvé el captcha o el código 2FA si aparecen.");
    log(`  Te espero hasta ${ESPERA_HUMANO / 60000} minutos…`);
    log("─".repeat(68) + "\n");

    try {
      await page.waitForURL("**/www.sernac.cl/**", { timeout: ESPERA_HUMANO });
      registrar("login ClaveÚnica (hecho por la persona)", "ok", { url: page.url() });
    } catch {
      registrar("login ClaveÚnica", "falla", { detalle: "no se volvió a sernac.cl a tiempo" });
      pantallas.login = await volcar(page, "02-login");
      return { ok: false, motivo: "el login no se completó" };
    }

    await page.waitForTimeout(3000);
    pantallas.dashboard = await volcar(page, "03-dashboard");

    // Pasos del dashboard: verificados en SKILL.md, pero por texto visible (frágil).
    // Si alguno falla, el inventario del dashboard ya quedó guardado arriba.
    await intentar(page, 'clic en "Reclamo"', async () => {
      await page.click('button:has-text("Reclamo")', { timeout: ESPERA_CORTA });
      await page.waitForTimeout(2000);
    });

    await intentar(page, 'clic en "Ingresar"', async () => {
      await page.click('button:has-text("Ingresar")', { timeout: ESPERA_CORTA });
      await page.waitForTimeout(2000);
    });

    await intentar(page, 'aceptar términos', async () => {
      await page.click('button:has-text("Acepto y continuar")', { timeout: ESPERA_CORTA });
      await page.waitForTimeout(2000);
    });

    pantallas.categorias = await volcar(page, "04-categorias");
    log(`\n  Categorías: ${pantallas.categorias.clickeables.length} elementos clickeables\n`);

    const filtro = process.argv[2]
      ? process.argv[2].split(",").map((s) => s.trim()).filter(Boolean)
      : null;

    const objetivo = filtro
      ? CATEGORIAS.filter((cat) => filtro.some((f) => coincide(cat, f)))
      : CATEGORIAS;

    // Empareja cada categoría objetivo con lo que realmente aparece clickeable en
    // pantalla: el texto exacto puede venir recortado o con otra tilde (coincide/1
    // compara normalizado y en ambas direcciones).
    const aVisitar = objetivo
      .map((categoria) => ({
        categoria,
        clic: pantallas.categorias.clickeables.find((c) => coincide(c.texto, categoria)),
      }))
      .filter((c) => c.clic);

    const sinEncontrar = objetivo.filter((cat) => !aVisitar.some((v) => v.categoria === cat));
    if (sinEncontrar.length > 0) {
      log(`  No aparecen en pantalla: ${sinEncontrar.join(", ")}\n`);
    }

    log(`  Recorriendo ${aVisitar.length} categoría(s)…\n`);
    pantallas.formularios = {};

    for (const { categoria, clic } of aVisitar) {
      log(`─ ${categoria} ${"─".repeat(Math.max(0, 60 - categoria.length))}`);

      const abrio = await intentar(page, `abrir "${categoria}"`, async () => {
        await page.click(`:text-is(${JSON.stringify(clic.texto)})`, { timeout: ESPERA_CORTA });
        await page.waitForSelector("textarea", { timeout: ESPERA_CORTA });
        await page.waitForTimeout(1000);
      });

      if (abrio) {
        pantallas.formularios[categoria] = await volcar(page, `05-formulario-${slug(categoria)}`);
        log(`    ${pantallas.formularios[categoria].campos.length} campos encontrados\n`);
      } else {
        pantallas.formularios[categoria] = await volcar(page, `05-sin-formulario-${slug(categoria)}`);
      }

      const volvio = await intentar(page, `volver a categorías desde "${categoria}"`, () =>
        volverACategorias(
          page,
          aVisitar.map((v) => v.clic.texto)
        )
      );

      if (!volvio) {
        log("\n  No se pudo volver a la pantalla de categorías: se corta acá el recorrido.\n");
        break;
      }
    }

    return { ok: true };
  } catch (error) {
    registrar("error inesperado", "falla", { detalle: error.message });
    return { ok: false, motivo: error.message };
  } finally {
    log("\nCerrando el navegador…");
    await browser.close();
  }
}

main()
  .then((resultado) => {
    process.stdout.write(
      JSON.stringify({ ...resultado, pasos, pantallas: pantallasGlobal, capturas_en: CAPTURAS }, null, 2)
    );
    process.exit(resultado && resultado.ok ? 0 : 1);
  })
  .catch((error) => {
    process.stdout.write(JSON.stringify({ ok: false, motivo: error.message, pasos }, null, 2));
    process.exit(1);
  });
