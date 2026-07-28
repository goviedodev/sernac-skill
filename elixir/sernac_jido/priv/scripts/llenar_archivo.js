// Aplica llenarReclamo (de submit_reclamo.js) a una página local, sin tocar el portal
// real. Mismo propósito que inventariar_archivo.js pero para la lógica de llenado: probar
// desde ExUnit (ver test/sernac/browser/submit_reclamo_test.exs) que valorPara asocia
// cada dato al campo correcto por su etiqueta, contra una página que no puede cambiar
// sin que el equipo se entere.
//
//   node llenar_archivo.js /ruta/a/pagina.html /ruta/a/entrada.json
//
// Corre headless: no abre ventana ni necesita intervención.

const { chromium } = require("playwright");
const path = require("path");
const fs = require("fs");
const { inventario } = require("./inventario");
const { llenarReclamo } = require("./submit_reclamo");

async function main() {
  const archivo = process.argv[2];
  const rutaEntrada = process.argv[3];

  if (!archivo || !rutaEntrada) {
    return { ok: false, motivo: "uso: node llenar_archivo.js <pagina.html> <entrada.json>" };
  }

  const entrada = JSON.parse(fs.readFileSync(rutaEntrada, "utf8"));
  const browser = await chromium.launch({ headless: true });

  try {
    const page = await browser.newPage();
    const destino = archivo.startsWith("http") ? archivo : `file://${path.resolve(archivo)}`;
    await page.goto(destino, { waitUntil: "domcontentloaded" });

    const { campos } = await inventario(page);
    const { tocados, saltados } = await llenarReclamo(page, campos, entrada, entrada.mercado);

    return { ok: true, tocados, saltados };
  } catch (error) {
    return { ok: false, motivo: error.message };
  } finally {
    await browser.close();
  }
}

main().then((resultado) => {
  process.stdout.write(JSON.stringify(resultado, null, 2));
  process.exitCode = resultado.ok ? 0 : 1;
});
