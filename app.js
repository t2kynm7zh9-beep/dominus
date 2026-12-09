(() => {
  const tabs = [...document.querySelectorAll('#tabs [role="tab"]')];
  const panels = [...document.querySelectorAll('[role="tabpanel"]')];
  const toastHost = document.getElementById('toast');

  function showTab(id, focus = false, updateHistory = false) {
    const activeTab = tabs.find(tab => tab.dataset.tab === id && !tab.hidden);
    const activePanel = panels.find(panel => panel.id === id);
    if (!activeTab || !activePanel) return;

    tabs.forEach(tab => {
      const selected = tab === activeTab;
      tab.classList.toggle('active', selected);
      tab.setAttribute('aria-selected', String(selected));
      tab.tabIndex = selected ? 0 : -1;
    });
    panels.forEach(panel => {
      const selected = panel === activePanel;
      panel.classList.toggle('hidden', !selected);
      panel.setAttribute('aria-hidden', String(!selected));
    });
    if (updateHistory && window.location.hash !== '#' + id) {
      window.history.pushState({ dominusTab: id }, '', '#' + id);
    }
    const label = activeTab.querySelector('.tab-label')?.textContent?.trim();
    document.title = label ? 'DOMINUS — ' + label : 'DOMINUS';
    if (focus) activeTab.focus();
  }

  window.dominusShowTab = id => showTab(id, false, true);

  const initialTab = window.location.hash.slice(1);
  showTab(panels.some(panel => panel.id === initialTab) ? initialTab : 'connect');
  window.addEventListener('popstate', () => {
    const requestedTab = window.location.hash.slice(1);
    showTab(panels.some(panel => panel.id === requestedTab) ? requestedTab : 'connect');
  });

  tabs.forEach((tab, index) => {
    tab.addEventListener('click', () => showTab(tab.dataset.tab, false, true));
    tab.addEventListener('keydown', event => {
      const availableTabs = tabs.filter(item => !item.hidden);
      const currentIndex = availableTabs.indexOf(tab);
      if (currentIndex < 0) return;
      let next = currentIndex;
      if (event.key === 'ArrowRight') next = (currentIndex + 1) % availableTabs.length;
      else if (event.key === 'ArrowLeft') next = (currentIndex - 1 + availableTabs.length) % availableTabs.length;
      else if (event.key === 'Home') next = 0;
      else if (event.key === 'End') next = availableTabs.length - 1;
      else return;
      event.preventDefault();
      showTab(availableTabs[next].dataset.tab, true, true);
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

  if ('serviceWorker' in navigator) {
    window.addEventListener('load', () => {
      navigator.serviceWorker.register('./sw.js').catch(() => {
        // The app remains usable online if offline support cannot be installed.
      });
    });
  }
})();
