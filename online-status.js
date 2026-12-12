(() => {
  const client = window.dominusSupabase;
  if (!client) return;

  let userId = null;
  let timer = null;
  let busy = false;
  let refreshQueued = false;
  let authSequence = 0;
  let lifecycleSequence = 0;

  const targets = () => [...new Set(
    [...document.querySelectorAll("[data-online-user-id]")]
      .map(item => item.dataset.onlineUserId)
      .filter(Boolean)
  )];

  function paint(onlineIds) {
    document.querySelectorAll("[data-online-user-id]").forEach(host => {
      host.querySelectorAll(".online-presence").forEach(item => item.remove());
      if (!onlineIds.has(host.dataset.onlineUserId)) return;
      const label = document.createElement("span");
      label.className = "online-presence";
      label.setAttribute("aria-label", "Online");
      const dot = document.createElement("span");
      dot.className = "online-presence-dot";
      dot.setAttribute("aria-hidden", "true");
      label.append(dot, document.createTextNode("Online"));
      const heading = host.querySelector("h2,h3");
      if (heading) heading.append(" ", label);
      else host.prepend(label);
    });
  }

  async function goOffline() {
    paint(new Set());
    if (!userId) return;
    try { await client.rpc("clear_my_online_presence"); } catch (_) {}
  }

  async function refresh() {
    if (document.visibilityState !== "visible") return;
    if (busy) {
      refreshQueued = true;
      return;
    }
    busy = true;
    const runSequence = lifecycleSequence;
    const isCurrent = () => runSequence === lifecycleSequence && document.visibilityState === "visible";
    try {
      const { data, error } = await client.auth.getSession();
      if (!isCurrent()) return;
      if (error) throw error;
      const nextUserId = data.session?.user?.id || null;
      userId = nextUserId;
      if (!userId) {
        paint(new Set());
        return;
      }

      await loadMyVisibility(isCurrent);
      if (!isCurrent()) return;
      const { error: heartbeatError } = await client.rpc("set_my_online_presence");
      if (!isCurrent()) return;
      if (heartbeatError) throw heartbeatError;
      const ids = targets().filter(id => id !== userId);
      if (!ids.length) {
        paint(new Set());
        return;
      }
      const { data: online, error: statusError } = await client.rpc("get_online_status", {
        p_user_ids: ids
      });
      if (!isCurrent()) return;
      if (statusError) throw statusError;
      paint(new Set((online || []).map(row => row.user_id)));
    } catch (_) {
      // Fail closed: never show a cached or unverified online indicator.
      if (isCurrent()) paint(new Set());
    } finally {
      busy = false;
      if (refreshQueued) {
        refreshQueued = false;
        refresh();
      }
    }
  }

  async function loadMyVisibility(isCurrent) {
    const { data, error } = await client.rpc("get_my_online_visibility");
    if (error) throw error;
    if (!isCurrent()) return;
    const enabled = new Set((data || []).map(row => row.relationship_id));
    document.querySelectorAll("[data-relationship-online-toggle]").forEach(input => {
      input.checked = enabled.has(input.dataset.relationshipOnlineToggle);
    });
  }

  function start() {
    if (timer) window.clearInterval(timer);
    refresh();
    // Refresh relationship-scoped indicators frequently enough to reflect an opt-in change without requiring a page reload.
    timer = window.setInterval(refresh, 10000);
  }

  // CONNECT cards are rendered asynchronously after auth/profile loading.
  // Refresh only when a new eligible card enters the DOM; presence badges
  // themselves do not match this observer and cannot create an update loop.
  const observer = new MutationObserver(records => {
    const addedEligibleCard = records.some(record =>
      [...record.addedNodes].some(item =>
        item.nodeType === 1 &&
        (item.matches?.("[data-online-user-id]") || item.querySelector?.("[data-online-user-id]"))
      )
    );
    if (addedEligibleCard) refresh();
  });
  observer.observe(document.body, { childList: true, subtree: true });

  document.addEventListener("visibilitychange", () => {
    lifecycleSequence += 1;
    if (document.visibilityState === "hidden") goOffline();
    else refresh();
  });
  window.addEventListener("pagehide", () => {
    lifecycleSequence += 1;
    goOffline();
  });
  window.addEventListener("dominus:online-preference-changed", refresh);
  client.auth.onAuthStateChange((_event, session) => {
    const sequence = ++authSequence;
    const nextUserId = session?.user?.id || null;
    // Leave Supabase's auth-state lock before making RPC/getSession calls.
    window.setTimeout(() => {
      if (sequence !== authSequence) return;
      lifecycleSequence += 1;
      // The old account's heartbeat expires automatically; an RPC after the
      // auth switch would run as the new account and could clear the wrong row.
      userId = nextUserId;
      paint(new Set());
      refresh();
    }, 0);
  });
  start();
})();
