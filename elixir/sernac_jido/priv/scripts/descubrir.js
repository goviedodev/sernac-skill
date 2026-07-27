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
// stdout = solo el JSON del resultado (lo consume Sernac.Browser.Bridge)
// stderr = progreso legible para la persona que está mirando la terminal
//
//   node descubrir.js

const { chromium } = require("playwright");
const path = require("path");
const fs = require("fs");
const { inventario } = require("./inventario");

const PORTAL = "https://www.sernac.cl/portal/617/w3-propertyvalue-518.html";
const ESPERA_HUMANO = 5 * 60 * 1000; // login, captcha y 2FA los resuelve la persona
const ESPERA_CORTA = 15 * 1000;
const CAPTURAS = path.join(__dirname, "capturas");

const log = (msg) => process.stderr.write(`${msg}\n`);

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

    // ── Segunda pausa: la categoría la elige la persona (depende de su caso) ──
    log("─".repeat(68));
    log("  Elegí en el navegador la categoría que corresponde a tu reclamo.");
    log("  Cuando se abra el formulario, anoto su estructura y termino.");
    log("─".repeat(68) + "\n");

    try {
      await page.waitForSelector("textarea", { timeout: ESPERA_HUMANO });
      await page.waitForTimeout(2000);
      registrar("formulario abierto", "ok", { url: page.url() });
      pantallas.formulario = await volcar(page, "05-formulario");
      log(`\n  Formulario: ${pantallas.formulario.campos.length} campos encontrados\n`);
    } catch {
      registrar("formulario", "falla", { detalle: "no apareció ningún textarea" });
      pantallas.formulario = await volcar(page, "05-sin-formulario");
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
