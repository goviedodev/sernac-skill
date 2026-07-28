// Aplica el inventario a una página local, sin tocar el portal real.
//
//   node inventariar_archivo.js /ruta/a/pagina.html
//
// Sirve para dos cosas: probar la lógica de extracción desde ExUnit (ver
// test/sernac/browser/bridge_test.exs) y analizar una pantalla ya guardada del portal
// sin tener que volver a loguearse.
//
// Corre headless: no abre ventana ni necesita intervención.

const { chromium } = require("playwright");
const path = require("path");
const { inventario } = require("./inventario");

async function main() {
  const archivo = process.argv[2];

  if (!archivo) {
    process.stdout.write(JSON.stringify({ ok: false, motivo: "falta la ruta del archivo" }));
    return 1;
  }

  const browser = await chromium.launch({ headless: true });

  try {
    const page = await browser.newPage();
    const destino = archivo.startsWith("http") ? archivo : `file://${path.resolve(archivo)}`;
    await page.goto(destino, { waitUntil: "domcontentloaded" });

    const datos = await inventario(page);
    process.stdout.write(JSON.stringify({ ok: true, url: page.url(), ...datos }, null, 2));
    return 0;
  } catch (error) {
    process.stdout.write(JSON.stringify({ ok: false, motivo: error.message }));
    return 1;
  } finally {
    await browser.close();
  }
}

// No usar process.exit() acá: corta la escritura a stdout antes de que el pipe termine
// de flushear si el JSON es grande (ver mismo comentario en descubrir.js/submit_reclamo.js).
main().then((codigo) => {
  process.exitCode = codigo;
});
