(() => {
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
      navigator.clipboard.writeText(button.dataset.copy).then(() => showToast("✓ Copied to clipboard"));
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
