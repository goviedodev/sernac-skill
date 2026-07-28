// Experimento: ¿el portal SERNAC reacciona distinto cuando, DESPUÉS de un login humano
// real, es un script el que llena el formulario? No hay forma de responder esto
// razonando — se responde probando y mirando qué aparece en pantalla.
//
// Mismo principio que descubrir.js: el navegador se abre, llega hasta ClaveÚnica y se
// detiene ahí. La persona escribe su RUT y su clave en la página REAL de ClaveÚnica —
// este script no las ve ni las toca. Recién cuando vuelve a sernac.cl, el script
// retoma solo.
//
// Este script LLENA los campos con datos de prueba, bien marcados como tales, pero
// NUNCA clickea el botón final de envío — eso decide hacerlo (o no) la persona, a mano,
// mirando el navegador que queda abierto. No se manda ningún reclamo real como parte de
// este experimento.
//
//   node fill_form.js "Telecomunicaciones"
//   node fill_form.js "Movistar"              ← también acepta una empresa o descripción libre
//
// Requiere UNA pista de mercado (el nombre exacto, la etiqueta visible, o algo como una
// empresa/descripción — ver identificarMercado en portal.js); no recorre todos como
// descubrir.js, porque llenar de prueba varios mercados en la misma sesión no aporta más
// señal sobre detección de bot.

const { chromium } = require("playwright");
const {
  MERCADOS,
  CAPTURAS,
  log,
  slug,
  identificarMercado,
  verificarPantalla,
  volcar,
  crearRegistrador,
  crearIntentador,
  abrirMercado,
  loginYHastaCategorias,
} = require("./portal");

const MARCA_PRUEBA =
  "*** PRUEBA AUTOMATIZADA — NO ES UN RECLAMO REAL. NO PROCESAR. " +
  "Generado por fill_form.js para verificar detección de automatización. ***";

const ESPERA_INSPECCION = 2 * 60 * 1000; // tiempo para que la persona revise antes de cerrar

const pasos = [];
const pantallasGlobal = {};

/**
 * Valor de prueba según el tipo de campo. Nunca reemplaza un valor que el portal ya
 * trajo prellenado (datos reales de la sesión de ClaveÚnica de la persona) — solo
 * completa lo que está vacío.
 */
function valorDePrueba(campo) {
  if (campo.tag === "textarea") return MARCA_PRUEBA;
  if (campo.tag === "select") return null; // se maneja aparte: elige una opción real
  if (campo.type === "email") return "prueba@ejemplo.cl";
  if (campo.type === "tel") return "912345678";
  if (campo.type === "number") return "1";
  if (campo.type === "checkbox" || campo.type === "radio") return null; // no se tocan
  return "PRUEBA";
}

function selectorDe(campo) {
  if (campo.id) return `#${CSS_escape(campo.id)}`;
  if (campo.name) return `[name="${campo.name}"]`;
  return null;
}

// Node no tiene `CSS.escape` fuera del navegador; los ids de formularios web rara vez
// traen caracteres especiales, pero por si acaso se escapan los más comunes a mano.
function CSS_escape(id) {
  return id.replace(/([ #.;,:!?'"()\[\]{}])/g, "\\$1");
}

/**
 * Llena los campos vacíos de la pantalla actual con datos de prueba. Devuelve cuántos
 * campos tocó y cuáles saltó (por no tener selector estable, o por venir prellenados).
 */
async function llenarPrueba(page, campos) {
  const tocados = [];
  const saltados = [];

  for (const campo of campos) {
    const selector = selectorDe(campo);
    if (!selector) {
      saltados.push({ ...campo, motivo: "sin id ni name para armar un selector estable" });
      continue;
    }

    const locator = page.locator(selector).first();
    if ((await locator.count()) === 0) {
      saltados.push({ ...campo, motivo: "el selector no matcheó nada en pantalla" });
      continue;
    }

    try {
      if (campo.tag === "select") {
        const opciones = (campo.opciones || []).filter((o) => o.value);
        if (opciones.length === 0) {
          saltados.push({ ...campo, motivo: "select sin opciones reales" });
          continue;
        }
        await locator.selectOption(opciones[0].value);
        tocados.push({ ...campo, valor: opciones[0].texto });
        continue;
      }

      if (campo.type === "checkbox" || campo.type === "radio") {
        saltados.push({ ...campo, motivo: "checkbox/radio: no se tocan en este experimento" });
        continue;
      }

      const actual = await locator.inputValue().catch(() => "");
      if (actual && actual.trim() !== "") {
        saltados.push({ ...campo, motivo: "ya venía prellenado por el portal", valor_previo: actual });
        continue;
      }

      const valor = valorDePrueba(campo);
      await locator.fill(valor);
      tocados.push({ ...campo, valor });
    } catch (error) {
      saltados.push({ ...campo, motivo: `fill falló: ${error.message.split("\n")[0]}` });
    }
  }

  return { tocados, saltados };
}

/**
 * Busca (sin clickear) el botón que enviaría el reclamo de verdad, y cualquier señal de
 * que el portal reaccionó distinto al llenado automatizado: captcha nuevo, mensaje de
 * error/bloqueo, o el propio botón de envío deshabilitado.
 */
async function observarSenales(page) {
  const enviar = page
    .locator(
      'button:has-text("Enviar"), button:has-text("Ingresar reclamo"), ' +
        'button[type="submit"], input[type="submit"]'
    )
    .first();

  const hayBotonEnviar = (await enviar.count()) > 0;
  const botonEnviarTexto = hayBotonEnviar ? (await enviar.innerText().catch(() => "")).trim() : null;
  const botonEnviarHabilitado = hayBotonEnviar ? await enviar.isEnabled().catch(() => null) : null;

  const hayCaptcha = await page
    .locator('iframe[src*="recaptcha"], iframe[src*="captcha"], .g-recaptcha, [class*="captcha" i]')
    .count();

  const textoPantalla = await page.evaluate(() => document.body.innerText).catch(() => "");
  const posibleBloqueo = /bloque|sospech|verificar que no.*robot|actividad inusual|error inesperado/i.test(
    textoPantalla
  );

  return { hayBotonEnviar, botonEnviarTexto, botonEnviarHabilitado, hayCaptcha, posibleBloqueo };
}

async function main() {
  const sinPantalla = verificarPantalla();
  if (sinPantalla) return sinPantalla;

  const pista = process.argv[2];
  if (!pista) {
    return {
      ok: false,
      motivo: "falta una pista de mercado",
      detalle:
        `Uso: node fill_form.js "<mercado o empresa>". Mercados conocidos: ` +
        MERCADOS.map((m) => m.etiqueta).join(", "),
    };
  }

  const mercado = identificarMercado(pista);
  if (!mercado) {
    return {
      ok: false,
      motivo: `no se identificó ningún mercado para "${pista}"`,
      detalle: `Mercados conocidos: ${MERCADOS.map((m) => m.etiqueta).join(", ")}`,
    };
  }

  const registrar = crearRegistrador(pasos);
  const intentar = crearIntentador(registrar);
  const browser = await chromium.launch({ headless: false, slowMo: 60 });
  const page = await browser.newPage();
  const pantallas = pantallasGlobal;

  try {
    const llego = await loginYHastaCategorias(page, pantallas, intentar, registrar);
    if (!llego.ok) return llego;

    const abrio = await intentar(page, `abrir "${mercado.etiqueta}"`, () => abrirMercado(page, mercado));

    if (!abrio) {
      pantallas.formulario = await volcar(page, `06-sin-formulario-${slug(mercado.etiqueta)}`);
      return { ok: false, motivo: "no se pudo abrir el formulario del mercado" };
    }

    pantallas.formulario_antes = await volcar(page, `06-antes-${slug(mercado.etiqueta)}`);
    log(`\n  Formulario: ${pantallas.formulario_antes.campos.length} campos encontrados\n`);

    log("─".repeat(68));
    log(`  ${MARCA_PRUEBA}`);
    log("─".repeat(68) + "\n");

    const { tocados, saltados } = await llenarPrueba(page, pantallas.formulario_antes.campos);
    registrar("llenado de prueba", "ok", { tocados: tocados.length, saltados: saltados.length });
    log(`  Campos llenados: ${tocados.length} · saltados: ${saltados.length}\n`);

    await page.waitForTimeout(1500);
    pantallas.formulario_despues = await volcar(page, `07-despues-${slug(mercado.etiqueta)}`);

    const senales = await observarSenales(page);
    registrar("observación de señales de bot-detection", "ok", senales);

    log("─".repeat(68));
    log("  Señales observadas (nada de esto se clickeó):");
    log(`    Botón de envío visible: ${senales.hayBotonEnviar} ("${senales.botonEnviarTexto ?? "—"}")`);
    log(`    Botón de envío habilitado: ${senales.botonEnviarHabilitado}`);
    log(`    Elementos de captcha en pantalla: ${senales.hayCaptcha}`);
    log(`    Texto sugiere bloqueo/sospecha: ${senales.posibleBloqueo}`);
    log("─".repeat(68));
    log(`\n  NO se envía nada. Quedan ${ESPERA_INSPECCION / 60000} minutos para que revises`);
    log("  el navegador a mano. Si querés enviarlo de verdad, hacelo vos con un clic;");
    log("  si no, cerrá la pestaña o esperá a que el script cierre solo.\n");

    await page.waitForTimeout(ESPERA_INSPECCION);

    return { ok: true, tocados, saltados, senales };
  } catch (error) {
    registrar("error inesperado", "falla", { detalle: error.message });
    return { ok: false, motivo: error.message };
  } finally {
    log("\nCerrando el navegador (no se clickeó ningún envío)…");
    await browser.close();
  }
}

// No usar process.exit() acá: con un JSON grande corta la escritura a stdout antes de
// que el pipe termine de flushear (ver mismo comentario en descubrir.js/submit_reclamo.js).
main()
  .then((resultado) => {
    process.stdout.write(
      JSON.stringify({ ...resultado, pasos, pantallas: pantallasGlobal, capturas_en: CAPTURAS }, null, 2)
    );
    process.exitCode = resultado && resultado.ok ? 0 : 1;
  })
  .catch((error) => {
    process.stdout.write(JSON.stringify({ ok: false, motivo: error.message, pasos }, null, 2));
    process.exitCode = 1;
  });
