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
// Después del login, recorre TODOS los mercados de la cuadrícula (o el subconjunto
// pedido) en una sola sesión: entra a cada uno, inventaria su formulario, y vuelve a la
// cuadrícula para seguir con el próximo. No hace falta que la persona elija uno — ya no
// hay una segunda pausa humana.
//
// stdout = solo el JSON del resultado (lo consume Sernac.Browser.Bridge)
// stderr = progreso legible para la persona que está mirando la terminal
//
//   node descubrir.js
//   node descubrir.js "Telecomunicaciones,Cobranzas"   ← limita a esos mercados
//   node descubrir.js "Movistar"                       ← también acepta pistas libres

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
  const browser = await chromium.launch({ headless: false, slowMo: 60 });
  const page = await browser.newPage();
  const pantallas = pantallasGlobal;

  try {
    const llego = await loginYHastaCategorias(page, pantallas, intentar, registrar);
    if (!llego.ok) return llego;

    const pistas = process.argv[2]
      ? process.argv[2].split(",").map((s) => s.trim()).filter(Boolean)
      : null;

    let aVisitar;
    if (pistas) {
      const identificados = pistas.map((pista) => ({ pista, mercado: identificarMercado(pista) }));
      const sinIdentificar = identificados.filter((i) => !i.mercado);
      if (sinIdentificar.length > 0) {
        log(`  No se identificó ningún mercado para: ${sinIdentificar.map((i) => i.pista).join(", ")}\n`);
      }
      const nombres = new Set();
      aVisitar = identificados
        .filter((i) => i.mercado)
        .map((i) => i.mercado)
        .filter((m) => (nombres.has(m.dataItemName) ? false : (nombres.add(m.dataItemName), true)));
    } else {
      aVisitar = MERCADOS;
    }

    log(`  Recorriendo ${aVisitar.length} mercado(s)…\n`);
    pantallas.formularios = {};

    for (const mercado of aVisitar) {
      const nombre = mercado.etiqueta;
      log(`─ ${nombre} ${"─".repeat(Math.max(0, 60 - nombre.length))}`);

      const abrio = await intentar(page, `abrir "${nombre}"`, () => abrirMercado(page, mercado));

      // Se indexa por `dataItemName` (el identificador estable del portal, el mismo que
      // usa submit_reclamo.js) y no por la etiqueta visible: la etiqueta puede cambiar de
      // redacción sin que cambie el mercado, y para varios mercados ni siquiera coincide
      // con su nombre ("Cobranzas" se muestra como "No me hostiguen cobranzas"). La
      // etiqueta se guarda igual, para poder mostrarla.
      const clave = mercado.dataItemName;

      if (abrio) {
        pantallas.formularios[clave] = { etiqueta: nombre, ...(await volcar(page, `05-formulario-${slug(nombre)}`)) };
        log(`    ${pantallas.formularios[clave].campos.length} campos encontrados\n`);
      } else {
        pantallas.formularios[clave] = { etiqueta: nombre, ...(await volcar(page, `05-sin-formulario-${slug(nombre)}`)) };
      }

      const volvio = await intentar(page, `volver a categorías desde "${nombre}"`, () =>
        volverACategorias(
          page,
          aVisitar.map((m) => m.etiqueta)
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

// No usar process.exit() acá: con un JSON grande (muchas pantallas/campos), corta la
// escritura a stdout a mitad de camino antes de que el pipe termine de flushear, y
// Sernac.Browser.Bridge recibe JSON truncado. Seteando exitCode y dejando que el
// proceso termine solo, Node espera a que stdout drene primero.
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
