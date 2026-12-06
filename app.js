(() => {
  const tabs = [...document.querySelectorAll('#tabs [role="tab"]')];
  const panels = [...document.querySelectorAll('[role="tabpanel"]')];
  const toastHost = document.getElementById('toast');

  function showTab(id, focus = false) {
    const activeTab = tabs.find(tab => tab.dataset.tab === id)
      || (id === 'roulette' || id === 'intelligence' ? tabs.find(tab => tab.dataset.tab === 'dynamic') : null);
    const activePanel = panels.find(panel => panel.id === id);
    if (!activeTab || !activePanel) return;

    tabs.forEach(tab => {
      const selected = tab === activeTab;
      tab.classList.toggle('active', selected);
      tab.setAttribute('aria-selected', String(selected));
      tab.tabIndex = selected ? 0 : -1;
    });
    panels.forEach(panel => panel.classList.toggle('hidden', panel !== activePanel));
    if (focus) activeTab.focus();
  }
  window.dominusShowTab = id => showTab(id);
  document.getElementById('rouletteBackToConnections')?.addEventListener('click', () => showTab('dynamic'));
  document.getElementById('intelligenceBackToConnections')?.addEventListener('click', () => showTab('dynamic'));

  tabs.forEach((tab, index) => {
    tab.addEventListener('click', () => showTab(tab.dataset.tab));
    tab.addEventListener('keydown', event => {
      let next = index;
      if (event.key === 'ArrowRight') next = (index + 1) % tabs.length;
      else if (event.key === 'ArrowLeft') next = (index - 1 + tabs.length) % tabs.length;
      else if (event.key === 'Home') next = 0;
      else if (event.key === 'End') next = tabs.length - 1;
      else return;
      event.preventDefault();
      showTab(tabs[next].dataset.tab, true);
    });
  });

  window.dominusToast = message => {
    if (!toastHost) return;
    toastHost.textContent = String(message);
    toastHost.style.display = 'block';
    window.clearTimeout(window.dominusToastTimer);
    window.dominusToastTimer = window.setTimeout(() => {
      toastHost.style.display = 'none';
    }, 2600);
  };

  const giftButton = document.getElementById('giftBtn');
  const giftArea = document.getElementById('giftArea');
  giftButton?.addEventListener('click', () => {
    if (!giftArea) return;
    giftArea.replaceChildren();
    const note = document.createElement('div');
    note.className = 'notice';
    note.textContent = 'Gavefunktionen er kun en visuel demo. Der oprettes ingen ordre, og der trækkes ingen betaling.';
    giftArea.append(note);
  });

  if ('serviceWorker' in navigator) {
    window.addEventListener('load', () => {
      navigator.serviceWorker.register('./sw.js').catch(() => {
        // The app remains usable online if offline support cannot be installed.
      });
    });
  }
})();
