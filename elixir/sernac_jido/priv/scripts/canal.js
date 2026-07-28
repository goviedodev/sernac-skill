// Canal bidireccional entre el script de Playwright y Elixir, en NDJSON (una línea JSON
// por mensaje) sobre stdout/stdin.
//
// ## Por qué existe
//
// Sin esto, un script solo puede contar lo que hizo cuando ya terminó: `System.cmd/3`
// bloquea y devuelve todo el stdout junto al final. Eso alcanza para descubrir la
// estructura del portal, pero no para un agente que tiene que avisar por dónde va y —
// sobre todo— preguntar algo a mitad de camino y esperar la respuesta con el navegador
// abierto.
//
// ## El protocolo
//
//     Node → Elixir (stdout):  {"tipo":"paso","paso":"abrir portal","estado":"ok"}
//                              {"tipo":"pregunta","id":3,"campo":{...}}
//                              {"tipo":"resultado","ok":true,"folio":"R2026..."}
//     Elixir → Node (stdin):   {"tipo":"respuesta","id":3,"valor":"3"}
//
// Cada pregunta lleva un `id` correlativo y su respuesta tiene que traer el mismo: si
// llegara una respuesta demorada de una pregunta anterior, se descarta en vez de
// atribuírsela a la pregunta en curso — que en este contexto significaría escribir un dato
// equivocado en un trámite legal.
//
// ## Modo streaming
//
// Solo se emite NDJSON si la variable de entorno `SERNAC_STREAM` está seteada. Sin ella,
// stdout queda como siempre (un único JSON al final, que es lo que espera
// `Sernac.Browser.Bridge.ejecutar/2`), así que las tareas Mix y los tests actuales no
// cambian de comportamiento.

const activo = () => Boolean(process.env.SERNAC_STREAM);

/**
 * Emite un evento como una línea JSON. No hace nada fuera del modo streaming.
 *
 * También arranca la escucha de stdin, aunque este script no vaya a preguntar nada: es lo
 * que permite detectar que Elixir cerró el canal y cerrar el navegador (ver `iniciar`).
 */
function emitir(evento) {
  if (!activo()) return;
  iniciar();
  process.stdout.write(JSON.stringify(evento) + "\n");
}

// ── Lectura de stdin ────────────────────────────────────────────────────────────────
//
// Se acumula en un buffer porque un `write` del otro lado puede llegar partido en varios
// chunks, o traer varias líneas juntas.

let buffer = "";
let esperando = null;
let iniciado = false;
let proximoId = 0;

function iniciar() {
  if (iniciado) return;
  iniciado = true;

  process.stdin.setEncoding("utf8");
  process.stdin.on("data", (chunk) => {
    buffer += chunk;

    let corte;
    while ((corte = buffer.indexOf("\n")) >= 0) {
      const linea = buffer.slice(0, corte).trim();
      buffer = buffer.slice(corte + 1);
      if (linea) entregar(linea);
    }
  });

  // Si Elixir cierra el Port (porque su proceso murió, o el LiveView se desconectó), stdin
  // llega a EOF. Sin esto quedaría un Chromium huérfano por cada reclamo interrumpido,
  // consumiendo memoria y con una sesión del portal abierta.
  process.stdin.on("end", () => {
    process.exit(0);
  });

  // La otra cara de lo mismo: si el canal se cierra justo mientras se está emitiendo, el
  // write falla con EPIPE. Sin este handler, Node lo convierte en excepción no capturada y
  // muere con un stack trace — ruido inútil para algo que solo significa "ya nadie escucha".
  process.stdout.on("error", (error) => {
    if (error.code === "EPIPE") process.exit(0);
  });
}

function entregar(linea) {
  let mensaje;
  try {
    mensaje = JSON.parse(linea);
  } catch {
    return; // basura en el canal: se ignora en vez de tumbar el navegador abierto
  }

  // Sin nadie esperando, o con el id de otra pregunta: se descarta. Ver la nota sobre
  // correlación en la cabecera — atribuir mal una respuesta es peor que perderla.
  if (!esperando || mensaje.id !== esperando.id) return;

  const { resolver, temporizador } = esperando;
  esperando = null;
  clearTimeout(temporizador);
  resolver(mensaje);
}

/**
 * Emite una pregunta y espera la respuesta de Elixir.
 *
 * Devuelve el valor recibido, o `null` si se agotó el tiempo — el llamador decide qué
 * hacer con eso (en `submit_reclamo.js`, dejar el navegador abierto para que la persona lo
 * complete a mano, nunca inventar el dato).
 */
function preguntar(campo, timeoutMs) {
  if (!activo()) return Promise.resolve(null);

  iniciar();
  const id = ++proximoId;

  return new Promise((resolve) => {
    const temporizador = setTimeout(() => {
      esperando = null;
      resolve(null);
    }, timeoutMs);

    esperando = { id, resolver: (mensaje) => resolve(mensaje.valor ?? null), temporizador };
    emitir({ tipo: "pregunta", id, campo });
  });
}

module.exports = { activo, emitir, preguntar };
