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
    // En un archivo local sin layout, getBoundingClientRect puede dar 0x0 aunque el
    // elemento sea parte del documento; por eso se acepta también todo lo que no esté
    // explícitamente oculto.
    const visible = (el) => {
      const estilo = window.getComputedStyle(el);
      if (estilo.display === "none" || estilo.visibility === "hidden") return false;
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
