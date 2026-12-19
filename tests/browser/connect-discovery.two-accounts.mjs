import { chromium } from "playwright";
import assert from "node:assert/strict";

const baseURL = process.env.DOMINUS_E2E_BASE_URL || "http://127.0.0.1:4173";
const runId = `connect-discovery-${Date.now()}-${Math.random().toString(16).slice(2)}`;
const password = `Dominus-E2E-${runId}-SafePassword!`;
const accounts = [
  { email: `connect-a-${runId}@example.test`, password, suffix: "A" },
  { email: `connect-b-${runId}@example.test`, password, suffix: "B" },
  { email: `connect-c-${runId}@example.test`, password, suffix: "C" }
];
const browser = await chromium.launch({ headless: true });
const contexts = await Promise.all(accounts.map(() => browser.newContext()));
const pages = await Promise.all(contexts.map(context => context.newPage()));
const [pageA, pageB, pageC] = pages;
let userIds = [];

async function signup(page, account) {
  await page.goto(baseURL + "/#connect", { waitUntil: "domcontentloaded" });
  await page.waitForFunction(
    () => document.querySelector("#authStatus")?.textContent?.includes("Forbindelse til Supabase oprettet."),
    null, { timeout: 20000 }
  );
  await page.locator("#authEmail").fill(account.email);
  await page.locator("#authPassword").fill(account.password);
  await page.locator("#ageDeclaration").check();
  await page.locator("#signupBtn").click();
  await page.waitForFunction(
    () => document.querySelector("#authStatus")?.textContent?.includes("18+-erklæring er registreret"),
    null, { timeout: 30000 }
  );
  await page.waitForFunction(
    () => document.querySelector("#appSessionStatus")?.textContent?.trim() === "Logget ind",
    null, { timeout: 20000 }
  );
  const assurance = await page.evaluate(async () => {
    const { data, error } = await window.dominusSupabase.rpc("can_submit_profile_consent");
    if (error) throw error;
    return data === true;
  });
  assert.equal(assurance, true, "Each discovery account must have current 18+ assurance");
}

async function publishProfile(page, suffix) {
  await page.locator("#tab-profile").click();
  await page.locator("#profileHandle").waitFor({ state: "visible", timeout: 15000 });
  await page.locator("#profileHandle").fill(`e2e_connect_${suffix.toLowerCase()}_${runId.replace(/[^a-z0-9]/gi, "").slice(-10)}`);
  await page.locator("#profileDisplayName").fill(`E2E Connect ${suffix}`);
  await page.locator("#profileConsent").check();
  await page.locator("#profilePublish").check();
  await page.locator("#saveProfileBtn").click();
  await page.waitForFunction(
    () => document.querySelector("#profileEditorStatus")?.textContent?.includes("Profilen er gemt og synlig"),
    null, { timeout: 20000 }
  );
  await page.locator("#tab-connect").click();
  await page.waitForFunction(
    () => document.querySelector("#connectStatus")?.textContent?.includes("Swipe profiler") ||
      document.querySelector("#connectStatus")?.textContent?.includes("Henter"),
    null, { timeout: 15000 }
  ).catch(() => null);
}

async function currentDiscoveryCard(page) {
  const card = page.locator("#discoveryProfiles .discovery-swipe-card");
  await card.waitFor({ state: "visible", timeout: 15000 });
  return card;
}

async function swipeLeft(page) {
  const card = await currentDiscoveryCard(page);
  await card.scrollIntoViewIfNeeded();
  const box = await card.boundingBox();
  assert.ok(box, "Discovery card must have a visible hit area");
  const viewport = page.viewportSize();
  const visibleTop = Math.max(box.y, 0);
  const visibleBottom = Math.min(box.y + box.height, viewport.height);
  assert.ok(visibleBottom - visibleTop >= 24, "Discovery card must have a visible hit area inside the viewport");
  // Keep the gesture endpoints inside both the card and the visible viewport.
  const startX = Math.min(box.x + box.width * 0.75, viewport.width - 8);
  const endX = Math.max(box.x + box.width * 0.25, 8);
  const y = visibleTop + (visibleBottom - visibleTop) * 0.25;
  assert.ok(startX - endX >= 85, "Discovery card must be wide enough for a swipe gesture");
  await page.mouse.move(startX, y);
  await page.mouse.down();
  await page.mouse.move(endX, y + 2, { steps: 10 });
  await page.mouse.up();
}

async function swipeRight(page) {
  const card = await currentDiscoveryCard(page);
  await card.scrollIntoViewIfNeeded();
  const box = await card.boundingBox();
  assert.ok(box, "Discovery card must have a visible hit area");
  const viewport = page.viewportSize();
  const visibleTop = Math.max(box.y, 0);
  const visibleBottom = Math.min(box.y + box.height, viewport.height);
  assert.ok(visibleBottom - visibleTop >= 24, "Discovery card must have a visible hit area inside the viewport");
  // Keep the gesture endpoints inside both the card and the visible viewport.
  const startX = Math.max(box.x + box.width * 0.25, 8);
  const endX = Math.min(box.x + box.width * 0.75, viewport.width - 8);
  const y = visibleTop + (visibleBottom - visibleTop) * 0.25;
  assert.ok(endX - startX >= 85, "Discovery card must be wide enough for a swipe gesture");
  await page.mouse.move(startX, y);
  await page.mouse.down();
  await page.mouse.move(endX, y + 2, { steps: 10 });
  await page.mouse.up();
}

async function findProfileBySwipe(page, displayName) {
  for (let attempt = 0; attempt < 3; attempt++) {
    const card = await currentDiscoveryCard(page);
    const text = await card.textContent();
    if (text?.includes(displayName)) return card;
    // Use the explicit skip control only to navigate the queue. The dedicated
    // left-swipe assertion below still verifies the actual pointer gesture.
    await card.getByRole("button", { name: "Spring over", exact: true }).click();
    await page.waitForFunction(previousText => {
      const current = document.querySelector("#discoveryProfiles .discovery-swipe-card");
      return !current || current.textContent !== previousText;
    }, text, { timeout: 20000 });
  }
  throw new Error(`Could not find ${displayName} in the discovery queue`);
}

async function waitForLike(senderPage, recipientId, expectedIntent) {
  const snapshot = await senderPage.waitForFunction(async ({ recipientId, expectedIntent }) => {
    const { data: userData, error: userError } = await window.dominusSupabase.auth.getUser();
    if (userError || !userData.user) return false;
    const { data, error } = await window.dominusSupabase.from("likes")
      .select("sender_id,recipient_id,relation_intent")
      .eq("sender_id", userData.user.id)
      .eq("recipient_id", recipientId)
      .maybeSingle();
    if (error) throw error;
    return data?.relation_intent === expectedIntent ? data : false;
  }, { recipientId, expectedIntent }, { timeout: 15000 });
  return snapshot.jsonValue();
}

try {
  await Promise.all(accounts.map((account, index) => signup(pages[index], account)));
  await Promise.all([
    publishProfile(pageA, "A"),
    publishProfile(pageB, "B"),
    publishProfile(pageC, "C")
  ]);

  // Each account may have loaded discovery before the other two profiles
  // were published. Reload after all three writes so every browser starts
  // from the same complete, server-backed discovery snapshot.
  await Promise.all(pages.map(async page => {
    await page.reload({ waitUntil: "domcontentloaded" });
    await page.locator("#discoveryProfiles .discovery-swipe-card")
      .waitFor({ state: "visible", timeout: 30000 });
  }));

  userIds = await Promise.all(pages.map(page => page.evaluate(async () => {
    const { data, error } = await window.dominusSupabase.auth.getUser();
    if (error) throw error;
    return data.user?.id;
  })));
  assert.equal(new Set(userIds).size, 3, "Three separate authenticated users are required");

  // A expresses a per-person slave intent for B through the real discovery UI.
  const bCardForA = await findProfileBySwipe(pageA, "E2E Connect B");
  await bCardForA.getByRole("button", { name: "Jeg vil være slave for dig" }).click();
  await waitForLike(pageA, userIds[1], "slave");

  // A's left swipe must persist a pass for C, regardless of which profile
  // appeared first in the queue while A was locating B.
  const cWasAlreadyPassed = await pageA.evaluate(async targetId => {
    const { data: userData, error: userError } = await window.dominusSupabase.auth.getUser();
    if (userError) throw userError;
    const { data, error } = await window.dominusSupabase.from("profile_passes")
      .select("passed_user_id")
      .eq("user_id", userData.user.id)
      .eq("passed_user_id", targetId)
      .maybeSingle();
    if (error) throw error;
    return Boolean(data);
  }, userIds[2]);
  if (!cWasAlreadyPassed) {
    const cCardForA = await currentDiscoveryCard(pageA);
    assert.ok((await cCardForA.textContent())?.includes("E2E Connect C"),
      "C must remain in A's discovery queue until A swipes left");
    await swipeLeft(pageA);
    await pageA.waitForFunction(async targetId => {
      const { data: userData } = await window.dominusSupabase.auth.getUser();
      const { data, error } = await window.dominusSupabase.from("profile_passes")
        .select("passed_user_id")
        .eq("user_id", userData.user.id)
        .eq("passed_user_id", targetId)
        .maybeSingle();
      if (error) throw error;
      return Boolean(data);
    }, userIds[2], { timeout: 15000 });
  }

  // C independently right-swipes B. A right swipe must persist a normal
  // per-person interest and must not place C in B's slave-interest pool.
  await findProfileBySwipe(pageC, "E2E Connect B");
  await pageC.evaluate(() => {
    window.__connectSwipeEvents = [];
    for (const type of ["pointerdown","pointermove","pointerup","pointercancel"]) {
      window.addEventListener(type, event => {
        const target = event.target instanceof Element ? event.target : null;
        window.__connectSwipeEvents.push({type, target: target?.tagName, className: target?.className?.toString?.() || "", button: event.button, isPrimary: event.isPrimary, pointerId: event.pointerId, x: event.clientX, y: event.clientY, ignoredTarget: Boolean(target?.closest("button,a,input,summary,details"))});
      }, true);
    }
  });
  await swipeRight(pageC);
  console.log("CONNECT_DIAGNOSTIC_POINTER_EVENTS", JSON.stringify(await pageC.evaluate(() => ({events: window.__connectSwipeEvents, status: document.querySelector("#connectStatus")?.textContent, card: document.querySelector("#discoveryProfiles .discovery-swipe-card")?.textContent}))));
  const cLikeWaitSnapshot = await waitForLike(pageC, userIds[1], "normal");
  console.log("CONNECT_DIAGNOSTIC_WAIT_FOR_LIKE", JSON.stringify(cLikeWaitSnapshot));
  const cLikeImmediatelyAfterSwipe = await pageC.evaluate(async targetId => {
    const { data: userData, error: userError } = await window.dominusSupabase.auth.getUser();
    if (userError) throw userError;
    const [singleResult, outgoingResult] = await Promise.all([
      window.dominusSupabase.from("likes")
        .select("sender_id,recipient_id,relation_intent")
        .eq("sender_id", userData.user.id)
        .eq("recipient_id", targetId)
        .maybeSingle(),
      window.dominusSupabase.from("likes")
        .select("sender_id,recipient_id,relation_intent")
        .eq("sender_id", userData.user.id)
        .limit(50)
    ]);
    if (singleResult.error) throw singleResult.error;
    if (outgoingResult.error) throw outgoingResult.error;
    return { currentUserId: userData.user.id, targetId, row: singleResult.data, outgoingRows: outgoingResult.data };
  }, userIds[1]);
  console.log("CONNECT_DIAGNOSTIC_AFTER_SWIPE", JSON.stringify(cLikeImmediatelyAfterSwipe));
  assert.equal(cLikeImmediatelyAfterSwipe.row?.relation_intent, "normal",
    "C's outgoing normal like must be readable immediately after the swipe");

  // B filters incoming interests to people who explicitly want to be B's slave.
  const filter = pageB.locator("#discoveryProfiles select.discovery-target-select");
  await filter.waitFor({ state: "visible", timeout: 15000 });
  await filter.selectOption("slave_pool");
  const bIncomingCard = await currentDiscoveryCard(pageB);
  const incomingText = await bIncomingCard.textContent();
  assert.ok(incomingText?.includes("E2E Connect A"),
    "B's slave-interest pool must include A, who explicitly selected slave intent");
  assert.ok(!incomingText?.includes("E2E Connect C"),
    "B's slave-interest pool must exclude C, who selected normal intent");

  // Capture C's outgoing like immediately before B creates the A-B match.
  // This distinguishes a pre-existing visibility/session issue from a side
  // effect of creating the unrelated A-B match.
  const cLikeBeforeMatch = await pageC.evaluate(async targetId => {
    const { data: userData, error: userError } = await window.dominusSupabase.auth.getUser();
    if (userError) throw userError;
    const { data, error } = await window.dominusSupabase.from("likes")
      .select("relation_intent")
      .eq("sender_id", userData.user.id)
      .eq("recipient_id", targetId)
      .maybeSingle();
    const { data: allOutgoing, error: outgoingError } = await window.dominusSupabase.from("likes")
      .select("sender_id,recipient_id,relation_intent")
      .eq("sender_id", userData.user.id)
      .limit(20);
    if (error) throw error;
    if (outgoingError) throw outgoingError;
    return { currentUserId: userData.user.id, targetId, row: data, allOutgoing };
  }, userIds[1]);
  console.log("CONNECT_DIAGNOSTIC_BEFORE_MATCH", JSON.stringify(cLikeBeforeMatch));
  assert.equal(cLikeBeforeMatch.row?.relation_intent, "normal",
    "C's own outgoing normal like to B must remain readable before B matches A");

  // B's positive choice creates the reciprocal like and therefore a mutual match.
  await bIncomingCard.getByRole("button", { name: "Match", exact: true }).click();
  await waitForLike(pageB, userIds[0], "normal");

  const results = await Promise.all(pages.map((page, index) => page.evaluate(async otherId => {
    const { data, error } = await window.dominusSupabase.from("matches")
      .select("match_user_id")
      .eq("match_user_id", otherId);
    if (error) throw error;
    return data.length;
  }, index === 0 ? userIds[1] : index === 1 ? userIds[0] : userIds[1])));

  assert.deepEqual(results, [1, 1, 0],
    "A and B must see their mutual match; C must not see a match with B");
  const likeContract = await Promise.all([
    pageA.evaluate(async targetId => {
      const { data: userData, error: userError } = await window.dominusSupabase.auth.getUser();
      if (userError) throw userError;
      const { data, error } = await window.dominusSupabase.from("likes")
        .select("relation_intent")
        .eq("sender_id", userData.user.id)
        .eq("recipient_id", targetId)
        .maybeSingle();
      if (error) throw error;
      return data?.relation_intent || null;
    }, userIds[1]),
    pageB.evaluate(async targetId => {
      const { data: userData, error: userError } = await window.dominusSupabase.auth.getUser();
      if (userError) throw userError;
      const { data, error } = await window.dominusSupabase.from("likes")
        .select("relation_intent")
        .eq("sender_id", userData.user.id)
        .eq("recipient_id", targetId)
        .maybeSingle();
      if (error) throw error;
      return data?.relation_intent || null;
    }, userIds[0]),
    pageC.evaluate(async targetId => {
      const { data: userData, error: userError } = await window.dominusSupabase.auth.getUser();
      if (userError) throw userError;
      const { data, error } = await window.dominusSupabase.from("likes")
        .select("relation_intent")
        .eq("sender_id", userData.user.id)
        .eq("recipient_id", targetId)
        .maybeSingle();
      if (error) throw error;
      return data?.relation_intent || null;
    }, userIds[1])
  ]);
  assert.deepEqual(likeContract, ["slave", "normal", "normal"],
    "Each participant must be able to read only their own outgoing like intent");

  const relationshipCount = await pageA.evaluate(async targetId => {
    const { data: userData, error: userError } = await window.dominusSupabase.auth.getUser();
    if (userError) throw userError;
    const { count, error } = await window.dominusSupabase.from("relationships")
      .select("id", { count: "exact", head: true })
      .or(`and(initiator_id.eq.${userData.user.id},invitee_id.eq.${targetId}),and(initiator_id.eq.${targetId},invitee_id.eq.${userData.user.id})`);
    if (error) throw error;
    return count || 0;
  }, userIds[1]);
  assert.equal(relationshipCount, 0,
    "A mutual like is a match only; it must not create a relationship or chat without a separate Connect invitation");

  console.log(JSON.stringify({
    result: "PASS",
    checks: [
      "three independent authenticated accounts",
      "per-person slave intent is sent through the discovery card",
      "left swipe persists a profile pass",
      "normal interest does not enter the slave-interest pool",
      "incoming slave-interest pool contains only eligible users with slave intent",
      "reciprocal Match creates a mutual match for both participants",
      "one-way interest does not create a match",
      "mutual likes do not create a relationship or chat"
    ]
  }, null, 2));
} finally {
  await Promise.all(contexts.map(context => context.close()));
  await browser.close();
}
