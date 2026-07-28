// Presenta el reclamo DE VERDAD en el portal SERNAC: a diferencia de fill_form.js (que
// nunca envía), este script llena el formulario con el texto ya aprobado por la persona
// y clickea "Enviar". Pensado para usarse solo con datos que la persona ya vio y aprobó
// en la conversación web (ver Sernac.Actions.Aprobar / ReclamoLive) — nunca con datos
// inventados ni de prueba.
//
// Mismo principio de siempre para las credenciales: el navegador se abre, llega hasta
// ClaveÚnica y se detiene ahí. La persona escribe su RUT y su clave en la página REAL de
// ClaveÚnica — este script no las ve ni las toca. Recién cuando vuelve a sernac.cl, sigue
// solo: elige la categoría, llena el formulario y clickea "Enviar" — pero solo si no
// quedó ningún campo obligatorio real sin dato (ver CAMPOS_OBLIGATORIOS_SIN_DATO).
//
//   node submit_reclamo.js <ruta-a-reclamo.json>
//
// El JSON de entrada tiene la forma:
//   { "mercado": "Telecomunicaciones",
//     "datos": { "empresa": "...", "producto": "...", "fecha": "...",
//                "descripcion": "...", "solicitud": "...", "monto": 0 },
//     "texto": "<reclamo redactado y ya aprobado por la persona>" }
//
// Cómo se llena cada campo, en orden de prioridad:
//
//   1. CAMPOS_VERIFICADOS: nombre real del campo (`name`), confirmado corriendo
//      `mix sernac.descubrir --solo "<mercado>"` contra el portal real (ver
//      priv/scripts/descubrimiento.json). Es la única fuente confiable — un nombre exacto
//      no puede confundirse con el widget equivocado.
//   2. reglasDeCampo: si no hay mapeo verificado para ese mercado/campo, se intenta por
//      palabra clave en la etiqueta/placeholder — más frágil, pensado como respaldo para
//      mercados que todavía no se descubrieron.
//   3. Si ninguna de las dos calza, el campo se deja vacío. A propósito NO existe (ya no)
//      una regla de "si es un textarea grande, asumí que ahí va el reclamo completo": esa
//      regla existió y le metió el reclamo entero a un selector de fecha con calendario
//      propio en una corrida real, porque su etiqueta real ("¿Cuándo cometió...?") no
//      calzaba con ningún campo esperado. Adivinar sobre un campo desconocido es peor que
//      dejarlo vacío.
//
// El campo "empresa" no es un input simple: hay que escribirlo, clickear "Buscar" y
// esperar a que el portal autocomplete "Nombre comercial" — ver buscarEmpresa.
//
// El botón "Enviar" solo se clickea si, después de llenar todo lo que sí tiene dato, no
// queda ningún campo obligatorio real vacío (ver CAMPOS_OBLIGATORIOS_SIN_DATO): el
// formulario real pide más datos de los que hoy recolecta la conversación (Sernac.LLM),
// e inventar una respuesta — un medio de pago, por ejemplo — sería poner un dato falso en
// un trámite legal. Si falta algo, el script se detiene, dice qué falta, y deja el
// navegador abierto para que la persona lo complete y envíe ella misma.

const fs = require("fs");
const { chromium } = require("playwright");
const canal = require("./canal");
const {
  CAPTURAS,
  ESPERA_CORTA,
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

const ESPERA_ACCION = 3 * 1000; // tope por fill/selectOption individual: varios campos del
// formulario real están ocultos hasta que se elige cierta opción (p. ej. "Precio exacto"
// solo aparece si el tramo de precio es "Quiero indicar el precio exacto"). Sin este
// timeout, Playwright usa su default de 30s por acción tratando de esperar a que un campo
// oculto se vuelva interactuable — con varios campos así, eso solo en esperas inútiles.
const ESPERA_CONFIRMACION = 10 * 1000; // tope: se corta antes solo con que la red quede quieta
const ESPERA_INSPECCION_FINAL = 8 * 1000; // el folio ya se guarda antes de esta espera, no depende de ella
const ESPERA_PENDIENTES = 3 * 60 * 1000; // tiempo para que la persona complete a mano lo que falte y envíe
// Cuánto se espera una respuesta por el canal. Generoso porque del otro lado hay una
// persona leyendo la pregunta en la web, pero acotado: mientras tanto la sesión del portal
// sigue corriendo su propio reloj.
const ESPERA_RESPUESTA = 2 * 60 * 1000;

const pasos = [];
const pantallasGlobal = {};

// Ver cabecera del archivo. Cada entrada es "name real del campo" -> función que arma su
// valor a partir de la entrada ya aprobada. Solo cubre lo que Sernac.LLM recolecta hoy
// (empresa/producto/fecha/descripcion/solicitud/monto) — el resto queda en
// CAMPOS_OBLIGATORIOS_SIN_DATO si el portal lo pide como obligatorio.
const CAMPOS_VERIFICADOS = {
  Telecomunicaciones: {
    fechaHecho: (entrada) => fechaConcreta(entrada.datos.fecha),
    productoServicio: (entrada) => entrada.datos.producto,
    situacionHecho: (entrada) => entrada.texto,
    solucionHecho: (entrada) => entrada.datos.solicitud,
  },
};

// Campos que el portal marca obligatorios (con un "*" en la etiqueta — no hay atributo
// HTML `required` real) y para los que hoy no hay dato en la conversación. Si alguno de
// estos sigue vacío después de llenar lo demás, no se clickea "Enviar".
const CAMPOS_OBLIGATORIOS_SIN_DATO = {
  Telecomunicaciones: [
    // "Nombre comercial" normalmente lo completa solo buscarEmpresa; si el catálogo del
    // portal no encontró la empresa, queda vacío y hay que revisarlo acá también.
    "nombreEmpresaCompleto",
    "nombreSucursal",
    "nombreCanalVenta",
    "medioPago",
    "numCliente",
    "tipotelefonoHecho",
    "tel_telefonoHecho",
    "medioContacto",
    "respuestaAnteEmpresa",
  ],
};

// El buscador de empresa (ver buscarEmpresa) maneja estos campos aparte: llenarReclamo no
// los toca.
const CAMPOS_EMPRESA = new Set([
  "nombreEmpresa",
  "nombreEmpresaCompleto",
  "nombreEmpresaNueva",
  "rutEmpresaNueva",
  "regionEmpresaNueva",
  "comunaEmpresaNueva",
  "direccionEmpresaNueva",
  "correoEmpresaNueva",
  "tel_telefonoEmpresaNueva",
]);

function leerEntrada(ruta) {
  if (!ruta) return { error: "falta la ruta al JSON con los datos del reclamo" };
  if (!fs.existsSync(ruta)) return { error: `no existe el archivo "${ruta}"` };

  let entrada;
  try {
    entrada = JSON.parse(fs.readFileSync(ruta, "utf8"));
  } catch (error) {
    return { error: `JSON inválido: ${error.message}` };
  }

  if (!entrada.texto || !entrada.texto.trim()) {
    return { error: "el JSON no trae 'texto' (el reclamo redactado y aprobado)" };
  }
  if (!entrada.mercado) return { error: "el JSON no trae 'mercado' (la categoría del portal)" };

  return {
    entrada: {
      ...entrada,
      datos: entrada.datos || {},
      // Respuestas que la persona ya dio en la conversación web para los campos que el
      // formulario exige y el relato no menciona (ver Sernac.Formularios /
      // Sernac.Actions.ResponderCampoPortal). Vienen con la clave y el valor exactos del
      // portal — acá solo se escriben, no se interpretan.
      campos_portal: entrada.campos_portal || {},
    },
  };
}

// Node no tiene `CSS.escape` fuera del navegador; los ids de formularios web rara vez
// traen caracteres especiales, pero por si acaso se escapan los más comunes a mano.
function CSS_escape(id) {
  return id.replace(/([ #.;,:!?'"()[\]{}])/g, "\\$1");
}

function selectorDe(campo) {
  if (campo.id) return `#${CSS_escape(campo.id)}`;
  if (campo.name) return `[name="${CSS_escape(campo.name)}"]`;
  return null;
}

const normalizar = (s) =>
  (s || "")
    .toLowerCase()
    .normalize("NFD")
    .replace(/[̀-ͯ]/g, "")
    .trim();

// Respaldo para mercados sin CAMPOS_VERIFICADOS: asocia por palabra clave en la
// etiqueta/placeholder/name. Más frágil que el mapeo por nombre real — ver cabecera.
function reglasDeCampo(entrada) {
  const { datos } = entrada;
  return [
    { patron: /monto|valor reclamad|precio|cuant/, valor: () => String(datos.monto ?? 0) },
    { patron: /fecha/, valor: () => datos.fecha || "" },
    { patron: /empresa|proveedor|razon social/, valor: () => datos.empresa || "" },
    { patron: /producto|servicio/, valor: () => datos.producto || "" },
    { patron: /solicita|solucion|pide|requiere|peticion/, valor: () => datos.solicitud || "" },
    {
      patron: /relato|detalle|descripcion|describa|explique|cuente|motivo|hechos|reclamo/,
      valor: () => entrada.texto,
    },
  ];
}

// undefined = "sin mapeo verificado, seguí probando otras reglas". null = "hay mapeo pero
// no hay dato". String = el valor a usar. Distinguir undefined de null importa: si
// devolviéramos null acá para "sin mapeo", valorPara no podría saber si debe caer al
// respaldo por palabra clave o no.
function valorVerificado(campo, entrada, mercadoNombre) {
  const mapa = CAMPOS_VERIFICADOS[mercadoNombre];
  const fn = mapa && campo.name && mapa[campo.name];
  if (!fn) return undefined;

  const valor = fn(entrada);
  return valor && String(valor).trim() !== "" ? String(valor) : null;
}

function valorPara(campo, entrada, mercadoNombre) {
  // Primero, lo que la persona ya respondió en la conversación web. Tiene prioridad sobre
  // todo lo demás: es un dato que dio explícitamente para este campo exacto, no algo
  // derivado ni adivinado. La clave es `name` o, si el campo no tiene, su `id` — varios
  // campos reales del portal ("Sucursal") solo traen id, y Sernac.Formularios.clave/1
  // usa el mismo criterio del lado de Elixir.
  const respondido = (entrada.campos_portal || {})[campo.name] ?? (entrada.campos_portal || {})[campo.id];
  if (respondido !== undefined && String(respondido).trim() !== "") return String(respondido);

  const verificado = valorVerificado(campo, entrada, mercadoNombre);
  if (verificado !== undefined) return verificado;

  // Para un mercado ya descubierto (tiene entrada en CAMPOS_VERIFICADOS), un campo sin
  // mapeo verificado se deja vacío a propósito: ya se conoce el formulario en detalle, así
  // que adivinar por palabra clave ahí solo produce falsos positivos (p. ej. "servicio" en
  // "¿Cómo realizó la compra del servicio?" matcheando la regla de "producto"). El
  // respaldo por palabra clave es solo para mercados que todavía no se corrieron por
  // `mix sernac.descubrir`.
  if (Object.prototype.hasOwnProperty.call(CAMPOS_VERIFICADOS, mercadoNombre)) return null;

  const etiqueta = normalizar(`${campo.etiqueta || ""} ${campo.placeholder || ""} ${campo.name || ""}`);
  if (!etiqueta) return null;

  for (const regla of reglasDeCampo(entrada)) {
    if (regla.patron.test(etiqueta)) {
      const valor = regla.valor();
      return valor && String(valor).trim() !== "" ? String(valor) : null;
    }
  }

  return null;
}

// El campo real de fecha (fechaHecho) es un input de texto con un selector de calendario
// propio: espera una fecha puntual dd/mm/yyyy, no una descripción libre como "durante 12
// meses" — que es justo lo que puede traer datos.fecha, porque Sernac.LLM la extrae como
// texto libre (ver Sernac.LLM) y a veces el relato describe algo continuo, no un día
// puntual. Si ya viene una fecha reconocible se usa tal cual; si describe una duración
// relativa ("hace 3 días", "durante 12 meses") se calcula una fecha concreta restando
// desde hoy; si no se puede interpretar nada, se usa hoy — mejor una fecha revisable por
// la persona que una frase que el widget no sabe procesar.
function fechaConcreta(textoFecha, ahora = new Date()) {
  const texto = normalizar(textoFecha);

  const explicita = texto.match(/(\d{1,2})[/-](\d{1,2})[/-](\d{4})/);
  if (explicita) {
    const [, d, m, y] = explicita;
    return `${d.padStart(2, "0")}/${m.padStart(2, "0")}/${y}`;
  }

  const relativa = texto.match(/(\d+)\s*(dia|semana|mes|ano|anio)/);
  if (relativa) {
    const cantidad = Number(relativa[1]);
    const unidad = relativa[2];
    const fecha = new Date(ahora);
    if (unidad === "dia") fecha.setDate(fecha.getDate() - cantidad);
    else if (unidad === "semana") fecha.setDate(fecha.getDate() - cantidad * 7);
    else if (unidad === "mes") fecha.setMonth(fecha.getMonth() - cantidad);
    else fecha.setFullYear(fecha.getFullYear() - cantidad);
    return formatearDDMMYYYY(fecha);
  }

  return formatearDDMMYYYY(ahora);
}

function formatearDDMMYYYY(fecha) {
  const d = String(fecha.getDate()).padStart(2, "0");
  const m = String(fecha.getMonth() + 1).padStart(2, "0");
  return `${d}/${m}/${fecha.getFullYear()}`;
}

// Los <input type="date"> exigen yyyy-mm-dd; el resto acepta la fecha como texto libre
// tal cual la extrajo el LLM (ver Sernac.LLM).
function formatearFecha(campo, valor) {
  if (campo.type !== "date") return valor;

  const match = valor.match(/(\d{1,2})[/-](\d{1,2})[/-](\d{4})/);
  if (!match) return valor;
  const [, d, m, y] = match;
  return `${y}-${m.padStart(2, "0")}-${d.padStart(2, "0")}`;
}

// "¿Cuál es el precio del producto o servicio reclamado?" (y equivalentes en otros
// mercados) no acepta el monto exacto: pide un tramo predefinido. Se elige el tramo cuyo
// rango contiene el monto — los montos de cada tramo están verificados contra las
// opciones reales del select (ver descubrimiento.json).
function tramoParaMonto(monto) {
  if (!monto || monto <= 0) return /no hay dinero asociado|no sufr[ií]/i;
  if (monto <= 10_000) return /hasta \$10\.000/i;
  if (monto <= 50_000) return /\$10\.001 a \$50\.000/i;
  if (monto <= 100_000) return /\$50\.001 a \$100\.000/i;
  if (monto <= 500_000) return /\$100\.001 a \$500\.000/i;
  if (monto <= 1_000_000) return /\$500\.001 a \$1\.000\.000/i;
  return /más de \$1\.000\.000/i;
}

async function seleccionarOpcion(locator, campo, valorBuscado) {
  const opciones = campo.opciones || [];
  const buscado = String(valorBuscado).trim();

  // Lo que viene de la conversación web ya es el `value` exacto del portal (la persona lo
  // eligió del desplegable, o el LLM tradujo su respuesta a ese código — ver
  // Sernac.Actions.ResponderCampoPortal). Se prueba primero, porque buscar "3" por texto
  // matchearía cualquier opción que contenga un 3.
  const porValor = opciones.find((o) => o.value === buscado);
  if (porValor) {
    await locator.selectOption(porValor.value, { timeout: ESPERA_ACCION });
    return { ok: true, valor: porValor.texto };
  }

  const normalizado = normalizar(buscado);
  const match = opciones.find((o) => o.value && normalizar(o.texto).includes(normalizado));
  if (!match) return { ok: false, motivo: "ninguna opción del select coincide con el valor buscado" };
  await locator.selectOption(match.value, { timeout: ESPERA_ACCION });
  return { ok: true, valor: match.texto };
}

async function seleccionarOpcionPorPatron(locator, campo, patron) {
  const opciones = campo.opciones || [];
  const match = opciones.find((o) => o.value && patron.test(o.texto));
  if (!match) return { ok: false, motivo: "ningún tramo del select coincide con el monto" };
  await locator.selectOption(match.value, { timeout: ESPERA_ACCION });
  return { ok: true, valor: match.texto };
}

/**
 * "¿Cuál es la empresa contra la que reclama?" no es un campo de texto simple: hay que
 * escribir el nombre, clickear "Buscar", y el portal autocompleta "Nombre comercial" si
 * encuentra un resultado real en su catálogo. Si no se autocompleta solo, se registra el
 * motivo y se deja el campo para que la persona elija a mano — no se adivina clickeando
 * el primero de una lista de resultados que no está verificada.
 */
async function buscarEmpresa(page, nombreEmpresa, registrar) {
  const campo = page.locator('input[name="nombreEmpresa"]').first();
  if ((await campo.count()) === 0) {
    registrar("buscar empresa", "falla", { detalle: 'no se encontró el campo "nombreEmpresa"' });
    return { tocados: [], saltados: [] };
  }

  await campo.fill(nombreEmpresa, { timeout: ESPERA_ACCION });

  // No siempre es un <button>: en el portal real es un <a> estilizado como botón.
  const boton = page.locator('button:has-text("Buscar"), a:has-text("Buscar"), input[value="Buscar" i]').first();
  if ((await boton.count()) === 0) {
    registrar("buscar empresa", "falla", { detalle: 'no se encontró el botón "Buscar"' });
    return { tocados: [{ name: "nombreEmpresa", valor: nombreEmpresa }], saltados: [] };
  }

  await boton.click({ timeout: ESPERA_CORTA });

  const completo = page.locator('input[name="nombreEmpresaCompleto"]').first();
  try {
    await page.waitForFunction(
      (sel) => {
        const el = document.querySelector(sel);
        return el && el.value && el.value.trim() !== "";
      },
      'input[name="nombreEmpresaCompleto"]',
      { timeout: 5000 }
    );
    const valor = await completo.inputValue();
    registrar("buscar empresa", "ok", { nombre_comercial: valor });
    return {
      tocados: [
        { name: "nombreEmpresa", valor: nombreEmpresa },
        { name: "nombreEmpresaCompleto", valor },
      ],
      saltados: [],
    };
  } catch {
    registrar("buscar empresa", "falla", {
      detalle:
        '"Nombre comercial" no se autocompletó tras buscar — probablemente haya una lista ' +
        "de resultados para elegir a mano, o la empresa no está en el catálogo del portal",
    });
    return {
      tocados: [{ name: "nombreEmpresa", valor: nombreEmpresa }],
      saltados: [{ name: "nombreEmpresaCompleto", motivo: "no se autocompletó tras buscar" }],
    };
  }
}

/**
 * Llena los campos vacíos del formulario con los datos YA aprobados del reclamo. Nunca
 * pisa un campo que el portal trajo prellenado, ni toca checkbox/radio, ni los campos de
 * empresa (los maneja buscarEmpresa aparte).
 */
async function llenarReclamo(page, campos, entrada, mercadoNombre) {
  const tocados = [];
  const saltados = [];

  for (const campo of campos) {
    if (campo.name && CAMPOS_EMPRESA.has(campo.name)) continue;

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

    if (campo.type === "checkbox" || campo.type === "radio") {
      saltados.push({ ...campo, motivo: "checkbox/radio: no se decide por la persona" });
      continue;
    }

    if (campo.tag === "select" && campo.name === "tramoValorComercial") {
      const resultado = await seleccionarOpcionPorPatron(locator, campo, tramoParaMonto(entrada.datos.monto));
      if (resultado.ok) tocados.push({ ...campo, valor: resultado.valor });
      else saltados.push({ ...campo, motivo: resultado.motivo });
      continue;
    }

    const valor = valorPara(campo, entrada, mercadoNombre);
    if (valor === null) {
      saltados.push({ ...campo, motivo: "sin dato verificado ni etiqueta conocida para este campo" });
      continue;
    }

    try {
      if (campo.tag === "select") {
        const resultado = await seleccionarOpcion(locator, campo, valor);
        if (resultado.ok) {
          tocados.push({ ...campo, valor: resultado.valor });
        } else {
          saltados.push({ ...campo, motivo: resultado.motivo });
        }
        continue;
      }

      const actual = await locator.inputValue().catch(() => "");
      if (actual && actual.trim() !== "") {
        saltados.push({ ...campo, motivo: "ya venía prellenado por el portal", valor_previo: actual });
        continue;
      }

      const valorFinal = formatearFecha(campo, valor);
      await locator.fill(valorFinal, { timeout: ESPERA_ACCION });
      tocados.push({ ...campo, valor: valorFinal });
    } catch (error) {
      saltados.push({ ...campo, motivo: `fill falló: ${error.message.split("\n")[0]}` });
    }
  }

  return { tocados, saltados };
}

/**
 * Pregunta por el canal, uno por uno, los campos obligatorios que quedaron sin dato, y
 * escribe cada respuesta en el formulario apenas llega.
 *
 * Es el momento en que el navegador deja de ser una caja negra: en vez de rendirse y pedir
 * que la persona complete a mano, el agente le pregunta desde la web con la sesión del
 * portal todavía abierta. Solo corre en modo streaming — sin canal no hay a quién
 * preguntarle (ver canal.js).
 *
 * Si una respuesta no llega a tiempo se corta el interrogatorio: seguir preguntando cuando
 * nadie contesta solo gasta el tiempo que le queda a la sesión del portal.
 */
async function resolverEnVivo(page, pendientes, campos, registrar) {
  const tocados = [];

  for (const nombre of pendientes) {
    const campo = campos.find((c) => c.name === nombre || c.id === nombre);
    if (!campo) continue;

    const valor = await canal.preguntar(campo, ESPERA_RESPUESTA);

    if (valor === null || String(valor).trim() === "") {
      registrar(`sin respuesta para "${nombre}"`, "falla", {
        detalle: "no llegó respuesta a tiempo; se deja para completar a mano",
      });
      break;
    }

    const resultado = await escribirCampo(page, campo, valor);

    if (resultado.ok) {
      registrar(`respondido en vivo: "${nombre}"`, "ok", { valor: resultado.valor });
      tocados.push({ ...campo, valor: resultado.valor });
    } else {
      registrar(`no se pudo escribir "${nombre}"`, "falla", { detalle: resultado.motivo });
    }
  }

  return tocados;
}

/** Escribe un valor en un campo ya inventariado. Comparte criterio con llenarReclamo. */
async function escribirCampo(page, campo, valor) {
  const selector = selectorDe(campo);
  if (!selector) return { ok: false, motivo: "sin id ni name para armar un selector estable" };

  const locator = page.locator(selector).first();
  if ((await locator.count()) === 0) return { ok: false, motivo: "el selector no matcheó nada" };

  try {
    if (campo.tag === "select") return await seleccionarOpcion(locator, campo, valor);

    const valorFinal = formatearFecha(campo, String(valor));
    await locator.fill(valorFinal, { timeout: ESPERA_ACCION });
    return { ok: true, valor: valorFinal };
  } catch (error) {
    return { ok: false, motivo: error.message.split("\n")[0] };
  }
}

/**
 * Campos obligatorios reales que siguen vacíos después de llenar lo que sí tiene dato. Se
 * relee el DOM en vez de confiar en tocados/saltados porque buscarEmpresa puede haber
 * completado "nombreEmpresaCompleto" por su cuenta.
 */
async function obligatoriosPendientes(page, mercadoNombre) {
  const nombres = CAMPOS_OBLIGATORIOS_SIN_DATO[mercadoNombre] || [];
  const pendientes = [];

  for (const name of nombres) {
    // Algunos campos reales (p. ej. "nombreSucursal") no tienen atributo `name`, solo
    // `id` — buscar solo por [name=...] los pasaba por alto en silencio, así que se
    // prueba por id también. Si no se encuentra por ninguno de los dos, se cuenta igual
    // como pendiente: mejor un falso positivo (revisar de más) que dar por lleno un
    // campo que no se pudo verificar.
    const locator = page.locator(`#${CSS_escape(name)}, [name="${CSS_escape(name)}"]`).first();
    if ((await locator.count()) === 0) {
      pendientes.push(name);
      continue;
    }
    const valor = await locator.inputValue().catch(() => "");
    if (!valor || valor.trim() === "") pendientes.push(name);
  }

  return pendientes;
}

function extraerFolio(texto) {
  const cercaDeFolio = texto.match(/folio[^A-Za-z0-9]{0,10}([A-Z]{1,3}\d{4}[A-Z]?\d{4,})/i);
  if (cercaDeFolio) return cercaDeFolio[1].toUpperCase();

  const patronGeneral = texto.match(/\b[A-Z]{1,2}\d{4}[A-Z]\d{5,}\b/);
  return patronGeneral ? patronGeneral[0] : null;
}

async function main() {
  const sinPantalla = verificarPantalla();
  if (sinPantalla) return sinPantalla;

  const { entrada, error } = leerEntrada(process.argv[2]);
  if (error) return { ok: false, motivo: error };

  const mercado = identificarMercado(entrada.mercado);
  if (!mercado) {
    return { ok: false, motivo: `no se identificó ningún mercado para "${entrada.mercado}"` };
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

    const empresa = entrada.datos.empresa
      ? await buscarEmpresa(page, entrada.datos.empresa, registrar)
      : { tocados: [], saltados: [] };
    const generales = await llenarReclamo(page, pantallas.formulario_antes.campos, entrada, mercado.dataItemName);

    const tocados = [...empresa.tocados, ...generales.tocados];
    const saltados = [...empresa.saltados, ...generales.saltados];
    registrar("llenado del reclamo", "ok", { tocados: tocados.length, saltados: saltados.length });

    log("  Campos llenados:");
    tocados.forEach((c) => log(`    ✓ ${c.etiqueta || c.name || c.id}: ${String(c.valor).slice(0, 60)}`));
    if (saltados.length > 0) {
      log("  Campos saltados (revisá si alguno era obligatorio):");
      saltados.forEach((c) => log(`    · ${c.etiqueta || c.name || c.id} — ${c.motivo}`));
    }

    await page.waitForTimeout(500);
    pantallas.formulario_despues = await volcar(page, `07-antes-de-enviar-${slug(mercado.etiqueta)}`);

    // Con el canal abierto (Fase B) esto ya casi no debería pasar: la conversación
    // pregunta por adelantado lo que el formulario exige. Pero el portal puede haber
    // cambiado, o revelar un campo condicional recién ahora — y ahí es donde el agente
    // pregunta EN VIVO, con el navegador abierto, en vez de rendirse.
    let pendientes = await obligatoriosPendientes(page, mercado.dataItemName);

    if (pendientes.length > 0 && canal.activo()) {
      const resueltos = await resolverEnVivo(page, pendientes, pantallas.formulario_antes.campos, registrar);
      tocados.push(...resueltos);
      pendientes = await obligatoriosPendientes(page, mercado.dataItemName);
    }

    if (pendientes.length > 0) {
      registrar("campos obligatorios sin dato", "falla", { pendientes });
      log(
        `\n  Quedan ${pendientes.length} campo(s) obligatorio(s) sin dato en la conversación: ` +
          `${pendientes.join(", ")}.`
      );
      log('  No se clickea "Enviar": completalos vos en el navegador y enviá cuando estés listo.');
      log(`  Dejo el navegador abierto ${ESPERA_PENDIENTES / 60000} minutos para eso.\n`);
      await page.waitForTimeout(ESPERA_PENDIENTES);
      return { ok: true, folio: null, pendientes, tocados, saltados };
    }

    const enviar = page
      .locator(
        'button:has-text("Enviar"), button:has-text("Ingresar reclamo"), ' +
          'button[type="submit"], input[type="submit"]'
      )
      .first();

    if ((await enviar.count()) === 0) {
      return { ok: false, motivo: "no se encontró el botón de envío en pantalla", tocados, saltados };
    }

    if (!(await enviar.isEnabled().catch(() => false))) {
      return {
        ok: false,
        motivo: "el botón de envío quedó deshabilitado — revisá los campos saltados/obligatorios",
        tocados,
        saltados,
      };
    }

    log("\n  Enviando el reclamo…\n");
    const clickeo = await intentar(page, "clic en Enviar", () => enviar.click({ timeout: ESPERA_CORTA }));
    if (!clickeo) {
      return { ok: false, motivo: "no se pudo clickear el botón de envío", tocados, saltados };
    }

    // Corta apenas la red se queda quieta (normalmente mucho antes del tope) en vez de
    // esperar siempre el máximo — la confirmación suele tardar segundos, no ESPERA_CONFIRMACION entero.
    await page.waitForLoadState("networkidle", { timeout: ESPERA_CONFIRMACION }).catch(() => {});
    pantallas.confirmacion = await volcar(page, `08-confirmacion-${slug(mercado.etiqueta)}`);

    const textoConfirmacion = await page.evaluate(() => document.body.innerText).catch(() => "");
    const folio = extraerFolio(textoConfirmacion);

    if (folio) {
      registrar("folio encontrado en pantalla", "ok", { folio });
    } else {
      registrar("folio NO encontrado en pantalla", "falla", {
        detalle: "el reclamo se envió, pero revisá la captura de confirmación y pegalo a mano",
      });
    }

    log(folio ? `\n  Folio: ${folio}` : "\n  No se pudo leer el folio automáticamente — revisá la captura.");
    log(`  Dejo el navegador abierto ${ESPERA_INSPECCION_FINAL / 60000} minutos para que lo revises.\n`);
    await page.waitForTimeout(ESPERA_INSPECCION_FINAL);

    return { ok: true, folio, tocados, saltados };
  } catch (error) {
    registrar("error inesperado", "falla", { detalle: error.message });
    return { ok: false, motivo: error.message };
  } finally {
    log("\nCerrando el navegador…");
    await browser.close();
  }
}

// El módulo se puede requerir como librería (ver llenar_archivo.js, que ejercita
// valorPara/llenarReclamo contra una página local desde
// test/sernac/browser/submit_reclamo_test.exs) sin que eso dispare main() — solo corre
// cuando el archivo se invoca directamente con `node submit_reclamo.js`.
if (require.main === module) {
  // Dos formas de reportar, según quién esté del otro lado:
  //
  //   * modo streaming: una línea `{"tipo":"resultado",…}`, cierre del último de muchos
  //     mensajes que ya se fueron emitiendo. Sin `pantallas` ni capturas: son varios cientos
  //     de KB que a la UI no le sirven y que ya quedaron en el archivo de siempre.
  //   * modo clásico: el JSON completo de una sola vez, que es lo que espera
  //     `Sernac.Browser.Bridge.ejecutar/2` con System.cmd.
  //
  // No usar process.exit() en ninguno: con un JSON grande corta la escritura a stdout a
  // mitad de camino antes de que el pipe termine de flushear, y Elixir recibe JSON
  // truncado — pasó de verdad en una corrida real. Seteando exitCode y dejando que el
  // proceso termine solo, Node espera a que stdout drene primero.
  const reportar = (resultado) => {
    if (canal.activo()) {
      canal.emitir({ tipo: "resultado", ...resultado, pasos });
      // Sin esto el proceso queda vivo indefinidamente: el lector de stdin del canal
      // mantiene el event loop despierto aunque ya no haya nada que esperar.
      process.stdin.pause();
    } else {
      process.stdout.write(
        JSON.stringify({ ...resultado, pasos, pantallas: pantallasGlobal, capturas_en: CAPTURAS }, null, 2)
      );
    }

    process.exitCode = resultado && resultado.ok ? 0 : 1;
  };

  main()
    .then(reportar)
    .catch((error) => reportar({ ok: false, motivo: error.message }));
}

module.exports = { valorPara, llenarReclamo, extraerFolio, formatearFecha, tramoParaMonto, fechaConcreta };
