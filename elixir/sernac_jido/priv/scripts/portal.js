// Utilidades compartidas para navegar el portal SERNAC ya logueado.
//
// Las usan tanto descubrir.js (inventario de todas las categorías) como
// fill_form.js (experimento: llenar un formulario y ver si el portal reacciona distinto
// a un llenado automatizado). El login sigue siendo el mismo en los dos: la persona
// escribe su RUT y su clave en la página REAL de ClaveÚnica, este módulo nunca las ve.
//
// Cada script llamador tiene su propio arreglo `pasos` (para poder emitirlo aunque el
// script termine por error) — por eso `registrar`/`intentar` se arman con
// crearRegistrador/crearIntentador en vez de vivir acá con estado propio.

const path = require("path");
const fs = require("fs");
const { inventario } = require("./inventario");

const PORTAL = "https://www.sernac.cl/portal/617/w3-propertyvalue-518.html";
// Destino real al que lleva el botón "Ingresa" de la página pública — verificado a mano
// navegándolo directo. Ir acá de una evita depender del selector del botón en la portada
// (más frágil, es la página de marketing) para llegar al mismo lugar.
const PORTAL_CONSUMIDOR = "https://www.sernac.cl/app/consumidor/index.php?c=home&a=home";
const ESPERA_HUMANO = 5 * 60 * 1000; // login y captcha los resuelve la persona
const ESPERA_CORTA = 15 * 1000;
const CAPTURAS = path.join(__dirname, "capturas");

// Los 6 "mercados" reales de la cuadrícula de categorías, confirmados con el HTML real
// del portal (no son los 12 que listaba SKILL.md — cosas como "Turismo" o "Educación" no
// son categoría propia, caen dentro de "Otros" según su propio tooltip). Cada tarjeta es
// un <a name="linkMercados" data-item-name="...">, así que se clickea por ese atributo
// exacto — no por el texto visible, que es justo lo que fallaba antes (ver
// abrirMercado/2 más abajo).
//
// palabrasClave es un heurístico de conveniencia para identificar el mercado a partir de
// una empresa o de una descripción libre (p. ej. "Movistar" o "me hostigan por una
// deuda"), pensado para elegir rápido qué categoría probar en un experimento — NO es un
// clasificador certero. Ante un reclamo real, la persona sigue siendo quien confirma la
// categoría correcta en el portal.
const MERCADOS = [
  {
    dataItemName: "Cobranzas",
    etiqueta: "No me hostiguen cobranzas",
    ejemplo:
      "Ej: cuando le hostigan por una deuda ya pagada, que es de otra persona, que ya fue " +
      "notificada judicialmente o se encuentra en la Superintendencia de Insolvencia y Reemprendimiento.",
    palabrasClave: ["cobranza", "cobranzas", "deuda", "hostig", "cobro indebido", "casa de cobranza"],
  },
  {
    dataItemName: "Telecomunicaciones",
    etiqueta: "Telecomunicaciones",
    ejemplo: "Ej: telefonía fija, móvil, internet, TV cable, etc.",
    palabrasClave: [
      "movistar", "entel", "claro", "vtr", "wom", "gtd", "telefonica", "telefónica",
      "telefonia", "telefonía", "celular", "movil", "móvil", "internet", "tv cable", "fibra",
    ],
  },
  {
    dataItemName: "Financieros",
    etiqueta: "Tarjetas, créditos, seguros, etc.",
    ejemplo: "Ej: bancos, tarjetas bancarias, cajas de compensación, seguros, etc.",
    palabrasClave: [
      "banco", "bancaria", "tarjeta", "credito", "crédito", "seguro", "isapre", "afp",
      "caja de compensacion", "caja de compensación", "financiera", "prestamo", "préstamo",
    ],
  },
  {
    dataItemName: "Comercio",
    etiqueta: "Comercio, tiendas, supermercados",
    ejemplo: "Ej: grandes tiendas, minimercados, hipermercados, comercio en general.",
    palabrasClave: [
      "tienda", "supermercado", "retail", "falabella", "paris", "ripley", "lider", "líder",
      "jumbo", "hites", "mercado libre", "compra online",
    ],
  },
  {
    dataItemName: "Servicios básicos",
    etiqueta: "Servicios básicos",
    ejemplo: "Ej: empresas de electricidad, agua, gas.",
    palabrasClave: [
      "luz", "electricidad", "agua potable", "gas", "enel", "cge", "aguas andinas", "metrogas", "chilquinta",
    ],
  },
  {
    dataItemName: "Otros",
    etiqueta: "Otros",
    ejemplo: "Ej: instituciones de educación, empresas de entretención, turismo, etc.",
    palabrasClave: [
      "colegio", "universidad", "educacion", "educación", "turismo", "aerolinea", "aerolínea",
      "entretencion", "entretención", "hotel", "viaje",
    ],
  },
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

/**
 * Identifica a qué mercado corresponde una entrada libre: el nombre exacto
 * (`dataItemName`), la etiqueta visible, o una empresa/descripción suelta ("Movistar",
 * "me hostigan por una deuda"). Prioriza el match más específico: dataItemName exacto >
 * etiqueta > cantidad de palabras clave encontradas. Devuelve `null` si no hay ningún
 * indicio — mejor no adivinar a "Otros" en silencio que elegir mal.
 */
function identificarMercado(entrada) {
  const normalizada = normalizar(entrada);
  if (!normalizada) return null;

  const porNombreExacto = MERCADOS.find((m) => normalizar(m.dataItemName) === normalizada);
  if (porNombreExacto) return porNombreExacto;

  const porEtiqueta = MERCADOS.find((m) => coincide(m.etiqueta, entrada) || coincide(m.dataItemName, entrada));
  if (porEtiqueta) return porEtiqueta;

  const puntajes = MERCADOS.map((m) => ({
    mercado: m,
    puntaje: m.palabrasClave.filter((p) => normalizada.includes(normalizar(p))).length,
  })).filter((p) => p.puntaje > 0);

  if (puntajes.length === 0) return null;

  puntajes.sort((a, b) => b.puntaje - a.puntaje);
  return puntajes[0].mercado;
}

const slug = (texto) =>
  normalizar(texto)
    .replace(/[^a-z0-9]+/g, "-")
    .replace(/(^-|-$)/g, "");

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

function crearRegistrador(pasos) {
  return function registrar(nombre, estado, extra = {}) {
    pasos.push({ paso: nombre, estado, ...extra });
    log(`${estado === "ok" ? "✓" : "✗"} ${nombre}${extra.detalle ? ` — ${extra.detalle}` : ""}`);
  };
}

/**
 * Ejecuta un paso ya verificado en el SKILL.md. Si falla, no aborta: deja registrada
 * la falla junto con el inventario de la pantalla, que es justamente lo que necesitamos
 * para corregir el selector.
 */
function crearIntentador(registrar) {
  return async function intentar(page, nombre, accion) {
    try {
      await accion();
      registrar(nombre, "ok", { url: page.url() });
      return true;
    } catch (error) {
      registrar(nombre, "falla", { detalle: error.message.split("\n")[0] });
      return false;
    }
  };
}

/**
 * Abre la tarjeta de un mercado en la cuadrícula, clickeando por su atributo
 * `data-item-name` — exacto y estable, confirmado con el HTML real de la cuadrícula. No
 * usa el texto visible: ese viene compuesto por el nombre + la descripción de ejemplo, y
 * `inventario.js` lo trunca a 80 caracteres, así que un match de texto (exacto o por
 * substring) es innecesariamente frágil comparado con este atributo.
 */
async function abrirMercado(page, mercado) {
  await page
    .locator(`a[name="linkMercados"][data-item-name="${mercado.dataItemName}"]`)
    .first()
    .click({ timeout: ESPERA_CORTA });
  await page.waitForSelector("textarea", { timeout: ESPERA_CORTA });
  await page.waitForTimeout(1000);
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
 * Recorre lo verificado en el SKILL.md desde el portal público hasta la cuadrícula de
 * categorías: abrir el portal, entrar a la sección consumidor, ClaveÚnica (acá se
 * detiene y espera a la persona), dashboard, "Reclamo" → "Ingresar" → aceptar términos.
 *
 * Devuelve `{ ok: true, categorias: <inventario de la cuadrícula> }` o
 * `{ ok: false, motivo }` sin lanzar — cada paso ya quedó registrado en `pasos` (a
 * través de `intentar`/`registrar`) y las pantallas alcanzadas en `pantallas`.
 */
async function loginYHastaCategorias(page, pantallas, intentar, registrar) {
  log("\nAbriendo el portal del SERNAC…\n");

  const entroDirecto = await intentar(page, "abrir portal consumidor (URL directa)", async () => {
    await page.goto(PORTAL_CONSUMIDOR, { waitUntil: "domcontentloaded", timeout: ESPERA_CORTA });
    if (!page.url().includes("/app/consumidor/")) throw new Error("no aterrizó en /app/consumidor/");
  });

  const entro =
    entroDirecto ||
    (await (async () => {
      // Fallback: la URL directa puede dejar de funcionar si SERNAC cambia el ruteo de
      // su app; se reintenta por el camino viejo (portada pública + clic en "Ingresa").
      await page.goto(PORTAL, { waitUntil: "domcontentloaded" });
      registrar("abrir portal", "ok", { url: page.url() });

      return intentar(page, 'clic en "Ingresa"', async () => {
        await page.click('a[href*="sernac.cl/app/consumidor"]', { timeout: ESPERA_CORTA });
        await page.waitForURL("**/app/consumidor/**", { timeout: ESPERA_CORTA });
      });
    })());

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
  //
  // "Reclamo" es un <a> con href real (confirmado inventariando el dashboard real, no
  // un <button> como se había asumido) — se navega directo por esa razón, igual que
  // PORTAL_CONSUMIDOR más arriba, en vez de depender del clic.
  await intentar(page, 'ir a "Reclamo"', async () => {
    const href = await page
      .locator('a[href*="a=reclamo"]')
      .first()
      .getAttribute("href", { timeout: ESPERA_CORTA });
    if (!href) throw new Error('no se encontró ningún link a "a=reclamo"');
    await page.goto(new URL(href, page.url()).toString(), { waitUntil: "domcontentloaded" });
    await page.waitForTimeout(2000);
  });

  // El dashboard trae un botón "Ingresar" idéntico por cada tarjeta de categoría (7 en
  // la práctica) — .first() evita que Playwright tire "strict mode violation" por
  // ambigüedad; alcanza porque después de "ir a Reclamo" el que importa es el primero.
  await intentar(page, 'clic en "Ingresar"', async () => {
    await page.locator('button:has-text("Ingresar")').first().click({ timeout: ESPERA_CORTA });
    await page.waitForTimeout(2000);
  });

  await intentar(page, 'aceptar términos', async () => {
    await page.locator('button:has-text("Acepto y continuar")').first().click({ timeout: ESPERA_CORTA });
    await page.waitForTimeout(2000);
  });

  pantallas.categorias = await volcar(page, "04-categorias");
  log(`\n  Categorías: ${pantallas.categorias.clickeables.length} elementos clickeables\n`);

  return { ok: true, categorias: pantallas.categorias };
}

module.exports = {
  PORTAL,
  ESPERA_HUMANO,
  ESPERA_CORTA,
  CAPTURAS,
  MERCADOS,
  log,
  normalizar,
  coincide,
  slug,
  identificarMercado,
  verificarPantalla,
  capturar,
  volcar,
  crearRegistrador,
  crearIntentador,
  abrirMercado,
  volverACategorias,
  loginYHastaCategorias,
};
