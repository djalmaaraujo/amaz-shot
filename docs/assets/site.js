(() => {
  const PT = {
    "✓ Copied to clipboard": "✓ Copiado",
    "Select": "Selecionar", "Click a mark to select it. Drag to move, Delete removes, arrows nudge.": "Clique numa marcação para selecionar. Arraste para mover, Delete apaga, setas ajustam.",
    "Arrow": "Seta", "Drag to point at something. Shift snaps to 45°.": "Arraste para apontar algo. Shift trava em 45°.",
    "Text": "Texto", "Click and type. Return commits, Shift+Return adds a line.": "Clique e digite. Return confirma, Shift+Return quebra a linha.",
    "Rectangle": "Retângulo", "Drag to frame what matters. Shift makes a square.": "Arraste para destacar o que importa. Shift faz um quadrado.",
    "Oval": "Oval", "Drag to circle it. Shift makes a perfect circle.": "Arraste para circular. Shift faz um círculo perfeito.",
    "Pencil": "Lápis", "Draw freehand.": "Desenhe à mão livre.",
    "Highlighter": "Marca-texto", "Mark text like a real marker: it multiplies, never hides.": "Marque como um marca-texto de verdade: realça sem esconder.",
    "Pixelate": "Pixelar", "Drag over secrets. Blocks are too coarse to read back.": "Arraste sobre segredos. Os blocos são grandes demais para ler de volta.",
    "Steps": "Passos", "Click to drop numbered badges. They count up on their own.": "Clique para pôr números. Eles contam sozinhos.",
    "Spotlight": "Holofote", "Drag to keep one part bright and dim the rest.": "Arraste para deixar uma parte clara e escurecer o resto.",
    "Crop": "Recortar", "Drag the area to keep. Return applies, Esc cancels.": "Arraste a área que fica. Return aplica, Esc cancela.",
    "Capture": "Captura", "The screen is frozen. Drag to select, or click for the whole screen.": "A tela está congelada. Arraste para selecionar, ou clique para a tela toda.",
    "Tab copies a color": "Tab copia uma cor", "Return applies the crop, Esc cancels.": "Return aplica o recorte, Esc cancela.",
    "Your browser blocked the copy — try Download": "O navegador bloqueou a cópia — tente Baixar",
    "✓ Captured — in the app it's on your clipboard now": "✓ Capturado — no app, já estaria no seu clipboard",
    "✓ Cropped": "✓ Recortado", "✓ Image copied to clipboard": "✓ Imagem copiada", "✓ Saved PNG": "✓ PNG salvo",
    "✓ Opened your image — it stays in this tab": "✓ Imagem aberta — ela não sai desta aba",
    "Tab to copy": "Tab copia", "✓ Copied": "✓ Copiado",
    "/month": "/mês", "every month": "todo mês", "every year": "a cada ano",
  };
  window.t = text => (document.documentElement.lang === "pt-BR" && PT[text]) || text;
  try { updatePricing(); } catch (e) { document.documentElement.classList.remove("price-pending"); }

  function updatePricing() {
    const root = document.documentElement;
    const nodes = [...document.querySelectorAll("[data-price]")];
    const pt = root.lang === "pt-BR";
    const initial = nodes.map(node => [node.textContent, node.hidden]);
    const key = "amazshot-pricing";
    const maxAge = 6 * 3600 * 1000;
    const valid = p => p && Number.isInteger(p.price_cents) && p.price_cents > 0;
    const money = cents => "US$" + (cents % 100 ? (cents / 100).toFixed(2).replace(".", pt ? "," : ".") : String(cents / 100));
    const every = months => months === 1 ? t("every month") : months === 12 ? t("every year")
      : months % 12 === 0 ? (pt ? `a cada ${months / 12} anos` : `every ${months / 12} years`)
      : (pt ? `a cada ${months} meses` : `every ${months} months`);

    const render = p => {
      const ends = p.launch_ends_at ? Date.parse(p.launch_ends_at) : NaN;
      const launch = p.launch === true && (isNaN(ends) || Date.now() < ends);
      const interval = every(p.interval_months > 0 ? p.interval_months : 24);
      const bill = `${money(p.price_cents)} ${interval}`;
      const monthly = p.monthly_cents > 0 ? money(p.monthly_cents) : null;
      const until = isNaN(ends) ? null : new Intl.DateTimeFormat(pt ? "pt-BR" : "en-US", { month: "long", day: "numeric", year: "numeric", timeZone: "UTC" }).format(ends);
      const regular = p.regular_price_cents > p.price_cents ? money(p.regular_price_cents) : null;
      const values = {
        "monthly": [monthly || money(p.price_cents), false],
        "per": [monthly ? t("/month") : ` ${interval}`, false],
        "monthly-text": [monthly ? monthly + t("/month") : bill, false],
        "billed": [null, !monthly],
        "bill": [bill, false],
        "regular": [regular, !(launch && regular)],
        "launch": [null, !launch],
        "until-wrap": [null, !until],
        "until": [until, !until],
        "limit": [p.link_limit > 0 ? String(p.link_limit) : null, false],
      };
      return nodes.map((node, i) => {
        const [text, hidden] = values[node.dataset.price] || [null, initial[i][1]];
        return [text == null ? initial[i][0] : text, hidden];
      });
    };
    const differs = (a, b) => a.some(([text, hidden], i) => text !== b[i][0] || hidden !== b[i][1]);
    const apply = p => render(p).forEach(([text, hidden], i) => {
      const node = nodes[i];
      if (hidden !== node.hidden) node.hidden = hidden;
      if (node.children.length === 0 && node.textContent !== text) node.textContent = text;
    });

    let cached = null;
    try { cached = JSON.parse(localStorage.getItem(key) || "null"); } catch (e) {}
    if (cached && valid(cached.data) && nodes.length) apply(cached.data);
    root.classList.remove("price-pending");
    if (cached && valid(cached.data) && Date.now() - cached.at < maxAge && cached.at <= Date.now()) return;
    fetch("https://api.amazshot.cloud/v1/pricing", { headers: { Accept: "application/json" } })
      .then(response => response.ok ? response.json() : null)
      .then(p => {
        if (!valid(p)) return;
        try { localStorage.setItem(key, JSON.stringify({ data: p, at: Date.now(), differs: nodes.length ? differs(render(p), initial) : !!(cached && cached.differs) })); } catch (e) {}
        if (nodes.length) apply(p);
      })
      .catch(() => {});
  }

  document.querySelectorAll("[data-lang]").forEach(link => {
    link.addEventListener("click", () => { try { localStorage.setItem("amazshot-lang", link.dataset.lang); } catch (e) {} });
  });
  const reduced = matchMedia("(prefers-reduced-motion: reduce)").matches;
  const toast = document.getElementById("toast");
  let toastTimer;

  window.showToast = text => {
    toast.textContent = text;
    toast.classList.add("show");
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => toast.classList.remove("show"), 1800);
  };

  document.querySelectorAll("[data-copy]").forEach(button => {
    button.addEventListener("click", () => {
      navigator.clipboard.writeText(button.dataset.copy).then(() => showToast(t("✓ Copied to clipboard")));
    });
  });

  const stage = document.getElementById("stage");
  const scene = document.getElementById("scene");
  if (stage && !reduced) {
    stage.addEventListener("pointermove", e => {
      const r = stage.getBoundingClientRect();
      const x = (e.clientX - r.left) / r.width - 0.5;
      const y = (e.clientY - r.top) / r.height - 0.5;
      scene.style.setProperty("--ry", `${-16 + x * 22}deg`);
      scene.style.setProperty("--rx", `${8 - y * 14}deg`);
    });
    stage.addEventListener("pointerleave", () => {
      scene.style.removeProperty("--ry");
      scene.style.removeProperty("--rx");
    });
  }

  if (!reduced) {
    document.querySelectorAll(".card").forEach(card => {
      card.addEventListener("pointermove", e => {
        const r = card.getBoundingClientRect();
        const x = (e.clientX - r.left) / r.width;
        const y = (e.clientY - r.top) / r.height;
        card.style.setProperty("--cy", `${(x - 0.5) * 14}deg`);
        card.style.setProperty("--cx", `${(0.5 - y) * 14}deg`);
        card.style.setProperty("--mx", `${x * 100}%`);
        card.style.setProperty("--my", `${y * 100}%`);
      });
      card.addEventListener("pointerleave", () => {
        card.style.setProperty("--cx", "0deg");
        card.style.setProperty("--cy", "0deg");
      });
    });
  }

  const observer = new IntersectionObserver(entries => {
    entries.forEach(entry => {
      if (entry.isIntersecting) {
        entry.target.classList.add("seen");
        observer.unobserve(entry.target);
      }
    });
  }, { threshold: 0.12 });
  document.querySelectorAll(".reveal").forEach(el => observer.observe(el));
})();
