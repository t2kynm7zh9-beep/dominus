(() => {
  const destinations = [
    ["helpOpenDynamic", "dynamic", "#dynamicContent"],
    ["helpOpenConnect", "connect", "#connect"],
    ["helpOpenProfile", "profile", "#boundaryProfileCard"],
    ["helpOpenIntelligence", "intelligence", "#intelligenceConsentStatus"]
  ];

  for (const [buttonId, tabId, targetSelector] of destinations) {
    const button = document.getElementById(buttonId);
    if (!button) continue;
    button.addEventListener("click", () => {
      if (typeof window.dominusShowTab !== "function") return;
      window.dominusShowTab(tabId);
      if (tabId === "connect") {
        const searchDetails = document.querySelector(".connect-search-details");
        if (searchDetails) searchDetails.open = true;
      }
      window.setTimeout(() => {
        const target = document.querySelector(targetSelector) || document.getElementById(tabId);
        target?.scrollIntoView({
          behavior: window.matchMedia("(prefers-reduced-motion: reduce)").matches ? "auto" : "smooth",
          block: "start"
        });
      }, 80);
    });
  }
})();
