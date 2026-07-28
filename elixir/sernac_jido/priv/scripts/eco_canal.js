// Emula el canal NDJSON de un recorrido real, sin abrir ningún navegador ni tocar el
// portal. Existe para poder testear `Sernac.Browser.Sesion` (el lado Elixir del canal) en
// milisegundos: emite la misma secuencia de eventos que emitiría `submit_reclamo.js`,
// incluida una pregunta que espera respuesta por stdin.
//
//   SERNAC_STREAM=1 node eco_canal.js [--sin-respuesta]
//
// Con `--sin-respuesta` no espera nada y cierra de inmediato, para ejercitar el camino en
// que el proceso termina solo.

const canal = require("./canal");

const CAMPO = {
  name: "medioPago",
  id: "medioPago",
  tag: "select",
  etiqueta: "¿Qué medio de pago utilizó?",
  obligatorio: true,
  opciones: [
    { valor: "1", texto: "Efectivo" },
    { valor: "3", texto: "Tarjeta de crédito bancaria" },
  ],
};

async function main() {
  canal.emitir({ tipo: "paso", paso: "abrir portal consumidor", estado: "ok" });
  canal.emitir({
    tipo: "esperando_humano",
    motivo: "login",
    detalle: "Escribí tu RUT y tu ClaveÚnica en el navegador que se abrió.",
  });
  canal.emitir({ tipo: "paso", paso: "login ClaveÚnica (hecho por la persona)", estado: "ok" });

  if (process.argv.includes("--sin-respuesta")) {
    return { ok: true, folio: "R2026SINPREGUNTA", pasos: [] };
  }

  const valor = await canal.preguntar(CAMPO, 10_000);

  if (valor === null) {
    return { ok: false, motivo: "no llegó respuesta a tiempo" };
  }

  canal.emitir({ tipo: "paso", paso: `respondido en vivo: "medioPago"`, estado: "ok", valor });

  return { ok: true, folio: "R2026W11298159", respondido: valor };
}

main()
  .then((resultado) => {
    canal.emitir({ tipo: "resultado", ...resultado });
    process.stdin.pause();
    process.exitCode = resultado.ok ? 0 : 1;
  })
  .catch((error) => {
    canal.emitir({ tipo: "resultado", ok: false, motivo: error.message });
    process.stdin.pause();
    process.exitCode = 1;
  });
