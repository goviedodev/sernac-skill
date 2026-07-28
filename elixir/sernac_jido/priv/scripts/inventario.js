// Extracción de la estructura de una pantalla: campos de formulario y elementos
// clickeables, con los datos necesarios para construir un selector confiable.
//
// Vive aparte de descubrir.js para poder probarlo contra páginas locales
// (ver inventariar_archivo.js y test/sernac/browser/bridge_test.exs) en vez de tener
// que ejercitarlo contra el portal real del SERNAC.

/**
 * Vuelca lo que hay en la pantalla. Es el corazón del descubrimiento: de acá salen los
 * selectores reales que reemplazan a los tentativos del SKILL.md.
 *
 * @param {import('playwright').Page} page
 */
async function inventario(page) {
  return page.evaluate(() => {
    // Se recorre el elemento Y TODOS sus ancestros: `display: none` no se hereda al
    // estilo computado del hijo, así que un input perfectamente "visible" puede estar
    // dentro de un contenedor oculto. Mirar solo su propio estilo hacía que el portal
    // SERNAC reportara como obligatorios campos condicionales que nunca están en
    // pantalla ("Sucursal", "Canal de venta") — y el agente terminaba preguntándolos.
    //
    // A propósito NO se usa getBoundingClientRect/offsetParent: en un archivo local sin
    // layout pueden dar 0x0 o null aunque el elemento sí forme parte del documento, y
    // los tests corren contra file:// (ver test/support/fixtures/formulario_ejemplo.html).
    // El estilo computado es determinístico en ambos contextos.
    const visible = (el) => {
      for (let nodo = el; nodo && nodo.nodeType === 1; nodo = nodo.parentElement) {
        const estilo = window.getComputedStyle(nodo);
        if (estilo.display === "none" || estilo.visibility === "hidden") return false;
      }
      return true;
    };

    const etiquetaDe = (el) => {
      if (el.id) {
        const lbl = document.querySelector(`label[for="${CSS.escape(el.id)}"]`);
        if (lbl) return lbl.innerText.trim();
      }
      const padre = el.closest("label");
      if (padre) return padre.innerText.trim();
      if (el.getAttribute("aria-label")) return el.getAttribute("aria-label").trim();
      return null;
    };

    const campos = [...document.querySelectorAll("input, select, textarea")]
      .filter(visible)
      .filter((el) => el.type !== "hidden")
      .map((el) => ({
        tag: el.tagName.toLowerCase(),
        type: el.type || null,
        name: el.name || null,
        id: el.id || null,
        placeholder: el.placeholder || null,
        required: el.required || false,
        etiqueta: etiquetaDe(el),
        opciones:
          el.tagName === "SELECT"
            ? [...el.options].slice(0, 30).map((o) => ({ value: o.value, texto: o.text.trim() }))
            : null,
      }));

    const clickeables = [...document.querySelectorAll("button, a, [role=button]")]
      .filter(visible)
      .map((el) => ({
        tag: el.tagName.toLowerCase(),
        texto: (el.innerText || el.value || "").trim().slice(0, 80),
        id: el.id || null,
        clases: el.className && typeof el.className === "string" ? el.className : null,
        href: el.getAttribute("href"),
      }))
      .filter((el) => el.texto || el.id);

    return { campos, clickeables, titulo: document.title };
  });
}

module.exports = { inventario };
