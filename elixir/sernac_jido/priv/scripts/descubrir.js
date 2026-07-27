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
const {
  CATEGORIAS,
  CAPTURAS,
  ESPERA_CORTA,
  log,
  coincide,
  slug,
  verificarPantalla,
  volcar,
  crearRegistrador,
  crearIntentador,
  volverACategorias,
  loginYHastaCategorias,
} = require("./portal");

const pasos = [];
// A nivel de módulo para que el reporte final se emita aunque main() termine por error.
const pantallasGlobal = {};

async function main() {
  const sinPantalla = verificarPantalla();
  if (sinPantalla) return sinPantalla;

  const registrar = crearRegistrador(pasos);
  const intentar = crearIntentador(registrar);
  const browser = await chromium.launch({ headless: false, slowMo: 250 });
  const page = await browser.newPage();
  const pantallas = pantallasGlobal;

  try {
    const llego = await loginYHastaCategorias(page, pantallas, intentar, registrar);
    if (!llego.ok) return llego;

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
        clic: llego.categorias.clickeables.find((c) => coincide(c.texto, categoria)),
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
